-- Library sync admission/feed validation against plain PostgreSQL with
-- Supabase stand-ins. Run after the schema, storage and sync migrations.
\set ON_ERROR_STOP on
\ir supabase_standin.sql
\ir ../migrations/20261217000000_library_schema.sql
\ir ../migrations/20261217010000_library_storage.sql
\ir ../migrations/20261217020000_library_sync.sql
\ir ../migrations/20261217030000_library_sync_base64.sql
\ir ../migrations/20261217040000_library_devices.sql
\ir ../migrations/20261217050000_library_export_erasure.sql
\ir ../migrations/20261217060000_library_erasure_reprovision.sql
\ir ../migrations/20261217070000_library_lifecycle.sql
\ir ../migrations/20261217080000_library_recovery_key.sql
\ir ../migrations/20261217090000_library_sweep_schedule.sql
\ir ../migrations/20261217100000_library_recompaction.sql
\ir ../migrations/20261217110000_library_item_chunk_generations.sql
\ir ../migrations/20261217120000_library_committed_upload_lifecycle.sql
\ir ../migrations/20261217130000_library_item_object_cleanup.sql
\ir ../migrations/20261217140000_library_replacement_object_cleanup.sql
\ir ../migrations/20261218000000_library_device_rename.sql
\ir ../migrations/20261218010000_library_auth_erasure.sql
\ir ../migrations/20261219000000_library_device_revocation.sql
\ir ../migrations/20261219010000_library_generation_deletion.sql
\ir ../migrations/20261219020000_library_upload_quota_reservation.sql
\ir ../migrations/20261221000000_library_metadata_usage.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', u, false);
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, false);
end $$;
create function pg_temp.refused(q text, state text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlstate = state then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;
create function pg_temp.refused_error(q text, message text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlerrm = message then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'sync@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'other@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001');

-- A committed two-chunk upload manifest is the only admitted source of item
-- chunk references. Its ciphertext fixture is opaque to every sync assertion.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', repeat('b', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('b', 64), 200);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501',
  '00000000-0000-0000-0000-000000000201', 2, '00000000-0000-0000-0000-000000000301',
  2, 300, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501', repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501', repeat('b', 64), 200);

-- A first item write applies exactly once and copies only the committed
-- manifest's opaque reference set.
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000311',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', null,
    encode(decode(repeat('21', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('11', 32)
  ) ->> 'outcome'
), 'applied', 'first item sync write applies');
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000311',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', null,
    encode(decode(repeat('21', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('11', 32)
  ) ->> 'serverRevision'
), '1', 'exact retry returns the original item revision');
select pg_temp.eq((select count(*) from public.shelf_sync_operations), 1::bigint, 'exact retry writes one durable receipt');
select pg_temp.eq((select count(*) from public.shelf_item_chunks where item_id = '00000000-0000-0000-0000-000000000201'), 2::bigint, 'item sync copies committed chunk references');
select pg_temp.eq((select ciphertext from public.shelf_items where item_id = '00000000-0000-0000-0000-000000000201'), decode(repeat('21', 40), 'hex'), 'item ciphertext is stored byte for byte');
select pg_temp.eq(octet_length(public.shelf_valid_ciphertext(
  'item',
  replace(encode(decode(repeat('31', 100), 'hex'), 'base64'), chr(10), '')
)), 100, 'canonical base64 longer than PostgreSQL MIME lines is accepted');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000311',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', null,
    encode(decode(repeat('22', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('12', 32)
  )
$q$, 'operation_conflict'), 'refused', 'same operation id with different payload conflicts');

-- Conditional admission is server-authoritative. A stale base leaves the row
-- unchanged and is itself receipted so its exact retry is stable.
select pg_temp.eq((select ciphertext from public.shelf_items where item_id = '00000000-0000-0000-0000-000000000201'), decode(repeat('21', 40), 'hex'), 'conflicting payload retry left the row unchanged');
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000312',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', 99,
    encode(decode(repeat('23', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('13', 32)
  ) ->> 'outcome'
), 'conflict', 'a stale base revision is a durable conflict outcome');
select pg_temp.eq((select count(*) filter (where outcome = 'conflict' and server_revision is null) from public.shelf_sync_operations), 1::bigint, 'conditional conflict is receipted without a server revision');
select pg_temp.eq((select ciphertext from public.shelf_items where item_id = '00000000-0000-0000-0000-000000000201'), decode(repeat('21', 40), 'hex'), 'conditional conflict does not overwrite ciphertext');
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000312',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', 99,
    encode(decode(repeat('23', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('13', 32)
  ) ->> 'outcome'
), 'conflict', 'conflict retry replays the same outcome');

-- A correct base updates the item. Delete keeps references for object deletion;
-- a later restore clears the tombstone and can point at the same committed chunks.
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000313',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', 1,
    encode(decode(repeat('24', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('14', 32)
  ) ->> 'serverRevision'
), '2', 'correct base revision admits an item update');

-- Replacing an item's chunk set must capture the removed opaque references in
-- the same admission transaction. Otherwise the new record is correct while
-- the old ciphertext objects leak forever. Sequence allocation is deliberately
-- non-transactional, so the isolated fixture restores the sequence before
-- rolling back its rows.
create temporary table change_seq_before(value bigint);
insert into change_seq_before select last_value from public.shelf_change_seq;
begin;
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64), 150);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502',
  '00000000-0000-0000-0000-000000000201', 2, '00000000-0000-0000-0000-000000000302',
  1, 150, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502', repeat('c', 64), 150);
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000390',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', 2,
    encode(decode(repeat('32', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000502', repeat('18', 32)
  ) ->> 'outcome'
), 'applied', 'replacement item sync write applies');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 2, 'replacement admission captures both removed chunk objects');
select pg_temp.eq((select count(*) from public.shelf_item_object_cleanup
  where user_id = '00000000-0000-0000-0000-000000000001'
    and item_id = '00000000-0000-0000-0000-000000000201'
    and chunk_id = repeat('c', 64)), 0::bigint,
  'replacement capture never treats retained live content as cleanup');
select pg_temp.eq((select count(*) from public.shelf_item_object_cleanup_pending_many(
  '00000000-0000-0000-0000-000000000001', array[
    '00000000-0000-0000-0000-000000000201',
    '00000000-0000-0000-0000-000000000299'
  ]::uuid[]
)), 2::bigint, 'batched cleanup status returns every requested item');
select pg_temp.eq((select item_remaining from public.shelf_item_object_cleanup_pending_many(
  '00000000-0000-0000-0000-000000000001', array[
    '00000000-0000-0000-0000-000000000201',
    '00000000-0000-0000-0000-000000000299'
  ]::uuid[]
) where item_id = '00000000-0000-0000-0000-000000000201'), 2::bigint,
  'batched cleanup status reports exact replacement evidence');
select pg_temp.eq((select item_remaining from public.shelf_item_object_cleanup_pending_many(
  '00000000-0000-0000-0000-000000000001', array[
    '00000000-0000-0000-0000-000000000201',
    '00000000-0000-0000-0000-000000000299'
  ]::uuid[]
) where item_id = '00000000-0000-0000-0000-000000000299'), 0::bigint,
  'batched cleanup status reports a clean live item without a mutation call');
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 2, 'live replacement cleanup queues only captured removed objects');
select pg_temp.eq((select count(*) from public.shelf_item_chunks
  where user_id = '00000000-0000-0000-0000-000000000001'
    and item_id = '00000000-0000-0000-0000-000000000201'
    and chunk_id = repeat('c', 64)), 1::bigint,
  'live replacement cleanup keeps the current item reference');
update public.shelf_object_deletions
set not_before = now() - interval '1 second',
    lease_token = '00000000-0000-0000-0000-000000000790',
    lease_expires_at = now() + interval '2 minutes'
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id in (repeat('a', 64), repeat('b', 64));
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64),
  '00000000-0000-0000-0000-000000000790');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 1, 'replacement object finish completes exactly one captured row');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('b', 64),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('b', 64),
  '00000000-0000-0000-0000-000000000790');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 0, 'replacement object cleanup reaches exact completion');
select setval('public.shelf_change_seq'::regclass, value, true) from change_seq_before;
rollback;
drop table change_seq_before;

select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000314',
    'item', '00000000-0000-0000-0000-000000000201', 'delete', 2,
    encode(decode(repeat('25', 40), 'hex'), 'base64'), null, repeat('15', 32)
  ) ->> 'serverRevision'
), '3', 'correct base revision admits an item tombstone');
select pg_temp.eq((select tombstoned_at is not null from public.shelf_items where item_id = '00000000-0000-0000-0000-000000000201'), true, 'delete marks server tombstone metadata');
select pg_temp.eq((select count(*) from public.shelf_item_chunks where item_id = '00000000-0000-0000-0000-000000000201'), 2::bigint, 'delete keeps chunk references for lifecycle deletion');
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000315',
    'item', '00000000-0000-0000-0000-000000000201', 'upsert', 3,
    encode(decode(repeat('26', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('16', 32)
  ) ->> 'serverRevision'
), '4', 'correct base revision admits a restore');
select pg_temp.eq((select tombstoned_at is null from public.shelf_items where item_id = '00000000-0000-0000-0000-000000000201'), true, 'restore clears server tombstone metadata');

-- Collection writes share the same revision ordering and exact-retry ledger.
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000316',
    'collection', '00000000-0000-0000-0000-000000000401', 'upsert', null,
    encode(decode(repeat('27', 40), 'hex'), 'base64'), null, repeat('17', 32)
  ) ->> 'serverRevision'
), '5', 'collection write shares the server revision sequence');
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000317',
    'collection', '00000000-0000-0000-0000-000000000401', 'delete', 5,
    encode(decode(repeat('28', 40), 'hex'), 'base64'), null, repeat('18', 32)
  ) ->> 'serverRevision'
), '6', 'collection delete shares the server revision sequence');

-- Feed rows are ordered across both target kinds, expose only ciphertext and
-- sync metadata, page exactly once, and preserve base64 transport shape.
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 0, 50
)), 2::bigint, 'feed returns latest item and collection rows');
select pg_temp.eq((select target_kind || ':' || server_revision::text from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 0, 1
)), 'item:4', 'feed first page is the lowest unseen server revision');
select pg_temp.eq((select target_kind || ':' || server_revision::text from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 4, 1
)), 'collection:6', 'feed cursor pages without repeating');
select pg_temp.eq((select ciphertext from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 0, 1
)), encode(decode(repeat('26', 40), 'hex'), 'base64'), 'feed returns canonical base64 ciphertext');
select pg_temp.eq((select tombstoned from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 4, 1
)), true, 'feed exposes collection tombstone lifecycle metadata');
select pg_temp.eq((select bool_and(has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 0, 1
)), true, 'row-limited feed truthfully reports more rows');
select pg_temp.eq((select bool_and(not has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 4, 1
)), true, 'final row-limited feed truthfully reports completion');
select pg_temp.eq(pg_temp.refused(
  'select * from public.shelf_sync_feed(''00000000-0000-0000-0000-000000000001'', -1, 1)',
  'P0001'), 'refused', 'negative feed cursor is invalid');
select pg_temp.eq(pg_temp.refused(
  'select * from public.shelf_sync_feed(''00000000-0000-0000-0000-000000000001'', 0, 51)',
  'P0001'), 'refused', 'oversized feed page is invalid');
select pg_temp.eq(pg_temp.refused_error(
  'select * from public.shelf_sync_feed(''00000000-0000-0000-0000-000000000001'', 0, 0)',
  'invalid_feed'
), 'refused', 'zero feed limit is exact invalid_feed');

-- Feed paging is bounded by decoded ciphertext bytes as well as row count.
-- Eight 1 MiB records fit the ordinary budget; the ninth waits for a later page.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
select '00000000-0000-0000-0000-000000000001', gen_random_uuid(), 2,
  repeat('a', 1048576)::bytea, gen_random_uuid()
from generate_series(1, 9);
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 6, 50
)), 8::bigint, 'feed byte budget stops before a ninth large record');
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 14, 50
)), 1::bigint, 'the record beyond the byte budget appears on the next page');
select pg_temp.eq((select bool_and(has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 6, 50
)), true, 'byte-budget page truthfully reports more rows');
select pg_temp.eq((select bool_and(not has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 14, 50
)), true, 'final byte-budget page truthfully reports completion');
select pg_temp.eq((select bool_and(position(chr(10) in ciphertext) = 0) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000001', 6, 50
)), true, 'large feed ciphertext is continuous canonical base64');

-- A page must not straddle the byte budget merely because the next row is
-- smaller than the single-record maximum. Only a first oversize record may
-- exceed it, and then it is alone.
insert into auth.users values
  ('00000000-0000-0000-0000-000000000003', 'bytes@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000003');
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
select '00000000-0000-0000-0000-000000000003', gen_random_uuid(), 2,
  repeat('c', 7340032)::bytea, gen_random_uuid()
from generate_series(1, 2);
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000003', 0, 50
)), 1::bigint, 'a second seven-MiB record waits instead of straddling the byte budget');
select pg_temp.eq((select bool_and(has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000003', 0, 50
)), true, 'straddling byte-budget page truthfully reports more rows');
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000003', (
    select min(server_revision) from public.shelf_items
    where user_id = '00000000-0000-0000-0000-000000000003'
  ), 50
)), 1::bigint, 'the straddling record appears on the next page');

-- The fixed row ceiling and the single-oversize escape both have exact
-- continuation evidence rather than being implied by the byte-budget cases.
insert into auth.users values
  ('00000000-0000-0000-0000-000000000004', 'rows@example.test'),
  ('00000000-0000-0000-0000-000000000005', 'oversize@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000004'),
  ('00000000-0000-0000-0000-000000000005');
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
select '00000000-0000-0000-0000-000000000004', gen_random_uuid(), 2,
  decode(repeat('42', 40), 'hex'), gen_random_uuid()
from generate_series(1, 51);
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000004', 0, 50
)), 50::bigint, 'feed row ceiling returns at most fifty rows');
select pg_temp.eq((select bool_and(has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000004', 0, 50
)), true, 'row-ceiling page truthfully reports more rows');
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
select '00000000-0000-0000-0000-000000000005', gen_random_uuid(), 2,
  repeat('d', 9437184)::bytea, gen_random_uuid()
from generate_series(1, 1);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000005', gen_random_uuid(), 2,
   decode(repeat('43', 40), 'hex'), gen_random_uuid());
select pg_temp.eq((select count(*) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000005', 0, 50
)), 1::bigint, 'a first oversize record appears alone');
select pg_temp.eq((select bool_and(has_more) from public.shelf_sync_feed(
  '00000000-0000-0000-0000-000000000005', 0, 50
)), true, 'single-oversize page truthfully reports more rows');

-- Invalid shapes fail before any row/receipt mutation.
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000329',
    'item', '00000000-0000-0000-0000-000000000202', null, null,
    encode(decode(repeat('36', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('28', 32)
  )
$q$, 'invalid_write'), 'refused', 'null write kind is exact invalid_write');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000330',
    null, '00000000-0000-0000-0000-000000000202', 'upsert', null,
    encode(decode(repeat('36', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('29', 32)
  )
$q$, 'invalid_write'), 'refused', 'null target kind is exact invalid_write');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000318',
    'item', '00000000-0000-0000-0000-000000000202', 'upsert', null,
    encode(decode(repeat('29', 39), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('19', 32)
  )
$q$, 'invalid_write'), 'refused', 'item ciphertext shorter than a sealed envelope is invalid');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000319',
    'item', '00000000-0000-0000-0000-000000000202', 'upsert', null,
    'not canonical base64!',
    '00000000-0000-0000-0000-000000000501', repeat('20', 32)
  )
$q$, 'invalid_write'), 'refused', 'malformed ciphertext transport is invalid');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000327',
    'item', '00000000-0000-0000-0000-000000000202', 'upsert', null,
    replace(encode(decode(repeat('30', 40), 'hex'), 'base64'), 'A==', 'B=='),
    '00000000-0000-0000-0000-000000000501', repeat('27', 32)
  )
$q$, 'invalid_write'), 'refused', 'nonzero base64 padding bits are not canonical');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000320',
    'item', '00000000-0000-0000-0000-000000000202', 'upsert', null,
    encode(decode(repeat('30', 40), 'hex'), 'base64'), null, repeat('21', 32)
  )
$q$, 'invalid_write'), 'refused', 'an item upsert requires a committed manifest');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000321',
    'collection', '00000000-0000-0000-0000-000000000402', 'upsert', null,
    encode(decode(repeat('31', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000501', repeat('22', 32)
  )
$q$, 'invalid_write'), 'refused', 'a collection cannot borrow an item manifest');
select pg_temp.eq((select count(*) from public.shelf_sync_operations where operation_id in
  ('00000000-0000-0000-0000-000000000318','00000000-0000-0000-0000-000000000319',
   '00000000-0000-0000-0000-000000000320','00000000-0000-0000-0000-000000000321',
   '00000000-0000-0000-0000-000000000327')), 0::bigint,
  'invalid writes leave no receipt');

-- A committed manifest whose chunk ledger was removed is not enough to admit
-- a live item; the client must upload again.
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502',
  '00000000-0000-0000-0000-000000000202', 2, '00000000-0000-0000-0000-000000000322',
  1, 100, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502', repeat('e', 64), 100);
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000323',
    'item', '00000000-0000-0000-0000-000000000202', 'upsert', null,
    encode(decode(repeat('32', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000502', repeat('23', 32)
  )
$q$, 'upload_incomplete'), 'refused', 'a live item cannot reference a missing chunk');

insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000503',
  '00000000-0000-0000-0000-000000000203', 2, '00000000-0000-0000-0000-000000000328',
  2, 300, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000503', repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000503', repeat('b', 64), 200);

-- Recompaction deduplicates by chunk id, not sealed length. A manifest whose
-- declaration still carries the pre-rewrite byte length must remain admissible
-- when the ledger now points at that valid rewrite generation.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64) ||
     '/rewrite/00000000-0000-4000-8000-000000000001', 333);
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000504',
  '00000000-0000-0000-0000-000000000204', 2, '00000000-0000-0000-0000-000000000329',
  1, 300, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000504', repeat('c', 64), 300);
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000325',
    'item', '00000000-0000-0000-0000-000000000204', 'upsert', null,
    encode(decode(repeat('34', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000504', repeat('25', 32)
  ) ->> 'outcome'
), 'applied', 'recompacted generation satisfies item chunk admission');
select pg_temp.eq((select count(*) from public.shelf_item_chunks
  where item_id = '00000000-0000-0000-0000-000000000204'), 1::bigint,
  'recompacted generation item copies its chunk reference');

-- Deletion evidence is object-generation-specific. Retiring the superseded
-- canonical generation of a recompacted chunk must not make its live rewrite
-- generation unusable by a receiving device; retiring the current generation
-- still must.
insert into public.shelf_object_deletions(user_id, chunk_id, object_key) values
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64));
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000505',
  '00000000-0000-0000-0000-000000000205', 2, '00000000-0000-0000-0000-000000000330',
  1, 300, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000505', repeat('c', 64), 300);
select pg_temp.eq((
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000330',
    'item', '00000000-0000-0000-0000-000000000205', 'upsert', null,
    encode(decode(repeat('35', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000505', repeat('26', 32)
  ) ->> 'outcome'
), 'applied', 'obsolete generation deletion does not block the live rewrite generation');
delete from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001';

insert into public.shelf_object_deletions(user_id, chunk_id, object_key) values
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64) ||
     '/rewrite/00000000-0000-4000-8000-000000000001');
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks,
  total_sealed_bytes, state, expires_at, committed_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000506',
  '00000000-0000-0000-0000-000000000206', 2, '00000000-0000-0000-0000-000000000331',
  1, 300, 'committed', now() + interval '10 minutes', now()
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000506', repeat('c', 64), 300);
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000331',
    'item', '00000000-0000-0000-0000-000000000206', 'upsert', null,
    encode(decode(repeat('36', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000506', repeat('27', 32)
  )
$q$, 'chunk_deleting'), 'refused', 'current generation deletion blocks item admission');
delete from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001';

-- A chunk already in the deletion outbox cannot be resurrected into a new live item.
insert into public.shelf_object_deletions(user_id, chunk_id, object_key) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64));
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000324',
    'item', '00000000-0000-0000-0000-000000000203', 'upsert', null,
    encode(decode(repeat('33', 40), 'hex'), 'base64'),
    '00000000-0000-0000-0000-000000000503', repeat('24', 32)
  )
$q$, 'chunk_deleting'), 'refused', 'a deleting chunk cannot be referenced by a new live item');
delete from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001';

-- Device registration is exact-retry by client-generated device id. Repeating
-- the same ciphertext label is stable; borrowing the id for a different label
-- or registering without an account fails closed.
select pg_temp.eq(public.shelf_register_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
  encode(decode(repeat('41', 40), 'hex'), 'base64')
), 'registered', 'first device registration applies');
select pg_temp.eq(public.shelf_register_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
  encode(decode(repeat('41', 40), 'hex'), 'base64')
), 'registered', 'exact device registration retry applies once');
select pg_temp.eq((select count(*) from public.shelf_devices), 1::bigint, 'exact device retry writes one row');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_register_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
    encode(decode(repeat('42', 40), 'hex'), 'base64')
  )
$q$, 'device_conflict'), 'refused', 'same device id with a different label conflicts');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_register_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000102',
    encode(decode(repeat('43', 39), 'hex'), 'base64')
  )
$q$, 'invalid_device'), 'refused', 'device label shorter than a sealed ciphertext is invalid');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_register_device(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000103',
    encode(decode(repeat('44', 40), 'hex'), 'base64')
  )
$q$, 'account_required'), 'refused', 'device registration requires a provisioned account');
insert into public.shelf_devices(user_id, device_id, label_ciphertext, revoked_at) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000104',
   decode(repeat('45', 40), 'hex'), now());
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_register_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000104',
    encode(decode(repeat('45', 40), 'hex'), 'base64')
  )
$q$, 'device_revoked'), 'refused', 'a revoked device id cannot be re-registered');

-- Device rename stores only replacement ciphertext and exact-operation evidence.
-- Replaying the same operation is stable; borrowing its id for another payload
-- conflicts, and revoked/missing devices fail closed.
select pg_temp.eq(public.shelf_claim_storage_rate(
  '00000000-0000-0000-0000-000000000001', 'rename_device'
), true, 'device rename has a reviewed rate action');
select pg_temp.eq(public.shelf_rename_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000111',
  '00000000-0000-0000-0000-000000000101',
  encode(decode(repeat('46', 40), 'hex'), 'base64'), repeat('a1', 32)
), 'renamed', 'first device rename applies');
select pg_temp.eq((select encode(label_ciphertext, 'hex') from public.shelf_devices
  where user_id = '00000000-0000-0000-0000-000000000001'
    and device_id = '00000000-0000-0000-0000-000000000101'), repeat('46', 40),
  'device rename replaces ciphertext only');
select pg_temp.eq(public.shelf_rename_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000111',
  '00000000-0000-0000-0000-000000000101',
  encode(decode(repeat('46', 40), 'hex'), 'base64'), repeat('a1', 32)
), 'replayed', 'exact device rename retry is replay evidence');
select pg_temp.eq((select count(*) from public.shelf_device_operations), 1::bigint,
  'exact device retry writes one operation receipt');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000111',
    '00000000-0000-0000-0000-000000000101',
    encode(decode(repeat('47', 40), 'hex'), 'base64'), repeat('a2', 32)
  )
$q$, 'operation_conflict'), 'refused', 'same device operation id with a different payload conflicts');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000112',
    '00000000-0000-0000-0000-000000000101',
    encode(decode(repeat('48', 39), 'hex'), 'base64'), repeat('a3', 32)
  )
$q$, 'invalid_device'), 'refused', 'rename label shorter than a sealed ciphertext is invalid');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000113',
    '00000000-0000-0000-0000-000000000199',
    encode(decode(repeat('49', 40), 'hex'), 'base64'), repeat('a4', 32)
  )
$q$, 'invalid_device'), 'refused', 'rename requires an existing device');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000114',
    '00000000-0000-0000-0000-000000000104',
    encode(decode(repeat('4a', 40), 'hex'), 'base64'), repeat('a5', 32)
  )
$q$, 'device_revoked'), 'refused', 'a revoked device cannot be renamed');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000115',
    '00000000-0000-0000-0000-000000000101',
    encode(decode(repeat('4b', 40), 'hex'), 'base64'), repeat('a6', 32)
  )
$q$, 'account_required'), 'refused', 'device rename requires a provisioned account');

-- Device revocation is exact-retry access control for the current registration.
-- It writes no key material, cannot be replayed into a second logical effect,
-- and leaves the revoked row visible in ciphertext-only inventory/export.
insert into public.shelf_devices(user_id, device_id, label_ciphertext) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000105',
   decode(repeat('4d', 40), 'hex'));
select pg_temp.eq(public.shelf_claim_storage_rate(
  '00000000-0000-0000-0000-000000000001', 'revoke_device'
), true, 'device revocation has a reviewed rate action');
select pg_temp.eq(public.shelf_revoke_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000121',
  '00000000-0000-0000-0000-000000000105', repeat('b1', 32)
), 'revoked', 'first device revocation applies');
select pg_temp.eq((select revoked_at is not null from public.shelf_devices
  where user_id = '00000000-0000-0000-0000-000000000001'
    and device_id = '00000000-0000-0000-0000-000000000105'), true,
  'device revocation marks the same row revoked');
select pg_temp.eq(public.shelf_revoke_device(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000121',
  '00000000-0000-0000-0000-000000000105', repeat('b1', 32)
), 'replayed', 'exact device revocation retry is replay evidence');
select pg_temp.eq((select count(*) from public.shelf_device_operations), 2::bigint,
  'rename and revocation each write one operation receipt');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_revoke_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000121',
    '00000000-0000-0000-0000-000000000105', repeat('b2', 32)
  )
$q$, 'operation_conflict'), 'refused', 'same revocation operation id with a different payload conflicts');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_revoke_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000122',
    '00000000-0000-0000-0000-000000000105', repeat('b3', 32)
  )
$q$, 'device_revoked'), 'refused', 'a distinct operation cannot revoke an already revoked device');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_revoke_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000123',
    '00000000-0000-0000-0000-000000000199', repeat('b4', 32)
  )
$q$, 'invalid_device'), 'refused', 'revocation requires an existing device');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_revoke_device(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000124',
    '00000000-0000-0000-0000-000000000105', repeat('b5', 32)
  )
$q$, 'account_required'), 'refused', 'device revocation requires a provisioned account');

-- Service-only execution and account preconditions.
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000325',
    'collection', '00000000-0000-0000-0000-000000000403', 'upsert', null,
    encode(decode(repeat('34', 40), 'hex'), 'base64'), null, repeat('25', 32)
  )
$q$, 'account_required'), 'refused', 'sync write requires a provisioned account');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_apply_sync_write(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000326',
    'collection', '00000000-0000-0000-0000-000000000403', 'upsert', null,
    encode(decode(repeat('35', 40), 'hex'), 'base64'), null, repeat('26', 32)
  )
$q$, '42501'), 'refused', 'member cannot execute sync writer directly');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_rename_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000116',
    '00000000-0000-0000-0000-000000000101',
    encode(decode(repeat('4c', 40), 'hex'), 'base64'), repeat('a7', 32)
  )
$q$, '42501'), 'refused', 'member cannot execute device rename directly');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_revoke_device(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000125',
    '00000000-0000-0000-0000-000000000101', repeat('b6', 32)
  )
$q$, '42501'), 'refused', 'member cannot execute device revocation directly');
select pg_temp.eq(pg_temp.refused(
  'select * from public.shelf_sync_feed(''00000000-0000-0000-0000-000000000001'', 0, 1)',
  '42501'), 'refused', 'member cannot execute sync feed directly');
reset role;

select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in ('shelf_valid_ciphertext', 'shelf_apply_sync_write', 'shelf_sync_feed', 'shelf_register_device', 'shelf_rename_device', 'shelf_revoke_device')
    and has_function_privilege('service_role', p.oid, 'execute')),
  6::bigint, 'service can execute exactly the sync helper/writer/feed/device functions');
select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in ('shelf_valid_ciphertext', 'shelf_apply_sync_write', 'shelf_sync_feed', 'shelf_register_device', 'shelf_rename_device', 'shelf_revoke_device')
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute sync RPCs or their helper directly');

select pg_temp.eq((select count(*) from public.shelf_sync_operations), 9::bigint, 'every admitted/conflicting valid operation has exactly one receipt');
select pg_temp.eq(1, 1, 'LIBRARY SYNC PASSED');
