"""Authenticated publisher. web-app streams one JSON line, LF, and the signed APK."""

import fcntl
import hashlib
import io
import os
import secrets
import tempfile
import urllib.request
from contextlib import contextmanager
from typing import BinaryIO

from fastapi import FastAPI, HTTPException, Request
from minio.error import S3Error
from starlette.concurrency import run_in_threadpool
from urllib3.exceptions import HTTPError

from .release import BUCKET, MANIFEST, MAX_SIZE, Release, apk, current, storage

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
MAX_HEADER = 32768
writer = storage()


def authorize(request: Request) -> None:
    token = os.environ.get("APP_PUBLISH_TOKEN", "")
    if (
            len(token) < 32
            or len(set(token)) < 8
            or not token.isascii()
            or not token.isprintable()
            or " " in token
    ):
        raise HTTPException(503, "Publishing disabled")
    supplied = request.headers.get("authorization", "")
    if not secrets.compare_digest(supplied.encode(), f"Bearer {token}".encode()):
        raise HTTPException(401, "Invalid publisher credentials")


async def receive(request: Request, file: BinaryIO) -> Release:
    length = request.headers.get("content-length", "")
    if not length.isascii() or not length.isdecimal():
        raise HTTPException(411, "Content-Length required")
    if len(length) > 10 or int(length) > MAX_SIZE + MAX_HEADER:
        raise HTTPException(413, "Upload too large")
    digest = hashlib.sha256()
    header = bytearray()
    release = None
    size = 0
    async for chunk in request.stream():
        if release is None:
            prefix, newline, chunk = chunk.partition(b"\n")
            header.extend(prefix)
            if len(header) >= MAX_HEADER:
                raise HTTPException(413, "Manifest too large")
            if not newline:
                continue
            try:
                release = Release.model_validate_json(header)
            except ValueError as exc:
                raise HTTPException(422, "Invalid release metadata") from exc
            if len(header) + 1 + release.size_bytes != int(length):
                raise HTTPException(422, "Unexpected APK length")
        size += len(chunk)
        if size > release.size_bytes:
            raise HTTPException(422, "Unexpected APK length")
        digest.update(chunk)
        await run_in_threadpool(file.write, chunk)
    if not release or size != release.size_bytes or digest.hexdigest() != release.sha256:
        raise HTTPException(422, "Missing or corrupt APK")
    return release


def resolve_release(release: Release, previous: Release | None) -> Release:
    if previous is None:
        return release
    minimum = release.minimum_build
    if "minimum_build" not in release.model_fields_set:
        minimum = previous.minimum_build
    if (
            release.latest_build < previous.latest_build
            or release.api_version < previous.api_version
            or tuple(map(int, release.version.split(".")))
            < tuple(map(int, previous.version.split(".")))
            or minimum < previous.minimum_build
    ):
        raise HTTPException(409, "Cannot downgrade a release")
    if release.api_version > previous.api_version:
        minimum = release.latest_build
    release = release.model_copy(update={"minimum_build": minimum})
    if release.latest_build == previous.latest_build and release != previous:
        raise HTTPException(409, "Build already published with other contents")
    return release


def publish(release: Release, file: BinaryIO) -> Release:
    previous = current(writer)
    release = resolve_release(release, previous)
    key = apk(release.latest_build)
    try:
        writer.stat_object(BUCKET, key)
    except S3Error as exc:
        if exc.code != "NoSuchKey":
            raise
        file.seek(0)
        writer.put_object(
            BUCKET,
            key,
            file,
            release.size_bytes,
            content_type="application/vnd.android.package-archive",
        )
    # Verify the exact bytes through the download route before changing policy.
    with urllib.request.urlopen(f"http://web-app:8002/updates/{key}", timeout=30) as data:
        if (
                int(data.headers.get("Content-Length", "0")) != release.size_bytes
                or hashlib.file_digest(data, "sha256").hexdigest() != release.sha256
        ):
            raise HTTPException(409, "Staged build has other contents")
    if previous != release:
        body = release.model_dump_json().encode()
        writer.put_object(
            BUCKET, MANIFEST, io.BytesIO(body), len(body), content_type="application/json"
        )
    return release


@contextmanager
def publication_lock():
    with open("/publisher/lock", "rb") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise HTTPException(409, "Another publication is in progress") from exc
        yield


@app.post("/updates/v1/publish")
async def upload(request: Request) -> Release:
    authorize(request)
    with publication_lock(), tempfile.TemporaryFile() as file:
        release = await receive(request, file)
        try:
            return await run_in_threadpool(publish, release, file)
        except (S3Error, HTTPError, OSError, ValueError) as exc:
            raise HTTPException(503, "Release storage unavailable") from exc
