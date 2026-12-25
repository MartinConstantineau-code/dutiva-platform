#!/usr/bin/env bash
# Concurrent sync-admission drill on a fresh disposable database. Per-member
# admission serialization must prevent a faster second writer from committing
# ahead of a slower first writer; exact retry races must produce one write.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
scratch="library_sync_race_$$"
tmp=$(mktemp -d)
cleanup() {
  psql -X -qAt -d postgres -c "drop database if exists $scratch" >/dev/null 2>&1 || true
  rm -rf -- "$tmp"
}
trap cleanup EXIT

psql -X -qAt -d postgres -c "create database $scratch" >/dev/null
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tests/supabase_standin.sql" >/dev/null
for migration in "$tests"/../migrations/*.sql; do
  psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
done
psql -X -qAt -d "$scratch" <<'SQL' >/dev/null
insert into auth.users(id, email) values
  ('00000000-0000-0000-0000-000000000001', 'sync-race@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001');
insert into public.shelf_devices(user_id, device_id, label_ciphertext) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
   decode(repeat('42', 40), 'hex'));
SQL

write_collection() {
  local file="$1" op="$2" target="$3" hash="$4" sleep_seconds="$5"
  cat >"$file" <<SQL
begin;
/* sync-race */
select public.shelf_apply_sync_write(
  '00000000-0000-0000-0000-000000000001', '$op',
  'collection', '$target', 'upsert', null,
  encode(decode(repeat('41', 40), 'hex'), 'base64'), null, repeat('$hash', 32)
);
select /* sync-race */ pg_sleep($sleep_seconds);
commit;
SQL
}

first_op='00000000-0000-0000-0000-000000000711'
second_op='00000000-0000-0000-0000-000000000712'
first_target='00000000-0000-0000-0000-000000000811'
second_target='00000000-0000-0000-0000-000000000812'
write_collection "$tmp/first.sql" "$first_op" "$first_target" aa 0.8
write_collection "$tmp/second.sql" "$second_op" "$second_target" ab 0

psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/first.sql" >"$tmp/first.out" 2>&1 &
first_pid=$!
sleep 0.2
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/second.sql" >"$tmp/second.out" 2>&1 &
second_pid=$!
sleep 0.35
visible_during_first=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_collections")
if [ "$visible_during_first" != "0" ]; then
  echo "sync race committed a later writer before the first writer" >&2
  exit 1
fi
set +e
wait "$first_pid"
first_rc=$?
wait "$second_pid"
second_rc=$?
set -e
if [ "$first_rc" -ne 0 ] || [ "$second_rc" -ne 0 ]; then
  echo "sync race writer failed" >&2
  cat "$tmp/first.out" "$tmp/second.out" >&2
  exit 1
fi
ordered=$(psql -X -qAt -d "$scratch" -c "select string_agg(collection_id::text || ':' || server_revision::text, ',' order by server_revision) from public.shelf_collections")
want="$first_target:1,$second_target:2"
if [ "$ordered" != "$want" ]; then
  echo "sync race ordering failed: got $ordered want $want" >&2
  exit 1
fi

# Two overlapping retries of one operation produce one row, one receipt and
# identical revision evidence. This is the exact lost-response race the writer
# must reconcile rather than writing twice.
retry_op='00000000-0000-0000-0000-000000000713'
retry_target='00000000-0000-0000-0000-000000000813'
write_collection "$tmp/retry-a.sql" "$retry_op" "$retry_target" ac 0.4
write_collection "$tmp/retry-b.sql" "$retry_op" "$retry_target" ac 0
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/retry-a.sql" >"$tmp/retry-a.out" 2>&1 &
retry_a_pid=$!
sleep 0.15
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/retry-b.sql" >"$tmp/retry-b.out" 2>&1 &
retry_b_pid=$!
set +e
wait "$retry_a_pid"
retry_a_rc=$?
wait "$retry_b_pid"
retry_b_rc=$?
set -e
if [ "$retry_a_rc" -ne 0 ] || [ "$retry_b_rc" -ne 0 ]; then
  echo "sync exact-retry race writer failed" >&2
  cat "$tmp/retry-a.out" "$tmp/retry-b.out" >&2
  exit 1
fi
rows=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_collections where collection_id = '$retry_target'")
receipts=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_sync_operations where operation_id = '$retry_op'")
revisions=$(psql -X -qAt -d "$scratch" -c "select count(distinct server_revision) from public.shelf_sync_operations where operation_id = '$retry_op'")
if [ "$rows" != "1" ] || [ "$receipts" != "1" ] || [ "$revisions" != "1" ]; then
  echo "sync exact-retry race wrote incorrect evidence: rows=$rows receipts=$receipts revisions=$revisions" >&2
  exit 1
fi
if ! grep -q '"serverRevision": 3' "$tmp/retry-a.out" || ! grep -q '"serverRevision": 3' "$tmp/retry-b.out"; then
  echo "sync exact-retry race did not return the same revision to both racers" >&2
  cat "$tmp/retry-a.out" "$tmp/retry-b.out" >&2
  exit 1
fi

# Overlapping revocation retries also serialize on the account row: one
# revocation, one device receipt, and no second logical effect even though both
# callers receive stable evidence.
revoke_op='00000000-0000-0000-0000-000000000714'
revoke_target='00000000-0000-0000-0000-000000000101'
write_revoke() {
  local file="$1" sleep_seconds="$2"
  cat >"$file" <<SQL
begin;
/* revoke-race */
select public.shelf_revoke_device(
  '00000000-0000-0000-0000-000000000001', '$revoke_op', '$revoke_target', repeat('b1', 32)
);
select /* revoke-race */ pg_sleep($sleep_seconds);
commit;
SQL
}
write_revoke "$tmp/revoke-a.sql" 0.4
write_revoke "$tmp/revoke-b.sql" 0
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/revoke-a.sql" >"$tmp/revoke-a.out" 2>&1 &
revoke_a_pid=$!
sleep 0.15
psql -X -qAt -d "$scratch" -v ON_ERROR_STOP=1 -f "$tmp/revoke-b.sql" >"$tmp/revoke-b.out" 2>&1 &
revoke_b_pid=$!
set +e
wait "$revoke_a_pid"
revoke_a_rc=$?
wait "$revoke_b_pid"
revoke_b_rc=$?
set -e
if [ "$revoke_a_rc" -ne 0 ] || [ "$revoke_b_rc" -ne 0 ]; then
  echo "device revocation exact-retry race failed" >&2
  cat "$tmp/revoke-a.out" "$tmp/revoke-b.out" >&2
  exit 1
fi
revoked_rows=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_devices where device_id = '$revoke_target' and revoked_at is not null")
revoke_receipts=$(psql -X -qAt -d "$scratch" -c "select count(*) from public.shelf_device_operations where operation_id = '$revoke_op' and action = 'revoke_device'")
if [ "$revoked_rows" != "1" ] || [ "$revoke_receipts" != "1" ]; then
  echo "device revocation exact-retry race wrote incorrect evidence: rows=$revoked_rows receipts=$revoke_receipts" >&2
  exit 1
fi
if ! grep -q '^revoked$' "$tmp/revoke-a.out" || ! grep -q '^replayed$' "$tmp/revoke-b.out"; then
  echo "device revocation exact-retry race did not return revoked/replayed evidence" >&2
  cat "$tmp/revoke-a.out" "$tmp/revoke-b.out" >&2
  exit 1
fi

echo "LIBRARY SYNC RACE PASSED"
