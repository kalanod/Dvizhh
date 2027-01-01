import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from auto_release import components, main, next_tag, reserve


class AutoReleaseTests(unittest.TestCase):
    def test_scopes(self):
        for path in (
                "app/src/android/app/build.gradle.kts",
                ".github/workflows/android-build.yml",
                ".github/workflows/android.yml",
                ".github/workflows/android-deploy.yml",
                "app/src/lib/main.dart",
                "app/src/pubspec.lock",
                "app/src/assets/icon.png",
                "app/src/config/live.json",
        ):
            self.assertEqual(components([path]), {"app"})
        for path in (
                ".github/workflows/server.yml",
                ".github/workflows/server-build.yml",
                ".github/workflows/server-deploy.yml",
                ".github/ci/server_release.py",
                "server/src/compose.yaml",
                "server/src/web-app/nginx.conf",
                "server/src/backend/alembic/versions/change.py",
        ):
            self.assertEqual(components([path]), {"server"})
        self.assertEqual(
            components(["app/src/lib/a.dart", "server/src/web-app/Dockerfile"]),
            {"app", "server"},
        )

    def test_no_runtime_changes(self):
        self.assertFalse(
            components(
                [
                    "README.md",
                    "server/src/backend/docs/API.md",
                    "server/src/auth-api/tests/test.py",
                    "server/deploy/install.sh",
                    "app/src/test/widget_test.dart",
                    "app/src/ios/Runner/AppDelegate.swift",
                    ".github/workflows/main.yml",
                    "server/src/.env.example",
                ]
            )
        )

    def test_numbering(self):
        self.assertEqual(next_tag("app", ["server-v4.2.1"]), "app-v0.1.0")
        self.assertEqual(
            next_tag(
                "server", ["server-v2.0.10", "server-v2.0.9", "server-v2.0.12-rc"]
            ),
            "server-v2.0.11",
        )
        self.assertEqual(next_tag("app", ["app-v1.999.999"]), "app-v2.0.0")

    @patch("auto_release.subprocess.run")
    @patch("auto_release.git")
    def test_retry_and_stale_commit(self, git, run):
        git.side_effect = ["app-v0.1.1", "same"]
        self.assertEqual(reserve("app", "same"), "app-v0.1.1")
        run.assert_not_called()
        git.side_effect = ["app-v0.1.1", "newer"]
        run.side_effect = subprocess.CalledProcessError(1, "git")
        with self.assertRaises(subprocess.CalledProcessError):
            reserve("app", "older")
        self.assertEqual(
            run.call_args.args[0][:3], ["git", "merge-base", "--is-ancestor"]
        )

    @patch("auto_release.subprocess.run")
    @patch("auto_release.git")
    def test_full_push_range_and_release_target(self, git, run):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "output"
            with patch.dict(
                    os.environ,
                    GITHUB_REF="refs/heads/main",
                    GITHUB_EVENT_NAME="push",
                    GITHUB_REPOSITORY="owner/repo",
                    GITHUB_SHA="after",
                    BEFORE="before",
                    GITHUB_OUTPUT=str(output),
            ):
                git.side_effect = ["after", "server/src/backend/src/foo.py\0", ""]
                main()
                self.assertEqual(output.read_text(), "server=server-v0.1.0\n")
                git.assert_any_call(
                    "diff", "--no-renames", "--name-only", "-z", "before", "after"
                )
                self.assertIn("sha=after", run.call_args.args[0])
                self.assertIn("ref=refs/tags/server-v0.1.0", run.call_args.args[0])

    def test_never_release_on_pr(self):
        with (
            patch.dict(
                os.environ,
                GITHUB_REF="refs/pull/42/merge",
                GITHUB_EVENT_NAME="pull_request",
            ),
            self.assertRaises(RuntimeError),
        ):
            main()
