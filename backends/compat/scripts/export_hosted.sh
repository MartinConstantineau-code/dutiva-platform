#!/bin/sh
# Preservation export for one hosted Supabase project. Secrets arrive only in
# the process environment and are never written to the artifact set.
set -eu

product=""
out=""
for arg in "$@"; do
  case "$arg" in
    --product=*) product=${arg#--product=} ;;
    --out=*) out=${arg#--out=} ;;
  esac
done
if [ -z "$product" ] || [ -z "$out" ]; then
  echo "usage: $0 --product=<product> --out=<directory>" >&2
  exit 2
fi
: "${SUPABASE_DB_URL:?SUPABASE_DB_URL is required}"

command -v pg_dump >/dev/null || { echo "pg_dump is required" >&2; exit 2; }
command -v psql >/dev/null || { echo "psql is required" >&2; exit 2; }
command -v python3 >/dev/null || PY=python
PY=${PY:-python3}
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

mkdir -p "$out/db" "$out/storage" "$out/evidence"
chmod 700 "$out" 2>/dev/null || true

echo "export: writing full database archive"
pg_dump --format=custom --compress=6 --no-owner \
  --file="$out/db/full-database.dump" "$SUPABASE_DB_URL"

echo "export: discovering product schemas"
schemas=$(psql -X -q -t -A "$SUPABASE_DB_URL" -c "select schema_name from information_schema.schemata where schema_name not in ('auth','storage','realtime','vault','extensions','graphql','graphql_public','information_schema','pg_catalog','pg_toast','supabase_migrations','dutiva_compat','net','cron','pgsodium','pgsodium_masks') and schema_name not like 'pg\_%' and schema_name not like '\_%' order by schema_name" | paste -sd ' ' -)
set --
for schema in $schemas public; do
  set -- "$@" --schema="$schema"
done
printf '%s\n' $schemas public | awk '!seen[$0]++' > "$out/evidence/product-schemas.txt"

echo "export: writing product schema+data archive for: $schemas public"
pg_dump --format=custom --compress=6 --no-owner \
  "$@" --file="$out/db/product-schema-data.dump" "$SUPABASE_DB_URL"

echo "export: writing account/storage metadata data archive"
auth_tables=$(psql -X -q -t -A "$SUPABASE_DB_URL" -c "select table_name from information_schema.tables where table_schema = 'auth' and table_name in ('users','identities','mfa_factors','mfa_challenges','mfa_amr_claims','audit_log_entries','sso_providers','sso_domains','saml_providers','oauth_clients','oauth_authorizations','oauth_consents') order by table_name")
printf '%s\n' $auth_tables > "$out/evidence/auth-tables-exported.txt"
for required in users identities; do
  grep -q "^$required$" "$out/evidence/auth-tables-exported.txt" || {
    echo "export: required auth.$required table was not found" >&2
    exit 1
  }
done
# pg_dump ignores --schema once any --table is present (verified against
# PostgreSQL 16/17 host binaries), so every required storage table is named
# explicitly; omitting them would lose bucket/object metadata rows.
storage_tables=$(psql -X -q -t -A "$SUPABASE_DB_URL" -c "select table_name from information_schema.tables where table_schema = 'storage' and table_name not in ('migrations') order by table_name")
printf '%s\n' $storage_tables > "$out/evidence/storage-tables-exported.txt"
for required in buckets objects; do
  grep -q "^$required$" "$out/evidence/storage-tables-exported.txt" || {
    echo "export: required storage.$required table was not found" >&2
    exit 1
  }
done
set --
for table in $auth_tables; do
  set -- "$@" --table="auth.$table"
done
for table in $storage_tables; do
  set -- "$@" --table="storage.$table"
done
pg_dump --format=custom --compress=6 --no-owner --data-only \
  "$@" --file="$out/db/platform-account-storage-data.dump" "$SUPABASE_DB_URL" || {
    echo "export: platform metadata archive failed; not treating export as complete" >&2
    exit 1
  }

echo "export: copying product runtime bindings and product-owned database roles"
"$PY" "$script_dir/export_runtime_bindings.py" \
  --database-url "$SUPABASE_DB_URL" \
  --product "$product" \
  --out "$out/db"

if psql -X -q -t -A "$SUPABASE_DB_URL" -c "select to_regclass('cron.job') is not null" 2>/dev/null | grep -q '^t$'; then
  pg_dump "$SUPABASE_DB_URL" \
    --format=custom --no-owner --data-only \
    --table=cron.job \
    -f "$out/db/cron-job-data.dump"
else
  echo "cron.job not found" > "$out/db/cron-job-data.MISSING.txt"
fi

if psql -X -q -t -A "$SUPABASE_DB_URL" -c "select to_regclass('supabase_migrations.schema_migrations') is not null" 2>/dev/null | grep -q '^t$'; then
  psql -X -q "$SUPABASE_DB_URL" -c "\copy (select version from supabase_migrations.schema_migrations order by version) to stdout with csv header" > "$out/evidence/supabase-migration-ledger.csv"
else
  echo "supabase_migrations.schema_migrations not found" > "$out/evidence/supabase-migration-ledger.MISSING.txt"
fi

if [ -n "${SUPABASE_URL:-}" ] && [ -n "${SUPABASE_SERVICE_ROLE_KEY:-}" ]; then
  echo "export: writing storage object bytes"
  "$PY" "$script_dir/export_storage.py" \
    --url "$SUPABASE_URL" \
    --service-key "$SUPABASE_SERVICE_ROLE_KEY" \
    --out "$out/storage"
else
  echo "SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY missing; storage bytes not exported" > "$out/storage/INCOMPLETE.txt"
fi

(
  cd "$out"
  "$PY" - <<'PY'
import hashlib
from pathlib import Path
rows=[]
for root in ['db','storage','evidence']:
    for p in sorted(Path(root).rglob('*')):
        if p.is_file() and p.name != 'SHA256SUMS':
            rows.append(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.as_posix()}")
Path('SHA256SUMS').write_text("\n".join(rows)+"\n")
PY
)

cat > "$out/evidence/export-manifest.txt" <<EOF2
product=$product
exported_at_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
full_database=db/full-database.dump
product_schema_data=db/product-schema-data.dump
platform_account_storage_data=db/platform-account-storage-data.dump
runtime_bindings=db/runtime-bindings.sql
product_roles=db/product-roles.sql
storage_manifest=storage/storage-manifest.json
privileges_preserved=true
checksums=SHA256SUMS
sessions_deliberately_excluded=true
vault_decrypted_secrets_deliberately_excluded=true
EOF2

echo "export: complete at $out"
echo "export: this is preservation evidence only; deletion remains blocked until a scratch restore rehearsal passes"
