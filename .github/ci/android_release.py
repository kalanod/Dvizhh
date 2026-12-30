"""Derive the Android release identity from a Git tag, never from mutable CI counters."""

import json
import os
import re
import subprocess
from pathlib import Path


def metadata(tag: str, message: str, api_version: str) -> dict:
    match = re.fullmatch(
        r"app-v(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})", tag
    )
    if not match:
        raise ValueError("Expected app-vX.Y.Z (minor and patch must be below 1000)")
    major, minor, patch = map(int, match.groups())
    build = major * 1_000_000 + minor * 1_000 + patch
    if not 0 < build <= 2_100_000_000:
        raise ValueError("Version outside Android versionCode range")
    if not re.fullmatch("[1-9][0-9]{0,8}", api_version):
        raise ValueError("Invalid API version")

    notes = []
    required = False
    for line in message.splitlines():
        line = line.strip()
        if line.startswith("-----BEGIN "):
            break
        if line.lower().startswith("force-update:"):
            if line != "Force-Update: true":
                raise ValueError(
                    "Use 'Force-Update: true' on a separate line or omit it"
                )
            required = True
        elif line:
            notes.append(line)
    if len(notes) > 12 or any(len(note) > 256 for note in notes):
        raise ValueError("Tag message supports up to 12 lines of 256 characters")
    return {
        "version": tag.removeprefix("app-v"),
        "latest_build": build,
        "api_version": int(api_version),
        "release_notes": notes,
        **({"minimum_build": build} if required else {}),
    }


def main() -> None:
    tag = os.environ["GITHUB_REF_NAME"]
    ref = f"refs/tags/{tag}"
    revision = subprocess.check_output(
        ["git", "rev-parse", f"{ref}^{{commit}}"], text=True
    ).strip()
    if revision != os.environ["GITHUB_SHA"]:
        raise ValueError("Tag no longer matches the triggering commit")
    message = subprocess.check_output(
        [
            "git",
            "for-each-ref",
            "--format=%(if:equals=tag)%(objecttype)%(then)%(contents)%(end)",
            ref,
        ],
        encoding="utf-8",
    )
    config = json.loads(Path("app/src/config/live.json").read_text(encoding="utf-8"))
    if config["API_ORIGIN"] != "https://dvizzh.space":
        raise ValueError("Unexpected release API origin")
    release = metadata(tag, message, config["API_VERSION"])
    Path("release.json").write_text(
        json.dumps(release, ensure_ascii=False), encoding="utf-8"
    )
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        print(f"version={release['version']}", file=output)
        print(f"build={release['latest_build']}", file=output)


if __name__ == "__main__":
    main()
