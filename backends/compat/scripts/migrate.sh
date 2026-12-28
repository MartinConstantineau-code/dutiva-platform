#!/bin/sh
# Applies one product's checked-in migrations exactly once, in lexical order.
# Each migration and its ledger row commit in one transaction. A hash mismatch
# is a hard failure: compatibility migration history is evidence, not a hint.
set -eu

host="${POSTGRES_HOST:-db}"
port="${POSTGRES_PORT:-5432}"
database="${POSTGRES_DB:-postgres}"
user="${POSTGRES_USER:-postgres}"
export PGPASSWORD="${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"

attempt=0
until pg_isready -h "$host" -p "$port" -U "$user" -d "$database" >/dev/null 2>&1; do
  attempt=$((attempt + 1))
  if [ "$attempt" -gt 120 ]; then
    echo "compat migrate: PostgreSQL did not become ready" >&2
    exit 1
  fi
  sleep 1
done

psql -X -v ON_ERROR_STOP=1 -h "$host" -p "$port" -U "$user" -d "$database" <<'SQL'
create schema if not exists dutiva_compat;
create table if not exists dutiva_compat.migration_ledger (
  version text primary key,
  sha256 text not null,
  applied_at timestamptz not null default now()
);
SQL

found=0
for file in /migrations/*.sql; do
  [ -f "$file" ] || continue
  found=1
  base=$(basename "$file")
  version=${base%.sql}
  case "$version" in
    ""|*[!A-Za-z0-9_]*)
      echo "compat migrate: unsafe migration filename $base" >&2
      exit 1
      ;;
  esac
  hash=$(sha256sum "$file" | awk '{print $1}')
  existing=$(psql -X -q -t -A -h "$host" -p "$port" -U "$user" -d "$database" \
    -c "select sha256 from dutiva_compat.migration_ledger where version = '$version'" | tr -d '[:space:]')
  if [ -n "$existing" ]; then
    if [ "$existing" = "$hash" ]; then
      echo "compat migrate: $version already applied"
      continue
    fi
    echo "compat migrate: $version hash mismatch (ledger $existing, file $hash)" >&2
    exit 1
  fi

  tmp="/tmp/dutiva-migration-$version.sql"
  cat "$file" > "$tmp"
  printf '\ninsert into dutiva_compat.migration_ledger(version, sha256) values (%s, %s);\n' \
    "'$version'" "'$hash'" >> "$tmp"
  echo "compat migrate: applying $version"
  psql -X -v ON_ERROR_STOP=1 --single-transaction \
    -h "$host" -p "$port" -U "$user" -d "$database" -f "$tmp"
  rm -f "$tmp"
done

if [ "$found" -eq 0 ]; then
  echo "compat migrate: no SQL files in /migrations" >&2
  exit 1
fi

if [ -x /compat/configure-runtime.sh ]; then
  echo "compat migrate: configuring deployment-local scheduler wiring"
  /compat/configure-runtime.sh
fi

echo "compat migrate: migration ledger is current"
