"""Use disposable PostGIS and pgvector on loopback ports 5432 and 5433 only."""

import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

from databases import PSQL, connection, migrate, run


@unittest.skipUnless(os.getenv("DISPOSABLE_MIGRATION_TEST") == "true", "isolated test only")
class TransferTest(unittest.TestCase):
    def test_resume_and_conflict(self) -> None:
        suffix = uuid4().hex[:8]
        with patch.dict(os.environ), tempfile.TemporaryDirectory() as directory:
            state = Path(directory)
            (state / "source-id").write_text(str(uuid4()))
            for old, label in ((True, "old"), (False, "new")):
                prefix = "OLD_" if old else ""
                user = "postgres" if old else "project_" + suffix
                os.environ[prefix + "AUTH_DB"] = f"{label}_auth_{suffix}"
                for service, port in (("VECTOR", "5433"), ("POSTGRES", "5432")):
                    name = prefix + service + "_"
                    os.environ[name + "HOST"] = "127.0.0.1"
                    os.environ[name + "PORT"] = port
                    os.environ[name + "USER"] = user
                    os.environ[name + "PASSWORD"] = "fixture"
                    os.environ[name + "DB"] = f"{label}_{service.lower()}_{suffix}"

                for kind in ("main", "auth", "vector"):
                    env = connection(kind, old=old)
                    env.pop("PGOPTIONS", None)
                    admin = dict(env, PGUSER="postgres", PGDATABASE="postgres")
                    if not old and kind != "auth":
                        run(admin, *PSQL, "-c", f"CREATE ROLE {user} LOGIN PASSWORD 'fixture'")
                    run(admin, *PSQL, "-c", f"CREATE DATABASE {env['PGDATABASE']} OWNER {user}")
                    if kind != "auth":
                        extension = "postgis" if kind == "main" else "vector"
                        run(
                            dict(env, PGUSER="postgres"),
                            *PSQL,
                            "-c",
                            f"CREATE EXTENSION IF NOT EXISTS {extension}",
                        )
                    if kind == "vector":
                        run(env, *PSQL, "-c", "CREATE TABLE event_embeddings(v vector(2))")
                        if old:
                            run(env, *PSQL, "-c", "INSERT INTO event_embeddings VALUES ('[1,2]')")
                    elif old:
                        run(env, *PSQL, "-c", "CREATE TABLE alembic_version(id int)")
                        if kind == "main":
                            run(
                                env,
                                *PSQL,
                                "-c",
                                "CREATE TABLE media_assets(id serial, g geometry);"
                                "INSERT INTO media_assets(g) VALUES ('POINT(1 1)')",
                            )
                        else:
                            run(
                                env,
                                *PSQL,
                                "-c",
                                "CREATE TABLE accounts(id int primary key);"
                                "INSERT INTO accounts VALUES (1)",
                            )
            migrate(state)
            migrate(state)
            target = connection("main", old=False)
            self.assertEqual(
                run(target, *PSQL, "-c", "SELECT ST_AsText(g) FROM media_assets"), "POINT(1 1)"
            )
            old_auth = connection("auth", old=True)
            old_auth.pop("PGOPTIONS")
            run(old_auth, *PSQL, "-c", "UPDATE accounts SET id=2")
            with self.assertRaisesRegex(RuntimeError, "Conflicting migration marker for auth"):
                migrate(state)
            self.assertEqual(
                run(connection("auth", old=False), *PSQL, "-c", "SELECT id FROM accounts"), "1"
            )
            (state / "source-id").write_text(str(uuid4()))
            with self.assertRaisesRegex(RuntimeError, "Conflicting"):
                migrate(state)


if __name__ == "__main__":
    unittest.main()
