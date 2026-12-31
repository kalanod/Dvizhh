"""Transfer the three frozen legacy databases before any application migrations."""

import hashlib
import json
import os
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import UUID

TABLES = """
SELECT c.relname
FROM pg_catalog.pg_class AS c
JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p') AND NOT c.relispartition
  AND NOT EXISTS (
    SELECT FROM pg_catalog.pg_depend AS d
    WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid AND d.deptype = 'e'
  )
ORDER BY c.relname
"""
MARKER = """
SELECT coalesce(obj_description(oid, 'pg_namespace'), 'unowned')
FROM pg_namespace WHERE nspname = 'dvizh_transfer'
"""
PSQL = ("psql", "-X", "-w", "-qAt", "-v", "ON_ERROR_STOP=1")


def connection(kind: str, *, old: bool) -> dict[str, str]:
    prefix = "OLD_" if old else ""
    service = prefix + ("VECTOR_" if kind == "vector" else "POSTGRES_")
    db = os.environ[prefix + "AUTH_DB" if kind == "auth" else service + "DB"]
    if not re.fullmatch(r"[a-zA-Z_][a-zA-Z_0-9]{0,62}", db) or db in {
        "postgres",
        "template0",
        "template1",
    }:
        raise ValueError(f"Invalid database for {kind}")
    env = {
        "PATH": os.environ["PATH"],
        "PGHOST": os.environ[service + "HOST"],
        "PGPORT": os.environ[service + "PORT"],
        "PGUSER": os.environ[service + "USER"],
        "PGPASSWORD": os.environ[service + "PASSWORD"],
        "PGDATABASE": db,
        "PGCONNECT_TIMEOUT": "10",
        "PGCLIENTENCODING": "UTF8",
    }
    if old:
        env["PGOPTIONS"] = "-c default_transaction_read_only=on"
    if not all(env.values()):
        raise ValueError(f"Incomplete connection for {kind}")
    return env


def run(env: dict[str, str], *args: str) -> str:
    # Never relay stderr from COPY, which can include complete rows of private data.
    result = subprocess.run(args, env=env, capture_output=True, check=False)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed for {env['PGDATABASE']} ({result.returncode})")
    return result.stdout.decode().strip()


def inventory(env: dict[str, str]) -> dict[str, int]:
    tables = run(env, *PSQL, "-c", TABLES).splitlines()
    if not tables:
        return {}
    if any(not re.fullmatch(r"[a-z_][a-z0-9_]*", name) for name in tables):
        raise RuntimeError("Unexpected table name")
    counts = run(
        env, *PSQL, "-c", ";".join(f'SELECT count(*) FROM public."{name}"' for name in tables)
    )
    return dict(zip(tables, map(int, counts.splitlines()), strict=True))


def source_signature(env: dict[str, str], counts: dict[str, int]) -> str:
    # Detect updates between attempts even when table counts have not changed.
    # Use only on the source, as the destination media bucket is rewritten later.
    return run(
        env,
        *PSQL,
        "-c",
        ";".join(
            f'SELECT coalesce(sum(hashtextextended(to_jsonb(t)::text, 0)), 0) FROM public."{name}" t'
            for name in counts
        ),
    )


def restore(
    kind: str,
    old: dict[str, str],
    new: dict[str, str],
    state: Path,
    token: str,
    counts: dict[str, int],
) -> None:
    archive = state / f"{kind}.dump"
    temporary = archive.with_suffix(".partial")
    flags = (
        ["--data-only", "--table=public.event_embeddings"]
        if kind == "vector"
        else ["--schema=public", "--exclude-table=public.spatial_ref_sys"]
    )
    run(old, "pg_dump", "-w", "-Fc", *flags, "-f", str(temporary))
    temporary.replace(archive)
    with TemporaryDirectory(dir=state) as work:
        folder = Path(work)
        toc = run(new, "pg_restore", "--list", str(archive))
        # public and the extensions are owned by the shared infrastructure.
        omit = re.compile(
            r"^\d+; \d+ \d+ (?:EXTENSION |COMMENT - EXTENSION |"
            r"SCHEMA - public |COMMENT - SCHEMA public\b)"
        )
        selected = folder / "restore.list"
        selected.write_text(
            "".join(line + "\n" for line in toc.splitlines() if not omit.match(line))
        )
        sql = folder / "restore.sql"
        run(
            new,
            "pg_restore",
            "--no-owner",
            "--no-acl",
            "--no-tablespaces",
            "--use-list",
            str(selected),
            "-f",
            str(sql),
            str(archive),
        )
        guard = folder / "guard.sql"
        guard.write_text(
            "CREATE SCHEMA dvizh_transfer;\n"
            "REVOKE ALL ON SCHEMA dvizh_transfer FROM PUBLIC;\n"
            f"COMMENT ON SCHEMA dvizh_transfer IS '{token}';\n"
            + (
                "LOCK TABLE public.event_embeddings IN EXCLUSIVE MODE;\n"
                if kind == "vector"
                else ""
            )
        )
        verify = folder / "verify.sql"
        verify.write_text(
            "".join(
                f'DO $$ BEGIN IF (SELECT count(*) FROM public."{table}") <> {count} '
                "THEN RAISE EXCEPTION 'Count mismatch'; END IF; END $$;\n"
                for table, count in counts.items()
            )
        )
        # One commit covers the import, checks and marker, including a lost client reply.
        run(new, *PSQL, "-1", "-f", str(guard), "-f", str(sql), "-f", str(verify))


def migrate(state: Path) -> None:
    source_id = str(UUID((state / "source-id").read_text().strip()))
    for kind, required in (
        ("main", {"media_assets", "alembic_version"}),
        ("auth", {"accounts", "alembic_version"}),
        ("vector", {"event_embeddings"}),
    ):
        old, new = connection(kind, old=True), connection(kind, old=False)
        counts = inventory(old)
        if not required.issubset(counts) or (kind == "vector" and counts.keys() != required):
            raise RuntimeError(f"Unexpected source schema for {kind}")
        identity = "SELECT inet_server_addr(), inet_server_port(), current_database()"
        origin = run(old, *PSQL, "-c", identity)
        if origin == run(new, *PSQL, "-c", identity):
            raise RuntimeError(f"Source and destination are identical for {kind}")
        fingerprint = source_signature(old, counts)
        signature = [source_id, kind, old["PGDATABASE"], new["PGDATABASE"], counts, fingerprint]
        token = hashlib.sha256(json.dumps(signature, sort_keys=True).encode()).hexdigest()
        marker = run(new, *PSQL, "-c", MARKER)
        if marker and marker != token:
            raise RuntimeError(f"Conflicting migration marker for {kind}")
        if not marker:
            blank = {"event_embeddings": 0} if kind == "vector" else {}
            if inventory(new) != blank:
                raise RuntimeError(f"Refusing non-empty target for {kind}")
            restore(kind, old, new, state, token, counts)
        if inventory(new) != counts or inventory(old) != counts:
            raise RuntimeError(f"Row totals changed during transfer of {kind}")
        if source_signature(old, counts) != fingerprint:
            raise RuntimeError(f"Source changed during transfer of {kind}")
        print(f"Verified {kind}: {len(counts)} tables, {sum(counts.values())} rows", flush=True)
