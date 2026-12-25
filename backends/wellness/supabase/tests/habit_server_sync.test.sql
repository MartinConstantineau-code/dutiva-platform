-- habit_server_sync — habits and ticks admit once, carry server ordering,
-- and a late retry cannot undo a later archive or untick.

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

select public.portal_habit_sync_write(
  '10000000-0000-4000-8000-000000000031',
  '00000000-0000-4000-8000-0000000000a1',
  'Stretch', null, 0, '2001-01-01T00:00:00Z', null
);
select pg_temp.ok(
  (select name = 'Stretch' and sync_revision is not null and updated_at > created_at
   from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a1'),
  'the first habit admission writes and server-stamps the row');

select public.portal_habit_sync_write(
  '10000000-0000-4000-8000-000000000031',
  '00000000-0000-4000-8000-0000000000a1',
  'Stretch', null, 0, '2001-01-01T00:00:00Z', null
);
select pg_temp.ok(
  (select name = 'Stretch' and small_version is null
   from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a1'),
  'an exact retried habit operation does not write a second time');
select pg_temp.expect_error(
  $$select public.portal_habit_sync_write(
    '10000000-0000-4000-8000-000000000031',
    '00000000-0000-4000-8000-0000000000a1',
    'Retry must not apply', 'bad', 4, '2001-01-01T00:00:00Z', null)$$,
  'key_conflict',
  'an altered habit retry is a key conflict');

select public.portal_habit_tick_write(
  '10000000-0000-4000-8000-000000000032',
  '00000000-0000-4000-8000-0000000000a1', '2026-01-02', true
);
select public.portal_habit_tick_write(
  '10000000-0000-4000-8000-000000000033',
  '00000000-0000-4000-8000-0000000000a1', '2026-01-02', false
);
select public.portal_habit_tick_write(
  '10000000-0000-4000-8000-000000000032',
  '00000000-0000-4000-8000-0000000000a1', '2026-01-02', true
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_habit_logs
    where habit_id = '00000000-0000-4000-8000-0000000000a1'
      and day = '2026-01-02'),
  'a late exact tick retry does not resurrect after the untick');
select pg_temp.expect_error(
  $$select public.portal_habit_tick_write(
    '10000000-0000-4000-8000-000000000032',
    '00000000-0000-4000-8000-0000000000a1', '2026-01-02', false)$$,
  'key_conflict',
  'an altered tick retry is a key conflict');

select public.portal_habit_tick_write(
  '10000000-0000-4000-8000-000000000034',
  '00000000-0000-4000-8000-0000000000a1', '2026-01-02', true
);
select pg_temp.ok(
  (select count(*) = 1 from public.portal_habit_logs
    where habit_id = '00000000-0000-4000-8000-0000000000a1'
      and day = '2026-01-02'),
  'a genuinely later tick after the untick still applies');

select public.portal_habit_sync_write(
  '10000000-0000-4000-8000-000000000035',
  '00000000-0000-4000-8000-0000000000a1',
  'Stretch', 'Stand up', 0, '2001-01-01T00:00:00Z', now()
);
select public.portal_habit_sync_write(
  '10000000-0000-4000-8000-000000000031',
  '00000000-0000-4000-8000-0000000000a1',
  'Stretch', null, 0, '2001-01-01T00:00:00Z', null
);
select pg_temp.ok(
  (select archived_at is not null
   from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a1'),
  'a late exact habit retry does not reopen the archived habit');

select pg_temp.expect_error(
  $$select public.portal_habit_sync_write(
    '10000000-0000-4000-8000-000000000036',
    '00000000-0000-4000-8000-0000000000a1',
    'Stretch', null, 0, now(), null)$$,
  'habit_archived',
  'a new write cannot silently reopen an archived habit');

insert into public.portal_habits
  (id, user_id, name, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000a2',
   '00000000-0000-4000-8000-0000000000d1',
   'Legacy direct write', '2001-01-01T00:00:00Z', '2999-01-01T00:00:00Z');
select pg_temp.ok(
  (select updated_at < '2999-01-01T00:00:00Z'::timestamptz
     and sync_revision is not null
   from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a2'),
  'a direct habit write cannot supply update authority');
insert into public.portal_habit_logs
  (habit_id, user_id, day, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000a2',
   '00000000-0000-4000-8000-0000000000d1', '2026-01-03',
   '2001-01-01T00:00:00Z', '2999-01-01T00:00:00Z');
select pg_temp.ok(
  (select updated_at < '2999-01-01T00:00:00Z'::timestamptz
     and sync_revision is not null
   from public.portal_habit_logs
    where habit_id = '00000000-0000-4000-8000-0000000000a2'
      and day = '2026-01-03'),
  'a direct tick write cannot supply update authority');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d2';
select pg_temp.expect_error(
  $$select public.portal_habit_sync_write(
    '10000000-0000-4000-8000-000000000037',
    '00000000-0000-4000-8000-0000000000a1',
    'Not mine', null, 0, now(), null)$$,
  'access_denied',
  'a cross-tenant habit id collision is refused');
select pg_temp.expect_error(
  $$select public.portal_habit_tick_write(
    '10000000-0000-4000-8000-000000000038',
    '00000000-0000-4000-8000-0000000000a1', '2026-01-02', true)$$,
  'access_denied',
  'a cross-tenant tick is refused');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d1';
select pg_temp.expect_error(
  $$delete from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a1'$$,
  'habit_delete_denied',
  'a member cannot hard-delete the archived habit row');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_habits
    where id = '00000000-0000-4000-8000-0000000000a1'),
  'the archived habit row survives the direct hard-delete attempt');

rollback;
