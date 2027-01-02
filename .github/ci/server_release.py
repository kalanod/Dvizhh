"""Build the same Compose services used in development and freeze their registry digests."""

import json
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
        if isinstance(build, str):
            build = {"context": build}
        unsupported = build.keys() - {"context", "dockerfile"}
        if unsupported:
            raise ValueError(f"Unsupported build options for {service}: {sorted(unsupported)}")
        context = build["context"]
        name = Path(context).name or service
        if name in builds and builds[name] != build:
            raise ValueError(f"Different builds share {name}")
        builds[name] = build
        spec["image"] = f"{REGISTRY}/{name}:{tag.removeprefix('server-v')}"
        images[name] = {"image": spec["image"], "build": build}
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


def build_and_push(image, build, metadata):
    context = build["context"]
    command = [
        "docker", "buildx", "build", "--platform", "linux/amd64", "--pull",
        "--push", "--progress=plain", "--tag", image, "--metadata-file", str(metadata),
    ]
    if "dockerfile" in build:
        command.extend(["--file", (Path(context) / build["dockerfile"]).as_posix()])
    print(f"Building and publishing {image}", flush=True)
    subprocess.run([*command, context], cwd=ROOT, check=True)
    digest_value = json.loads(metadata.read_text(encoding="utf-8")).get("containerimage.digest")
    if not isinstance(digest_value, str) or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest_value):
        raise ValueError(f"Invalid BuildKit manifest digest for {image}")
    return f"{image.rsplit(':', 1)[0]}@{digest_value}"


def publish(config, images, directory):
    pinned = {}
    for name, spec in images.items():
        image = spec["image"]
        pinned[image] = build_and_push(image, spec["build"], directory / f"{name}.json")
    for spec in config["services"].values():
        image = spec["image"]
        if image not in pinned:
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
