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
  hr-legacy-boundary)
    require python3
    python3 backends/hr/scripts/check_legacy_boundary.py
    ;;
  hr-node)
    require node
    clean node --experimental-strip-types --test backends/hr/scripts/test-advisor-validation.mjs backends/hr/scripts/test-candidate-submission-outcome.mjs
    ;;
  hr-vitest)
    require node
    require npm
    (cd tool/hr-vitest && npm ci --ignore-scripts >/dev/null && npm test)
    ;;
  hr-scanner)
    require node
    node backends/hr/services/attachment-scanner/harness.cjs
    ;;
  hr-deno)
    require deno
    (
      cd backends/hr/supabase/functions
      mapfile -t entrypoints < <(find . -mindepth 2 -maxdepth 2 -name index.ts | sort)
      deno check "${entrypoints[@]}"
      deno test --allow-env --allow-read=. --allow-net=127.0.0.1 _shared/cloudOff_test.ts _shared/modelUpstreamRedirect_test.ts _shared/httpBody_test.ts _shared/requestEnvelope_test.ts
    )
    ;;
  invest-deno)
    require deno
    (
      cd backends/invest
      mapfile -t entrypoints < <(find supabase/functions -mindepth 2 -maxdepth 2 -name index.ts | sort)
      deno test --allow-all --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock supabase/functions/
      deno check --import-map=../../tool/backend-deno-imports.json --lock=../../tool/backend-deno-invest.lock "${entrypoints[@]}"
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
  invest-sql|wellness-sql|ops-sql|press-sql|sentinel-sql|hr-proposal-sql|hr-full-sql|hr-candidate-sql)
    # A fresh cluster is initialized under a private temporary directory.
    # Force Unix-domain sockets only; no TCP listener or external connection.
    for command in initdb pg_ctl psql createdb; do require "$command"; done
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
    product="${mode%-sql}"
    case "$product" in
      invest) require node; scratch node backends/invest/scripts/test-rls.mjs ;;
      wellness) require node; scratch node backends/wellness/scripts/test-db.mjs ;;
      hr-proposal) scratch createdb backend_test; scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f backends/hr/supabase/tests/advisor_agent_proposals.test.sql ;;
      hr-full) scratch createdb backend_test; scratch env PGDATABASE=backend_test python3 tool/backend_hr_apply_sql.py verify ;;
      hr-candidate) scratch createdb backend_test; scratch env PGDATABASE=backend_test python3 tool/backend_hr_apply_sql.py candidate-reservations ;;
      sentinel)
        scratch createdb backend_test
        scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f backends/sentinel/supabase/tests/sentinel_test.sql
        scratch env PGDATABASE=backend_test bash backends/sentinel/supabase/tests/managed_race.sh
        scratch env PGDATABASE=backend_test bash backends/sentinel/supabase/tests/managed_migration_rollback.sh
        ;;
      *) scratch createdb backend_test; scratch psql -X -v ON_ERROR_STOP=1 -d backend_test -f "backends/$product/supabase/tests/${product}_test.sql" ;;
    esac
    ;;
  ops-deno|press-deno|sentinel-deno)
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
    echo "Usage: bash tool/backend_checks_local.sh {integrity|hr-legacy-boundary|hr-node|invest-sql|wellness-sql|ops-sql|press-sql|sentinel-sql|hr-proposal-sql|hr-full-sql|hr-candidate-sql|hr-vitest|hr-scanner|hr-deno|invest-deno|wellness-deno|ops-deno|press-deno|sentinel-deno}" >&2
    exit 2
    ;;
esac
