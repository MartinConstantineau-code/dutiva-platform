-- Library metadata-byte measurement validation. The measurement is exact
-- stored ciphertext evidence only; it is not charged against the allowance.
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
  ('00000000-0000-0000-0000-000000000001', 'metadata@example.test'),
  ('00000000-0000-0000-0000-000000000002', 'other-metadata@example.test');
insert into public.shelf_accounts(user_id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002');

-- Rows that already exist when the migration runs must be backfilled exactly.
insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000101',
   2, decode(repeat('11', 40), 'hex'), '00000000-0000-0000-0000-000000000201');
insert into public.shelf_collections(user_id, collection_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000102',
   1, decode(repeat('22', 45), 'hex'), '00000000-0000-0000-0000-000000000202');

\ir ../migrations/20261221000000_library_metadata_usage.sql

select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 85::bigint,
  'migration backfills existing item and collection ciphertext bytes');
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000002'), 0::bigint,
  'an account without metadata starts at zero');

update public.shelf_items set ciphertext = decode(repeat('33', 44), 'hex')
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000101';
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 89::bigint,
  'replacement item ciphertext changes only its byte delta');

insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000103',
   2, decode(repeat('44', 40), 'hex'), '00000000-0000-0000-0000-000000000203');
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 129::bigint,
  'a second item adds its exact ciphertext bytes once');

update public.shelf_collections set ciphertext = decode(repeat('55', 42), 'hex')
where user_id = '00000000-0000-0000-0000-000000000001'
  and collection_id = '00000000-0000-0000-0000-000000000102';
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 126::bigint,
  'replacement collection ciphertext changes only its byte delta');

insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id) values
  ('00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000104',
   2, decode(repeat('66', 40), 'hex'), '00000000-0000-0000-0000-000000000204');
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 126::bigint,
  'another member metadata does not alter the first member measurement');
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000002'), 40::bigint,
  'the second member has her own exact measurement');
select pg_temp.eq(pg_temp.refused($q$
  update public.shelf_items set user_id = '00000000-0000-0000-0000-000000000002'
  where user_id = '00000000-0000-0000-0000-000000000001'
    and item_id = '00000000-0000-0000-0000-000000000101'
$q$, 'P0001'), 'refused', 'an item cannot move its metadata measurement to another member');
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 126::bigint,
  'the refused owner move leaves the first member measurement unchanged');

delete from public.shelf_items
where user_id = '00000000-0000-0000-0000-000000000001'
  and item_id = '00000000-0000-0000-0000-000000000103';
select pg_temp.eq((select metadata_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 86::bigint,
  'row deletion subtracts exactly the deleted ciphertext bytes');

-- The member may read the measurement through the existing usage RLS row but
-- cannot write the server-maintained rollup directly.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001');
select pg_temp.eq((select metadata_bytes from public.shelf_usage), 86::bigint,
  'owner reads her exact metadata-byte measurement');
select pg_temp.eq(pg_temp.refused(
  'update public.shelf_usage set metadata_bytes = 0 where user_id = auth.uid()',
  '42501'), 'refused', 'member cannot write metadata-byte usage directly');
reset role;

-- Chunk-byte quota accounting is deliberately unchanged: metadata measurement
-- does not consume the stored-byte allowance while the product decision is open.
select pg_temp.eq((select stored_bytes from public.shelf_usage
  where user_id = '00000000-0000-0000-0000-000000000001'), 0::bigint,
  'metadata measurement leaves chunk stored-byte accounting unchanged');

select pg_temp.eq(1, 1, 'LIBRARY METADATA USAGE PASSED');
