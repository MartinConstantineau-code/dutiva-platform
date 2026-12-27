#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <postgres-connection-uri>" >&2
  exit 2
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(cd "$root/../../.." && pwd)"

cat \
  "$root/sql/0000_postgres_compat.sql" \
  "$repo_root/backends/library/supabase/migrations"/*.sql \
  "$root/sql/9999_portable_identity.sql" |
  psql "$1" --single-transaction -v ON_ERROR_STOP=1 -q -f -
