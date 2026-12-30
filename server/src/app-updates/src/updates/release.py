from pathlib import Path
from typing import Annotated, Literal

from minio import Minio
from pydantic import BaseModel, ConfigDict, Field, model_validator
from urllib3 import PoolManager, Timeout

BUCKET = "dvizzh-updates"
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


def storage(*, publisher: bool = False) -> Minio:
    return Minio(
        "minio:9000",
        access_key="dvizzh-update-writer" if publisher else "dvizzh-update-reader",
        secret_key=Path("/publisher/writer" if publisher else "/credentials/reader")
        .read_text()
        .strip(),
        secure=False,
        region="us-east-1",
        http_client=PoolManager(timeout=Timeout(connect=2, read=15), retries=False),
    )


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
