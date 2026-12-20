#!/usr/bin/env bash
# Concurrent quota admission drill on a fresh disposable database. Two writers
# hold overlapping transactions with only one minimum sealed chunk left; exactly one may commit.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
migration="$tests/../migrations/20261217000000_library_schema.sql"
scratch="library_quota_race_$$"
tmp=$(mktemp -d)
cleanup() {
  psql -X -qAt -d postgres -c "drop database if exists $scratch" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

psql -X -qAt -d postgres -c "create database $scratch" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tests/supabase_standin.sql" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
for next_migration in "$tests"/../migrations/202612*.sql; do
  [ "$next_migration" = "$migration" ] && continue
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$next_migration" >/dev/null
done
psql -X -qAt -d "$scratch" <<'SQL' >/dev/null
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-000000000001', 'quota@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001');
update public.shelf_usage set stored_bytes = 4999999957
where user_id = '00000000-0000-0000-0000-000000000001';
SQL

write_insert() {
  local file="$1" chunk="$2"
  cat >"$file" <<SQL
begin;
/* quota-race */
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '$chunk',
   'owner/00000000-0000-0000-0000-000000000001/chunks/$chunk', 43);
select /* quota-race */ pg_sleep(0.4);
commit;
SQL
}

for round in 1 2 3 4 5; do
  first=$(printf '%064x' $((round * 2)))
  second=$(printf '%064x' $((round * 2 + 1)))
  write_insert "$tmp/first.sql" "$first"
  write_insert "$tmp/second.sql" "$second"
  set +e
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/first.sql" >"$tmp/first.out" 2>&1 &
  first_pid=$!
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/second.sql" >"$tmp/second.out" 2>&1 &
  second_pid=$!
  overlap=0
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    racers=$(psql -X -qAt -d "$scratch" -c "select count(*) from pg_stat_activity where datname = '$scratch' and pid <> pg_backend_pid() and query like '%quota-race%' and query not like '%pg_stat_activity%'")
    if [ "$racers" -ge 2 ]; then
      overlap=1
      break
    fi
    sleep 0.05
  done
  wait "$first_pid"
  first_rc=$?
  wait "$second_pid"
  second_rc=$?
  set -e

  if [ "$overlap" -ne 1 ]; then
    echo "quota race round $round did not overlap its writers" >&2
    exit 1
  fi

  failures=0
  [ "$first_rc" -ne 0 ] && failures=$((failures + 1))
  [ "$second_rc" -ne 0 ] && failures=$((failures + 1))
  committed=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_chunks where chunk_id in ('$first', '$second')")
  usage=$(psql -X -qAt -d "$scratch" -c "select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'")
  if [ "$failures" -ne 1 ] || [ "$committed" != "1" ] || [ "$usage" != "5000000000" ]; then
    echo "quota race failed in round $round: failures=$failures committed=$committed usage=$usage" >&2
    cat "$tmp/first.out" "$tmp/second.out" >&2
    exit 1
  fi
  if ! grep -q 'quota_exceeded' "$tmp/first.out" "$tmp/second.out"; then
    echo "quota race round $round did not surface quota_exceeded" >&2
    exit 1
  fi
  psql -X -qAt -d "$scratch" -c "delete from public.shelf_chunks where chunk_id in ('$first', '$second')" >/dev/null
  usage=$(psql -X -qAt -d "$scratch" -c "select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'")
  if [ "$usage" != "4999999957" ]; then
    echo "quota race cleanup left usage $usage in round $round" >&2
    exit 1
  fi
done

# Open first-upload reservations use the same serialization. With one minimum
# chunk left, concurrent declarations in distinct open manifests cannot both
# reserve that byte allowance.
psql -X -qAt -d "$scratch" <<'SQL' >/dev/null
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, expires_at
) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000601',
   '00000000-0000-0000-0000-000000000501', 2, '00000000-0000-0000-0000-000000000701', 1, 43, now() + interval '1 day'),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000602',
   '00000000-0000-0000-0000-000000000502', 2, '00000000-0000-0000-0000-000000000702', 1, 43, now() + interval '1 day');
SQL

write_reservation() {
  local file="$1" manifest="$2" chunk="$3"
  cat >"$file" <<SQL
begin;
/* quota-reservation-race */
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  '$manifest',
  jsonb_build_array(jsonb_build_object('chunkId', '$chunk', 'sealedBytes', 43))
);
select /* quota-reservation-race */ pg_sleep(0.4);
commit;
SQL
}

first=$(printf '%064x' 101)
second=$(printf '%064x' 102)
write_reservation "$tmp/reserve-first.sql" "00000000-0000-0000-0000-000000000601" "$first"
write_reservation "$tmp/reserve-second.sql" "00000000-0000-0000-0000-000000000602" "$second"
set +e
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/reserve-first.sql" >"$tmp/reserve-first.out" 2>&1 &
first_pid=$!
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/reserve-second.sql" >"$tmp/reserve-second.out" 2>&1 &
second_pid=$!
overlap=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  racers=$(psql -X -qAt -d "$scratch" -c "select count(*) from pg_stat_activity where datname = '$scratch' and pid <> pg_backend_pid() and query like '%quota-reservation-race%' and query not like '%pg_stat_activity%'")
  if [ "$racers" -ge 2 ]; then
    overlap=1
    break
  fi
  sleep 0.05
done
wait "$first_pid"
first_rc=$?
wait "$second_pid"
second_rc=$?
set -e
if [ "$overlap" -ne 1 ]; then
  echo "open reservation race did not overlap its writers" >&2
  exit 1
fi
failures=0
[ "$first_rc" -ne 0 ] && failures=$((failures + 1))
[ "$second_rc" -ne 0 ] && failures=$((failures + 1))
declared=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_manifest_chunks where chunk_id in ('$first', '$second')")
if [ "$failures" -ne 1 ] || [ "$declared" != "1" ]; then
  echo "open reservation race failed: failures=$failures declared=$declared" >&2
  cat "$tmp/reserve-first.out" "$tmp/reserve-second.out" >&2
  exit 1
fi
if ! grep -q 'quota_exceeded' "$tmp/reserve-first.out" "$tmp/reserve-second.out"; then
  echo "open reservation race did not surface quota_exceeded" >&2
  cat "$tmp/reserve-first.out" "$tmp/reserve-second.out" >&2
  exit 1
fi

echo "LIBRARY QUOTA RACE PASSED"
