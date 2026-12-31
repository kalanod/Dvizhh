"""Read-only evidence for a failed GHCR push. Never print HTTP bodies or raw daemon logs."""

import base64
import http.client
import json
import os
import re
import subprocess
from urllib.parse import urlencode

DIGEST = re.compile(r"sha256:[a-f0-9]{64}")


def local(*args):
    try:
        return subprocess.check_output(
            args, text=True, stderr=subprocess.DEVNULL, timeout=8,
            env={"PATH": os.environ["PATH"], "HOME": os.environ["HOME"]},
        ).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def candidates(diff_id, driver):
    # Classic Docker stores the compressed registry digests separately from diffIDs.
    if not DIGEST.fullmatch(diff_id) or driver not in {"overlay2", "overlay", "btrfs"}:
        return {}
    path = f"/var/lib/docker/image/{driver}/distribution/v2metadata-by-diffid/sha256/{diff_id[7:]}"
    entries = json.loads(local("sudo", "-n", "cat", path) or "[]")
    return {
        row["Digest"]: row.get("SourceRepository", "")
        for row in entries if DIGEST.fullmatch(row.get("Digest", ""))
    }


def journal():
    lines = local("sudo", "-n", "journalctl", "-u", "docker.service", "-n", "300",
                  "--since=-5min", "--no-pager")
    for line in lines.splitlines():
        match = re.search(r"unknown blob|blob unknown|manifest_blob_unknown|denied|timeout",
                          line, re.I)
        if match:
            print("dockerd:", match[0], *DIGEST.findall(line))
    if not lines:
        print("No recent Docker daemon logs available")


def pull_token(repo):
    auth = os.environ["GITHUB_ACTOR"] + ":" + os.environ["GH_TOKEN"]
    query = urlencode({"service": "ghcr.io", "scope": f"repository:{repo}:pull"})
    conn = http.client.HTTPSConnection("ghcr.io", timeout=10)
    try:
        conn.request("GET", "/token?" + query, headers={
            "Authorization": "Basic " + base64.b64encode(auth.encode()).decode()
        })
        response = conn.getresponse()
        print("GHCR pull authorization HTTP", response.status)
        if response.status == 200:
            return json.loads(response.read())["token"]
    finally:
        conn.close()


def probe(repo, digest, token):
    conn = http.client.HTTPSConnection("ghcr.io", timeout=8)
    try:
        conn.request("HEAD", f"/v2/{repo}/blobs/{digest}",
                     headers={"Authorization": "Bearer " + token})
        response = conn.getresponse()
        request_id = response.getheader("X-GitHub-Request-Id", "")
        if not re.fullmatch(r"[a-zA-Z0-9:-]*", request_id):
            request_id = ""
        print(f"  {digest} HTTP {response.status} request_id={request_id}", flush=True)
    except (OSError, http.client.HTTPException) as exc:
        print("  Probe failed:", type(exc).__name__)
    finally:
        conn.close()


def main():
    image = os.environ["FAILED_IMAGE"]
    if not re.fullmatch(r"ghcr\.io/kalanod/dvizhh/[a-z0-9._-]+:[0-9.]+", image):
        raise ValueError("Unexpected image reference")
    repo = image.split("/", 1)[1].split(":")[0]
    print("Failed image:", image, flush=True)
    journal()
    driver = local("docker", "info", "--format", "{{.Driver}}")
    config = local("docker", "image", "inspect", "--format", "{{.Id}}", image)
    layers = json.loads(local("docker", "image", "inspect", "--format",
                              "{{json .RootFS.Layers}}", image) or "[]")
    statuses = json.loads(os.environ.get("LAYER_STATUS") or "{}")
    probes = {}
    print("Local image ID (config candidate):", config)
    if DIGEST.fullmatch(config):
        probes[config] = None
    for index, diff_id in enumerate(layers):
        status = statuses.get(diff_id[7:19], "unknown")
        print(f"Layer {index} diffID={diff_id} push={status}")
        mapped = candidates(diff_id, driver)
        if not mapped:
            print("  Compressed digest unavailable")
        for digest, source in mapped.items():
            origin = "target" if source in (repo, "ghcr.io/" + repo) else "other/unknown"
            print(f"  Candidate {digest} metadata={origin}")
            probes[digest] = None
    token = pull_token(repo)
    if token:
        print("GHCR HEAD results for candidate blobs, redirects not followed:")
        for digest in probes:
            probe(repo, digest, token)


if __name__ == "__main__":
    main()
