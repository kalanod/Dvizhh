"""Use the MLflow identity for both serving and offline artifact copies."""

import argparse
import boto3
import os
from botocore.config import Config
from pathlib import Path


def load_credentials(directory: Path = Path("/credentials")) -> None:
    for filename, variable in (
            ("access_key", "AWS_ACCESS_KEY_ID"), ("secret_key", "AWS_SECRET_ACCESS_KEY"),
    ):
        value = (directory / filename).read_text(encoding="utf-8").strip()
        if not value:
            raise ValueError("Empty MLflow S3 credentials")
        os.environ[variable] = value
    os.environ["AWS_DEFAULT_REGION"] = "us-east-1"


def storage():
    return boto3.client(
        "s3", endpoint_url=os.environ["MLFLOW_S3_ENDPOINT_URL"],
        config=Config(s3={"addressing_style": "path"}),
    )


def mirror(directory: Path, *, restore: bool) -> None:
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError("Invalid artifact directory")
    client = storage()
    bucket = os.environ["MLFLOW_BUCKET"]
    remote = set()
    for page in client.get_paginator("list_objects_v2").paginate(Bucket=bucket):
        for item in page.get("Contents", []):
            key = item["Key"]
            if item["Size"] == 0 and key.endswith("/"):
                continue
            if any(part in {"", ".", ".."} for part in key.split("/")):
                raise ValueError("Invalid artifact path")
            if restore:
                remote.add(key)
            else:
                target = directory / key
                target.parent.mkdir(parents=True, exist_ok=True)
                client.download_file(bucket, key, str(target))
    if restore:
        for path in directory.rglob("*"):
            if path.is_file():
                key = path.relative_to(directory).as_posix()
                client.upload_file(str(path), bucket, key)
                remote.discard(key)
        # Prune stale artifacts only after all restored files have been uploaded.
        for key in remote:
            client.delete_object(Bucket=bucket, Key=key)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("backup", "restore"))
    args = parser.parse_args()
    load_credentials()
    if args.action == "restore" and os.environ["MLFLOW_S3_ENDPOINT_URL"] != "http://seaweed:8333":
        raise SystemExit("Restore requires project-local SeaweedFS.")
    mirror(Path("/backup/artifacts"), restore=args.action == "restore")
