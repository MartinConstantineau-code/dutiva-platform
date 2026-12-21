-- Library hosted recompaction validation against plain PostgreSQL with
-- Supabase stand-ins. The object server itself is covered by endpoint/live
-- tests; this suite pins the exact database state machine.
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
create function pg_temp.ok(got boolean, what text) returns void language plpgsql as $$
begin
  if got is distinct from true then raise exception 'FAIL %', what; end if;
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
  ('00000000-0000-0000-0000-000000000001', 'ada@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001');
set role service_role;

-- A stored, live-referenced 200-byte ciphertext chunk.
create temporary table opened(manifest_id uuid);
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000301',
  '00000000-0000-0000-0000-000000000201',
  1, 200);
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened),
  jsonb_build_array(jsonb_build_object('chunkId', repeat('a', 64), 'sealedBytes', 200)));
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('a', 64), 200);
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001', (select manifest_id from opened));
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', 2,
   decode(repeat('17', 40), 'hex'), '00000000-0000-0000-0000-000000000302');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('a', 64));
update public.shelf_manifests set item_admitted_at = now()
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000201';

select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 200::bigint, 'fixture stores 200 bytes');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_sign_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000901'', repeat(''a'', 64), 200)',
  'P0001'), 'refused', 'a rewrite that is not smaller is invalid');
select pg_temp.ok(public.shelf_claim_storage_rate(
  '00000000-0000-0000-0000-000000000001', 'sign_rewrite'), 'rewrite signing has a fixed rate action');
select pg_temp.ok(public.shelf_claim_storage_rate(
  '00000000-0000-0000-0000-000000000001', 'complete_rewrite'), 'rewrite completion has a fixed rate action');

begin;
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('e', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('e', 64), 100);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_sign_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000906'', repeat(''e'', 64), 50)',
  'P0001'), 'refused', 'an unreferenced chunk cannot enter rewrite');
rollback;

-- Concurrent first uploads of one chunk id may share the canonical object only
-- when their sealed byte length is identical. A different recompression
-- generation must wait for ledgered dedupe rather than overwriting the object
-- with uncertain size accounting.
begin;
delete from opened;
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000308',
  '00000000-0000-0000-0000-000000000206',
  1, 100);
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened),
  jsonb_build_array(jsonb_build_object('chunkId', repeat('9', 64), 'sealedBytes', 100)));
create temporary table concurrent_open(manifest_id uuid) on commit drop;
insert into concurrent_open
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000309',
  '00000000-0000-0000-0000-000000000207',
  1, 80);
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_add_manifest_chunks(''00000000-0000-0000-0000-000000000001'', (select manifest_id from concurrent_open), jsonb_build_array(jsonb_build_object(''chunkId'', repeat(''g'', 64), ''sealedBytes'', 80)))',
  'P0001'), 'refused', 'a different-size first upload cannot race the canonical object');
rollback;

create temporary table first_sign(payload jsonb);
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000901', repeat('a', 64), 80);
select pg_temp.eq((select payload->>'state' from first_sign), 'signing', 'first rewrite signs');
select pg_temp.eq((select payload->>'objectKey' from first_sign),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64) || '/rewrite/00000000-0000-0000-0000-000000000901',
  'rewrite receives a versioned object key');
select pg_temp.eq((
  select (public.shelf_sign_rewrite(
    '00000000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000901', repeat('a', 64), 80))->>'objectKey'
), (select payload->>'objectKey' from first_sign), 'rewrite signing exact retry returns the same object');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_sign_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000901'', repeat(''a'', 64), 79)',
  'P0001'), 'refused', 'rewrite operation id cannot be reused with different bytes');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_sign_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000902'', repeat(''a'', 64), 80)',
  'P0001'), 'refused', 'only one active rewrite may sign for a chunk');
select pg_temp.eq((select count(*) from public.shelf_chunk_rewrites), 1::bigint, 'signing writes one durable rewrite row');

-- A HEAD size conflict cancels instead of silently changing accounting. The
-- rewrite-specific object is retained until the 16-minute signed-URL drain.
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_complete_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000901'', repeat(''a'', 64), 79)',
  'P0001'), 'refused', 'rewrite completion rejects the wrong object size');
select public.shelf_cancel_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000901', repeat('a', 64));
select pg_temp.eq((select state from public.shelf_chunk_rewrites where operation_id = '00000000-0000-0000-0000-000000000901'), 'cancelled', 'endpoint object evidence cancels the rewrite');
create temporary table cleanups(operation_id uuid, chunk_id text, object_key text);
insert into cleanups
select * from public.shelf_claim_rewrite_cleanups(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 4, 120);
select pg_temp.eq((select count(*) from cleanups), 0::bigint, 'rewrite cleanup waits for signed URL expiry');
update public.shelf_chunk_rewrites
set last_signed_at = now() - interval '17 minutes'
where operation_id = '00000000-0000-0000-0000-000000000901';
insert into cleanups
select * from public.shelf_claim_rewrite_cleanups(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 4, 120);
select pg_temp.eq((select count(*) from cleanups), 1::bigint, 'expired-signature rewrite cleanup is claimable');
select public.shelf_finish_rewrite_cleanup(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000901', '00000000-0000-0000-0000-000000000701');
select pg_temp.eq((select count(*) from public.shelf_chunk_rewrites where operation_id = '00000000-0000-0000-0000-000000000901'), 0::bigint, 'confirmed rewrite cleanup removes the cancelled row');

-- Expired signing cannot complete. The cleanup claim is what terminally
-- cancels it, then exact cleanup retry is safe after object evidence.
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000905', repeat('a', 64), 80);
update public.shelf_chunk_rewrites
set created_at = now() - interval '20 minutes', expires_at = now() - interval '1 minute',
  last_signed_at = now() - interval '17 minutes'
where operation_id = '00000000-0000-0000-0000-000000000905';
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_complete_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000905'', repeat(''a'', 64), 80)',
  'P0001'), 'refused', 'an expired rewrite cannot complete');
delete from cleanups;
insert into cleanups
select * from public.shelf_claim_rewrite_cleanups(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 4, 120);
select pg_temp.eq((select count(*) from cleanups), 1::bigint, 'expired rewrite is cancelled and claimable');
select public.shelf_finish_rewrite_cleanup(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000905', '00000000-0000-0000-0000-000000000701');
select public.shelf_finish_rewrite_cleanup(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000905', '00000000-0000-0000-0000-000000000701');

-- Successful completion switches the ledger to the rewrite-specific key only
-- after object evidence, deducts the byte delta, and queues only the superseded
-- object without making the current object look deleted.
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000902', repeat('a', 64), 80);
select pg_temp.eq(public.shelf_complete_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000902', repeat('a', 64), 80), 80::bigint,
  'rewrite completion returns the verified sealed size');
select pg_temp.eq((select object_key from public.shelf_chunks where chunk_id = repeat('a', 64)),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64) || '/rewrite/00000000-0000-0000-0000-000000000902',
  'completion switches the ledger object key');
select pg_temp.eq((select sealed_bytes from public.shelf_chunks where chunk_id = repeat('a', 64)), 80::bigint,
  'completion records the smaller verified size');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 80::bigint,
  'usage becomes the recompacted size');
select pg_temp.eq((select state from public.shelf_chunk_rewrites where operation_id = '00000000-0000-0000-0000-000000000902'), 'completed',
  'completion marks durable rewrite evidence');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 1::bigint,
  'completion queues one superseded object');
select pg_temp.ok((select not delete_ledger from public.shelf_object_deletions where chunk_id = repeat('a', 64)),
  'the superseded object is not logical chunk deletion');
select pg_temp.ok(not public.shelf_chunk_deletion_pending('00000000-0000-0000-0000-000000000001', repeat('a', 64)),
  'a superseded object does not make the current object unavailable');
select pg_temp.eq(public.shelf_complete_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000902', repeat('a', 64), 80), 80::bigint,
  'completion exact retry succeeds after a lost response');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_complete_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000902'', repeat(''a'', 64), 79)',
  'P0001'), 'refused', 'completed rewrite operation id cannot be replayed with another size');
select pg_temp.eq(pg_temp.refused(
  format('update public.shelf_chunks set object_key = ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''a'', 64) || ''/rewrite/00000000-0000-0000-0000-000000000999'' where user_id = ''00000000-0000-0000-0000-000000000001'' and chunk_id = repeat(''a'', 64)'),
  'P0001'), 'refused', 'object keys cannot be rewritten outside completion');

-- A second rewrite may begin while the first superseded object still waits for
-- signed-url drainage. This requires multiple deletion rows for one logical
-- chunk and is why the outbox is keyed by object key.
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000903', repeat('a', 64), 43);
delete from public.shelf_object_deletions
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id = repeat('a', 64)
  and object_key = 'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64);
insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64), now(), false);
select pg_temp.eq((select state from public.shelf_chunk_rewrites where operation_id = '00000000-0000-0000-0000-000000000903'), 'signing',
  'object-only cleanup does not cancel an active rewrite');
select public.shelf_complete_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000903', repeat('a', 64), 43);
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 2::bigint,
  'two superseded object generations can be queued independently');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 43::bigint,
  'the second recompaction deducts its delta');

-- A device still holding an older sealed generation deduplicates to the
-- recompacted hosted chunk rather than overwriting or conflicting.
delete from opened;
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000304',
  '00000000-0000-0000-0000-000000000203',
  1, 200);
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened),
  jsonb_build_array(jsonb_build_object('chunkId', repeat('a', 64), 'sealedBytes', 200)));
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('a', 64), 200);
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001', (select manifest_id from opened));
select pg_temp.eq((select sealed_bytes from public.shelf_chunks where chunk_id = repeat('a', 64)), 43::bigint,
  'older-generation dedupe preserves the recompacted ledger size');
select pg_temp.eq((select object_key from public.shelf_chunks where chunk_id = repeat('a', 64)),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64) || '/rewrite/00000000-0000-0000-0000-000000000903',
  'older-generation dedupe preserves the rewrite object key');

-- An expired first-upload manifest can leave its canonical object as an
-- orphaned duplicate after the ledger moved to a rewrite generation, even
-- while the rewritten chunk remains referenced. Cleanup must delete that
-- object generation without touching the live ledger. Roll back this fixture;
-- it is isolated from the accounting assertions around it.
begin;
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('f', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('f', 64), 100);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000203', 2,
   decode(repeat('19', 40), 'hex'), '00000000-0000-0000-0000-000000000305');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000203', repeat('f', 64));
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000907', repeat('f', 64), 50);
select public.shelf_complete_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000907', repeat('f', 64), 50);
delete from public.shelf_object_deletions
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id = repeat('f', 64)
  and object_key = 'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('f', 64);
delete from opened;
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000306',
  '00000000-0000-0000-0000-000000000204',
  1, 100);
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened),
  jsonb_build_array(jsonb_build_object('chunkId', repeat('f', 64), 'sealedBytes', 100)));
select public.shelf_complete_chunk(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened), repeat('f', 64), 100);
select public.shelf_commit_manifest(
  '00000000-0000-0000-0000-000000000001', (select manifest_id from opened));
select pg_temp.ok(exists(
  select 1 from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'
    and chunk_id = repeat('f', 64)
    and object_key = 'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('f', 64)
    and not delete_ledger
), 'committed dedupe queues the orphaned canonical duplicate as object cleanup only');
delete from public.shelf_object_deletions
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id = repeat('f', 64);
delete from opened;
insert into opened
select public.shelf_open_upload(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000307',
  '00000000-0000-0000-0000-000000000205',
  1, 100);
select public.shelf_add_manifest_chunks(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from opened),
  jsonb_build_array(jsonb_build_object('chunkId', repeat('f', 64), 'sealedBytes', 100)));
update public.shelf_manifests
set created_at = now() - interval '2 minutes', expires_at = now() - interval '1 minute'
where user_id = '00000000-0000-0000-0000-000000000001'
  and manifest_id = (select manifest_id from opened);
select pg_temp.eq(public.shelf_prepare_expired_upload(
  '00000000-0000-0000-0000-000000000001', (select manifest_id from opened)), 1,
  'expired upload queues the orphaned canonical rewrite duplicate');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('f', 64)), 1::bigint,
  'referenced rewrite ledger object is not queued by expired-upload cleanup');
rollback;

-- Logical deletion queues the current object. Superseded rows can finish without
-- deleting the ledger; finishing the current row then removes the ledger.
update public.shelf_items set tombstoned_at = now()
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000201';
select public.shelf_prepare_item_chunk_deletion(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201');

select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 2::bigint,
  'a still-useful committed upload blocks premature logical object deletion');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 1, 'blocked logical deletion remains exact pending item cleanup');
-- When the protecting committed upload expires unadmitted, its own lifecycle
-- cleanup takes the deterministic handoff and queues the object generation.
update public.shelf_manifests
set created_at = now() - interval '2 minutes', expires_at = now() - interval '1 second'
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000203';
select pg_temp.eq(public.shelf_prepare_committed_upload(
  '00000000-0000-0000-0000-000000000001',
  (select manifest_id from public.shelf_manifests
   where user_id = '00000000-0000-0000-0000-000000000001'
     and item_id = '00000000-0000-0000-0000-000000000203')
), 2, 'expired protecting upload takes over object cleanup');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 3::bigint,
  'lifecycle handoff adds the current object beside superseded generations');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64) and delete_ledger), 1::bigint,
  'only the current object carries ledger deletion');
update public.shelf_object_deletions set not_before = now() - interval '1 second'
where user_id = '00000000-0000-0000-0000-000000000001';
create temporary table object_rows(chunk_id text, object_key text, delete_ledger boolean);
insert into object_rows
select d.chunk_id, d.object_key, d.delete_ledger
from public.shelf_object_deletions d where user_id = '00000000-0000-0000-0000-000000000001';
update public.shelf_object_deletions
set lease_token = '00000000-0000-0000-0000-000000000701', lease_expires_at = now() + interval '2 minutes'
where user_id = '00000000-0000-0000-0000-000000000001';
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from object_rows where not delete_ledger order by object_key limit 1),
  '00000000-0000-0000-0000-000000000701');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from object_rows where not delete_ledger order by object_key offset 1 limit 1),
  '00000000-0000-0000-0000-000000000701');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id = repeat('a', 64)), 1::bigint,
  'superseded object cleanup does not delete the chunk ledger');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from object_rows where delete_ledger),
  '00000000-0000-0000-0000-000000000701');
select pg_temp.eq((select count(*) from public.shelf_chunks where chunk_id = repeat('a', 64)), 0::bigint,
  'current object confirmation deletes the chunk ledger');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', repeat('a', 64),
  (select object_key from object_rows where delete_ledger),
  '00000000-0000-0000-0000-000000000701');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where chunk_id = repeat('a', 64)), 0::bigint,
  'object finish exact retry is clean');
select pg_temp.eq(public.shelf_item_object_cleanup_pending(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201'
), 0, 'finishing the handed-off object completes item cleanup');

-- Erasure cancels active rewrite signing and cannot finish while either object
-- rows or rewrite cleanup rows remain.
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('d', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('d', 64), 100);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000202', 2,
   decode(repeat('18', 40), 'hex'), '00000000-0000-0000-0000-000000000303');
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000202', repeat('d', 64));
insert into first_sign
select public.shelf_sign_rewrite(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000904', repeat('d', 64), 50);
select public.shelf_begin_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000801');
select pg_temp.eq((select state from public.shelf_chunk_rewrites where operation_id = '00000000-0000-0000-0000-000000000904'), 'cancelled',
  'erasure cancels active rewrite signing');
select pg_temp.eq((select (public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000801'))->>'stage'),
  'objects_pending', 'erasure stays pending while object rows exist');
update public.shelf_object_deletions
set lease_token = '00000000-0000-0000-0000-000000000701', lease_expires_at = now() + interval '2 minutes'
where user_id = '00000000-0000-0000-0000-000000000001';
do $$
declare
  deletion record;
begin
  for deletion in
    select chunk_id, object_key from public.shelf_object_deletions
    where user_id = '00000000-0000-0000-0000-000000000001'
  loop
    perform public.shelf_finish_object_deletion(
      '00000000-0000-0000-0000-000000000001', deletion.chunk_id, deletion.object_key,
      '00000000-0000-0000-0000-000000000701');
  end loop;
end $$;
select pg_temp.eq((select count(*) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint,
  'erasure object rows can finish independently by object key');
select pg_temp.eq((select (public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000801'))->>'stage'),
  'objects_pending', 'erasure stays pending while rewrite cleanup exists');
update public.shelf_chunk_rewrites
set last_signed_at = now() - interval '17 minutes'
where operation_id = '00000000-0000-0000-0000-000000000904';
delete from cleanups;
insert into cleanups
select * from public.shelf_claim_rewrite_cleanups(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000701', 4, 120);
select pg_temp.eq((select count(*) from cleanups), 1::bigint, 'erasure rewrite cleanup is claimable after drainage');
select public.shelf_finish_rewrite_cleanup(
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000904', '00000000-0000-0000-0000-000000000701');
select pg_temp.eq((select (public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000801'))->>'stage'),
  'finished', 'erasure finishes after object and rewrite cleanup');

set role authenticated;
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_sign_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000905'', repeat(''a'', 64), 43)',
  '42501'), 'refused', 'rewrite signing is service-only');
select pg_temp.eq(pg_temp.refused(
  'select public.shelf_complete_rewrite(''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000905'', repeat(''a'', 64), 43)',
  '42501'), 'refused', 'rewrite completion is service-only');

select 'LIBRARY RECOMPACTION PASSED' as result;
