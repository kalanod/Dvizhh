"""Build the same Compose services used in development and freeze their registry digests."""

import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "server/src"
REGISTRY = "ghcr.io/kalanod/dvizhh"
FILES = ("compose.mlflow.prod.yaml", "mlflow/Caddyfile")
COMPOSE = ["docker", "compose", "--env-file", ".env.example", "--profile", "*"]


def source():
    # Keep variable references intact, including escaped dollars in health checks.
    return json.loads(
        subprocess.check_output(
            [
                *COMPOSE,
                "-f",
                "compose.yaml",
                "config",
                "--no-interpolate",
                "--no-path-resolution",
                "--no-normalize",
                "--format",
                "json",
            ],
            cwd=ROOT,
        )
    )


def plan(config, tag):
    if not re.fullmatch(
        r"server-v(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}", tag
    ):
        raise ValueError("Expected server-vX.Y.Z")
    builds = {}
    images = {}
    services = config["services"]
    for service, spec in services.items():
        build = spec.pop("build", None)
        if build is None:
            continue
        context = build["context"] if isinstance(build, dict) else build
        name = Path(context).name or service
        if name in builds and builds[name] != build:
            raise ValueError(f"Different builds share {name}")
        builds[name] = build
        spec["image"] = f"{REGISTRY}/{name}:{tag.removeprefix('server-v')}"
        images[name] = {"image": spec["image"]}
    for name in images:
        if services[name]["image"] != images[name]["image"]:
            raise ValueError(f"No canonical service for {name}")
    return images


def digest(image):
    refs = json.loads(
        subprocess.check_output(
            ["docker", "image", "inspect", "--format", "{{json .RepoDigests}}", image]
        )
    )
    repo = image.rsplit(":", 1)[0]
    matches = {
        ref.removeprefix("docker.io/library/")
        for ref in refs
        if re.fullmatch(
            re.escape(repo) + r"@sha256:[0-9a-f]{64}",
            ref.removeprefix("docker.io/library/"),
        )
    }
    if len(matches) != 1:
        raise ValueError(f"Cannot identify pushed digest of {image}")
    return matches.pop()


def push_image(image):
    try:
        result = subprocess.run(
            ["docker", "push", image], check=True, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
    except subprocess.CalledProcessError as error:
        output = error.stdout or ""
        print(output, flush=True)
        if os.getenv("GITHUB_OUTPUT"):
            statuses = re.findall(
                r"(?m)^([a-f0-9]{12}): (Pushed|Layer already exists|Mounted from [a-z0-9._/-]+)$",
                output,
            )
            with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as out:
                print(f"failed_image={image}", file=out)
                print(f"layers={json.dumps(dict(statuses))}", file=out)
        raise
    print(result.stdout, flush=True)


def publish(config, images, directory):
    override = directory / "images.json"
    override.write_text(json.dumps({"services": images}))
    subprocess.run(
        [
            *COMPOSE,
            "-f",
            "compose.yaml",
            "-f",
            str(override),
            "build",
            "--pull",
            *images,
        ],
        cwd=ROOT,
        check=True,
    )
    pinned = {}
    for spec in config["services"].values():
        image = spec["image"]
        if image not in pinned:
            if image.startswith(REGISTRY + "/"):
                push_image(image)
            else:
                subprocess.run(["docker", "pull", image], check=True)
            pinned[image] = digest(image)
        spec["image"] = pinned[image]


def bundle(config, tag, directory, output):
    for service in config["services"].values():
        if "build" in service or not re.fullmatch(
            r".+@sha256:[a-f0-9]{64}", service["image"]
        ):
            raise ValueError("All production images must be pinned")
    manifest = directory / "compose.yaml"
    manifest.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
    (directory / "VERSION").write_text(tag + "\n", encoding="ascii")
    subprocess.run(
        [*COMPOSE, "-f", str(manifest), "config", "--quiet"], cwd=ROOT, check=True
    )
    with tarfile.open(output, "w:gz") as archive:
        for name in (*FILES, "VERSION", "compose.yaml"):
            path = (ROOT if name in FILES else directory) / name
            if not path.is_file() or path.is_symlink():
                raise ValueError(f"Expected regular file {name}")
            archive.add(path, arcname=name, recursive=False)


if __name__ == "__main__":
    tag = sys.argv[1]
    config = source()
    images = plan(config, tag)
    with tempfile.TemporaryDirectory() as tmp:
        publish(config, images, Path(tmp))
        bundle(config, tag, Path(tmp), "server.tar.gz")
