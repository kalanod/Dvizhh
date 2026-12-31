"""Run with python3 server/deploy/test_apply.py on Linux, without Docker or network."""

import hashlib
import io
import json
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path


def bundle(tag, extra=()):
    output = io.BytesIO()
    names = (
        "compose.yaml",
        "compose.mlflow.prod.yaml",
        "mlflow/Caddyfile",
    )
    with tarfile.open(fileobj=output, mode="w:gz") as archive:
        for name in (*names, "VERSION", *extra):
            data = tag.encode() if name == "VERSION" else b"fixture"
            entry = tarfile.TarInfo(name)
            entry.size = len(data)
            archive.addfile(entry, io.BytesIO(data))
    return output.getvalue()


FAKE_DOCKER = r"""
docker() {
    echo "$*" >> "$root/log"
    case "$*" in
        *"config --services") python3 -c 'import json, sys; print(*json.load(sys.stdin)["services"], sep="\n")' < "$root/config.json" ;;
        *"config --format json") cat "$root/config.json" ;;
        compose*" ps -q "*) echo "${!#}" > "$root/service"; echo abcdef123456 ;;
        "ps -q --filter label=com.docker.compose.project=dvizh --filter label=com.docker.compose.service=nginx")
            if [[ -n ${LEGACY:-} ]]; then echo abc123def456; fi ;;
        "ps -q --filter label=com.docker.compose.project=dvizh --filter label=com.docker.compose.service="*)
            echo "${*: -1}" | cut -d= -f3 > "$root/service"
            echo abcdef123456 ;;
        "stop --time 60 abcdef123456") return 0 ;;
        *"pull storage-migration"|*" -T database-init") return 0 ;;
        *"WRITERS_STOPPED=yes storage-migration") [[ -z ${FAIL_COPY:-} ]] ;;
        "port abc123def456") echo "80/tcp -> $LEGACY" ;;
        "stop abc123def456"|"start abc123def456") return 0 ;;
        inspect*) echo "dvizh_$(cat "$root/service")-data${BAD_VOLUME:-}" ;;
        *" -T s3-init") [[ -z ${FAIL_S3:-} ]] ;;
        *" pull") return 0 ;;
        *"pg_dump"*) [[ -z ${FAIL_DUMP:-} ]] && echo SQL ;;
        *" up -d --no-build --wait"*) [[ -z ${FAIL_UP:-} ]] ;;
        *) echo "Unexpected Docker arguments: $*" >&2; return 2 ;;
    esac
}
"""


class DeploymentTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / ".env").write_text("APP_BIND_HOST=127.0.0.1\nAPP_PORT=9001\n")
        web = {"ports": [{"host_ip": "127.0.0.1", "published": "9001"}]}
        config = {"services": {"web-app": web}, "volumes": {}}
        config["services"]["database-init"] = {
            "environment": {"POSTGRES_HOST": "postgres", "VECTOR_HOST": "pgvector"}
        }
        config["services"]["backend"] = {"environment": {"S3_ENDPOINT": "seaweed:8333"}}
        for name in ("postgres", "pgvector", "seaweed", "redis"):
            target = (
                "/data" if name in ("seaweed", "redis") else "/var/lib/postgresql/data"
            )
            mount = {"source": name + "-data", "type": "volume", "target": target}
            config["services"][name] = {"volumes": [mount]}
            config["volumes"][name + "-data"] = {"name": f"dvizh_{name}-data"}
        config["services"]["s3-init"] = {"environment": {
            "S3_SECURE": "false", "SEAWEEDFS_SECRET_KEY": "fixture",
        }}
        (self.root / "config.json").write_text(json.dumps(config))

        # Override boundaries in a temporary copy only. Fail if a replacement no longer applies.
        script = Path(__file__).with_name("apply.sh").read_text()
        for original, replacement in (
            ("root=/srv/projects/dvizh", "root=$PWD\n" + FAKE_DOCKER),
            (
                "from urllib.request import Request, urlopen",
                'from urllib.request import Request\ndef urlopen(*args, **kwargs): return io.StringIO(os.environ["API"])',
            ),
        ):
            self.assertEqual(script.count(original), 1)
            script = script.replace(original, replacement)
        (self.root / "apply.sh").write_text(script)
        self.current = self.root / "deploy/current"

    def deploy(self, tag, *, extra=(), reject=False, bad_digest=False, **env):
        data = bundle(tag, extra)
        digest = "sha256:" + hashlib.sha256(data).hexdigest()
        asset = {
            "name": "server.tar.gz",
            "state": "uploaded",
            "digest": "bad" if bad_digest else digest,
        }
        response = {
            "tag_name": tag,
            "published_at": "2026-01-01",
            "draft": False,
            "assets": [asset],
        }
        result = subprocess.run(
            ["/bin/bash", "apply.sh"],
            cwd=self.root,
            check=False,
            input=data,
            capture_output=True,
            env={"API": json.dumps(response), **env},
            timeout=15,
        )
        self.assertEqual(result.returncode != 0, reject, result.stderr.decode())

    def shared_storage(self):
        path = self.root / "config.json"
        config = json.loads(path.read_text())
        services = config["services"]
        for name in ("postgres", "pgvector", "seaweed"):
            del services[name]
        path.write_text(json.dumps(config))
        self.deploy("server-v1.2.3", reject=True)
        services["database-init"]["environment"].update(POSTGRES_HOST="db", VECTOR_HOST="db",
            PG_ADMIN_PASSWORD="fixture", POSTGRES_PASSWORD="fixture", VECTOR_PASSWORD="fixture",
            RECSYS_READER_PASSWORD="fixture", MLFLOW_DATABASE_PASSWORD="fixture",
        )
        for name in ("backend", "app-updates", "app-publisher"):
            services[name] = {"environment": {
                "S3_ENDPOINT": "storage:8333",
            }}
        path.write_text(json.dumps(config))

    def test_one_time_migration(self):
        self.shared_storage()
        with (self.root / ".env").open("a") as out:
            out.write("DVIZH_STORAGE_MIGRATION=1\n")
        marker = self.root / "deploy/storage-migration.done"
        self.deploy("server-v1.2.3", reject=True, FAIL_COPY="1")
        self.assertFalse(marker.exists())
        log = self.root / "log"
        self.assertNotIn(" up -d ", log.read_text())
        log.write_text("")
        self.deploy("server-v1.2.3")
        commands = log.read_text()
        self.assertLess(commands.index(" -T database-init"), commands.index("stop --time"))
        self.assertLess(commands.index("stop --time"), commands.index("pg_dumpall"))
        self.assertLess(commands.rindex("pg_dumpall"), commands.index("WRITERS_STOPPED=yes"))
        self.assertLess(commands.index("WRITERS_STOPPED=yes"), commands.index(" up -d "))
        self.assertTrue(marker.exists())
        log.write_text("")
        self.deploy("server-v1.2.3")
        self.assertNotIn("stop --time", log.read_text())
        self.assertNotIn("storage-migration", log.read_text())

    def test_shared_storage(self):
        self.shared_storage()
        self.deploy("server-v1.2.3")
        commands = (self.root / "log").read_text()
        self.assertNotIn("pg_dumpall", commands)
        self.assertNotIn("ps -q postgres", commands)
        self.assertIn("ps -q redis", commands)
        self.assertEqual(
            {p.name for p in (self.root / "deploy/backups").glob("*/*.sql.gz")},
            {"main.sql.gz", "auth.sql.gz", "vector.sql.gz"},
        )
        self.deploy("server-v1.2.4", reject=True, FAIL_DUMP="1")
        self.assertEqual(self.current.resolve().name, "server-v1.2.3")

    def test_ml_preserves_local_profiles(self):
        path = self.root / "config.json"
        config = json.loads(path.read_text())
        config["services"].update({
            "mlflow": {"environment": {"MLFLOW_S3_ENDPOINT_URL": "http://seaweed:8333"}},
            "mlflow-gateway": {},
        })
        path.write_text(json.dumps(config))
        (self.root / "deploy").mkdir(exist_ok=True)
        (self.root / "deploy/mlflow.enabled").touch()
        self.deploy("server-v1.2.3")
        commands = (self.root / "log").read_text()
        self.assertIn("--profile local-db --profile local-s3 --profile ml", commands)

    def test_first_migration(self):
        for endpoint, fail in (
            ("127.0.0.1:9001", ""),
            ("0.0.0.0:9001", "1"),
            ("127.0.0.1:9002", ""),
        ):
            with self.subTest(endpoint=endpoint):
                log = self.root / "log"
                log.write_text("")
                self.deploy(
                    "server-v1.2.3", reject=bool(fail), LEGACY=endpoint, FAIL_UP=fail
                )
                commands = log.read_text()
                if endpoint.endswith(":9001"):
                    self.assertLess(
                        commands.rindex("pg_dumpall"),
                        commands.index("stop abc123def456"),
                    )
                    self.assertLess(
                        commands.index("stop abc123def456"), commands.index(" up -d ")
                    )
                else:
                    self.assertNotIn("stop ", commands)
                self.assertEqual("start abc123def456" in commands, bool(fail))

    def test_installer_preserves_settings(self):
        installer = Path(__file__).with_name("install.sh").read_text()
        code = installer.split("<<'PY'\n", 1)[1].split("\nPY\n", 1)[0]
        path = self.root / ".env"
        path.write_text("OTHER=test\nAPP_PORT=9000")
        for _ in range(2):
            subprocess.run(
                ["python3", "-I", "-c", code, str(path), "127.0.0.1", "9001"],
                check=True,
            )
        self.assertEqual(
            path.read_text(), "OTHER=test\nAPP_PORT=9000\nAPP_BIND_HOST=127.0.0.1\n"
        )

    def test_bad_input_never_reaches_docker(self):
        self.deploy("../outside", reject=True)
        self.deploy("server-v1.2.3", extra=("../outside",), reject=True)
        self.deploy("server-v1.2.3", extra=("VERSION",), reject=True)
        self.deploy("server-v1.2.3", bad_digest=True, reject=True)
        self.assertFalse((self.root / "log").exists())

    def test_replay_and_rollback(self):
        old, new = "server-v1.2.3", "server-v2.0.0"
        for tag in (old, old, new, old):
            self.deploy(tag)
            self.assertEqual(
                self.current.resolve(), self.root / "deploy/releases" / tag
            )
        self.assertEqual(
            len(list((self.root / "deploy/backups").glob("*/*.sql.gz"))), 8
        )

    def test_failure_keeps_previous_release(self):
        self.deploy("server-v1.2.3")
        before = self.current.resolve()
        for fault in ("BAD_VOLUME", "FAIL_S3", "FAIL_DUMP", "FAIL_UP"):
            with self.subTest(fault=fault):
                log = self.root / "log"
                log.write_text("")
                self.deploy(
                    "server-v2.0.0",
                    reject=True,
                    LEGACY="127.0.0.1:9001",
                    **{fault: "1"},
                )
                self.assertEqual(self.current.resolve(), before)
                self.assertEqual(" up -d " in log.read_text(), fault == "FAIL_UP")
                self.assertEqual(
                    "stop abc123def456" in log.read_text(), fault == "FAIL_UP"
                )


if __name__ == "__main__":
    unittest.main()
