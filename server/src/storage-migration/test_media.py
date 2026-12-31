"""Run with the transfer image and disposable pg, minio and seaweed network aliases."""

import hashlib
import os
import unittest
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

import psycopg2
from botocore.exceptions import ClientError
from transfer import client, copy_media


@unittest.skipUnless(os.getenv("DISPOSABLE_MIGRATION_TEST") == "true", "isolated test only")
class MediaTest(unittest.TestCase):
    def test_transfer_retry_and_conflict(self) -> None:
        suffix = uuid4().hex[:12]
        old, new = f"old-{suffix}", f"new-{suffix}"
        with patch.dict(
            os.environ, OLD_MEDIA_BUCKET=old, S3_BUCKET=new, S3_ENDPOINT="seaweed:8333",
            S3_SECURE="false", OLD_MINIO_USER="fixture", OLD_MINIO_PASSWORD="fixture-test",
            POSTGRES_HOST="pg", POSTGRES_PORT="5432", POSTGRES_USER="postgres",
            POSTGRES_PASSWORD="fixture", POSTGRES_DB="media_test",
        ):
            for name, value in (("access_key", "testmedia"), ("secret_key", "test-media-secret")):
                with (Path("/credentials") / name).open("x") as handle:
                    handle.write(value)
            source, target = client(True), client(False)
            source.create_bucket(Bucket=old)
            target.create_bucket(Bucket=new)
            db = psycopg2.connect(
                host="pg", user="postgres", password="fixture", dbname="media_test"
            )
            self.addCleanup(db.close)
            db.autocommit = True
            cursor = db.cursor()
            cursor.execute(
                "CREATE TABLE media_assets (bucket text, object_key text, size_bytes bigint, "
                "checksum_sha256 text)"
            )
            key = "avatars/sample.png"
            body = b"fixture-media"
            source.put_object(
                Bucket=old, Key=key, Body=body, ContentType="image/png", Metadata={"sample": "yes"}
            )
            cursor.execute(
                "INSERT INTO media_assets VALUES (%s,%s,%s,%s)",
                (old, key, len(body), hashlib.sha256(body).hexdigest()),
            )
            copy_media()
            copy_media()
            cursor.execute("SELECT bucket FROM media_assets")
            self.assertEqual(cursor.fetchall(), [(new,)])
            result = target.get_object(Bucket=new, Key=key)
            self.assertEqual(result["Body"].read(), body)
            self.assertEqual(result["ContentType"], "image/png")
            self.assertEqual(result["Metadata"]["sample"], "yes")
            with self.assertRaises(ClientError) as conflict:
                target.put_object(Bucket=new, Key=key, Body=b"collision", IfNoneMatch="*")
            self.assertEqual(conflict.exception.response["ResponseMetadata"]["HTTPStatusCode"], 412)
            target.put_object(Bucket=new, Key=key, Body=b"foreign")
            with self.assertRaisesRegex(RuntimeError, "SHA-256"):
                copy_media()
            self.assertEqual(target.get_object(Bucket=new, Key=key)["Body"].read(), b"foreign")
            self.assertEqual(source.get_object(Bucket=old, Key=key)["Body"].read(), body)


if __name__ == "__main__":
    unittest.main()
