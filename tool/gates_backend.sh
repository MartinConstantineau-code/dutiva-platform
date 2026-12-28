#!/usr/bin/env bash
# Product-scoped backend gate. `static` and `deno` need no service; `vitest`
# uses the pinned npm harness for products that have one. `sql` expects PG*
# to point at a disposable PostgreSQL service/database; it refuses
# a non-loopback/non-service host unless DUTIVA_BACKEND_SCRATCH_OK=1 is set
# explicitly. CI uses the same script as local validation so the product
# gates cannot drift apart.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

product="${1:?usage: tool/gates_backend.sh <product> [static|deno|sql|vitest|all]}"
mode="${2:-all}"
case "$product" in
  invest|wellness|hr|careers|press|ops|sentinel|library) ;;
  *) echo "gates_backend: unknown product $product" >&2; exit 64 ;;
esac
case "$mode" in
  static|deno|sql|vitest|all) ;;
  *) echo "gates_backend: unknown mode $mode" >&2; exit 64 ;;
esac

step() { printf '\n== %s\n' "$*"; }
run() { step "$*"; "$@"; }

deno_env() {
  env -i PATH="$PATH" HOME="$HOME" DENO_DIR="${DENO_DIR:-/tmp/backend-deno}" "$@"
}

run_static() {
  case "$product" in
    invest) run python3 tool/invest_migration_contract_test.py ;;
    wellness) run python3 tool/wellness_migration_contract_test.py ;;
    hr|careers)
      run python3 tool/hr_migration_contract_test.py
      run python3 backends/hr/scripts/check_legacy_boundary.py
      run python3 backends/hr/scripts/check_legacy_boundary_test.py
      ;;
    press|ops) run python3 tool/press_ops_migration_contract_test.py ;;
    sentinel)
      run python3 tool/sentinel_config_test.py
      run python3 tool/sentinel_migration_contract_test.py
      ;;
    library)
      run python3 tool/library_migration_contract_test.py
      run python3 tool/library_sync_vector_test.py
      run python3 tool/library_portable_contract_test.py
      run python3 tool/library_sync_conformance_contract_test.py
      ;;
  esac
  run python3 tool/migration_contract_scanner_test.py
  run python3 tool/request_envelope_contract_test.py
  run python3 tool/check_backend_project_isolation.py
  run python3 tool/backend_project_isolation_test.py
}

run_deno() {
  case "$product" in
    ops|press|sentinel|library)
      step "$product backend Deno check/test"
      (
        cd "backends/$product/supabase/functions"
        deno_env deno task check
        deno_env deno task test
      )
      if [[ "$product" == library ]]; then
        step "library portable Deno check/test"
        (
          cd backends/library/portable
          deno_env deno task check
          deno_env deno task test
        )
      fi
      if [[ "$product" == press ]]; then
        step "press newsroom Deno check/test"
        (
          cd backends/press
          deno_env deno task check
          deno_env deno task test
        )
      fi
      ;;
    hr|careers)
      step "hr backend Deno check/test"
      (
        cd backends/hr/supabase/functions
        entrypoints=$(find . -mindepth 2 -maxdepth 2 -name index.ts | sort | tr '\n' ' ')
        deno_env deno check $entrypoints
        deno_env deno test --allow-env --allow-read=. --allow-net=127.0.0.1 \
          _shared/cloudOff_test.ts _shared/modelUpstreamRedirect_test.ts \
          _shared/httpBody_test.ts _shared/requestEnvelope_test.ts \
          support-attachment-scan/scanUrl_test.ts
      )
      ;;
    invest|wellness)
      step "$product backend Deno check/test"
      (
        cd "backends/$product"
        entrypoints=$(find supabase/functions -mindepth 2 -maxdepth 2 -name index.ts | sort | tr '\n' ' ')
        deno_env deno test --allow-all --import-map=../../tool/backend-deno-imports.json \
          --lock="../../tool/backend-deno-$product.lock" supabase/functions/
        deno_env deno check --import-map=../../tool/backend-deno-imports.json \
          --lock="../../tool/backend-deno-$product.lock" $entrypoints
      )
      ;;
  esac
}

run_vitest() {
  case "$product" in
    hr|careers|invest)
      suite=hr
      [[ "$product" == invest ]] && suite=invest
      command -v npm >/dev/null || { echo "gates_backend: missing npm" >&2; exit 1; }
      step "$product backend Vitest contracts"
      (
        cd tool/hr-vitest
        lock_hash="$(sha256sum package-lock.json | awk '{print $1}')"
        lock_stamp=node_modules/.package-lock.sha256
        if [[ ! -d node_modules || ! -f "$lock_stamp" || "$(cat "$lock_stamp")" != "$lock_hash" ]]; then
          npm ci --ignore-scripts
          printf '%s' "$lock_hash" >"$lock_stamp"
        fi
        npm run "test:$suite"
      )
      ;;
    *) step "$product backend Vitest skipped (no suite)" ;;
  esac
}

require_scratch_postgres() {
  : "${PGHOST:?set PGHOST to a disposable PostgreSQL service}"
  : "${PGUSER:=postgres}"
  : "${PGDATABASE:=postgres}"
  export PGUSER PGDATABASE
  case "$PGHOST" in
    postgres|localhost|127.0.0.1|::1) ;;
    *)
      if [[ "${DUTIVA_BACKEND_SCRATCH_OK:-}" != 1 ]]; then
        echo "gates_backend: PGHOST=$PGHOST is not an obvious disposable service; set DUTIVA_BACKEND_SCRATCH_OK=1 only for a reviewed scratch database" >&2
        exit 64
      fi
      ;;
  esac
  command -v createdb >/dev/null || { echo "gates_backend: missing postgresql client tools" >&2; exit 1; }
}

fresh_db() {
  dropdb --if-exists "$1" >/dev/null 2>&1 || true
  createdb "$1"
}

run_sql() {
  require_scratch_postgres
  case "$product" in
    invest) run node backends/invest/scripts/test-rls.mjs ;;
    wellness) run node backends/wellness/scripts/test-db.mjs ;;
    ops|press|sentinel|library)
      run fresh_db backend_test
      run psql -X -v ON_ERROR_STOP=1 -d backend_test -f "backends/$product/supabase/tests/${product}_test.sql"
      if [[ "$product" == library ]]; then
        run fresh_db backend_storage_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_storage_test -f backends/library/supabase/tests/library_storage_test.sql
        run fresh_db backend_sync_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_sync_test -f backends/library/supabase/tests/library_sync_test.sql
        run fresh_db backend_export_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_export_test -f backends/library/supabase/tests/library_export_erasure_test.sql
        run fresh_db backend_lifecycle_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_lifecycle_test -f backends/library/supabase/tests/library_lifecycle_test.sql
        run fresh_db backend_recovery_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_recovery_test -f backends/library/supabase/tests/library_recovery_key_test.sql
        run fresh_db backend_sweep_schedule_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_sweep_schedule_test -f backends/library/supabase/tests/library_sweep_schedule_test.sql
        run fresh_db backend_recompaction_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_recompaction_test -f backends/library/supabase/tests/library_recompaction_test.sql
        run bash backends/library/supabase/tests/library_migration_rollback.sh
        run bash backends/library/supabase/tests/library_quota_race.sh
        run bash backends/library/supabase/tests/library_sync_race.sh
        run fresh_db backend_metadata_usage_test
        run psql -X -v ON_ERROR_STOP=1 -d backend_metadata_usage_test -f backends/library/supabase/tests/library_metadata_usage_test.sql
        run bash backends/library/supabase/tests/library_metadata_usage_race.sh
      fi
      ;;
    hr|careers)
      run fresh_db backend_verify
      run fresh_db backend_candidates
      run fresh_db backend_hiring
      run fresh_db backend_proposals
      run env PGDATABASE=backend_verify python3 tool/backend_hr_apply_sql.py verify
      run env PGDATABASE=backend_candidates python3 tool/backend_hr_apply_sql.py candidate-reservations
      run env PGDATABASE=backend_hiring psql -X -v ON_ERROR_STOP=1 -f backends/hr/supabase/tests/hiring_rls_and_membership_expiry.test.sql
      run env PGDATABASE=backend_proposals psql -X -v ON_ERROR_STOP=1 -f backends/hr/supabase/tests/advisor_agent_proposals.test.sql
      run env PGDATABASE=backend_proposals bash backends/hr/supabase/tests/advisor_proposal_race.sh
      ;;
  esac
}

if [[ "$mode" == static || "$mode" == all ]]; then run_static; fi
if [[ "$mode" == deno || "$mode" == all ]]; then run_deno; fi
if [[ "$mode" == vitest || "$mode" == all ]]; then run_vitest; fi
if [[ "$mode" == sql || "$mode" == all ]]; then run_sql; fi

step "$product backend $mode gate passed"
