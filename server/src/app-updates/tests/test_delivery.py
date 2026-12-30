"""Exercise HTTPS publishing through isolated nginx, MinIO and update services."""

import hashlib
import json
import os
import secrets
import shutil
import ssl
import subprocess
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[2]


class DeliveryTest(unittest.TestCase):
    def compose(self, *args):
        return subprocess.check_output(
            [
                "docker",
                "compose",
                "-p",
                self.project,
                "--env-file",
                ".env.example",
                "-f",
                "compose.yaml",
                "-f",
                "app-updates/tests/compose.test.yaml",
                *args,
            ],
            cwd=ROOT,
            env=self.env,
        )

    def setUp(self):
        self.project = "updates-test-" + uuid4().hex[:12]
        certs = Path(self.enterContext(tempfile.TemporaryDirectory()))
        openssl = shutil.which("openssl") or "C:/Program Files/Git/usr/bin/openssl.exe"
        subprocess.run(
            [
                openssl,
                "req",
                "-x509",
                "-nodes",
                "-newkey",
                "rsa:2048",
                "-days",
                "1",
                "-subj",
                "/CN=127.0.0.1",
                "-addext",
                "subjectAltName=IP:127.0.0.1",
                "-keyout",
                "certificate.key",
                "-out",
                "certificate.crt",
            ],
            cwd=certs,
            check=True,
            capture_output=True,
        )
        shutil.copyfile(certs / "certificate.crt", certs / "certificate_ca.crt")
        context = ssl.create_default_context(cafile=str(certs / "certificate.crt"))
        self.opener = urllib.request.build_opener(
            urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=context)
        )
        self.token = secrets.token_hex(32)
        self.env = os.environ | {
            "APP_PUBLISH_TOKEN": self.token,
            "TEST_UPDATE_CERTS": certs.as_posix(),
        }
        self.addCleanup(self.compose, "down", "--volumes", "--timeout", "3")
        self.compose("build", "minio", "app-updates-init", "nginx", "app-publisher", "app-updates")
        self.compose("up", "-d", "--wait", "app-updates", "app-publisher")
        self.compose("run", "--rm", "--no-deps", "-T", "app-updates-init")
        self.compose("up", "-d", "nginx")
        self.base = "https://" + self.compose("port", "nginx", "443").decode().strip()
        self.http = "http://" + self.compose("port", "nginx", "80").decode().strip()
        self.check = self.base + "/updates/v1/check"
        for attempt in range(25):
            try:
                with self.opener.open(self.check, timeout=3) as reply:
                    self.assertEqual(reply.status, 204)
                return
            except OSError:
                if attempt == 24:
                    raise
                time.sleep(1)

    def publish(self, build, content, *, status=200, token=None, base=None, **fields):
        meta = {
            "version": "0.2.0",
            "latest_build": build,
            "release_notes": ["Тест"],
            "size_bytes": len(content),
            "sha256": hashlib.sha256(content).hexdigest(),
            **fields,
        }
        request = urllib.request.Request(
            (base or self.base) + "/updates/v1/publish",
            data=json.dumps(meta).encode() + b"\n" + content,
            headers={
                "Content-Type": "application/octet-stream",
                "Authorization": "Bearer " + (self.token if token is None else token),
            },
        )
        # nginx needs one Docker DNS refresh after the token rotation below.
        for attempt in range(16):
            try:
                with self.opener.open(request, timeout=40) as reply:
                    self.assertEqual(reply.status, status)
                    return json.load(reply)
            except urllib.error.HTTPError as error:
                if status == 503 and error.code == 502 and attempt < 15:
                    error.close()
                    time.sleep(1)
                    continue
                self.assertEqual(error.code, status, error.read())
                return

    def test_delivery(self):
        payload = b"fixture" * 1000000  # exercise multipart storage
        self.publish(3, b"test", base=self.http, status=403)
        self.publish(3, b"test", token="invalid", status=401)
        self.publish(3, b"test", size_bytes=5, status=422)
        self.publish(3, b"test", minimum_build=4, status=422)
        self.publish(3, b"test", sha256="0" * 64, status=422)
        with self.assertRaises(urllib.error.HTTPError) as missing:
            self.opener.open(self.base + "/updates/android/3.apk", timeout=3)
        self.assertEqual(missing.exception.code, 404)
        first = self.publish(3, payload)
        self.assertEqual(first["minimum_build"], 1)
        self.assertEqual(first["api_version"], 1)
        self.assertEqual(self.publish(3, payload), first)
        self.publish(3, b"other", status=409)
        self.publish(2, b"old", status=409)
        self.publish(4, b"old", version="0.1.9", status=409)
        with self.opener.open(self.check) as reply:
            info = json.load(reply)
        self.assertEqual(info, first | {"download_url": "/updates/android/3.apk"})
        with self.opener.open(self.base + info["download_url"]) as reply:
            self.assertEqual(reply.read(), payload)
        upgraded = self.publish(4, b"new", version="0.10.0", api_version=2)
        self.assertEqual(upgraded["minimum_build"], 4)
        self.assertEqual(self.publish(4, b"new", version="0.10.0", api_version=2), upgraded)
        self.publish(5, b"old", version="0.11.0", api_version=1, status=409)
        self.publish(5, b"old", version="0.11.0", api_version=2, minimum_build=3, status=409)
        self.assertEqual(
            self.publish(5, b"ok", version="0.11.0", api_version=2)["minimum_build"], 4
        )
        for weak in ["", "a" * 64]:
            self.env["APP_PUBLISH_TOKEN"] = weak
            self.compose("up", "-d", "--no-deps", "--wait", "app-publisher")
            self.publish(6, b"test", token=weak, status=503)
        with self.opener.open(self.check) as reply:
            self.assertEqual(json.load(reply)["latest_build"], 5)


if __name__ == "__main__":
    unittest.main()
