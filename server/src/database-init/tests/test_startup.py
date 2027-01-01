"""Verify automatic database preparation on disposable containers."""

import subprocess
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4


def docker(*args: str) -> str:
    result = subprocess.run(["docker", *args], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    return result.stdout.strip()


class StartupTests(unittest.TestCase):
    def setUp(self) -> None:
        self.network = "dvizh-init-test-" + uuid4().hex
        self.containers = []
        docker("network", "create", self.network)
        self.addCleanup(self.cleanup)
        for alias, image in (("postgres", "dvizh-postgres"), ("pgvector", "dvizh-pgvector")):
            name = self.network + "-" + alias
            docker(
                "run", "--detach", "--rm", "--pull", "never", "--name", name,
                "--network", self.network, "--network-alias", alias,
                "--env", "POSTGRES_USER=startup", "--env", "POSTGRES_PASSWORD=startup",
                "--env", "POSTGRES_DB=postgres",
                image,
            )
            self.containers.append(name)
            for _attempt in range(100):
                ready = subprocess.run(
                    ["docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "startup"],
                    capture_output=True,
                )
                if ready.returncode == 0:
                    break
                time.sleep(0.2)
            else:
                raise RuntimeError(docker("logs", name))
        self.source, self.vector = self.containers

    def cleanup(self) -> None:
        for name in reversed(self.containers):
            subprocess.run(["docker", "stop", name], capture_output=True)
        subprocess.run(["docker", "network", "rm", self.network], capture_output=True)

    def sql(self, container: str, sql: str, database: str = "postgres") -> str:
        return docker(
            "exec", container, "psql", "-X", "-U", "startup", "-d", database,
            "-At", "-v", "ON_ERROR_STOP=1", "-c", sql,
        )

    def prepare(self, **overrides: str) -> None:
        settings = {
            "PG_ADMIN_USER": "startup", "PG_ADMIN_PASSWORD": "startup",
            "POSTGRES_USER": "project_owner", "POSTGRES_PASSWORD": "project_password",
            "POSTGRES_DB": "project_data", "AUTH_DB": "project_auth",
            "RECSYS_READER_PASSWORD": "reader",
            "MLFLOW_USER": "project_ml", "MLFLOW_DB": "project_tracking",
            "MLFLOW_DATABASE_PASSWORD": "tracking-'@:$!/",
            "VECTOR_USER": "project_vector", "VECTOR_PASSWORD": "vectors",
            "VECTOR_DB": "project_vectors",
            **overrides,
        }
        output = docker(
            "run", "--rm", "--pull", "never", "--network", self.network,
            *(arg for key, value in settings.items() for arg in ("--env", f"{key}={value}")),
            "dvizh-database-init",
        )
        self.assertIn("Database preparation complete.", output)

    def test_concurrent_and_repeated_startup(self) -> None:
        with ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _: self.prepare(), range(2)))
        self.sql(self.source, "SET ROLE project_owner; CREATE TABLE probe (id int); "
                              "INSERT INTO probe VALUES (123)", "project_data")
        self.assertEqual(self.sql(
            self.source,
            "SELECT has_table_privilege('recsys_reader', 'probe', 'SELECT') "
            "AND NOT has_table_privilege('recsys_reader', 'probe', 'INSERT')",
            "project_data",
        ), "t")
        self.assertEqual(self.sql(
            self.source, "SELECT NOT has_database_privilege('recsys_reader', "
                         "'project_auth', 'CONNECT') AND NOT has_database_privilege('project_ml', "
                         "'project_data', 'CONNECT')",
        ), "t")
        self.assertEqual(self.sql(
            self.source, "SELECT count(*) FROM pg_extension WHERE extname='postgis'",
            "project_data",
        ), "1")
        self.assertEqual(self.sql(
            self.source, "SELECT count(*) FROM pg_roles WHERE rolname IN "
                         "('project_owner','project_ml','recsys_reader') AND rolcanlogin AND NOT "
                         "(rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls)",
        ), "3")
        with self.assertRaisesRegex(RuntimeError, "password authentication failed"):
            self.prepare(MLFLOW_DATABASE_PASSWORD="different")
        self.prepare(POSTGRES_HOST=self.source, VECTOR_HOST=self.vector)
        self.assertEqual(self.sql(self.source, "SELECT id FROM probe", "project_data"), "123")
        self.assertEqual(self.sql(
            self.vector,
            "SELECT to_regclass('public.event_embeddings') IS NOT NULL "
            "AND to_regclass('public.event_embeddings_hnsw') IS NOT NULL",
            "project_vectors",
        ), "t")
        self.sql(self.source, "GRANT INSERT ON probe TO recsys_reader", "project_data")
        with self.assertRaisesRegex(RuntimeError, "must not have write privileges"):
            self.prepare()

    def test_preexisting_databases_and_collision_guards(self) -> None:
        self.sql(self.source, "CREATE ROLE foreign_login LOGIN PASSWORD 'unrelated'")
        for key in ("POSTGRES_USER", "RECSYS_READER_USER"):
            with self.subTest(key=key):
                with self.assertRaisesRegex(RuntimeError, "password authentication failed"):
                    self.prepare(**{key: "foreign_login"})
                self.assertEqual(self.sql(
                    self.source, "SELECT count(*) FROM pg_database WHERE datname='project_data'",
                ), "0")
        self.sql(self.source, "CREATE DATABASE project_data")
        with self.assertRaisesRegex(RuntimeError, "different owner"):
            self.prepare()
        self.assertEqual(self.sql(
            self.source, "SELECT pg_get_userbyid(datdba) FROM pg_database "
                         "WHERE datname='project_data'",
        ), "startup")
        with self.assertRaisesRegex(RuntimeError, "unprivileged"):
            self.prepare(POSTGRES_USER="startup")
        with self.assertRaisesRegex(RuntimeError, "distinct"):
            self.prepare(AUTH_DB="project_data")
        self.sql(self.source, "CREATE DATABASE existing OWNER project_owner")
        self.sql(self.source, "SET ROLE project_owner; CREATE TABLE existing_probe (id int); "
                              "INSERT INTO existing_probe VALUES (42)", "existing")
        self.prepare(POSTGRES_DB="existing", POSTGRES_HOST=self.source, VECTOR_HOST=self.vector)
        self.assertEqual(self.sql(
            self.source, "SELECT id FROM existing_probe", "existing",
        ), "42")
        self.assertEqual(self.sql(
            self.source, "SELECT has_table_privilege('recsys_reader', 'existing_probe', 'SELECT') "
                         "AND NOT has_table_privilege('recsys_reader', 'existing_probe', 'INSERT')",
            "existing",
        ), "t")


if __name__ == "__main__":
    unittest.main(verbosity=2)
