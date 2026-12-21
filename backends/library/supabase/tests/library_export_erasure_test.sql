-- Library ciphertext export and account-data erasure validation against plain
-- PostgreSQL with Supabase stand-ins.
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
  ('00000000-0000-0000-0000-000000000001', 'export@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'other@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002');

-- Export metadata is ciphertext plus quota/lifecycle data only. Long bytea
-- values exercise PostgreSQL's MIME base64 encoder; export must emit the same
-- continuous canonical representation as sync.
insert into public.shelf_devices(user_id, device_id, label_ciphertext) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
   decode(repeat('51', 100), 'hex'));
insert into public.shelf_keys(user_id, format, ciphertext) values
  ('00000000-0000-0000-0000-000000000001', 1, decode(repeat('52', 100), 'hex'));
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', repeat('b', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('b', 64), 200),
  ('00000000-0000-0000-0000-000000000001', repeat('c', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('c', 64), 300),
  ('00000000-0000-0000-0000-000000000002', repeat('d', 64),
   'owner/00000000-0000-0000-0000-000000000002/chunks/' || repeat('d', 64), 400);
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000111',
   2, decode(repeat('61', 40), 'hex'), '00000000-0000-0000-0000-000000000211');
insert into public.shelf_collections(user_id, collection_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000112',
   1, decode(repeat('62', 45), 'hex'), '00000000-0000-0000-0000-000000000212');

select pg_temp.eq((public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') ->> 'allowanceBytes')::bigint,
  5000000000::bigint, 'export metadata carries the fixed launch allowance');
select pg_temp.eq((public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') ->> 'storedBytes')::bigint,
  600::bigint, 'export metadata carries stored ciphertext bytes');
select pg_temp.eq((public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') ->> 'metadataBytes')::bigint,
  85::bigint, 'export metadata carries sealed item and collection ciphertext bytes');
select pg_temp.eq(public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') #>> '{devices,0,deviceId}',
  '00000000-0000-0000-0000-000000000101', 'export metadata carries the opaque device id');
select pg_temp.eq(public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') #>> '{devices,0,labelCiphertext}',
  replace(encode(decode(repeat('51', 100), 'hex'), 'base64'), chr(10), ''),
  'device label export is continuous canonical base64');
select pg_temp.eq(public.shelf_export_metadata('00000000-0000-0000-0000-000000000001') #>> '{recoveryKey,ciphertext}',
  replace(encode(decode(repeat('52', 100), 'hex'), 'base64'), chr(10), ''),
  'recovery ciphertext export is continuous canonical base64');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_export_metadata('00000000-0000-0000-0000-000000000099')
$q$, 'account_required'), 'refused', 'metadata export requires a provisioned account');

select pg_temp.eq((select count(*) from public.shelf_export_chunks(
  '00000000-0000-0000-0000-000000000001', null, 2
)), 2::bigint, 'chunk export returns the requested bounded page');
select pg_temp.eq((select bool_and(has_more) from public.shelf_export_chunks(
  '00000000-0000-0000-0000-000000000001', null, 2
)), true, 'chunk export truthfully marks a following page');
select pg_temp.eq((select array_agg(chunk_id order by chunk_id) from public.shelf_export_chunks(
  '00000000-0000-0000-0000-000000000001', null, 2
)), array[repeat('a', 64), repeat('b', 64)], 'chunk export uses opaque chunk-id order');
select pg_temp.eq((select array_agg(chunk_id order by chunk_id) from public.shelf_export_chunks(
  '00000000-0000-0000-0000-000000000001', repeat('b', 64), 2
)), array[repeat('c', 64)], 'chunk export resumes after the cursor');
select pg_temp.eq((select bool_and(not has_more) from public.shelf_export_chunks(
  '00000000-0000-0000-0000-000000000001', repeat('b', 64), 2
)), true, 'chunk export truthfully marks completion');
select pg_temp.eq(pg_temp.refused_error($q$
  select * from public.shelf_export_chunks(
    '00000000-0000-0000-0000-000000000001', 'not-a-chunk', 2
  )
$q$, 'invalid_export'), 'refused', 'chunk export rejects a malformed cursor');
select pg_temp.eq(pg_temp.refused_error($q$
  select * from public.shelf_export_chunks(
    '00000000-0000-0000-0000-000000000099', null, 2
  )
$q$, 'account_required'), 'refused', 'chunk export requires a provisioned account');

-- An open upload can have a signed PUT in flight whose completion never
-- reaches the chunk ledger. Erasure must still queue that deterministic
-- object key, and deletion must wait until every presigned PUT issued before
-- erasure can no longer land. The extra manifest chunk is intentionally not
-- ledgered and therefore does not affect the export assertions above.
insert into public.shelf_manifests(
  user_id, manifest_id, item_id, shelf_format, operation_id,
  expected_chunks, total_sealed_bytes, expires_at
) values (
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000601',
  '00000000-0000-0000-0000-000000000201', 2, '00000000-0000-0000-0000-000000000701',
  1, 100, now() + interval '1 hour'
);
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes, last_signed_at) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000601', repeat('e', 64), 100, now());

-- Erasure queues every chunk object before atomically removing every database
-- row for the member. The second member's rows remain intact.
select pg_temp.eq(public.shelf_begin_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'objects_pending', 'erasure begins with object cleanup pending');
select pg_temp.eq((select count(*) from public.shelf_erasure_operations), 1::bigint,
  'erasure writes one exact-retry receipt');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001'),
  4::bigint, 'erasure queues every ledgered and never-ledgered chunk object');
select pg_temp.eq((select object_key from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'
    and chunk_id = repeat('e', 64)),
  'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('e', 64),
  'erasure queues the deterministic object key for a never-ledgered upload chunk');
select pg_temp.eq((select not_before > now() + interval '15 minutes'
  from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'
    and chunk_id = repeat('e', 64)), true,
  'erasure delays the signed upload object until its PUT drain window ends');
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000909', 64, 300
)), 3::bigint, 'erasure immediately claims only objects without live signed-PUT evidence');
select pg_temp.eq((select bool_and(chunk_id <> repeat('e', 64)) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000909', 64, 300
)), true, 'the not-yet-due signed upload object is not claimable');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', chunk_id, object_key, '00000000-0000-0000-0000-000000000909'
) from public.shelf_object_deletions
where user_id = '00000000-0000-0000-0000-000000000001'
  and chunk_id <> repeat('e', 64);
select pg_temp.eq((select count(*) from public.shelf_object_deletions
  where user_id = '00000000-0000-0000-0000-000000000001'), 1::bigint,
  'only the signed upload object remains pending');
select pg_temp.eq((select count(*) from public.shelf_accounts where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erasure removes the account row');
select pg_temp.eq((select count(*) from public.shelf_devices where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erasure removes device rows');
select pg_temp.eq((select count(*) from public.shelf_keys where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erasure removes recovery ciphertext');
select pg_temp.eq((select count(*) from public.shelf_chunks where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erasure removes chunk ledger rows');
select pg_temp.eq((select count(*) from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erasure removes usage rows');
select pg_temp.eq((select count(*) from public.shelf_accounts where user_id = '00000000-0000-0000-0000-000000000002'),
  1::bigint, 'erasure leaves another member account intact');
select pg_temp.eq((select count(*) from public.shelf_chunks where user_id = '00000000-0000-0000-0000-000000000002'),
  1::bigint, 'erasure leaves another member chunk intact');
select pg_temp.eq(public.shelf_begin_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'objects_pending', 'exact erasure retry returns the original pending receipt');
select pg_temp.eq((select count(*) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001'),
  1::bigint, 'exact erasure retry does not duplicate object rows');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_begin_account_erasure(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000902'
  )
$q$, 'operation_conflict'), 'refused', 'a different erasure operation id conflicts');
select pg_temp.eq(public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'objects_pending', 'erasure honestly remains pending while object rows remain');

-- While object cleanup is pending the erased identity cannot silently create
-- a replacement account row that would make the erasure receipt impossible to
-- finish. This guard must apply to the member's direct self-provisioning path,
-- not only to service RPCs.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq(pg_temp.refused_error($q$
  insert into public.shelf_accounts(user_id)
  values ('00000000-0000-0000-0000-000000000001')
$q$, 'erasure_in_progress'), 'refused', 'pending erasure blocks account re-provisioning');
reset role;

-- Move the disposable clock boundary forward, then confirm every queued
-- object through the same deletion outbox contract the endpoint uses. Only
-- then can the exact erasure receipt become finished.
update public.shelf_object_deletions
set not_before = now() - interval '1 minute'
where user_id = '00000000-0000-0000-0000-000000000001';
select pg_temp.eq((select count(*) from public.shelf_claim_object_deletions(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000910', 64, 300
)), 1::bigint, 'erasure deletion lease claims the delayed signed-upload object');
select public.shelf_finish_object_deletion(
  '00000000-0000-0000-0000-000000000001', chunk_id, object_key, '00000000-0000-0000-0000-000000000910'
) from public.shelf_object_deletions
where user_id = '00000000-0000-0000-0000-000000000001';
select pg_temp.eq((select count(*) from public.shelf_object_deletions where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'confirmed object removal empties the erasure outbox');

-- Auth deletion and receipt completion are one transaction. Injected failure
-- must leave both sides untouched rather than producing an unreconcilable
-- half-finished erasure.
create function pg_temp.fail_auth_delete() returns trigger language plpgsql as $$
begin
  raise exception 'injected auth delete failure';
end $$;
create trigger fail_auth_delete before delete on auth.users
for each row execute function pg_temp.fail_auth_delete();
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_finish_account_erasure(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
  )
$q$, 'injected auth delete failure'), 'refused', 'auth deletion failure refuses erasure completion');
select pg_temp.eq((select stage from public.shelf_erasure_operations
  where user_id = '00000000-0000-0000-0000-000000000001'), 'objects_pending',
  'failed auth deletion leaves the receipt pending');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000001'),
  1::bigint, 'failed auth deletion leaves the auth identity intact');
drop trigger fail_auth_delete on auth.users;

select pg_temp.eq(public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'finished', 'erasure finishes after object cleanup');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'finished erasure removes the Supabase Auth user');
select pg_temp.eq(public.shelf_finish_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'finished', 'finishing erasure is exactly retryable');
select pg_temp.eq(public.shelf_begin_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
) ->> 'stage', 'finished', 'exact retry after cleanup returns the finished receipt');
select pg_temp.eq((select count(*) from public.shelf_erasure_operations where user_id = '00000000-0000-0000-0000-000000000001'),
  1::bigint, 'finished erasure leaves one minimal receipt');
select pg_temp.eq(pg_temp.refused($q$
  insert into public.shelf_erasure_operations(user_id, operation_id, stage, chunk_count, sealed_bytes)
  values (
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000901',
    'finished', 0, 0
  )
$q$, '23505'), 'refused', 'an erasure operation id names one receipt globally');

-- A finished receipt also blocks direct re-provisioning of the same auth
-- identity even though the Supabase Auth user is gone. A genuinely later
-- signup must have a distinct auth identity and cannot reuse this one because
-- the identity itself has been deleted.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq(pg_temp.refused_error($q$
  insert into public.shelf_accounts(user_id)
  values ('00000000-0000-0000-0000-000000000001')
$q$, 'account_erased'), 'refused', 'finished erasure blocks same-identity re-provisioning');
reset role;
select pg_temp.eq((select count(*) from public.shelf_accounts where user_id = '00000000-0000-0000-0000-000000000001'),
  0::bigint, 'erased account remains absent after the re-provisioning refusal');

-- Export/erasure writes are service-only even though members can read their
-- ordinary ciphertext ledger rows through RLS.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_export_metadata('00000000-0000-0000-0000-000000000002')
$q$, '42501'), 'refused', 'member cannot execute metadata export RPC directly');
select pg_temp.eq(pg_temp.refused($q$
  select * from public.shelf_export_chunks('00000000-0000-0000-0000-000000000002', null, 1)
$q$, '42501'), 'refused', 'member cannot execute chunk export RPC directly');
select pg_temp.eq(pg_temp.refused($q$
  select public.shelf_begin_account_erasure(
    '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000903'
  )
$q$, '42501'), 'refused', 'member cannot execute erasure RPC directly');
select pg_temp.eq(pg_temp.refused(
  'select count(*) from public.shelf_erasure_operations', '42501'
), 'refused', 'member cannot read erasure receipts directly');
reset role;

select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in (
      'shelf_export_metadata', 'shelf_export_chunks',
      'shelf_begin_account_erasure', 'shelf_finish_account_erasure'
    )
    and has_function_privilege('service_role', p.oid, 'execute')),
  4::bigint, 'service can execute exactly the export and erasure RPCs');
select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname in (
      'shelf_export_metadata', 'shelf_export_chunks',
      'shelf_begin_account_erasure', 'shelf_finish_account_erasure'
    )
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute export or erasure RPCs directly');

select pg_temp.eq(1, 1, 'LIBRARY EXPORT ERASURE PASSED');
