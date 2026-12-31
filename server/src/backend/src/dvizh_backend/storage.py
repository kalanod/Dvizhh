import asyncio
from io import BytesIO

import urllib3
from minio import Minio
from minio.error import S3Error

from dvizh_backend.logging import log_dependency

from .config import Settings
from .services.media_errors import StorageUnavailableError


class MediaStorage:
    """Blocking MinIO SDK work is isolated from the ASGI event loop."""

    def __init__(self, settings: Settings) -> None:
        directory = settings.s3_credentials_dir
        access_key, secret_key = settings.s3_access_key, settings.s3_secret_key
        if directory is not None:
            access_key = (directory / "access_key").read_text().strip()
            secret_key = (directory / "secret_key").read_text().strip()
            if not access_key or not secret_key:
                raise ValueError("Missing media S3 credentials")
        self.client = Minio(
            settings.s3_endpoint,
            access_key=access_key,
            secret_key=secret_key,
            secure=settings.s3_secure,
            region="us-east-1",
            http_client=urllib3.PoolManager(
                timeout=urllib3.Timeout(
                    connect=settings.s3_timeout_seconds, read=settings.s3_timeout_seconds
                ),
                retries=False,
            ),
        )

    async def put(self, bucket: str, key: str, data: bytes) -> None:
        def upload() -> None:
            with log_dependency("s3", "put_object"):
                self.client.put_object(
                    bucket, key, BytesIO(data), len(data), content_type="image/webp"
                )

        task = asyncio.create_task(asyncio.to_thread(upload))
        try:
            await asyncio.shield(task)
        except asyncio.CancelledError:
            # Wait for the thread before rollback removes its object.
            try:
                await task
            finally:
                raise
        except (S3Error, urllib3.exceptions.HTTPError, OSError) as exc:
            raise StorageUnavailableError("Media storage is unavailable") from exc

    async def read(self, bucket: str, key: str, limit: int) -> bytes:
        def download() -> bytes:
            with log_dependency("s3", "get_object"):
                response = self.client.get_object(bucket, key)
                try:
                    data = response.read(limit + 1)
                    if len(data) > limit:
                        raise StorageUnavailableError("Stored media exceeds the size limit")
                    return data
                finally:
                    response.close()
                    response.release_conn()

        try:
            return await asyncio.to_thread(download)
        except (S3Error, urllib3.exceptions.HTTPError, OSError) as exc:
            raise StorageUnavailableError("Media storage is unavailable") from exc

    async def remove(self, bucket: str, key: str) -> None:
        def delete() -> None:
            with log_dependency("s3", "remove_object"):
                self.client.remove_object(bucket, key)

        await asyncio.to_thread(delete)
