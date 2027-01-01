import json
import os
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import server_release as release


class ReleaseTests(unittest.TestCase):
    def test_buildx_failure_stops_without_retry(self):
        with tempfile.TemporaryDirectory() as tmp, patch(
                "server_release.subprocess.run", side_effect=subprocess.CalledProcessError(1, "buildx")
        ) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                release.build_and_push("test:1", {"context": "."}, Path(tmp) / "meta.json")
            run.assert_called_once()

    def test_requires_manifest_digest(self):
        with tempfile.TemporaryDirectory() as tmp, patch("server_release.subprocess.run"):
            metadata = Path(tmp) / "meta.json"
            for value in (None, "sha256:abc"):
                metadata.write_text(json.dumps({
                    "containerimage.digest": value,
                    "containerimage.config.digest": "sha256:" + "a" * 64,
                }))
                with self.assertRaises(ValueError):
                    release.build_and_push("test:1", {"context": "."}, metadata)

    def test_tag(self):
        for tag in ("main", "server-v1", "server-v01.0.0", "server-v1.2.3/xx"):
            with self.assertRaises(ValueError):
                release.plan({}, tag)

    def test_image_identity(self):
        ref = "redis@sha256:" + "f" * 64
        with patch("server_release.subprocess.check_output") as inspect:
            inspect.return_value = json.dumps(["docker.io/library/" + ref, ref])
            self.assertEqual(release.digest("redis:8"), ref)
            with self.assertRaises(ValueError):
                release.digest("other:8")

    def test_storage_profiles(self):
        for profiles, expected in (
                ("", set()),
                ("local-db", {"postgres", "pgvector"}),
                ("local-s3", {"seaweed"}),
                ("local-db,local-s3", {"postgres", "pgvector", "seaweed"}),
        ):
            with self.subTest(profiles=profiles):
                model = json.loads(subprocess.check_output(
                    ["docker", "compose", "--env-file", ".env.example",
                     "config", "--format", "json"],
                    cwd=release.ROOT,
                    env=dict(os.environ, COMPOSE_PROFILES=profiles, POSTGRES_HOST="db.test",
                             VECTOR_HOST="vector.test", S3_ENDPOINT="files.test:8333"),
                ))
                services = model["services"]
                self.assertEqual(set(services) & {"postgres", "pgvector", "seaweed"}, expected)

                self.assertIn("database-init", services)
                self.assertIn("@db.test:", services["auth-api"]["environment"]["DATABASE_URL"])
                self.assertIn(
                    "@vector.test:", services["backend"]["environment"]["VECTOR_DATABASE_URL"]
                )
                for name in ("backend", "app-updates", "app-publisher"):
                    self.assertEqual(
                        services[name]["environment"]["S3_ENDPOINT"], "files.test:8333"
                    )

    def test_credential_isolation(self):
        services = release.source()["services"]
        for name, service in services.items():
            env = service.get("environment", {})
            if name not in {"database-init", "postgres", "pgvector"}:
                self.assertNotIn("ADMIN_PASSWORD", str(env))
            if name not in {"s3-init", "seaweed"}:
                self.assertNotIn("SEAWEEDFS_SECRET_KEY", str(env))
        for name, role in (("app-updates", "reader"), ("app-publisher", "writer"),
                           ("backend", "media"), ("mlflow", "mlflow")):
            service = services[name]
            self.assertEqual(service["depends_on"]["s3-init"]["condition"],
                             "service_completed_successfully")
            mounts = [m for m in service["volumes"] if "credentials" in str(m)]
            self.assertEqual(len(mounts), 1)
            self.assertEqual(mounts[0]["source"], f"{role}-credentials")
            self.assertEqual(mounts[0]["target"], "/credentials")
            self.assertTrue(mounts[0]["read_only"])
        for name in ("backend", "auth-api", "recommendation-service", "mlflow"):
            self.assertEqual(services[name]["depends_on"]["database-init"]["condition"],
                             "service_completed_successfully")

    def test_production_compose(self):
        config = release.source()
        services = config["services"]
        tag = "server-v1.2.3"
        images = release.plan(config, tag)
        self.assertNotIn("nginx", services)
        self.assertEqual(
            services["web-app"]["ports"],
            ["${APP_BIND_HOST:-0.0.0.0}:${APP_PORT:-8080}:8002"],
        )
        self.assertEqual({name for name in services if name.endswith("-init")},
                         {"database-init", "s3-init"})
        self.assertEqual(
            {profile for service in services.values() for profile in service.get("profiles", [])},
            {"local-db", "local-s3", "ml"},
        )
        self.assertIn("s3-init", images)
        self.assertIn("database-init", images)
        self.assertIn("mlflow", images)
        self.assertEqual(
            services["app-publisher"]["image"], services["app-updates"]["image"]
        )
        self.assertIn("seaweed", images)
        self.assertEqual(services["seaweed"]["profiles"], ["local-s3"])
        for name in ("postgres", "pgvector"):
            self.assertEqual(services[name]["profiles"], ["local-db"])
        self.assertIn(
            "${POSTGRES_PASSWORD", services["backend"]["environment"]["DATABASE_URL"]
        )
        self.assertIn(
            "$${POSTGRES_USER}", services["postgres"]["healthcheck"]["test"][1]
        )
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            output = directory / "test.tar.gz"
            with self.assertRaises(ValueError):
                release.bundle(config, tag, directory, output)

            def simulate(command, **kwargs):
                if command[:2] == ["docker", "pull"]:
                    return
                self.assertEqual(command[:3], ["docker", "buildx", "build"])
                self.assertIn("--push", command)
                self.assertNotIn("--load", command)
                self.assertEqual(command[command.index("--platform") + 1], "linux/amd64")
                self.assertEqual(kwargs["cwd"], release.ROOT)
                if command[-1] == ".":
                    self.assertEqual(
                        command[command.index("--file") + 1], "database-init/Dockerfile"
                    )
                self.assertNotIn("--build-context", command)
                metadata = Path(command[command.index("--metadata-file") + 1])
                metadata.write_text(json.dumps({"containerimage.digest": "sha256:" + "b" * 64}))

            with (
                patch("server_release.subprocess.run", side_effect=simulate) as run,
                patch(
                    "server_release.digest",
                    side_effect=lambda image: (
                            image.split(":")[0] + "@sha256:" + "a" * 64
                    ),
                ),
            ):
                release.publish(config, images, directory)
                self.assertEqual(run.call_count, len(images) + 1)
                for name in ("app-publisher", "app-updates"):
                    self.assertEqual(services[name]["image"],
                                     release.REGISTRY + "/app-updates@sha256:" + "b" * 64)
            release.bundle(config, tag, directory, output)

            def runtime(path):
                model = json.loads(
                    subprocess.check_output(
                        [
                            *release.COMPOSE,
                            "-f",
                            str(path),
                            "config",
                            "--no-path-resolution",
                            "--format",
                            "json",
                        ],
                        cwd=release.ROOT,
                    )
                )
                for service in model["services"].values():
                    service.pop("build", None)
                    service.pop("image", None)
                return model

            self.assertEqual(
                runtime("compose.yaml"), runtime(directory / "compose.yaml")
            )
            with tarfile.open(output) as archive:
                self.assertEqual(
                    set(archive.getnames()), {*release.FILES, "VERSION", "compose.yaml"}
                )
                self.assertEqual(json.load(archive.extractfile("compose.yaml")), config)
