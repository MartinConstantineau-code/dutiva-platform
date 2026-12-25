-- Library schema/RLS validation against plain PostgreSQL with Supabase stand-ins.
-- Run: createdb library_test && psql -d library_test -f supabase/tests/library_test.sql
\set ON_ERROR_STOP on
\ir supabase_standin.sql

\ir ../migrations/20261217000000_library_schema.sql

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

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'ada@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'eve@example.test');

-- Anonymous callers have no rows or write path.
set role anon;
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_accounts', '42501'), 'refused', 'anon cannot read accounts');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_devices', '42501'), 'refused', 'anon cannot read devices');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_accounts(user_id) values (''00000000-0000-0000-0000-000000000001'')',
  '42501'), 'refused', 'anon cannot create an account');
reset role;

-- Ada can create only her own fixed-allowance account. Device and recovery
-- writes stay service-only because later pairing/recovery endpoints must own
-- their authorization and exact retry semantics.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
insert into public.shelf_accounts(user_id) values (auth.uid());
select pg_temp.eq((select allowance_bytes from public.shelf_accounts), 5000000000::bigint, 'launch allowance is 5 GB');
select pg_temp.eq((select stored_bytes from public.shelf_usage), 0::bigint, 'a provisioned account starts with zero usage');
select pg_temp.eq(pg_temp.refused('update public.shelf_accounts set allowance_bytes = 1 where user_id = auth.uid()', '42501'), 'refused', 'member cannot change her allowance');
select pg_temp.eq(pg_temp.refused('delete from public.shelf_accounts where user_id = auth.uid()', '42501'), 'refused', 'member cannot delete her account entitlement directly');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_accounts(user_id) values (''00000000-0000-0000-0000-000000000002'')',
  '42501'), 'refused', 'a member cannot create another member account');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_devices(user_id, device_id, label_ciphertext) values (auth.uid(), ''00000000-0000-0000-0000-000000000101'', decode(repeat(''aa'', 24), ''hex''))',
  '42501'), 'refused', 'member cannot write a device directly');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_keys(user_id, format, ciphertext) values (auth.uid(), 1, decode(repeat(''cc'', 40), ''hex''))',
  '42501'), 'refused', 'member cannot write a recovery envelope directly');
select pg_temp.eq(pg_temp.refused(
  'select nextval(''public.shelf_change_seq'')',
  '42501'), 'refused', 'member cannot consume the server revision sequence');
reset role;
set role service_role;
insert into public.shelf_devices(user_id, device_id, label_ciphertext)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101', decode(repeat('aa', 24), 'hex'));
insert into public.shelf_keys(user_id, format, ciphertext)
values ('00000000-0000-0000-0000-000000000001', 1, decode(repeat('cc', 40), 'hex'));
reset role;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq((select count(*) from public.shelf_devices), 1::bigint, 'owner reads her device');
select pg_temp.eq((select count(*) from public.shelf_keys), 1::bigint, 'owner reads her recovery envelope');

-- Eve cannot see or alter Ada's rows.
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
select pg_temp.eq((select count(*) from public.shelf_accounts), 0::bigint, 'stranger reads no account');
select pg_temp.eq((select count(*) from public.shelf_devices), 0::bigint, 'stranger reads no devices');
select pg_temp.eq((select count(*) from public.shelf_keys), 0::bigint, 'stranger reads no recovery envelope');
select pg_temp.eq(pg_temp.refused('update public.shelf_devices set revoked_at = now()', '42501'), 'refused', 'stranger cannot alter a device');
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq((select count(*) from public.shelf_devices where revoked_at is not null), 0::bigint, 'stranger update touched nothing');
reset role;

-- The launch allowance check cannot be bypassed even by a service fixture.
set role service_role;
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_accounts(user_id, allowance_bytes) values (''00000000-0000-0000-0000-000000000002'', 1)',
  '23514'), 'refused', 'allowance is the fixed launch allowance');

-- Service-side sync/upload writes create server-ordered ciphertext rows.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201',
   2, decode(repeat('11', 40), 'hex'), '00000000-0000-0000-0000-000000000301'),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000202',
   2, decode(repeat('12', 40), 'hex'), '00000000-0000-0000-0000-000000000302');
insert into public.shelf_collections(user_id, collection_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000401',
   1, decode(repeat('13', 40), 'hex'), '00000000-0000-0000-0000-000000000303');
insert into public.shelf_sync_operations(user_id, operation_id, target_kind, target_id, write_kind, payload_sha256, outcome, server_revision) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301', 'item', '00000000-0000-0000-0000-000000000201', 'upsert', decode(repeat('20', 32), 'hex'), 'applied', 1),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302', 'item', '00000000-0000-0000-0000-000000000202', 'upsert', decode(repeat('21', 32), 'hex'), 'applied', 2),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000303', 'collection', '00000000-0000-0000-0000-000000000401', 'upsert', decode(repeat('22', 32), 'hex'), 'applied', 3);
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('a', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', repeat('b', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('b', 64), 200);
insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('a', 64)),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000201', repeat('b', 64)),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000202', repeat('a', 64));
insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501',
  '00000000-0000-0000-0000-000000000201', 2, '00000000-0000-0000-0000-000000000304', 2, 300,
  now() + interval '10 minutes');
insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501', repeat('a', 64), 100),
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000501', repeat('b', 64), 200);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'deduplicated chunks count once in usage');
select pg_temp.eq((select count(*) from (select server_revision from public.shelf_items union select server_revision from public.shelf_collections) r), 3::bigint, 'item and collection feed revisions share one ordering');
update public.shelf_items set ciphertext = decode(repeat('16', 40), 'hex'), operation_id = '00000000-0000-0000-0000-000000000315'
where user_id = '00000000-0000-0000-0000-000000000001' and item_id = '00000000-0000-0000-0000-000000000201';
select pg_temp.eq((select server_revision from public.shelf_items where user_id = '00000000-0000-0000-0000-000000000001' and item_id = '00000000-0000-0000-0000-000000000201'), 4::bigint, 'an update receives a fresh server revision');
reset role;

-- The owner reads server-ordered ciphertext metadata, but cannot write the ledger directly.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq((select count(*) from public.shelf_items), 2::bigint, 'owner reads item ciphertext rows');
select pg_temp.eq((select count(*) from public.shelf_collections), 1::bigint, 'owner reads collection ciphertext rows');
select pg_temp.eq((select count(*) from public.shelf_sync_operations), 3::bigint, 'owner reads sync operation receipts');
select pg_temp.eq((select count(*) from public.shelf_chunks), 2::bigint, 'owner reads chunk ledger');
select pg_temp.eq((select count(*) from public.shelf_item_chunks), 3::bigint, 'owner reads item chunk references');
select pg_temp.eq((select count(*) from public.shelf_manifests), 1::bigint, 'owner reads upload manifest');
select pg_temp.eq((select stored_bytes from public.shelf_usage), 300::bigint, 'owner reads usage');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values (auth.uid(), ''00000000-0000-0000-0000-000000000203'', 2, decode(repeat(''14'', 40), ''hex''), ''00000000-0000-0000-0000-000000000305'')',
  '42501'), 'refused', 'member cannot write item ledger directly');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (auth.uid(), repeat(''c'', 64), ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''c'', 64), 1)',
  '42501'), 'refused', 'member cannot write chunk ledger directly');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_sync_operations(user_id, operation_id, target_kind, target_id, write_kind, payload_sha256, outcome, server_revision) values (auth.uid(), ''00000000-0000-0000-0000-000000000309'', ''item'', ''00000000-0000-0000-0000-000000000201'', ''upsert'', decode(repeat(''23'', 32), ''hex''), ''applied'', 4)',
  '42501'), 'refused', 'member cannot write sync receipts directly');
select pg_temp.eq(pg_temp.refused('update public.shelf_usage set stored_bytes = 0', '42501'), 'refused', 'member cannot write usage');

-- Eve remains outside every table.
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
select pg_temp.eq((select count(*) from public.shelf_items), 0::bigint, 'stranger reads no items');
select pg_temp.eq((select count(*) from public.shelf_collections), 0::bigint, 'stranger reads no collections');
select pg_temp.eq((select count(*) from public.shelf_sync_operations), 0::bigint, 'stranger reads no sync receipts');
select pg_temp.eq((select count(*) from public.shelf_chunks), 0::bigint, 'stranger reads no chunks');
select pg_temp.eq((select count(*) from public.shelf_item_chunks), 0::bigint, 'stranger reads no chunk references');
select pg_temp.eq((select count(*) from public.shelf_manifests), 0::bigint, 'stranger reads no manifests');
select pg_temp.eq((select count(*) from public.shelf_manifest_chunks), 0::bigint, 'stranger reads no manifest chunks');
select pg_temp.eq((select count(*) from public.shelf_usage), 0::bigint, 'stranger reads no usage');
reset role;

-- With rows present, anonymous access is enumerated across every table.
set role anon;
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_accounts', '42501'), 'refused', 'anon cannot enumerate accounts');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_devices', '42501'), 'refused', 'anon cannot enumerate devices');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_keys', '42501'), 'refused', 'anon cannot enumerate recovery envelopes');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_items', '42501'), 'refused', 'anon cannot enumerate items');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_collections', '42501'), 'refused', 'anon cannot enumerate collections');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_sync_operations', '42501'), 'refused', 'anon cannot enumerate sync receipts');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_chunks', '42501'), 'refused', 'anon cannot enumerate chunks');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_item_chunks', '42501'), 'refused', 'anon cannot enumerate chunk references');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_manifests', '42501'), 'refused', 'anon cannot enumerate manifests');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_manifest_chunks', '42501'), 'refused', 'anon cannot enumerate manifest chunks');
select pg_temp.eq(pg_temp.refused('select count(*) from public.shelf_usage', '42501'), 'refused', 'anon cannot enumerate usage');
reset role;

-- Object keys, references and manifest concurrency invariants fail closed.
set role service_role;
insert into public.shelf_accounts(user_id) values ('00000000-0000-0000-0000-000000000002');
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('9', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('9', 64), 43);
select pg_temp.eq(pg_temp.refused(
  'update public.shelf_chunks set user_id = ''00000000-0000-0000-0000-000000000002'', object_key = ''owner/00000000-0000-0000-0000-000000000002/chunks/'' || repeat(''9'', 64) where user_id = ''00000000-0000-0000-0000-000000000001'' and chunk_id = repeat(''9'', 64)',
  'P0001'), 'refused', 'stored chunk identity cannot move owners');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 343::bigint, 'rejected owner transfer leaves source usage unchanged');
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000002'), 0::bigint, 'rejected owner transfer leaves destination usage at zero');
delete from public.shelf_chunks
where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('9', 64);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'identity-race fixture cleanup restores usage');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (''00000000-0000-0000-0000-000000000001'', repeat(''c'', 64), ''anything'', 1)',
  '23514'), 'refused', 'chunk object keys stay owner-scoped and canonical');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000204'', 2, decode(repeat(''15'', 39), ''hex''), ''00000000-0000-0000-0000-000000000312'')',
  '23514'), 'refused', 'item ciphertext shorter than a sealed envelope fails');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (''00000000-0000-0000-0000-000000000001'', repeat(''8'', 64), ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''8'', 64), 262187)',
  '23514'), 'refused', 'a chunk larger than shelf@2 permits fails');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (''00000000-0000-0000-0000-000000000001'', repeat(''7'', 64), ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''7'', 64), 42)',
  '23514'), 'refused', 'a chunk smaller than shelf@2 sealing permits fails');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000505'', ''00000000-0000-0000-0000-000000000202'', 1, ''00000000-0000-0000-0000-000000000313'', 0, 0, now() + interval ''10 minutes'')',
  '23514'), 'refused', 'legacy shelf@1 uploads are not accepted');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000507'', ''00000000-0000-0000-0000-000000000202'', 2, ''00000000-0000-0000-0000-000000000316'', 1, 0, now() + interval ''10 minutes'')',
  '23514'), 'refused', 'manifest byte totals must match their chunk count envelope');
insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at)
values ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000506',
  '00000000-0000-0000-0000-000000000202', 2, '00000000-0000-0000-0000-000000000314', 0, 0,
  now() + interval '10 minutes');
select pg_temp.eq((select count(*) from public.shelf_manifests where manifest_id = '00000000-0000-0000-0000-000000000506'), 1::bigint, 'an empty file may have a zero-chunk upload manifest');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_item_chunks(user_id, item_id, chunk_id) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000201'', repeat(''f'', 64))',
  '23503'), 'refused', 'a reference cannot name a missing chunk');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (''00000000-0000-0000-0000-000000000001'', repeat(''a'', 64), ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''a'', 64), 100)',
  '23505'), 'refused', 'deduplicated chunk identity is unique');
select pg_temp.eq(pg_temp.refused(
  'delete from public.shelf_chunks where user_id = ''00000000-0000-0000-0000-000000000001'' and chunk_id = repeat(''a'', 64)',
  '23001'), 'refused', 'a referenced chunk cannot be hard-deleted');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000502'', ''00000000-0000-0000-0000-000000000201'', 2, ''00000000-0000-0000-0000-000000000306'', 1, 43, now() + interval ''10 minutes'')',
  '23505'), 'refused', 'one open upload manifest per item');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_sync_operations(user_id, operation_id, target_kind, target_id, write_kind, payload_sha256, outcome, server_revision) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000301'', ''item'', ''00000000-0000-0000-0000-000000000201'', ''upsert'', decode(repeat(''24'', 32), ''hex''), ''applied'', 4)',
  '23505'), 'refused', 'sync operation identity is unique');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_sync_operations(user_id, operation_id, target_kind, target_id, write_kind, payload_sha256, outcome) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000310'', ''item'', ''00000000-0000-0000-0000-000000000201'', ''upsert'', decode(repeat(''25'', 32), ''hex''), ''applied'')',
  '23514'), 'refused', 'applied sync receipt requires its server revision');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_sync_operations(user_id, operation_id, target_kind, target_id, write_kind, payload_sha256, outcome, server_revision) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000311'', ''item'', ''00000000-0000-0000-0000-000000000201'', ''upsert'', decode(repeat(''26'', 32), ''hex''), ''conflict'', 4)',
  '23514'), 'refused', 'conflicted sync receipt cannot claim a revision');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, expires_at) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000503'', ''00000000-0000-0000-0000-000000000202'', 2, ''00000000-0000-0000-0000-000000000307'', 1, 43, now())',
  '23514'), 'refused', 'upload manifest expiry must be after creation');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id, expected_chunks, total_sealed_bytes, state, expires_at) values (''00000000-0000-0000-0000-000000000001'', ''00000000-0000-0000-0000-000000000504'', ''00000000-0000-0000-0000-000000000202'', 2, ''00000000-0000-0000-0000-000000000308'', 1, 43, ''committed'', now() + interval ''10 minutes'')',
  '23514'), 'refused', 'committed upload manifest requires commit evidence');

-- Stored chunks may fill the decimal 5 GB allowance exactly, but never pass it.
update public.shelf_usage set stored_bytes = 4999999957
where user_id = '00000000-0000-0000-0000-000000000001';
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('e', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('e', 64), 43);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 5000000000::bigint, 'a chunk may fill the allowance exactly');
select pg_temp.eq(pg_temp.refused(
  'insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values (''00000000-0000-0000-0000-000000000001'', repeat(''f'', 64), ''owner/00000000-0000-0000-0000-000000000001/chunks/'' || repeat(''f'', 64), 43)',
  'P0001'), 'refused', 'a chunk past the allowance is refused');
delete from public.shelf_chunks
where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('e', 64);
update public.shelf_usage set stored_bytes = 300
where user_id = '00000000-0000-0000-0000-000000000001';

-- Usage follows size correction and hard deletion without counting references twice.
update public.shelf_chunks set sealed_bytes = 150
where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('b', 64);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 250::bigint, 'a smaller corrected chunk size leaves usage');
update public.shelf_chunks set sealed_bytes = 200
where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('b', 64);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'a corrected chunk size returns to usage');
insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
  ('00000000-0000-0000-0000-000000000001', repeat('d', 64),
   'owner/00000000-0000-0000-0000-000000000001/chunks/' || repeat('d', 64), 50);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 350::bigint, 'unreferenced chunk counts while stored');
delete from public.shelf_chunks
where user_id = '00000000-0000-0000-0000-000000000001' and chunk_id = repeat('d', 64);
select pg_temp.eq((select stored_bytes from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001'), 300::bigint, 'deleted unreferenced chunk leaves usage');
delete from public.shelf_accounts where user_id = '00000000-0000-0000-0000-000000000001';
select pg_temp.eq((select count(*) from public.shelf_items where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint, 'account erasure cascades item rows');
select pg_temp.eq((select count(*) from public.shelf_chunks where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint, 'account erasure cascades chunk rows');
select pg_temp.eq((
  (select count(*) from public.shelf_devices where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_keys where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_collections where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_sync_operations where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_item_chunks where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_manifests where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_manifest_chunks where user_id = '00000000-0000-0000-0000-000000000001') +
  (select count(*) from public.shelf_usage where user_id = '00000000-0000-0000-0000-000000000001')
), 0::bigint, 'account erasure cascades every dependent shelf row');
reset role;

select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'),
  11::bigint, 'expected shelf table inventory');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\' and rowsecurity),
  11::bigint, 'every shelf table has row security enabled');

select pg_temp.eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'shelf\_%' escape '\' and p.prosecdef),
  1::bigint, 'only account usage provisioning is security definer');
select pg_temp.eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shelf_create_usage' and p.prosecdef and p.proconfig = array['search_path=""']::text[]),
  1::bigint, 'the security-definer provisioning trigger has an empty search path');

select pg_temp.eq((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like 'shelf\_%' escape '\'
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute internal shelf functions');

select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'
    and has_table_privilege('authenticated', format('%I.%I', schemaname, tablename), 'select')),
  11::bigint, 'members have table-level select on shelf ciphertext metadata');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'
    and has_table_privilege('authenticated', format('%I.%I', schemaname, tablename), 'insert')),
  1::bigint, 'members have table-level insert only for account provisioning');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'
    and (has_table_privilege('authenticated', format('%I.%I', schemaname, tablename), 'update')
      or has_table_privilege('authenticated', format('%I.%I', schemaname, tablename), 'delete'))),
  0::bigint, 'members have no table-level ledger update or delete privilege');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'
    and (has_table_privilege('anon', format('%I.%I', schemaname, tablename), 'select')
      or has_table_privilege('anon', format('%I.%I', schemaname, tablename), 'insert')
      or has_table_privilege('anon', format('%I.%I', schemaname, tablename), 'update')
      or has_table_privilege('anon', format('%I.%I', schemaname, tablename), 'delete'))),
  0::bigint, 'anonymous callers have no shelf table privileges');
select pg_temp.eq((select count(*) from pg_tables
  where schemaname = 'public' and tablename like 'shelf\_%' escape '\'
    and has_table_privilege('service_role', format('%I.%I', schemaname, tablename), 'select')
    and has_table_privilege('service_role', format('%I.%I', schemaname, tablename), 'insert')
    and has_table_privilege('service_role', format('%I.%I', schemaname, tablename), 'update')
    and has_table_privilege('service_role', format('%I.%I', schemaname, tablename), 'delete')),
  11::bigint, 'the service role can maintain every shelf ledger');
select pg_temp.eq(has_sequence_privilege('service_role', 'public.shelf_change_seq', 'usage'), true, 'the service role can advance shelf revisions');
select pg_temp.eq(has_sequence_privilege('authenticated', 'public.shelf_change_seq', 'usage'), false, 'members cannot advance shelf revisions');

-- Schema privacy invariant: no descriptive plaintext columns exist in shelf tables.
select pg_temp.eq((select count(*) from information_schema.columns
  where table_schema = 'public'
    and table_name like 'shelf\_%' escape '\'
    and column_name in ('title', 'file_name', 'tags', 'notes', 'search_text', 'thumbnail', 'library_key', 'file_key')),
  0::bigint, 'no plaintext content or key columns exist');

select pg_temp.eq(1, 1, 'LIBRARY PASSED');
