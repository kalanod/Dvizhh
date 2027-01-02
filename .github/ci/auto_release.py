"""Plan independent release tags from the actual push range, including squashed PRs."""

import os
import re
import subprocess
from pathlib import Path


def components(paths):
    selected = set()
    for path in paths:
        if path.startswith("app/src/"):
            relative = path.removeprefix("app/src/")
            if relative.startswith(
                    ("android/", "lib/", "assets/", "config/", "third_party/")
            ) or relative in ("pubspec.yaml", "pubspec.lock"):
                selected.add("app")
        elif path in {
            ".github/workflows/android-build.yml",
            ".github/workflows/android-deploy.yml",
            ".github/workflows/android.yml",
        }:
            selected.add("app")
        elif path in {
            ".github/workflows/server.yml",
            ".github/workflows/server-build.yml",
            ".github/workflows/server-deploy.yml",
            ".github/ci/server_release.py",
        }:
            selected.add("server")
        elif path.startswith("server/src/"):
            relative = path.removeprefix("server/src/")
            if relative.endswith((".md", ".rst")) or relative.startswith(
                    (".env", "compose.logs", "observability/")
            ):
                continue
            if set(relative.split("/")[:-1]) & {"docs", "tests", "test", "__pycache__"}:
                continue
            selected.add("server")
    return selected


def versions_for(component, tags):
    versions = {}
    for tag in tags:
        match = re.fullmatch(
            rf"{component}-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", tag
        )
        if match:
            versions[tuple(map(int, match.groups()))] = tag
    return versions


def next_tag(component, tags):
    versions = versions_for(component, tags)
    if not versions:
        return f"{component}-v0.1.0"
    major, minor, patch = max(versions)
    carry, patch = divmod(patch + 1, 1000)
    carry, minor = divmod(minor + carry, 1000)
    return f"{component}-v{major + carry}.{minor}.{patch}"


def git(*args):
    return (
        subprocess.check_output(["git", *args])
        .decode("utf-8", "surrogateescape")
        .strip("\n")
    )


def reserve(component, sha):
    tags = git("tag", "--list", f"{component}-v*").splitlines()
    versions = versions_for(component, tags)
    if versions:
        latest = versions[max(versions)]
        previous = git("rev-parse", "refs/tags/" + latest + "^{commit}")
        if previous == sha:
            return latest
        # A retry of an old workflow must never deploy stale code under a new version.
        subprocess.run(
            ["git", "merge-base", "--is-ancestor", previous, sha], check=True
        )
    tag = next_tag(component, tags)
    subprocess.run(
        [
            "gh",
            "api",
            "--silent",
            "--method",
            "POST",
            f"repos/{os.environ['GITHUB_REPOSITORY']}/git/refs",
            "-f",
            f"ref=refs/tags/{tag}",
            "-f",
            f"sha={sha}",
        ],
        check=True,
    )
    return tag


def main():
    if (
            os.environ["GITHUB_REF"] != "refs/heads/main"
            or os.environ["GITHUB_EVENT_NAME"] != "push"
    ):
        raise RuntimeError("Only main pushes can reserve versions")
    sha = os.environ["GITHUB_SHA"]
    if git("rev-parse", "HEAD") != sha:
        raise RuntimeError("Unexpected checkout")
    before = os.environ["BEFORE"]
    if before == "0" * 40:
        paths = git("ls-tree", "-r", "--name-only", "-z", sha)
    else:
        paths = git("diff", "--no-renames", "--name-only", "-z", before, sha)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as output:
        for component in sorted(components(paths.split("\0"))):
            tag = reserve(component, sha)
            print(f"{component}={tag}", file=output)
            print(f"{component}: {tag} at {sha}")


if __name__ == "__main__":
    main()
