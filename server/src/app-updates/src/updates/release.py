import os
from pathlib import Path
from typing import Annotated, Literal

from minio import Minio
from minio.helpers import check_bucket_name
from pydantic import BaseModel, ConfigDict, Field, model_validator
from urllib3 import PoolManager, Timeout

MANIFEST = "android/beta.json"
MAX_SIZE = 512 * 1024 * 1024
Build = Annotated[int, Field(gt=0, le=2_100_000_000)]


class Release(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    platform: Literal["android"] = "android"
    channel: Literal["beta"] = "beta"
    version: str = Field(pattern=r"^[0-9]+\.[0-9]+\.[0-9]+$", max_length=40)
    latest_build: Build
    minimum_build: Build = 1
    api_version: Build = 1
    size_bytes: int = Field(gt=0, le=MAX_SIZE)
    sha256: str = Field(pattern=r"^[0-9a-f]{64}$")
    release_notes: list[Annotated[str, Field(min_length=1, max_length=256)]] = Field(max_length=12)

    @model_validator(mode="after")
    def check_minimum(self) -> "Release":
        if self.minimum_build > self.latest_build:
            raise ValueError("Minimum exceeds available build")
        return self


def apk(build: int) -> str:
    return f"android/{build}.apk"


def required(name: str) -> str:
    value = os.environ.get(name)
    if not value or not value.strip():
        raise ValueError(f"{name} is required")
    return value


def credential(name: str) -> str:
    value = (Path("/credentials") / name).read_text().strip()
    if not value:
        raise ValueError("Missing S3 credential")
    return value


def storage() -> Minio:
    secure = required("S3_SECURE").lower()
    if secure not in {"true", "false"}:
        raise ValueError("S3_SECURE must be true or false")
    return Minio(
        required("S3_ENDPOINT"),
        access_key=credential("access_key"),
        secret_key=credential("secret_key"),
        secure=secure == "true",
        region="us-east-1",
        http_client=PoolManager(timeout=Timeout(connect=2, read=15), retries=False),
    )


BUCKET = required("S3_BUCKET")
check_bucket_name(BUCKET, strict=True)


def current(client: Minio) -> Release | None:
    from minio.error import S3Error

    try:
        stream = client.get_object(BUCKET, MANIFEST)
    except S3Error as exc:
        if exc.code == "NoSuchKey":
            return None
        raise
    try:
        return Release.model_validate_json(stream.read(32768))
    finally:
        stream.close()
        stream.release_conn()
