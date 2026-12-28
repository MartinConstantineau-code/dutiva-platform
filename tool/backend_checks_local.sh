#!/usr/bin/env bash
# Runner-independent tests. Never deploy, never use an existing database.
# From a clean clone of the migration branch, run one product/mode at a time.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mode="${1:-}"
require() { command -v "$1" >/dev/null || { echo "Required tool unavailable: $1" >&2; exit 2; }; }
# Debian/Ubuntu keep PostgreSQL's cluster tools out of PATH.
for pg_bin in /usr/lib/postgresql/*/bin; do
  [[ -x "$pg_bin/initdb" ]] && PATH="$pg_bin:$PATH"
done
clean() { env -i PATH="$PATH" HOME="${HOME:-/tmp}" "$@"; }
case "$mode" in
  integrity)
    require python3
    python3 tool/verify_backend_blobs.py
    ;;
  library-live)
    require python3
    require docker
    require deno
    clean python3 backends/library/supabase/tests/library_live_postgrest.py
    ;;
  library-conformance)
    require python3
    require docker
    require deno
    require psql
    report_dir="$(mktemp -d /tmp/dutiva-library-conformance.XXXXXXXX)"
    clean python3 tool/library_sync_conformance.py \
      --profile reference-local \
      --fixture-dir "$report_dir/reference-fixture" \
      --report "$report_dir/reference-report.json"
    clean python3 tool/library_sync_conformance.py \
      --profile portable-local \
      --fixture-dir "$report_dir/portable-fixture" \
      --report "$report_dir/portable-report.json"
    echo "library conformance reports: $report_dir"
    ;;
  sentinel-live)
    require python3
    require docker
    require cargo
    require psql
    clean python3 backends/sentinel/supabase/tests/sentinel_live_postgrest.py
    ;;
  hr-advisor-live)
    require python3
    require docker
    require deno
    require psql
    clean python3 tool/backend_hr_advisor_live_test.py
    ;;
  invest-postgrest)
    require python3
    require docker
    require psql
    clean python3 backends/invest/supabase/tests/row_sync_postgrest.py
    clean python3 backends/invest/supabase/tests/export_paging_postgrest.py
    clean python3 backends/invest/supabase/tests/split_postgrest.py
    clean python3 backends/invest/supabase/tests/internal_tier_postgrest.py
    clean python3 backends/invest/supabase/tests/realized_export_postgrest_auth.py
    clean python3 backends/invest/supabase/tests/realized_export_matrix_postgrest.py
    ;;
  invest-browser-export)
    require python3
    require docker
    require psql
    require cargo
    require flutter
    require wasm-bindgen
    bash tool/invest_browser_signed_export_matrix.sh
    ;;
  press-postgrest)
    require python3
    require docker
    require psql
    require cargo
    clean python3 backends/press/supabase/tests/press_paging_postgrest.py
    ;;
  hr-careers-postgrest)
    require python3
    require docker
    require psql
    require cargo
    clean python3 backends/hr/supabase/tests/hr_careers_paging_postgrest.py
    ;;
  ops-postgrest)
    require python3
    require docker
    require psql
    require cargo
    clean python3 backends/ops/supabase/tests/ops_paging_postgrest.py
    ;;
  wellness-postgrest)
    require python3
    require docker
    require psql
    require cargo
    clean python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py
    clean python3 backends/wellness/supabase/tests/memory_paging_postgrest.py
    clean python3 backends/wellness/supabase/tests/memory_consent_cutover_rehearsal.py
    clean python3 backends/wellness/supabase/tests/conversation_paging_postgrest.py
    clean python3 backends/wellness/supabase/tests/inbox_preview_paging_postgrest.py
    ;;
  library-supabase)
    require python3
    require docker
    require deno
    require cargo
    clean python3 backends/library/supabase/tests/library_supabase_e2e.py
    clean python3 backends/library/supabase/tests/library_hosted_object_client.py
    ;;
  hr-legacy-boundary)
    require python3
    python3 backends/hr/scripts/check_legacy_boundary.py
    python3 backends/hr/scripts/check_legacy_boundary_test.py
    ;;
  hr-node)
    require node
    clean node --experimental-strip-types --test backends/hr/scripts/test-advisor-validation.mjs backends/hr/scripts/test-candidate-submission-outcome.mjs
    ;;
  hr-vitest)
    require node
    require npm
    bash tool/gates_backend.sh hr vitest
    ;;
  invest-vitest)
    require node
    require npm
    bash tool/gates_backend.sh invest vitest
    ;;
  hr-scanner)
    require node
    require python3
    require deno
    node backends/hr/services/attachment-scanner/harness.cjs
    clean python3 backends/hr/supabase/tests/attachment_scan_url_harness.py
    ;;
  hr-deno)
    require deno
    (
      cd backends/hr/supabase/functions
      mapfile -t entrypoints < <(find . -mindepth 2 -maxdepth 2 -name index.ts | sort)
      deno check "${entrypoints[@]}"
      deno test --allow-env --allow-read=. --allow-net=127.0.0.1 _shared/cloudOff_test.ts _shared/modelUpstreamRedirect_test.ts _shared/httpBody_test.ts _shared/requestEnvelope_test.ts support-attachment-scan/scanUrl_test.ts
    )
    ;;
  invest-deno)
    require deno
    (
      cd backends/invest
      mapfile -t entrypoints < <(find supabase/functions -mindepth 2 -maxdepth 2 -name index.ts | sort)
      deno test --allow-all --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock supabase/functions/ scripts/backfillHttp_test.ts
      deno check --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock "${entrypoints[@]}" scripts/backfill-alert-text.ts scripts/backfillHttp.ts
    )
    ;;
  wellness-deno)
    require deno
    (
      cd backends/wellness
      mapfile -t entrypoints < <(find supabase/functions -mindepth 2 -maxdepth 2 -name index.ts | sort)
      deno test --allow-all --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-wellness.lock supabase/functions/
      deno check --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-wellness.lock "${entrypoints[@]}"
    )
    ;;
  invest-sql|wellness-sql|ops-sql|press-sql|sentinel-sql|library-sql|hr-proposal-sql|hr-full-sql|hr-candidate-sql)
    # Use a local PostgreSQL 18 cluster when one is installed. Older local
    # clusters cannot replay security-invoker migrations, so fall back to a
    # disposable loopback-only PostgreSQL 18 container. Either way the test
    # database is fresh and nothing touches a real project.
    require psql
    require createdb
    pg_major=0
    if command -v initdb >/dev/null 2>&1; then
      pg_major="$(initdb --version | sed -n 's/^initdb (PostgreSQL) \([0-9][0-9]*\).*/\1/p')"
      pg_major="${pg_major:-0}"
    fi
    container=""
    if [[ "$pg_major" -ge 18 ]]; then
      for command in initdb pg_ctl; do require "$command"; done
      require mktemp
      cluster="$(mktemp -d /tmp/dutiva-backend-test.XXXXXXXX)"
      chmod 700 "$cluster"
      mkdir "$cluster/socket"
      cleanup() {
        clean pg_ctl -D "$cluster/data" -m immediate stop >/dev/null 2>&1 || true
        rm -rf -- "$cluster"
      }
      trap cleanup EXIT
      clean initdb -D "$cluster/data" -U postgres -A trust --encoding=UTF8 --locale=en_US.utf8 > /dev/null
      clean pg_ctl -D "$cluster/data" -l "$cluster/postgres.log" -o "-c listen_addresses='' -c unix_socket_directories=$cluster/socket" -w start > /dev/null
      scratch() { env -i PATH="$PATH" HOME="${HOME:-/tmp}" PGHOST="$cluster/socket" PGPORT=5432 PGUSER=postgres PGDATABASE=postgres "$@"; }
    else
      require docker
      container="dutiva-backend-test-$$"
      docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=test -p 127.0.0.1::5432 postgres:18 >/dev/null
      cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
      trap cleanup EXIT
      pg_port="$(docker port "$container" 5432/tcp | sed -n 's/.*://p' | head -1)"
      PGPASSWORD=test bash tool/wait_postgres.sh 127.0.0.1 "$pg_port" postgres postgres
      scratch() { env -i PATH="$PATH" HOME="${HOME:-/tmp}" PGHOST=127.0.0.1 PGPORT="$pg_port" PGUSER=postgres PGPASSWORD=test PGDATABASE=postgres "$@"; }
    fi
    product="${mode%-sql}"
    case "$product" in
      invest) require node; scratch node backends/invest/scripts/test-rls.mjs ;;
      wellness) require node; scratch node backends/wellness/scripts/test-db.mjs ;;
      hr-proposal)
        scratch createdb backend_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f backends/hr/supabase/tests/advisor_agent_proposals.test.sql
        scratch env PGDATABASE=backend_test bash backends/hr/supabase/tests/advisor_proposal_race.sh
        ;;
      hr-full) scratch createdb backend_test; scratch env PGDATABASE=backend_test python3 tool/backend_hr_apply_sql.py verify ;;
      hr-candidate) scratch createdb backend_test; scratch env PGDATABASE=backend_test python3 tool/backend_hr_apply_sql.py candidate-reservations ;;
      sentinel)
        scratch createdb backend_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f backends/sentinel/supabase/tests/sentinel_test.sql
        scratch env PGDATABASE=backend_test bash backends/sentinel/supabase/tests/managed_race.sh
        scratch env PGDATABASE=backend_test bash backends/sentinel/supabase/tests/managed_migration_rollback.sh
        ;;
      library)
        scratch createdb backend_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f backends/library/supabase/tests/library_test.sql
        scratch createdb backend_storage_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_storage_test -f backends/library/supabase/tests/library_storage_test.sql
        scratch createdb backend_sync_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_sync_test -f backends/library/supabase/tests/library_sync_test.sql
        scratch createdb backend_export_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_export_test -f backends/library/supabase/tests/library_export_erasure_test.sql
        scratch createdb backend_metadata_usage_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_metadata_usage_test -f backends/library/supabase/tests/library_metadata_usage_test.sql
        scratch createdb backend_lifecycle_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_lifecycle_test -f backends/library/supabase/tests/library_lifecycle_test.sql
        scratch createdb backend_recovery_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_recovery_test -f backends/library/supabase/tests/library_recovery_key_test.sql
        scratch createdb backend_sweep_schedule_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_sweep_schedule_test -f backends/library/supabase/tests/library_sweep_schedule_test.sql
        scratch createdb backend_recompaction_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_recompaction_test -f backends/library/supabase/tests/library_recompaction_test.sql
        scratch bash backends/library/supabase/tests/library_migration_rollback.sh
        scratch bash backends/library/supabase/tests/library_quota_race.sh
        scratch bash backends/library/supabase/tests/library_metadata_usage_race.sh
        scratch bash backends/library/supabase/tests/library_sync_race.sh
        ;;
      *) scratch createdb backend_test; scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f "backends/$product/supabase/tests/${product}_test.sql" ;;
    esac
    ;;
  ops-deno|press-deno|sentinel-deno|library-deno)
    require deno
    product="${mode%-deno}"
    cd "backends/$product/supabase/functions"
    clean deno task check
    clean deno task test
    if [[ "$product" == press ]]; then
      cd ../..
      clean deno task check
      clean deno task test
    fi
    ;;
  *)
    echo "Usage: bash tool/backend_checks_local.sh {integrity|library-live|library-conformance|sentinel-live|hr-advisor-live|invest-postgrest|invest-browser-export|press-postgrest|wellness-postgrest|library-supabase|hr-legacy-boundary|hr-node|invest-sql|wellness-sql|ops-sql|press-sql|sentinel-sql|library-sql|hr-proposal-sql|hr-full-sql|hr-candidate-sql|hr-vitest|invest-vitest|hr-scanner|hr-deno|invest-deno|wellness-deno|ops-deno|press-deno|sentinel-deno|library-deno}" >&2
    exit 2
    ;;
esac
