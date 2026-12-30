import json
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import server_release as release


class ReleaseTests(unittest.TestCase):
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
        self.assertIn("database-init", images)
        self.assertIn("mlflow", images)
        self.assertEqual(
            services["app-publisher"]["image"], services["app-updates"]["image"]
        )
        self.assertEqual(
            services["minio-init"]["image"], services["app-updates-init"]["image"]
        )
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
            with (
                patch("server_release.subprocess.run") as run,
                patch(
                    "server_release.digest",
                    side_effect=lambda image: (
                        image.split(":")[0] + "@sha256:" + "a" * 64
                    ),
                ),
            ):
                release.publish(config, images, directory)
                self.assertEqual(run.call_count, len(images) + 2)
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
