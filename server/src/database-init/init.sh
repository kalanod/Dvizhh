#!/bin/sh
set -eu

export PGCONNECT_TIMEOUT=10
export PGHOST="${POSTGRES_HOST:-postgres}" PGPORT="${POSTGRES_PORT:-5432}"
export PGUSER="${PG_ADMIN_USER:?}" PGPASSWORD="${PG_ADMIN_PASSWORD:?}"
export PGDATABASE=postgres
export AUTH_DB="${AUTH_DB:-dvizh_auth}" RECSYS_READER_USER="${RECSYS_READER_USER:-recsys_reader}"

# Values also appear in connection URLs. Never let a database name become a libpq DSN.
validate_names() {
    seen=" "
    for name in "$@"; do
        case "$name" in
            ""|postgres|template0|template1|pg_*|[0-9]*|*[!a-zA-Z0-9_]*)
                echo "Invalid project database or role name" >&2; exit 1 ;;
        esac
        if [ "${#name}" -gt 63 ]; then echo "Identifier too long" >&2; exit 1; fi
        case "$seen" in
            *" $name "*) echo "Project identifiers must be distinct" >&2; exit 1 ;;
        esac
        seen="$seen$name "
    done
}

validate_names "$POSTGRES_USER" "$RECSYS_READER_USER" "$MLFLOW_USER" "$VECTOR_USER"
validate_names "$POSTGRES_DB" "$AUTH_DB" "$MLFLOW_DB" "$VECTOR_DB"
: "${POSTGRES_PASSWORD:?}" "${RECSYS_READER_PASSWORD:?}" "${MLFLOW_DATABASE_PASSWORD:?}" "${VECTOR_PASSWORD:?}"

sql() {
    psql -X -w -q -v ON_ERROR_STOP=1 "$@"
}

ensure_login() {
    LOGIN_NAME="$1" LOGIN_PASSWORD="$2" sql <<'SQL'
\getenv login LOGIN_NAME
\getenv password LOGIN_PASSWORD
BEGIN;
SELECT pg_advisory_xact_lock(1736284001);
SELECT NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'login') AS missing
\gset
\if :missing
CREATE ROLE :"login" LOGIN NOINHERIT PASSWORD :'password';
\endif
SELECT EXISTS (
    SELECT FROM pg_roles WHERE rolname = :'login' AND rolcanlogin AND
    NOT (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls)
    AND NOT EXISTS (SELECT FROM pg_auth_members WHERE member = pg_roles.oid)
) AS valid
\gset
\if :valid
\else
DO $$ BEGIN RAISE EXCEPTION 'Expected a dedicated unprivileged project login'; END $$;
\endif
COMMIT;
SQL
    # Verify an existing login before assigning it a database or any grants.
    # The maintenance database must permit CONNECT and demand password authentication.
    PGPASSWORD="$2" sql -U "$1" -d postgres -c 'SELECT 1' >/dev/null
}

ensure_database() {
    # CREATE DATABASE cannot run inside a transaction. The session lock covers
    # both the ownership check and the grant, including simultaneous startups.
    sql -v db="$1" -v owner="$2" <<'SQL'
SELECT pg_advisory_lock(1736284001);
SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'owner')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db')
\gexec
SELECT pg_get_userbyid(datdba) = :'owner' AS owned FROM pg_database WHERE datname = :'db'
\gset
\if :owned
REVOKE CONNECT ON DATABASE :"db" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db" TO :"owner";
\else
DO $$ BEGIN RAISE EXCEPTION 'Project database has a different owner'; END $$;
\endif
SQL
    PGPASSWORD="$3" sql -U "$2" -d "$1" -c 'SELECT 1' >/dev/null
}

echo "Preparing application, authentication and MLflow databases..."
ensure_login "$POSTGRES_USER" "$POSTGRES_PASSWORD"
ensure_login "$RECSYS_READER_USER" "$RECSYS_READER_PASSWORD"
ensure_login "$MLFLOW_USER" "$MLFLOW_DATABASE_PASSWORD"
ensure_database "$POSTGRES_DB" "$POSTGRES_USER" "$POSTGRES_PASSWORD"
ensure_database "$AUTH_DB" "$POSTGRES_USER" "$POSTGRES_PASSWORD"
ensure_database "$MLFLOW_DB" "$MLFLOW_USER" "$MLFLOW_DATABASE_PASSWORD"

sql -d "$POSTGRES_DB" -v db="$POSTGRES_DB" -v reader="$RECSYS_READER_USER" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(1736284001);
CREATE EXTENSION IF NOT EXISTS postgis;
SELECT has_schema_privilege(:'reader', 'public', 'CREATE') OR EXISTS (
    SELECT FROM pg_class WHERE relnamespace = 'public'::regnamespace
    AND relkind IN ('r', 'p', 'v', 'f')
    AND has_table_privilege(:'reader', oid, 'INSERT,UPDATE,DELETE,TRUNCATE')
) AS writable
\gset
\if :writable
DO $$ BEGIN RAISE EXCEPTION 'Recommendation reader must not have write privileges'; END $$;
\endif
GRANT CONNECT ON DATABASE :"db" TO :"reader";
COMMIT;
SQL
PGPASSWORD="$RECSYS_READER_PASSWORD" sql -U "$RECSYS_READER_USER" -d "$POSTGRES_DB" -c 'SELECT 1' >/dev/null
PGPASSWORD="$POSTGRES_PASSWORD" sql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v reader="$RECSYS_READER_USER" <<'SQL'
BEGIN;
SELECT pg_advisory_xact_lock(1736284001);
GRANT USAGE ON SCHEMA public TO :"reader";
SELECT format('GRANT SELECT ON TABLE %I.%I TO %I', schemaname, tablename, :'reader')
FROM pg_tables WHERE schemaname = 'public' AND tableowner = current_user
\gexec
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO :"reader";
COMMIT;
SQL

echo "Preparing vector database..."
export PGHOST="${VECTOR_HOST:-pgvector}" PGPORT="${VECTOR_PORT:-5432}"
export PGUSER="${VECTOR_ADMIN_USER:-$PG_ADMIN_USER}" PGPASSWORD="${VECTOR_ADMIN_PASSWORD:-$PG_ADMIN_PASSWORD}"
ensure_login "$VECTOR_USER" "$VECTOR_PASSWORD"
ensure_database "$VECTOR_DB" "$VECTOR_USER" "$VECTOR_PASSWORD"
sql -d "$VECTOR_DB" -1 -c 'SELECT pg_advisory_xact_lock(1736284001)' -c 'CREATE EXTENSION IF NOT EXISTS vector'
PGPASSWORD="$VECTOR_PASSWORD" sql -U "$VECTOR_USER" -d "$VECTOR_DB" -1 \
    -c 'SELECT pg_advisory_xact_lock(1736284001)' -f /opt/dvizh/vector.sql
echo "Database preparation complete."
