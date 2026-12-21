-- Library wrapped recovery-envelope write validation against plain PostgreSQL
-- with Supabase stand-ins. The server stores ciphertext only; receipts make a
-- lost write response exactly retryable even after a later replacement.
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
  ('00000000-0000-0000-0000-000000000001', 'recovery@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'other-recovery@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002');

select pg_temp.eq(public.shelf_claim_storage_rate(
  '00000000-0000-0000-0000-000000000001', 'put_recovery_key'
), true, 'recovery-envelope writes have a bounded action ceiling');

-- A first write stores the envelope byte for byte. The ciphertext fixture is
-- opaque; only its length and canonical transport shape matter here.
select pg_temp.eq((
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301',
    replace(encode(decode(repeat('31', 100), 'hex'), 'base64'), chr(10), ''),
    encode(sha256(decode(repeat('31', 100), 'hex')), 'hex')
  ) ->> 'outcome'
), 'inserted', 'first recovery envelope write inserts ciphertext');
select pg_temp.eq((select ciphertext from public.shelf_keys
  where user_id = '00000000-0000-0000-0000-000000000001'),
  decode(repeat('31', 100), 'hex'), 'recovery envelope ciphertext is stored byte for byte');
select pg_temp.eq((select outcome from public.shelf_key_operations
  where user_id = '00000000-0000-0000-0000-000000000001'
    and operation_id = '00000000-0000-0000-0000-000000000301'),
  'inserted', 'first recovery write leaves a durable inserted receipt');

-- Exact retry returns the original receipt without another logical write.
select pg_temp.eq((
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301',
    replace(encode(decode(repeat('31', 100), 'hex'), 'base64'), chr(10), ''),
    encode(sha256(decode(repeat('31', 100), 'hex')), 'hex')
  ) ->> 'outcome'
), 'inserted', 'exact recovery-write retry returns the original outcome');
select pg_temp.eq((select count(*) from public.shelf_key_operations
  where user_id = '00000000-0000-0000-0000-000000000001'), 1::bigint,
  'exact recovery-write retry does not duplicate receipts');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301',
    replace(encode(decode(repeat('32', 100), 'hex'), 'base64'), chr(10), ''),
    encode(sha256(decode(repeat('32', 100), 'hex')), 'hex')
  )
$q$, 'operation_conflict'), 'refused', 'same recovery operation id with different ciphertext conflicts');

-- A deliberately later operation may replace the wrapped envelope. Receipts
-- remain independent of the mutable latest row: retrying the first operation
-- after replacement still reports its own original outcome and does not roll
-- the envelope back.
select pg_temp.eq((
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000302',
    replace(encode(decode(repeat('33', 100), 'hex'), 'base64'), chr(10), ''),
    encode(sha256(decode(repeat('33', 100), 'hex')), 'hex')
  ) ->> 'outcome'
), 'replaced', 'a new recovery operation replaces the wrapped envelope');
select pg_temp.eq((select ciphertext from public.shelf_keys
  where user_id = '00000000-0000-0000-0000-000000000001'),
  decode(repeat('33', 100), 'hex'), 'replacement recovery ciphertext is stored byte for byte');
select pg_temp.eq((
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000301',
    replace(encode(decode(repeat('31', 100), 'hex'), 'base64'), chr(10), ''),
    encode(sha256(decode(repeat('31', 100), 'hex')), 'hex')
  ) ->> 'outcome'
), 'inserted', 'old recovery retry keeps its original receipt after replacement');
select pg_temp.eq((select ciphertext from public.shelf_keys
  where user_id = '00000000-0000-0000-0000-000000000001'),
  decode(repeat('33', 100), 'hex'), 'old recovery retry does not roll back the replacement');
select pg_temp.eq((select count(*) from public.shelf_key_operations
  where user_id = '00000000-0000-0000-0000-000000000001'), 2::bigint,
  'both recovery operations remain receipted');

-- Transport and hash validation fail closed before any write.
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000303',
    replace(encode(decode(repeat('34', 100), 'hex'), 'base64'), chr(10), ''),
    repeat('00', 32)
  )
$q$, 'invalid_write'), 'refused', 'a mismatched recovery payload fingerprint is refused');
select pg_temp.eq(pg_temp.refused_error($q$
  select public.shelf_put_recovery_key(
    '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000303',
    'not-base64', repeat('00', 32)
  )
$q$, 'invalid_write'), 'refused', 'malformed recovery ciphertext transport is refused');
select pg_temp.eq((select count(*) from public.shelf_key_operations
  where user_id = '00000000-0000-0000-0000-000000000001'
    and operation_id = '00000000-0000-0000-0000-000000000303'), 0::bigint,
  'invalid recovery writes leave no receipt');

-- Members can read their own ciphertext metadata/receipt but cannot write the
-- ledger directly; a stranger sees neither.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq((select count(*) from public.shelf_keys), 1::bigint, 'owner reads her recovery envelope');
select pg_temp.eq((select count(*) from public.shelf_key_operations), 2::bigint, 'owner reads her recovery receipts');
select pg_temp.eq(pg_temp.refused($q$
  insert into public.shelf_keys(user_id, format, ciphertext)
  values (auth.uid(), 1, decode(repeat('cc', 40), 'hex'))
$q$, '42501'), 'refused', 'member cannot insert recovery ciphertext directly');
select pg_temp.eq(pg_temp.refused($q$
  insert into public.shelf_key_operations(user_id, operation_id, payload_sha256, outcome)
  values (auth.uid(), '00000000-0000-0000-0000-000000000399', decode(repeat('00', 32), 'hex'), 'inserted')
$q$, '42501'), 'refused', 'member cannot insert recovery receipts directly');
select pg_temp.as_user('00000000-0000-0000-0000-000000000002');
select pg_temp.eq((select count(*) from public.shelf_keys), 0::bigint, 'stranger reads no recovery envelope');
select pg_temp.eq((select count(*) from public.shelf_key_operations), 0::bigint, 'stranger reads no recovery receipts');
reset role;

select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shelf_put_recovery_key'
    and has_function_privilege('service_role', p.oid, 'execute')),
  1::bigint, 'service can execute recovery envelope writes');
select pg_temp.eq((select count(*)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shelf_put_recovery_key'
    and has_function_privilege('authenticated', p.oid, 'execute')),
  0::bigint, 'members cannot execute recovery envelope RPCs directly');

-- Erasure removes both the latest envelope and its exact-retry receipts.
select public.shelf_begin_account_erasure(
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000901'
);
select pg_temp.eq((select count(*) from public.shelf_keys
  where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint,
  'erasure removes the recovery envelope');
select pg_temp.eq((select count(*) from public.shelf_key_operations
  where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint,
  'erasure removes recovery exact-retry receipts');

select pg_temp.eq(1, 1, 'LIBRARY RECOVERY KEY PASSED');
