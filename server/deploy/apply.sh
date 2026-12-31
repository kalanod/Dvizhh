#!/bin/bash
# SSH forced command. Only published GitHub releases may supply Compose files.
set -euo pipefail
umask 077
export PATH=/usr/local/bin:/usr/bin:/bin
root=/srv/projects/dvizh
deploy=$root/deploy

fail() { echo "$*" >&2; exit 1; }
[[ $# == 0 && -z ${SSH_ORIGINAL_COMMAND:-} ]] || fail "Expected only a release archive on stdin"
[[ -s $root/.env && -r $root/.env ]] || fail "Missing $root/.env"
for key in APP_BIND_HOST APP_PORT; do
    grep -Eq "^[[:blank:]]*(export[[:blank:]]+)?$key[[:blank:]]*=[[:blank:]]*[^[:space:]#]" "$root/.env" ||
        fail "Set $key in $root/.env before deploying"
done
mkdir -p "$deploy/releases" "$deploy/backups"
exec 9>"$deploy/apply.lock"
flock -n 9 || fail "Another deployment is in progress"
stage=$(mktemp -d "$deploy/.incoming.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

# Bound both compressed and decompressed input. Never extract archive paths or modes.
tag=$(python3 -I - "$stage" 3<&0 <<'PY'
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import sys
import tarfile
from urllib.request import Request, urlopen

stage = Path(sys.argv[1]) / "bundle"
stage.mkdir()
expected = {"compose.yaml", "compose.mlflow.prod.yaml", "mlflow/Caddyfile", "VERSION"}
limit = 2 * 1024 * 1024
payload = os.fdopen(3, "rb").read(limit + 1)
if len(payload) > limit:
    sys.exit("Archive too large")
with gzip.GzipFile(fileobj=io.BytesIO(payload)) as compressed:
    data = compressed.read(limit + 1)
if len(data) > limit:
    sys.exit("Uncompressed archive too large")

files = {}
with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as archive:
    for member in archive:
        if member.name not in expected or member.type not in (tarfile.REGTYPE, tarfile.AREGTYPE) or member.sparse is not None:
            sys.exit("Unexpected archive entry")
        expected.remove(member.name)
        files[member.name] = archive.extractfile(member).read()
if expected:
    sys.exit("Incomplete archive")
version = files["VERSION"]
if not re.fullmatch(rb"server-v[0-9]{1,12}\.[0-9]{1,12}\.[0-9]{1,12}\n?", version):
    sys.exit("Invalid release version")
tag = version.decode().rstrip()

url = f"https://api.github.com/repos/kalanod/Dvizhh/releases/tags/{tag}"
with urlopen(Request(url, headers={"Accept": "application/vnd.github+json"}), timeout=20) as response:
    release = json.load(response)
digests = [a.get("digest") for a in release["assets"] if a["name"] == "server.tar.gz" and a["state"] == "uploaded"]
if (release["tag_name"] != tag or release["draft"] or not release["published_at"]
        or digests != ["sha256:" + hashlib.sha256(payload).hexdigest()]):
    sys.exit("Archive does not match the published GitHub release")

for name, content in files.items():
    path = stage / name
    path.parent.mkdir(exist_ok=True)
    path.write_bytes(content)
    path.chmod(0o644)
print(tag)
PY
)
release=$deploy/releases/$tag
bundle=$stage/bundle
ln -s "$root/.env" "$bundle/.env"
if [[ -e $release ]]; then
    diff -qr --no-dereference "$bundle" "$release" >/dev/null || fail "Different bundle already exists for $tag"
else
    mv -T "$bundle" "$release"
fi

cd "$release"
compose=(docker compose -p dvizh --env-file .env -f compose.yaml)
if [[ -f $deploy/mlflow.enabled ]]; then
    # Explicit --profile replaces COMPOSE_PROFILES, so preserve active local stores.
    enabled=$("${compose[@]}" config --services)
    if grep -qx postgres <<< "$enabled"; then compose+=(--profile local-db); fi
    if grep -qx seaweed <<< "$enabled"; then compose+=(--profile local-s3); fi
    compose+=(--profile ml -f compose.mlflow.prod.yaml)
fi

# Check the rendered destination and the live mounts before pulling or starting anything.
deployment=$("${compose[@]}" config --format json | python3 -c '
import json, sys
from ipaddress import IPv4Address
config = json.load(sys.stdin)
services = config["services"]
port, = services["web-app"]["ports"]
host = IPv4Address(port["host_ip"])
if host.is_unspecified or not 1 <= int(port["published"]) <= 65535:
    sys.exit("Expected a specific APP_BIND_HOST and APP_PORT")
if "mlflow" in services and "mlflow-gateway" not in services:
    sys.exit("Enable MLflow using deploy/mlflow.enabled")
db = services["database-init"]["environment"]
media = services["backend"]["environment"]
for service, host in (("postgres", db["POSTGRES_HOST"]), ("pgvector", db["VECTOR_HOST"]),
                      ("seaweed", media.get("S3_ENDPOINT", "").split(":")[0])):
    if not host or (service in services) != (host == service):
        sys.exit("Check host and COMPOSE_PROFILES for " + service)
storage = services["s3-init"]["environment"]
if "seaweed" not in services:
    if storage["SEAWEEDFS_SECRET_KEY"] == "local-storage-admin":
        sys.exit("Set the shared SeaweedFS credentials")
if "postgres" not in services:
    if db["PG_ADMIN_PASSWORD"] == "local-db-admin":
        sys.exit("Set the shared PostgreSQL credentials")
    if any(db[key].startswith("change-me") for key in
           ("POSTGRES_PASSWORD", "VECTOR_PASSWORD", "RECSYS_READER_PASSWORD", "MLFLOW_DATABASE_PASSWORD")):
        sys.exit("Set unique project database passwords")
if "mlflow" in services:
    scheme = "https" if storage["S3_SECURE"].lower() == "true" else "http"
    if services["mlflow"]["environment"]["MLFLOW_S3_ENDPOINT_URL"] != scheme + "://" + media["S3_ENDPOINT"]:
        sys.exit("MLflow must use the provisioned S3 endpoint")
for service in ("postgres", "pgvector", "seaweed", "redis"):
    if service != "redis" and service not in services:
        continue
    print(service)
    target = "/var/lib/postgresql/data" if service in ("postgres", "pgvector") else "/data"
    volume = service + "-data"
    mounts = config["services"][service].get("volumes", [])
    if config["volumes"][volume]["name"] != "dvizh_" + volume or not any(
        m["target"] == target and m["type"] == "volume" and m["source"] == volume for m in mounts
    ):
        sys.exit("Unexpected release volume for " + service)
')
mapfile -t targets <<< "$deployment"
declare -A live
for service in "${targets[@]}"; do
    id=$("${compose[@]}" ps -q "$service")
    [[ $id =~ ^[0-9a-f]{12,64}$ ]] || fail "Expected one running dvizh $service"
    target=/data
    if [[ $service == postgres || $service == pgvector ]]; then
        target=/var/lib/postgresql/data
    fi
    mount=$(docker inspect -f "{{range .Mounts}}{{if eq .Destination \"$target\"}}{{.Name}}{{end}}{{end}}" "$id")
    [[ $mount == "dvizh_${service}-data" ]] || fail "Unexpected live volume for $service"
    live[$service]=$id
done

"${compose[@]}" pull
backup=$(mktemp -d "$deploy/backups/$tag-$(date -u +%Y%m%dT%H%M%SZ).XXXXXXXX")
echo "Saving database dumps in $backup"
if [[ -n ${live[postgres]:-} ]]; then
    for service in postgres pgvector; do
        docker exec "${live[$service]}" sh -ec 'exec pg_dumpall -w -U "$POSTGRES_USER"' |
            gzip > "$backup/$service.sql.gz.partial"
        mv "$backup/$service.sql.gz.partial" "$backup/$service.sql.gz"
    done
else
    # Dump only project databases. Credentials stay in the service environment.
    databases=(main auth vector)
    if [[ -f $deploy/mlflow.enabled ]]; then databases+=(mlflow); fi
    for db in "${databases[@]}"; do
        "${compose[@]}" run --rm --no-deps -T --entrypoint sh database-init -euc '
            export PGCONNECT_TIMEOUT=10 PGHOST="$POSTGRES_HOST" PGPORT="$POSTGRES_PORT"
            export PGUSER="$POSTGRES_USER" PGPASSWORD="$POSTGRES_PASSWORD" PGDATABASE="$POSTGRES_DB"
            case "$1" in
                auth) export PGDATABASE="$AUTH_DB" ;;
                vector) export PGHOST="$VECTOR_HOST" PGPORT="$VECTOR_PORT" PGUSER="$VECTOR_USER" \
                    PGPASSWORD="$VECTOR_PASSWORD" PGDATABASE="$VECTOR_DB" ;;
                mlflow) export PGDATABASE="$MLFLOW_DB" PGUSER="$MLFLOW_USER" PGPASSWORD="$MLFLOW_DATABASE_PASSWORD" ;;
            esac
            exec pg_dump --no-password
        ' dump "$db" | gzip > "$backup/$db.sql.gz.partial"
        mv "$backup/$db.sql.gz.partial" "$backup/$db.sql.gz"
    done
fi

if ! "${compose[@]}" up -d --no-build --wait --wait-timeout 300; then
    fail "Deployment failed. Verify containers and database migrations."
fi
ln -s "$release" "$stage/current.tmp"
mv -Tf "$stage/current.tmp" "$deploy/current"
echo "Deployed $tag"
