#!/usr/bin/env bash
# Migration failure drill on a fresh disposable database. The simulated runner
# opens one transaction, applies Library's first migration, then fails as though
# the migration-history write failed. Transaction-safe migration content must
# roll back completely and remain reappliable.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
migrations="$tests/../migrations"
migration="$migrations/20261217000000_library_schema.sql"
scratch="library_migration_rollback_$$"
tmp=$(mktemp -d)
cleanup() {
  psql -X -qAt -d postgres -c "drop database if exists $scratch" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

psql -X -qAt -d postgres -c "create database $scratch" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tests/supabase_standin.sql" >/dev/null

runner="$tmp/runner.sql"
printf 'begin;\n' >"$runner"
cat "$migration" >>"$runner"
cat <<'SQL' >>"$runner"

do $$ begin raise exception 'simulated migration-runner failure'; end $$;
rollback;
SQL
psql -X -d "$scratch" -f "$runner" >"$tmp/runner.out" 2>&1 || true
if ! grep -q 'simulated migration-runner failure' "$tmp/runner.out"; then
  echo "library migration rollback drill did not inject its runner failure" >&2
  cat "$tmp/runner.out" >&2
  exit 1
fi

table_missing=$(psql -X -qAt -d "$scratch" -c "select to_regclass('public.shelf_accounts') is null")
sequence_missing=$(psql -X -qAt -d "$scratch" -c "select to_regclass('public.shelf_change_seq') is null")
if [ "$table_missing" != "t" ] || [ "$sequence_missing" != "t" ]; then
  echo "library migration rollback left partial changes: table_missing=$table_missing sequence_missing=$sequence_missing" >&2
  exit 1
fi

psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
table_present=$(psql -X -qAt -d "$scratch" -c "select to_regclass('public.shelf_accounts') is not null")
if [ "$table_present" != "t" ]; then
  echo "library migration did not reapply after rollback" >&2
  exit 1
fi

echo "LIBRARY MIGRATION ROLLBACK PASSED"
