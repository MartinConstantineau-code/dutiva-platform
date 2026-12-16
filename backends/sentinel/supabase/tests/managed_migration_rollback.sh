#!/usr/bin/env bash
# Migration failure drill on a fresh disposable database. The simulated runner
# opens one transaction, applies migration 0022, then fails as though the
# migration-history write failed. Transaction-safe migration content must roll
# back completely; embedded COMMIT would leave partial schema and row changes.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
migrations="$tests/../migrations"
scratch="sentinel_migration_rollback_$$"
tmp=$(mktemp -d)
cleanup() {
  psql -X -qAt -d postgres -c "drop database if exists $scratch" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

psql -X -qAt -d postgres -c "create database $scratch" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tests/supabase_standin.sql" >/dev/null

for migration in "$migrations"/00*.sql; do
  version=$(basename "$migration" | cut -c1-4)
  if [ "$version" -le 21 ]; then
    psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
  fi
done

psql -X -qAt -d "$scratch" <<'SQL' >/dev/null
insert into public.ai_model_providers
  (id,provider_key,display_name,provider_type,status)
values
  ('00000000-0000-0000-0000-00000000f001','rollback-probe','Rollback probe','openai','active');
insert into public.ai_model_routes
  (id,route_key,operation,provider_id,model_name,status)
values
  ('00000000-0000-0000-0000-00000000f002','sentinel_ai','chat',
   '00000000-0000-0000-0000-00000000f001','rollback-probe','active');
SQL

runner="$tmp/runner.sql"
printf 'begin;\n' >"$runner"
cat "$migrations/0022_external_processor_routes_off.sql" >>"$runner"
cat <<'SQL' >>"$runner"

do $$ begin raise exception 'simulated migration-runner failure'; end $$;
rollback;
SQL
set +e
psql -X -d "$scratch" -f "$runner" >"$tmp/runner.out" 2>&1
runner_rc=$?
set -e
if ! grep -q 'simulated migration-runner failure' "$tmp/runner.out"; then
  echo "migration rollback drill did not inject its runner failure (rc $runner_rc)" >&2
  cat "$tmp/runner.out" >&2
  exit 1
fi

function_missing=$(psql -X -qAt -d "$scratch" -c "select to_regproc('public.sentinel_guard_external_ai_routes') is null")
trigger_count=$(psql -X -qAt -d "$scratch" -c "select count(*) from pg_trigger where tgname in ('sentinel_ai_routes_external_guard','sentinel_ai_providers_external_guard')")
route_status=$(psql -X -qAt -d "$scratch" -c "select status from public.ai_model_routes where id='00000000-0000-0000-0000-00000000f002'")
if [ "$function_missing" != "t" ] || [ "$trigger_count" != "0" ] || [ "$route_status" != "active" ]; then
  echo "migration rollback drill left partial changes: function_missing=$function_missing triggers=$trigger_count route=$route_status" >&2
  exit 1
fi

psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migrations/0022_external_processor_routes_off.sql" >/dev/null
function_present=$(psql -X -qAt -d "$scratch" -c "select to_regproc('public.sentinel_guard_external_ai_routes') is not null")
route_status=$(psql -X -qAt -d "$scratch" -c "select status from public.ai_model_routes where id='00000000-0000-0000-0000-00000000f002'")
if [ "$function_present" != "t" ] || [ "$route_status" != "inactive" ]; then
  echo "migration 0022 did not apply after the rollback drill: function=$function_present route=$route_status" >&2
  exit 1
fi

echo "MANAGED MIGRATION ROLLBACK PASSED"
