-- record_server_sync — health-record admission is idempotent, server-stamped
-- and delete-final; erasure removes its sync metadata.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.expect_error(sql text, expected text, label text)
returns void language plpgsql as $$
declare
  v_error text;
begin
  begin
    execute sql;
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from expected then
    raise exception 'FAIL: % error was %', label, v_error;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000d1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000d2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d1';

select public.portal_record_sync_write(
  '10000000-0000-4000-8000-000000000011',
  '00000000-0000-4000-8000-0000000000f1',
  'medication', 'Vitamin D', 'With breakfast', '2026-01-02', false,
  '2001-01-01T00:00:00Z', false
);

select pg_temp.ok(
  (select title = 'Vitamin D'
     and detail ->> 'note' = 'With breakfast'
     and sync_revision is not null
     and updated_at > created_at
   from public.portal_health_items
    where id = '00000000-0000-4000-8000-0000000000f1'),
  'the first record admission writes the row and server-stamps it');

select public.portal_record_sync_write(
  '10000000-0000-4000-8000-000000000011',
  '00000000-0000-4000-8000-0000000000f1',
  'medication', 'Vitamin D', 'With breakfast', '2026-01-02', false,
  '2001-01-01T00:00:00Z', false
);
select pg_temp.ok(
  (select title = 'Vitamin D' and detail ->> 'note' = 'With breakfast'
   from public.portal_health_items
    where id = '00000000-0000-4000-8000-0000000000f1'),
  'an exact retried record operation does not write a second time');
select pg_temp.expect_error(
  $$select public.portal_record_sync_write(
    '10000000-0000-4000-8000-000000000011',
    '00000000-0000-4000-8000-0000000000f1',
    'medication', 'A mistaken retry must not apply', null, null, true,
    '2001-01-01T00:00:00Z', false)$$,
  'key_conflict',
  'an altered record retry is a key conflict');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and operation_id = '10000000-0000-4000-8000-000000000011'
      and coll = 'portal_health_items'),
  'the record admission has one durable receipt');

select public.portal_record_sync_write(
  '10000000-0000-4000-8000-000000000012',
  '00000000-0000-4000-8000-0000000000f1',
  'medication', 'Vitamin D', 'With breakfast', '2026-01-02', false,
  '2001-01-01T00:00:00Z', true
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_health_items
    where id = '00000000-0000-4000-8000-0000000000f1'),
  'the record delete admission removes the row');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and coll = 'portal_health_items'
      and row_id = '00000000-0000-4000-8000-0000000000f1'),
  'the record delete admission writes a tombstone');

select public.portal_record_sync_write(
  '10000000-0000-4000-8000-000000000011',
  '00000000-0000-4000-8000-0000000000f1',
  'medication', 'Vitamin D', 'With breakfast', '2026-01-02', false,
  '2001-01-01T00:00:00Z', false
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_health_items
    where id = '00000000-0000-4000-8000-0000000000f1'),
  'a late record retry after delete does not resurrect the item');

select pg_temp.expect_error(
  $$select public.portal_record_sync_write(
    '10000000-0000-4000-8000-000000000013',
    '00000000-0000-4000-8000-0000000000f1',
    'medication', 'Again', null, null, false, now(), false)$$,
  'member_row_deleted',
  'a later record upsert is delete-final');

insert into public.portal_health_items
  (id, user_id, kind, title, detail, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-0000000000d1',
   'condition', 'Legacy direct write', null,
   '2001-01-01T00:00:00Z', '2999-01-01T00:00:00Z');
select pg_temp.ok(
  (select updated_at < '2999-01-01T00:00:00Z'::timestamptz
     and sync_revision is not null
   from public.portal_health_items
    where id = '00000000-0000-4000-8000-0000000000f2'),
  'a direct record write cannot supply update authority');
delete from public.portal_health_items
 where id = '00000000-0000-4000-8000-0000000000f2';
select pg_temp.ok(
  (select count(*) = 1 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and coll = 'portal_health_items'
      and row_id = '00000000-0000-4000-8000-0000000000f2'),
  'a direct record delete writes the tombstone');

insert into public.portal_health_items
  (id, user_id, kind, title, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000f3',
   '00000000-0000-4000-8000-0000000000d1',
   'provider', 'Still mine',
   '2001-01-01T00:00:00Z', '2001-01-01T00:00:00Z');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d2';
select pg_temp.expect_error(
  $$select public.portal_record_sync_write(
    '10000000-0000-4000-8000-000000000014',
    '00000000-0000-4000-8000-0000000000f3',
    'provider', 'Not mine', null, null, false, now(), false)$$,
  'access_denied',
  'a cross-tenant record id collision is refused');

reset role;
select public.erase_member(
  '00000000-0000-4000-8000-0000000000d1',
  '10000000-0000-4000-8000-0000000000e6'
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure removes record operation receipts');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure removes record tombstones after delete triggers run');
select pg_temp.ok(
  (select count(*) = 0 from auth.users
    where id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure still deletes the auth identity atomically');

rollback;
