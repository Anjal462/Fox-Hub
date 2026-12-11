#!/usr/bin/env bash
# Run migrations and tests on a throw-away database. Usage: PGHOST=... PGPORT=... PGUSER=... tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB=foxhub_test_$$
psql -q -d postgres -c "create database $DB" >/dev/null
trap 'psql -q -d postgres -c "drop database $DB" >/dev/null' EXIT
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f tests/00_supabase_stub.sql
for f in migrations/*.sql; do echo "migration $f"; psql -q -v ON_ERROR_STOP=1 -d "$DB" -f "$f"; done
psql -q -v ON_ERROR_STOP=1 -d "$DB" -f tests/10_rights.sql
