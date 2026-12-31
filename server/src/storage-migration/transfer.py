"""One-time transfer from the frozen Dvizh stack. Never delete or replace objects."""

import fcntl
import hashlib
import os
import sys
from pathlib import Path
from uuid import uuid4

import boto3
import databases
import psycopg2
from botocore.config import Config
from botocore.exceptions import ClientError

STATE = Path("/state")


def client(old: bool):
    env = os.environ
    scheme = "https" if env["S3_SECURE"].lower() == "true" else "http"
    return boto3.client(
        "s3",
        endpoint_url="http://minio:9000"
        if old
        else scheme + "://" + env["S3_ENDPOINT"],
        region_name="us-east-1",
        aws_access_key_id=env["OLD_MINIO_USER"]
        if old
        else Path("/credentials/access_key").read_text().strip(),
        aws_secret_access_key=env["OLD_MINIO_PASSWORD"]
        if old
        else Path("/credentials/secret_key").read_text().strip(),
        config=Config(
            s3={"addressing_style": "path"}, connect_timeout=5, read_timeout=30
        ),
    )


def fetch(storage, bucket: str, key: str, size: int, digest: str):
    obj = storage.get_object(Bucket=bucket, Key=key)
    with obj["Body"] as stream:
        payload = stream.read(size + 1)
    if len(payload) != size or hashlib.sha256(payload).hexdigest() != digest:
        raise RuntimeError("Object size or SHA-256 mismatch")
    return payload, obj


def copy_media() -> None:
    source, target = client(True), client(False)
    old, new = os.environ["OLD_MEDIA_BUCKET"], os.environ["S3_BUCKET"]
    pg = databases.connection("main", old=False)
    with (
        psycopg2.connect(
            host=pg["PGHOST"],
            port=pg["PGPORT"],
            user=pg["PGUSER"],
            password=pg["PGPASSWORD"],
            dbname=pg["PGDATABASE"],
            connect_timeout=10,
        ) as db,
        db.cursor() as cursor,
    ):
        cursor.execute("LOCK TABLE media_assets IN SHARE ROW EXCLUSIVE MODE")
        cursor.execute(
            "SELECT bucket,object_key,size_bytes,checksum_sha256 FROM media_assets"
        )
        rows = cursor.fetchall()
        objects = {
            entry["Key"]
            for page in source.get_paginator("list_objects_v2").paginate(Bucket=old)
            for entry in page.get("Contents", [])
        }
        if not rows or len(rows) != len(objects) or {row[1] for row in rows} != objects:
            raise RuntimeError("MinIO inventory differs from media_assets")
        for bucket, key, size, digest in rows:
            if bucket not in (old, new) or not digest or not 0 < size <= 64 * 1024**2:
                raise RuntimeError("Unexpected media record")
            data, obj = fetch(source, old, key, size, digest)
            try:
                fetch(target, new, key, size, digest)
            except ClientError as error:
                if error.response["Error"]["Code"] != "NoSuchKey":
                    raise
                metadata = {
                    k: obj[k]
                    for k in (
                        "ContentType",
                        "ContentDisposition",
                        "ContentEncoding",
                        "CacheControl",
                        "Metadata",
                    )
                    if k in obj
                }
                target.put_object(
                    Bucket=new, Key=key, Body=data, IfNoneMatch="*", **metadata
                )
                fetch(target, new, key, size, digest)
        cursor.execute("UPDATE media_assets SET bucket=%s WHERE bucket=%s", (new, old))
        print(
            f"Verified {len(rows)} media objects against database SHA-256", flush=True
        )


def transfer() -> None:
    os.umask(0o077)
    with (STATE / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if (STATE / "complete").is_file():
            print("Storage transfer already complete")
            return
        if os.environ.get("WRITERS_STOPPED") != "yes":
            raise RuntimeError("Use the deployment script to freeze writers first")
        marker = STATE / "source-id"
        if not marker.exists():
            marker.write_text(str(uuid4()))
        databases.migrate(STATE)
        copy_media()
        (STATE / "complete.tmp").write_text(marker.read_text())
        (STATE / "complete.tmp").replace(STATE / "complete")


if __name__ == "__main__":
    try:
        transfer()
    except Exception as exc:  # noqa: BLE001 - sanitize all client and driver errors
        # Never log database rows, credentials, object keys or server responses.
        stage = str(exc) if type(exc) is RuntimeError else type(exc).__name__
        sys.exit(f"Storage transfer stopped: {stage}")
