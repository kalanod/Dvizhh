"""Prepare the project's private SeaweedFS buckets and per-service credentials."""

import boto3
import fcntl
import json
import os
import re
import secrets
import sys
import time
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

CREDENTIALS = Path("/credentials")
PUBLISHER = Path("/publisher")
ROLES = ("media", "reader", "writer", "mlflow")


class ProvisionError(RuntimeError):
    """A safe, operator-facing diagnostic without credentials."""


def client(service: str, endpoint: str, key: str, secret: str) -> Any:
    return boto3.client(
        service,
        endpoint_url=endpoint,
        region_name="us-east-1",
        aws_access_key_id=key,
        aws_secret_access_key=secret,
        config=Config(
            signature_version="s3v4" if service == "s3" else "v4",
            s3={"addressing_style": "path"},
            connect_timeout=3,
            read_timeout=10,
            retries={"total_max_attempts": 1},
        ),
    )


def endpoint_url() -> str:
    secure = {"true": "https", "false": "http"}[os.environ["S3_SECURE"].lower()]
    address = urlsplit(f"{secure}://{os.environ['S3_ENDPOINT']}")
    if (
            not address.hostname
            or address.username
            or address.path
            or address.query
            or address.fragment
    ):
        raise ValueError("Invalid endpoint")
    return address.geturl()


def bucket_names() -> dict[str, str]:
    media, updates, mlflow = (
        os.environ[name] for name in ("S3_BUCKET", "UPDATES_BUCKET", "MLFLOW_BUCKET")
    )
    names = {media, updates, mlflow}
    if len(names) != 3 or not all(
            re.fullmatch(r"[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]", name) and ".." not in name
            for name in names
    ):
        raise ValueError("Expected three distinct bucket names")
    return {"media": media, "reader": updates, "writer": updates, "mlflow": mlflow}


def policy(role: str, bucket: str) -> str:
    arn = f"arn:aws:s3:::{bucket}"
    objects = arn + ("/android/*" if role in {"reader", "writer"} else "/*")
    actions = ["s3:GetObject"]
    if role != "reader":
        actions.extend(["s3:PutObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"])
    if role in {"media", "mlflow"}:
        actions.append("s3:DeleteObject")
    return json.dumps(
        {
            "Version": "2012-10-17",
            "Statement": [
                {
                    "Effect": "Allow",
                    "Action": ["s3:ListBucket", "s3:GetBucketLocation"],
                    "Resource": arn,
                },
                {"Effect": "Allow", "Action": actions, "Resource": objects},
            ],
        }
    )


def exists(call: Any, missing: str, **kwargs: str) -> bool:
    try:
        call(**kwargs)
    except ClientError as error:
        if error.response["Error"]["Code"] != missing:
            raise
        return False
    return True


def save(path: Path, value: str, mode: int = 0o444) -> None:
    temporary = path.with_suffix(".tmp")
    temporary.write_text(value, encoding="utf-8")
    temporary.chmod(mode)
    temporary.replace(path)


def prepare_bucket(s3: Any, name: str, owner: str) -> None:
    tag = {"Key": "dvizh-owner", "Value": owner}
    if exists(s3.head_bucket, "404", Bucket=name):
        if tag not in s3.get_bucket_tagging(Bucket=name)["TagSet"]:
            raise ProvisionError("Bucket ownership mismatch; check the media credentials volume")
        return
    s3.create_bucket(Bucket=name)
    s3.put_bucket_tagging(Bucket=name, Tagging={"TagSet": [tag]})


def provision(iam: Any, owner: str, role: str, bucket: str) -> None:
    name = f"dvizh-{role}"
    directory = CREDENTIALS / role
    key, secret = directory / "access_key", directory / "secret_key"
    if exists(iam.get_user, "NoSuchEntity", UserName=name):
        # The random policy name binds this IAM user to our persistent volumes.
        if not exists(iam.get_user_policy, "NoSuchEntity", UserName=name, PolicyName=owner):
            raise ProvisionError(f"Refusing to modify unrelated user {name}")
    else:
        if key.exists() or secret.exists():
            raise ProvisionError(f"Existing credentials without matching IAM user {name}")
        iam.create_user(UserName=name)
    keys = iam.list_access_keys(UserName=name)["AccessKeyMetadata"]
    if keys:
        if (
                len(keys) != 1
                or not key.is_file()
                or not secret.is_file()
                or keys[0]["AccessKeyId"] != key.read_text()
                or not secret.read_text()
        ):
            raise ProvisionError(f"Unexpected IAM credentials for {name}; restore its volume")
    elif key.exists() or secret.exists():
        raise ProvisionError(f"IAM key for {name} missing on server")
    iam.put_user_policy(UserName=name, PolicyName=owner, PolicyDocument=policy(role, bucket))
    if keys:
        return
    pair = iam.create_access_key(UserName=name)["AccessKey"]
    save(secret, pair["SecretAccessKey"])
    save(key, pair["AccessKeyId"])


def check_access(endpoint: str, role: str, bucket: str) -> None:
    directory = CREDENTIALS / role
    s3 = client(
        "s3",
        endpoint,
        (directory / "access_key").read_text(),
        (directory / "secret_key").read_text(),
    )
    for attempt in range(20):
        try:
            s3.head_bucket(Bucket=bucket)
            return
        except ClientError:
            if attempt == 19:
                raise
            time.sleep(1)


def bootstrap() -> None:
    endpoint = endpoint_url()
    buckets = bucket_names()
    key, secret = os.environ["SEAWEEDFS_ACCESS_KEY"], os.environ["SEAWEEDFS_SECRET_KEY"]
    if not key or not secret:
        raise ValueError("Missing credentials")
    s3, iam = (client(service, endpoint, key, secret) for service in ("s3", "iam"))
    for role in ROLES:
        directory = CREDENTIALS / role
        directory.mkdir(parents=True, exist_ok=True)
        directory.chmod(0o755)
    with (CREDENTIALS / "media/.bootstrap.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        marker = CREDENTIALS / "media/.owner"
        if not marker.exists():
            save(marker, "dvizh-" + secrets.token_hex(16), 0o600)
        owner = marker.read_text()
        if not re.fullmatch("dvizh-[a-f0-9]{32}", owner):
            raise ProvisionError("Invalid ownership file")
        for bucket in dict.fromkeys(buckets.values()):
            prepare_bucket(s3, bucket, owner)
        for role, bucket in buckets.items():
            provision(iam, owner, role, bucket)
            check_access(endpoint, role, bucket)
        PUBLISHER.mkdir(exist_ok=True)
        publish_lock = PUBLISHER / "lock"
        publish_lock.touch(mode=0o600)
        os.chown(publish_lock, 65534, 65534)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        bootstrap()
    except ProvisionError as error:
        sys.exit(f"S3 initialization failed: {error}")
    except ClientError as error:
        sys.exit(
            f"S3 initialization failed: {error.operation_name} {error.response['Error']['Code']}"
        )
    except (BotoCoreError, ValueError, KeyError, OSError, RuntimeError) as error:
        sys.exit(f"S3 initialization failed: {type(error).__name__}")
    print("S3 buckets and service credentials ready.")
