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
expected = {"compose.yaml", "compose.mlflow.prod.yaml", "app-updates/init.sh", "mlflow/Caddyfile", "VERSION"}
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
    compose+=(--profile ml -f compose.mlflow.prod.yaml)
fi

# Check the rendered destination and the live mounts before pulling or starting anything.
endpoint=$("${compose[@]}" config --format json | python3 -c '
import json, sys
from ipaddress import IPv4Address
config = json.load(sys.stdin)
if "nginx" in config["services"]:
    sys.exit("This release requires the old gateway")
port, = config["services"]["web-app"]["ports"]
host = IPv4Address(port["host_ip"])
if host.is_unspecified or not 1 <= int(port["published"]) <= 65535:
    sys.exit("Expected a specific APP_BIND_HOST and APP_PORT")
print(str(host) + ":" + str(port["published"]))
for service in ("postgres", "pgvector", "minio", "redis"):
    target = "/var/lib/postgresql/data" if service in ("postgres", "pgvector") else "/data"
    volume = service + "-data"
    mounts = config["services"][service].get("volumes", [])
    if config["volumes"][volume]["name"] != "dvizh_" + volume or not any(
        m["target"] == target and m["type"] == "volume" and m["source"] == volume for m in mounts
    ):
        sys.exit("Unexpected release volume for " + service)
')
declare -A live
for service in postgres pgvector minio redis; do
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
for service in postgres pgvector; do
    docker exec "${live[$service]}" sh -ec 'exec pg_dumpall -w -U "$POSTGRES_USER"' |
        gzip > "$backup/$service.sql.gz.partial"
    mv "$backup/$service.sql.gz.partial" "$backup/$service.sql.gz"
done

# First migration only. Leave unrelated containers and non-conflicting listeners alone.
legacy=$(docker ps -q --filter label=com.docker.compose.project=dvizh --filter label=com.docker.compose.service=nginx)
stopped=
if [[ -n $legacy ]]; then
    [[ $legacy =~ ^[0-9a-f]{12,64}$ ]] || fail "Ambiguous legacy nginx containers"
    ports=$(docker port "$legacy" | awk '/\/tcp -> / {print $NF}')
    if grep -Fqx -e "$endpoint" -e "0.0.0.0:${endpoint##*:}" -e "[::]:${endpoint##*:}" <<< "$ports"; then
        docker stop "$legacy"
        stopped=$legacy
    fi
fi

# Docker refuses to restart the old listener if the new one already owns the port.
# Never stop the new application or restore dumps on a failed health check.
if ! "${compose[@]}" up -d --no-build --wait --wait-timeout 300; then
    if [[ -n $stopped ]]; then
        docker start "$stopped" || echo "Could not restart legacy nginx. Check running services." >&2
    fi
    fail "Deployment failed. Verify containers and database migrations."
fi
ln -s "$release" "$stage/current.tmp"
mv -Tf "$stage/current.tmp" "$deploy/current"
echo "Deployed $tag"
