#!/bin/sh
# Scratch bootstrap rehearsal for one exported hosted project.
# This mutates the target Compose database. It refuses to run unless
# DUTIVA_RESTORE_SCRATCH_CONFIRM=YES is present in the environment.
set -eu

archive=""
migrations=""
compose_dir="."
for arg in "$@"; do
  case "$arg" in
    --archive=*) archive=${arg#--archive=} ;;
    --migrations=*) migrations=${arg#--migrations=} ;;
    --compose-dir=*) compose_dir=${arg#--compose-dir=} ;;
  esac
done
if [ -z "$archive" ] || [ -z "$migrations" ]; then
  echo "usage: $0 --archive=<export-dir> --migrations=<repo-migrations> [--compose-dir=<rendered-dir>]" >&2
  exit 2
fi
if [ "${DUTIVA_RESTORE_SCRATCH_CONFIRM:-}" != "YES" ]; then
  echo "refusing: set DUTIVA_RESTORE_SCRATCH_CONFIRM=YES only for a disposable scratch target" >&2
  exit 2
fi

# Canonicalize every input to an absolute path before changing directory:
# the script cds into the compose project, and relative arguments would
# otherwise silently resolve against it instead of the caller's directory.
abspath() {
  # Resolve through the shell so git-bash drive paths (/c/...) and any
  # other shell-resolvable form canonicalize the same way.
  (CDPATH= cd -- "$1" 2>/dev/null && pwd) || { echo "restore: input path not found: $1" >&2; exit 2; }
}
archive=$(abspath "$archive")
migrations=$(abspath "$migrations")
compose_dir=$(abspath "$compose_dir")

test -f "$archive/db/product-schema-data.dump"
test -f "$archive/db/platform-account-storage-data.dump"
test -f "$archive/db/runtime-bindings.sql"
test -f "$archive/db/product-roles.sql" || {
  echo "restore: archive predates product-role preservation; refusing a privilege-incomplete restore" >&2
  exit 1
}
test -f "$archive/evidence/supabase-migration-ledger.csv"
grep -q '^privileges_preserved=true$' "$archive/evidence/export-manifest.txt" 2>/dev/null || {
  echo "restore: archive predates privilege-preserving export; refusing an authorization-unsafe restore" >&2
  exit 1
}
command -v docker >/dev/null || { echo "docker is required" >&2; exit 2; }
command -v python3 >/dev/null || PY=python
PY=${PY:-python3}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

cd "$compose_dir"
mkdir -p restore-evidence
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM

echo "restore: starting database and internal Supabase services"
docker compose up -d --wait db auth imgproxy storage realtime

echo "restore: seeding compatibility migration ledger from hosted evidence"
"$PY" "$script_dir/seed_compat_ledger.py" \
  --migrations "$migrations" \
  --ledger "$archive/evidence/supabase-migration-ledger.csv" \
  --out "$work/seed-ledger.sql" > "$work/seed-report.json"
cat "$work/seed-report.json" > restore-evidence/seed-report.json

dbcid=$(docker compose ps -q db)
[ -n "$dbcid" ] || { echo "restore: db container id not found" >&2; exit 1; }
docker cp "$archive/db/product-schema-data.dump" "$dbcid:/tmp/product-schema-data.dump"
docker cp "$archive/db/platform-account-storage-data.dump" "$dbcid:/tmp/platform-account-storage-data.dump"
docker cp "$archive/db/runtime-bindings.sql" "$dbcid:/tmp/runtime-bindings.sql"
docker cp "$archive/db/product-roles.sql" "$dbcid:/tmp/product-roles.sql"
docker cp "$work/seed-ledger.sql" "$dbcid:/tmp/seed-ledger.sql"

# Account and storage metadata loads before product rows: product tables
# reference auth.users, and creating those foreign keys against an empty
# auth.users fails validation and rolls the product restore back.
echo "restore: restoring account and storage metadata rows (sessions excluded by export)"
docker compose exec -T db pg_restore -U postgres -d postgres \
  --no-owner --single-transaction --disable-triggers /tmp/platform-account-storage-data.dump

echo "restore: restoring product-owned database roles before privilege-bearing objects"
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
  -f /tmp/product-roles.sql

echo "restore: restoring product schemas and rows"
# pg_dump emits CREATE SCHEMA public for the always-included public schema.
# The compatibility database already has it, and --single-transaction makes
# that one duplicate-object error fatal, so filter only that TOC entry while
# preserving schema objects, rows and access-control entries.
docker compose exec -T db sh -c "pg_restore --list /tmp/product-schema-data.dump | sed '/^[0-9][0-9]*; [0-9][0-9]* [0-9][0-9]* SCHEMA - public /s/^/;/' > /tmp/product-schema-data.list"
docker compose exec -T db pg_restore -U postgres -d postgres \
  --no-owner --single-transaction -L /tmp/product-schema-data.list /tmp/product-schema-data.dump

echo "restore: restoring product policies, triggers and realtime publication bindings"
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
  -f /tmp/runtime-bindings.sql

if [ -f "$archive/db/cron-job-data.dump" ]; then
  echo "restore: restoring pg_cron job definitions"
  docker cp "$archive/db/cron-job-data.dump" "$dbcid:/tmp/cron-job-data.dump"
  docker compose exec -T db pg_restore -U postgres -d postgres \
    --no-owner --single-transaction --disable-triggers /tmp/cron-job-data.dump
  docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres \
    -c "select setval('cron.jobid_seq', coalesce(max(jobid), 1), max(jobid) is not null) from cron.job"
elif grep -R -q 'cron\.schedule' "$migrations" 2>/dev/null; then
  echo "restore: local migrations schedule pg_cron jobs but the export has no cron.job archive" >&2
  exit 1
else
  echo "restore: no pg_cron jobs to restore"
fi

echo "restore: recording hosted migrations already represented in the restored schema"
docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -f /tmp/seed-ledger.sql

if [ -f "$archive/storage/storage-manifest.json" ] && [ ! -f "$archive/storage/INCOMPLETE.txt" ]; then
  echo "restore: importing object bytes and verifying hashes/xattrs"
  # No pipeline here: tee would mask import_storage.py's exit status and a
  # failed byte verification would read as a successful restore.
  if "$PY" "$script_dir/import_storage.py" \
    --compose-dir "$compose_dir" \
    --storage-export "$archive/storage" > restore-evidence/import-storage.json; then
    cat restore-evidence/import-storage.json
  else
    cat restore-evidence/import-storage.json >&2
    echo "restore: storage import/verification failed" >&2
    exit 1
  fi
else
  echo "restore: storage object archive missing/incomplete" >&2
  exit 1
fi

echo "restore: applying any local migrations missing from the hosted ledger"
docker compose up -d migrate >/dev/null
migratecid=$(docker compose ps -q migrate)
attempt=0
while :; do
  state=$(docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' "$migratecid" 2>/dev/null || echo 'missing 1')
  set -- $state
  [ "${1:-}" = "exited" ] && break
  attempt=$((attempt + 1))
  [ "$attempt" -le 180 ] || { echo "restore: migrate did not finish" >&2; exit 1; }
  sleep 2
done
docker compose logs --no-color migrate > restore-evidence/migrate.log 2>&1 || true
if [ "${2:-1}" != "0" ]; then
  echo "restore: migration runner failed; see restore-evidence/migrate.log" >&2
  exit 1
fi

echo "restore: starting remaining services"
docker compose up -d --wait

echo "restore: bootstrap completed; run scripts/smoke.py, then product workflow evidence. This script does not authorize deletion."
