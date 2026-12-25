#!/usr/bin/env bash
# Concurrent metadata measurement drill on a fresh disposable database. Several
# writers contend for one usage row; every exact ciphertext byte delta must be
# retained once.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch="library_metadata_usage_race_$$"
tmp=$(mktemp -d)
cleanup() {
  psql -X -qAt -d postgres -c "drop database if exists $scratch" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

psql -X -qAt -d postgres -c "create database $scratch" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tests/supabase_standin.sql" >/dev/null
for migration in "$tests"/../migrations/202612*.sql; do
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
done
psql -X -qAt -d "$scratch" <<'SQL' >/dev/null
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-000000000001', 'metadata-race@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001');
SQL

for worker in 1 2 3 4 5; do
  cat >"$tmp/insert-$worker.sql" <<SQL
begin;
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
select
  '00000000-0000-0000-0000-000000000001',
  ('00000000-0000-0000-0000-' || lpad(to_hex($worker * 1000 + g), 12, '0'))::uuid,
  2,
  decode(repeat('11', 40), 'hex'),
  ('00000000-0000-0000-0000-' || lpad(to_hex($worker * 2000 + g), 12, '0'))::uuid
from generate_series(1, 4) g;
insert into public.shelf_collections(user_id, collection_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001',
   ('00000000-0000-0000-0000-' || lpad(to_hex(3000 + $worker), 12, '0'))::uuid,
   1,
   decode(repeat('22', 45), 'hex'),
   ('00000000-0000-0000-0000-' || lpad(to_hex(4000 + $worker), 12, '0'))::uuid);
select pg_sleep(0.2);
commit;
SQL
done

pids=()
for worker in 1 2 3 4 5; do
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/insert-$worker.sql" >"$tmp/insert-$worker.out" 2>&1 &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done

total=$(psql -X -qAt -d "$scratch" -c "select metadata_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'")
if [ "$total" != "1025" ]; then
  echo "concurrent metadata insertion measured $total, want 1025" >&2
  exit 1
fi

for worker in 1 2 3 4 5; do
  cat >"$tmp/update-$worker.sql" <<SQL
begin;
update public.shelf_items
set ciphertext = decode(repeat('33', 41), 'hex')
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id in (
    select ('00000000-0000-0000-0000-' || lpad(to_hex($worker * 1000 + g), 12, '0'))::uuid
    from generate_series(1, 4) g
  );
select pg_sleep(0.2);
commit;
SQL
done

pids=()
for worker in 1 2 3 4 5; do
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/update-$worker.sql" >"$tmp/update-$worker.out" 2>&1 &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done

total=$(psql -X -qAt -d "$scratch" -c "select metadata_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'")
if [ "$total" != "1045" ]; then
  echo "concurrent metadata replacement measured $total, want 1045" >&2
  exit 1
fi

echo "LIBRARY METADATA USAGE RACE PASSED"
