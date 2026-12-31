import io
import json
import os
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

import ghcr_diagnostics as diag
import server_release


class DiagnosticsTests(unittest.TestCase):
    def test_push_stops_and_records_statuses(self):
        image = "ghcr.io/kalanod/dvizhh/mlflow:0.1.1"
        log = ("457314a949a5: Layer already exists\n845dac646cb9: Pushed\n"
               "825ef6e111a7: Mounted from kalanod/dvizhh/auth-api\nmanifest blob unknown")
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "output"
            with (
                patch.dict(os.environ, GITHUB_OUTPUT=str(output)),
                patch("server_release.subprocess.run",
                      side_effect=subprocess.CalledProcessError(1, "push", output=log)) as run,
                redirect_stdout(io.StringIO()),
                self.assertRaises(subprocess.CalledProcessError),
            ):
                server_release.push_image(image)
            run.assert_called_once()
            fields = dict(line.split("=", 1) for line in output.read_text().splitlines())
            self.assertEqual(fields["failed_image"], image)
            self.assertEqual(len(json.loads(fields["layers"])), 3)

    def test_probe_compressed_digest_without_logging_credentials(self):
        config, diff, blob = ("sha256:" + char * 64 for char in "abc")
        stdout = io.StringIO()
        with (
            patch.dict(os.environ, GITHUB_ACTOR="fixture", GH_TOKEN="private-value",
                       FAILED_IMAGE="ghcr.io/kalanod/dvizhh/backend:0.1.1", LAYER_STATUS="{}"),
            patch.object(diag, "local", side_effect=[
                "unknown blob private-value", "overlay2", config, json.dumps([diff]),
                json.dumps([{"Digest": blob, "SourceRepository": "private-value"}]),
            ]),
            patch("http.client.HTTPSConnection") as https,
            redirect_stdout(stdout),
        ):
            response = https.return_value.getresponse.return_value
            response.read.return_value = b'{"token":"private-value"}'
            response.status = 200
            response.getheader.return_value = "ABC:123"
            diag.main()
            calls = https.return_value.request.call_args_list
            self.assertEqual([c.args[0] for c in calls], ["GET", "HEAD", "HEAD"])
            self.assertTrue(calls[2].args[1].endswith("/blobs/" + blob))
            self.assertNotIn("private-value", stdout.getvalue())

    def test_no_guess_when_mapping_is_missing(self):
        with patch.object(diag, "local", return_value=""):
            self.assertEqual(diag.candidates("sha256:" + "a" * 64, "overlay2"), {})
