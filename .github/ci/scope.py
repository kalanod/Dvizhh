"""Select checks against the PR merge commit. Merge queues run everything."""

import os
import subprocess


def suites(paths: list[str]) -> tuple[bool, bool]:
    flutter = server = False
    for path in paths:
        if path.startswith(("docs/", ".github/ISSUE_TEMPLATE/")) or path in {
            "README.md",
            "AGENTS.md",
            "LICENSE",
        }:
            continue
        if path.startswith("app/"):
            flutter = True
            if (
                    "/domain/" in path
                    or "/data/" in path
                    or path.startswith(
                (
                        "app/src/lib/core/",
                        "app/src/config/",
                        "app/src/test/core/network/",
                        "app/src/test/support/",
                        "app/src/pubspec.",
                        "app/src/lib/features/updates/",
                )
            )
            ):
                server = True
        elif path.startswith("server/"):
            server = True
            if path.startswith(
                    (
                            "server/src/backend/",
                            "server/src/auth-api/",
                            "server/src/app-updates/",
                            "server/src/compose.yaml",
                            "server/src/web-app/nginx.conf",
                    )
            ):
                flutter = True
        else:
            return True, True
    return flutter, server


if __name__ == "__main__":
    base = os.environ.get("BASE")
    if base:
        changes = subprocess.check_output(
            ["git", "diff", "--no-renames", "--name-only", "-z", base, "HEAD"]
        )
        flutter, server = suites(os.fsdecode(changes).split("\0")[:-1])
    else:
        flutter = server = True
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print(f"flutter={str(flutter).lower()}", file=output)
        print(f"server={str(server).lower()}", file=output)
