"""Run inside s3-init against a disposable local SeaweedFS only."""

import os
import unittest
from io import BytesIO

from botocore.exceptions import ClientError

from bootstrap import (
    CREDENTIALS,
    ROLES,
    bootstrap,
    bucket_names,
    client,
    endpoint_url,
    prepare_bucket,
)


def read_credentials(role: str) -> tuple[str, str]:
    path = CREDENTIALS / role
    return (path / "access_key").read_text(), (path / "secret_key").read_text()


@unittest.skipUnless(
    os.getenv("S3_ENDPOINT") in {"localhost:8333", "seaweed:8333"}
    and os.getenv("S3_TEST_DISPOSABLE") == "true",
    "requires isolated storage",
)
class StorageTest(unittest.TestCase):
    def test_isolation_and_repeat(self) -> None:
        bootstrap()
        keys = {role: read_credentials(role) for role in ROLES}
        self.assertEqual(len(set(keys.values())), len(ROLES))
        storage = {role: client("s3", endpoint_url(), *key) for role, key in keys.items()}
        buckets = bucket_names()
        updates = buckets["writer"]
        for role, s3 in storage.items():
            for bucket in set(buckets.values()) - {buckets[role]}:
                with self.assertRaises(ClientError) as forbidden:
                    s3.list_objects_v2(Bucket=bucket)
                self.assertEqual(
                    forbidden.exception.response["ResponseMetadata"]["HTTPStatusCode"], 403
                )
        with self.assertRaises(ClientError):
            storage["reader"].put_object(Bucket=updates, Key="android/check", Body=b"x")
        with self.assertRaises(ClientError):
            storage["writer"].put_object(Bucket=updates, Key="outside", Body=b"x")
        storage["writer"].upload_fileobj(BytesIO(b"x" * 10000000), updates, "android/check")
        storage["media"].put_object(Bucket=buckets["media"], Key="check", Body=b"photo")
        bootstrap()
        for role in ROLES:
            self.assertTrue(read_credentials(role) == keys[role])
        result = storage["reader"].head_object(Bucket=updates, Key="android/check")
        self.assertEqual(result["ContentLength"], 10000000)
        self.assertEqual(
            storage["media"].get_object(Bucket=buckets["media"], Key="check")["Body"].read(),
            b"photo",
        )
        admin = client(
            "s3",
            endpoint_url(),
            os.environ["SEAWEEDFS_ACCESS_KEY"],
            os.environ["SEAWEEDFS_SECRET_KEY"],
        )
        with self.assertRaises(RuntimeError):
            prepare_bucket(admin, updates, "different-owner")


if __name__ == "__main__":
    os.umask(0o077)
    unittest.main()
