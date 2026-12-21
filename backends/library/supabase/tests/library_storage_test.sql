-- Library storage RPC validation against plain PostgreSQL with Supabase stand-ins.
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

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'ada@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'eve@example.test'),
  ('00000000-0000-0000-0000-000000000003', 'carol@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003');

-- Opening is small and exact-retry safe; chunk rows are added separately so
-- even a worst-case shelf@2 import never needs one huge member request.
set role service_role;
create temporary table opened(manifest_id uuid);
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000301',
  '00000000-0000-0000-0000-000000000201',
  2, 300);
select pg_temp.eq((select count(*) from opened), 1::bigint, 'open upload returns a manifest');
select pg_temp.eq((
  select public.shelf_open_upload(
    '00000000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000301',
    '00000000-0000-0000-0000-000000000201',
    2, 300)
), (select manifest_id from opened), 'open upload exact retry returns the same manifest');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_open_upload(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000301'', ''00000000-0000-0000-0000-000000000201'', 2, 301)',
  'P0001'), 'refused', 'open upload retry with different bytes conflicts');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_open_upload(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000302'', ''00000000-0000-0000-0000-000000000202'', 1, 1)',
  'P0001'), 'refused', 'open upload enforces the sealed byte envelope');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_open_upload(''00000000-0000-0000-0000-000000000099'', ''00000000-0000-0000-0000-000000000399'', ''00000000-0000-0000-0000-000000000299'', 0, 0)',
  'P0001'), 'refused', 'open upload requires a provisioned account');

-- Batches are transactional and idempotent by chunk identity; conflicting
-- sizes and overflow fail closed.
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_add_manifest_chunks(%L::uuid, (select manifest_id from opened)::text::uuid, %L::jsonb)',
    '00000000-0000-0000-0000-000000000001',
    '[{"chunkId":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","sealedBytes":100},{"chunkId":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","sealedBytes":100}]'),
  'P0001'), 'refused', 'duplicate chunks in one batch are refused');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''z'', 64), ''sealedBytes'', null::int)))'),
  'P0001'), 'refused', 'a chunk batch without a byte size is refused');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''z'', 64), ''sealedBytes'', ''abc'')))'),
  'P0001'), 'refused', 'non-numeric sealed bytes are a stable batch refusal');
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000001',
    (select manifest_id from opened),
    jsonb_build_array(
      jsonb_build_object('chunkId', repeat('a', 64), 'sealedBytes', 100),
      jsonb_build_object('chunkId', repeat('b', 64), 'sealedBytes', 200)
    ))
), 2::integer, 'a valid chunk batch is accepted');
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000001',
    (select manifest_id from opened),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('a', 64), 'sealedBytes', 100)))
), 0::integer, 'replayed batch chunks are idempotent');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''a'', 64), ''sealedBytes'', 150)))'),
  'P0001'), 'refused', 'a replayed chunk with different bytes conflicts');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''c'', 64), ''sealedBytes'', 100)))'),
  'P0001'), 'refused', 'declaring more chunks than expected fails');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_complete_chunk(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), repeat(''c'', 64), 100)'),
  'P0001'), 'refused', 'undeclared chunks cannot complete');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_complete_chunk(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened), repeat(''a'', 64), 150)'),
  'P0001'), 'refused', 'a mismatched landed size cannot complete');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_commit_manifest(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened))'),
  'P0001'), 'refused', 'commit before every chunk lands is incomplete');

-- Completion is ledgered once at exact size, exact retry succeeds, and commit
-- is then idempotent.
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('a', 64), 100);
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('a', 64), 100);
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('b', 64), 200);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'completed chunks count once');
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened));
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened));
select pg_temp.eq((select state from public.shelf_manifests where manifest_id = (select manifest_id from opened)), 'committed', 'committed upload is idempotent');

insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at)
values ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000203', 2, '00000000-0000-0000-0000-000000000308', 1, 100, now() + interval '10 minutes');
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
values ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000503', repeat('1', 64), 43);
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000503', repeat('1', 64), 43);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_commit_manifest(''00000000-0000-0000-0000-000000000002'', ''00000000-0000-0000-0000-000000000503'')',
  'P0001'), 'refused', 'commit rejects a chunk byte total different from the manifest');

-- A different sealed length for an already ledgered chunk id is a valid
-- recompressed generation of the same plaintext. It dedupes to the existing
-- hosted object instead of overwriting it or counting new bytes.
insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000202', 2, '00000000-0000-0000-0000-000000000305', 1, 150, now() + interval '10 minutes');
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502', repeat('a', 64), 150);
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502', repeat('a', 64), 150);
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000502');
select pg_temp.eq((select sealed_bytes from public.shelf_chunks
  where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('a', 64)), 100::bigint,
  'cross-generation dedupe preserves the existing ledger length');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint,
  'cross-generation dedupe does not count duplicate bytes');
-- Model that upload's later admission lifecycle finishing before the unrelated
-- tombstone below; an admitted manifest is not independent object evidence.
update public.shelf_manifests set item_admitted_at = now()
where user_id = '00000000-0000-0000-0000-000000000001'
  and manifest_id = '00000000-0000-0000-0000-000000000502';

-- Tombstoned item deletion is prepared transactionally, leases are exact, and
-- usage leaves only after the object deletion is confirmed.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', 2, decode(repeat('17', 40), 'hex'), now(), '00000000-0000-0000-0000-000000000306');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('a', 64)),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('b', 64));
update public.shelf_manifests set item_admitted_at = now()
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000201';
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_complete_chunk(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened)::text::uuid, repeat(''d'', 64), 43)',
  'P0001'), 'refused', 'completion still rejects an undeclared chunk before deletion');
select public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201');
select pg_temp.eq((select count(*) from public.shelf_item_chunks where item_id = '00000000-0000-0000-0000-000000000201'), 0::bigint, 'deletion preparation removes the item references');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001'), 2::bigint, 'deletion preparation writes durable object evidence');
select pg_temp.eq((select count(*) from public.shelf_chunks where user_id = '00000000-0000-0000-0000-000000000001'), 2::bigint, 'chunks remain ledgered until object deletion is confirmed');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'usage remains while deletion is pending');
create temporary table claimed(chunk_id text, object_key text);
insert into claimed
select * from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 2, 120);
select pg_temp.eq((select count(*) from claimed), 2::bigint, 'deletion claim returns both pending objects');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where lease_token = '00000000-0000-0000-0000-000000000701'), 2::bigint, 'deletion claim records its lease');
delete from claimed;
insert into claimed
select * from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 2, 120);
select pg_temp.eq((select count(*) from claimed), 2::bigint, 'the same deletion lease can continue before expiry');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_finish_object_deletion(''00000000-0000-0000-0000-000000000001'', repeat(''a'', 64), %L, ''00000000-0000-0000-0000-000000000702'')',
    'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64)),
  'P0001'), 'refused', 'the wrong deletion lease token cannot finish');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from claimed where chunk_id = repeat('a', 64)),
  '00000000-0000-0000-0000-000000000701');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from claimed where chunk_id = repeat('a', 64)),
  '00000000-0000-0000-0000-000000000701');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 1, 'finishing one object completes only its captured cleanup row');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id = repeat('a', 64)), 0::bigint, 'confirmed deletion removes the chunk ledger');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 0::bigint, 'confirmed deletion removes its outbox row');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 200::bigint, 'usage leaves only after confirmed deletion');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_complete_chunk(''00000000-0000-0000-0000-000000000001'', (select manifest_id from opened)::text::uuid, repeat(''a'', 64), 100)'),
  'P0001'), 'refused', 'completion cannot resurrect a deleted chunk after commit');

-- Two tombstoned items may share one deduplicated chunk. The first confirmed
-- object deletion retires the logically dead references instead of deadlocking
-- behind cleanup for the other tombstone.
begin;
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('8', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('8', 64), 100);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210', 2, decode(repeat('20', 40), 'hex'), now(), '00000000-0000-0000-0000-000000000310'),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000211', 2, decode(repeat('21', 40), 'hex'), now(), '00000000-0000-0000-0000-000000000311');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210', repeat('8', 64)),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000211', repeat('8', 64));
select public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210');
update public.shelf_object_deletions
set not_before = now() - interval '1 second',
    lease_token = '00000000-0000-0000-0000-000000000703',
    lease_expires_at = now() + interval '2 minutes'
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id = repeat('8', 64);
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('8', 64),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('8', 64),
  '00000000-0000-0000-0000-000000000703');
select pg_temp.eq((select count(*) from public.shelf_item_chunks where chunk_id = repeat('8', 64)), 0::bigint,
  'confirmed deletion retires shared tombstoned references');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id = repeat('8', 64)), 0::bigint,
  'confirmed deletion removes the shared tombstoned ledger');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210'
), 0, 'the winning item cleanup completes');
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000211'
), 0, 'the second tombstone has no object left to clean');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000211'
), 0, 'the second tombstone is exactly complete');
-- A completed cleanup row is history, not a permanent suppression key. When
-- the same item later returns with the same plaintext chunk and is tombstoned
-- again, capture reopens so the new hosted object cannot leak.
update public.shelf_items set tombstoned_at = null
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000210';
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('8', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('8', 64), 100);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210', repeat('8', 64));
update public.shelf_items set tombstoned_at = now()
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000210';
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('8', 64),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('8', 64),
  '00000000-0000-0000-0000-000000000703');
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210'
), 1, 'a returned item reopens cleanup for a repeated chunk');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210'
), 1, 'reopened cleanup is exactly pending again');
select pg_temp.eq(pg_temp.refused(
  format('select public.shelf_finish_object_deletion(''00000000-0000-0000-0000-000000000001'', repeat(''8'', 64), %L, ''00000000-0000-0000-0000-000000000703'')',
    'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('8', 64)),
  'P0001'), 'refused', 'a stale finish lease cannot finish the reuploaded object');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000210'
), 1, 'a stale finish retry cannot complete reuploaded object evidence');
rollback;

-- A live item cannot enter physical deletion.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000203', 2, decode(repeat('18', 40), 'hex'), '00000000-0000-0000-0000-000000000307');
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('f', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('f', 64), 60);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000203', repeat('f', 64));
select pg_temp.eq(public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000203'
), 0, 'live item cleanup without replacement evidence is a no-op');
select pg_temp.eq((select count(*) from public.shelf_item_chunks
  where user_id = '00000000-0000-0000-0000-000000000001'
    and item_id = '00000000-0000-0000-0000-000000000203'
    and chunk_id = repeat('f', 64)), 1::bigint,
  'live item cleanup never removes current content');
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'
    and chunk_id = repeat('f', 64)), 0::bigint,
  'live item cleanup never queues current content');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_prepare_item_chunk_deletion(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000299'')',
  'P0001'), 'refused', 'missing item deletion is not falsely successful');

-- Open first-upload reservations count toward the same allowance before a
-- signed PUT can land. Eve is 43 bytes below the cap: one new 43-byte chunk
-- exactly fills it, while any additional new chunk must stop before object
-- upload. Exact retry and already-ledgered deduplication remain allowed.
update public.shelf_usage set stored_bytes = 4999999957
where user_id = '00000000-0000-0000-0000-000000000002';
create temporary table quota_open(manifest_id uuid);
insert into quota_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000910',
  '00000000-0000-0000-0000-000000000210',
  2, 86);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000002'', (select manifest_id from quota_open), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''0'', 64), ''sealedBytes'', 43), jsonb_build_object(''chunkId'', repeat(''2'', 64), ''sealedBytes'', 43)))',
  'P0001'), 'refused', 'declaring new chunks beyond the remaining allowance fails before signing');
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000002',
    (select manifest_id from quota_open),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('0', 64), 'sealedBytes', 43)))
), 1::integer, 'one new chunk that exactly fills the allowance can be declared');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000002'', (select manifest_id from quota_open), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''2'', 64), ''sealedBytes'', 43)))',
  'P0001'), 'refused', 'a second new chunk cannot be declared past the allowance');
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000002',
    (select manifest_id from quota_open),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('0', 64), 'sealedBytes', 43)))
), 0::integer, 'exact declaration retry remains idempotent at the allowance boundary');
select pg_temp.eq(public.shelf_mark_chunk_sign(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_open), repeat('0', 64)
), 43::bigint, 'a chunk that exactly fills the allowance can be signed');
select pg_temp.eq(public.shelf_mark_chunk_sign(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_open), repeat('0', 64)
), 43::bigint, 'exact signing retry remains allowed at the allowance boundary');
create temporary table quota_dedupe_open(manifest_id uuid);
insert into quota_dedupe_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000911',
  '00000000-0000-0000-0000-000000000211',
  1, 43);
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000002',
    (select manifest_id from quota_dedupe_open),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('0', 64), 'sealedBytes', 43)))
), 1::integer, 'the same unledgered chunk in a second open upload does not reserve twice');
select pg_temp.eq(public.shelf_mark_chunk_sign(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_dedupe_open), repeat('0', 64)
), 43::bigint, 'the shared unledgered chunk can sign in either upload without double reservation');
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_open), repeat('0', 64), 43);
select pg_temp.eq((select stored_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000002'), 5000000000::bigint,
  'the completed reservation becomes exact ledgered usage');
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_dedupe_open), repeat('0', 64), 43);
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000002',
  (select manifest_id from quota_dedupe_open));
select pg_temp.eq((select stored_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000002'), 5000000000::bigint,
  'dedupe at a full allowance adds no stored bytes');
create temporary table quota_over_open(manifest_id uuid);
insert into quota_over_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000912',
  '00000000-0000-0000-0000-000000000212',
  1, 43);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000002'', (select manifest_id from quota_over_open), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''2'', 64), ''sealedBytes'', 43)))',
  'P0001'), 'refused', 'a new chunk cannot be declared once the allowance is full');

-- Expired rows still in open state are conservative reservations until the
-- lifecycle boundary aborts them; after abortion the allowance is reusable.
update public.shelf_usage set stored_bytes = 4999999957
where user_id = '00000000-0000-0000-0000-000000000003';
create temporary table quota_expired_open(manifest_id uuid);
insert into quota_expired_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000920',
  '00000000-0000-0000-0000-000000000220',
  1, 43);
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000003',
    (select manifest_id from quota_expired_open),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('2', 64), 'sealedBytes', 43)))
), 1::integer, 'an upload can exactly reserve the remaining allowance before expiry');
update public.shelf_manifests
set created_at = now() - interval '2 days', expires_at = now() - interval '1 minute'
where user_id = '00000000-0000-0000-0000-000000000003'
  and manifest_id = (select manifest_id from quota_expired_open);
create temporary table quota_after_expired_open(manifest_id uuid);
insert into quota_after_expired_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000921',
  '00000000-0000-0000-0000-000000000221',
  1, 43);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000003'', (select manifest_id from quota_after_expired_open), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''3'', 64), ''sealedBytes'', 43)))',
  'P0001'), 'refused', 'an expired open row remains a conservative reservation before lifecycle abortion');
select pg_temp.eq(public.shelf_prepare_expired_upload(
  '00000000-0000-0000-0000-000000000003',
  (select manifest_id from quota_expired_open)
), 1, 'expired lifecycle preparation aborts the open upload');
select pg_temp.eq((
  select public.shelf_add_manifest_chunks(
    '00000000-0000-0000-0000-000000000003',
    (select manifest_id from quota_after_expired_open),
    jsonb_build_array(jsonb_build_object('chunkId', repeat('3', 64), 'sealedBytes', 43)))
), 1::integer, 'aborting the expired upload releases its reservation');

-- Fixed distributed ceilings are exact. The first 60 open requests pass and
-- the 61st inside the same hour is refused.
select pg_temp.eq((select bool_and(public.shelf_claim_storage_rate('00000000-0000-0000-0000-000000000002', 'open_upload')) from generate_series(1, 60)), true, 'sixty open-upload claims pass');
select pg_temp.eq(public.shelf_claim_storage_rate('00000000-0000-0000-0000-000000000002', 'open_upload'), false, 'the sixty-first open-upload claim is refused');
select pg_temp.eq(public.shelf_claim_storage_rate('00000000-0000-0000-0000-000000000002', 'cleanup_status'), true, 'batched cleanup status has a fixed rate action');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_item_object_cleanup_pending_many(
    '00000000-0000-0000-0000-000000000001', array[]::uuid[]
  )
$q$, 'P0001'), 'refused', 'an empty cleanup-status batch is invalid');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_item_object_cleanup_pending_many(
    '00000000-0000-0000-0000-000000000001', array[null]::uuid[]
  )
$q$, 'P0001'), 'refused', 'a null cleanup-status item is invalid');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_item_object_cleanup_pending_many(
    '00000000-0000-0000-0000-000000000001', (
      select array_agg('00000000-0000-0000-0000-000000000201'::uuid) from generate_series(1, 201)
    )
  )
$q$, 'P0001'), 'refused', 'cleanup-status batches over 200 items are invalid');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_item_object_cleanup_pending_many(
    '00000000-0000-0000-0000-000000000099', array['00000000-0000-0000-0000-000000000201']::uuid[]
  )
$q$, 'P0001'), 'refused', 'cleanup status requires a provisioned account');
select pg_temp.eq(public.shelf_claim_storage_rate('00000000-0000-0000-0000-000000000002', 'not_an_action'), false, 'unknown rate actions fail closed');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_claim_storage_rate(''00000000-0000-0000-0000-000000000099'', ''sign_download'')',
  'P0001'), 'refused', 'rate claiming an unprovisioned account is a stable account refusal');
update public.shelf_rate_windows
set request_count = 2147483647
where user_id = '00000000-0000-0000-0000-000000000002' and action = 'open_upload';
select pg_temp.eq(public.shelf_claim_storage_rate('00000000-0000-0000-0000-000000000002', 'open_upload'), false, 'rate counters cap instead of overflowing');
reset role;

-- New tables are private service ledgers, with RLS and exact function grants.
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename in ('shelf_rate_windows', 'shelf_object_deletions', 'shelf_item_object_cleanup') and rowsecurity),
  3::bigint, 'storage support tables have row security enabled');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename in ('shelf_rate_windows', 'shelf_object_deletions', 'shelf_item_object_cleanup')
    and (has_table_privilege('authenticated', format('%I.%I', schemaname, tablename), 'select')
      or has_table_privilege('anon', format('%I.%I', schemaname, tablename), 'select'))),
  0::bigint, 'members and anonymous callers cannot read storage support ledgers');
select pg_temp.eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'shelf\_%' escape '\'
    and p.proname in ('shelf_claim_storage_rate', 'shelf_open_upload', 'shelf_add_manifest_chunks', 'shelf_complete_chunk', 'shelf_commit_manifest', 'shelf_prepare_item_chunk_deletion', 'shelf_claim_object_deletions', 'shelf_finish_object_deletion', 'shelf_item_object_cleanup_pending', 'shelf_item_object_cleanup_pending_many')
    and has_function_privilege('service_role', p.oid, 'execute')),
  10::bigint, 'the service role can execute exactly the storage RPCs');
select pg_temp.eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname in ('shelf_claim_storage_rate', 'shelf_open_upload', 'shelf_add_manifest_chunks', 'shelf_complete_chunk', 'shelf_commit_manifest', 'shelf_prepare_item_chunk_deletion', 'shelf_claim_object_deletions', 'shelf_finish_object_deletion', 'shelf_item_object_cleanup_pending', 'shelf_item_object_cleanup_pending_many')
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute storage RPCs directly');

select pg_temp.eq(1, 1, 'LIBRARY STORAGE PASSED');
