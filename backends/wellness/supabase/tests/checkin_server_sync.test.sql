-- checkin_server_sync — check-in content and day modes admit once, carry
-- server ordering, and mode-only cleanup is honest and retry-safe.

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
  ('00000000-0000-4000-8000-0000000000d1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d1';

select public.portal_checkin_sync_write(
  '10000000-0000-4000-8000-000000000051', '2026-01-02',
  3, null, null, true, 'Before the drop'
);
select pg_temp.ok(
  (select note = 'Before the drop' and sync_revision is not null and updated_at is not null
   from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-02'),
  'the first check-in admission writes and server-stamps the row');

select public.portal_checkin_sync_write(
  '10000000-0000-4000-8000-000000000052', '2026-01-02',
  4, null, null, false, 'Later words'
);
select public.portal_checkin_sync_write(
  '10000000-0000-4000-8000-000000000051', '2026-01-02',
  3, null, null, true, 'Before the drop'
);
select pg_temp.ok(
  (select mood = 4 and note = 'Later words' and mira_reads = false
   from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-02'),
  'a late exact check-in retry does not overwrite the later day save');
select pg_temp.expect_error(
  $$select public.portal_checkin_sync_write(
    '10000000-0000-4000-8000-000000000051', '2026-01-02',
    1, null, null, true, 'Retry must not apply')$$,
  'key_conflict',
  'an altered check-in retry is a key conflict');

select public.portal_checkin_mode_write(
  '10000000-0000-4000-8000-000000000053', '2026-01-03', 'full'
);
select pg_temp.ok(
  (select day_mode = 'full' and mood is null and note is null
   from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-03'),
  'a mode alone can be admitted');
select public.portal_checkin_mode_write(
  '10000000-0000-4000-8000-000000000054', '2026-01-03', null
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-03'),
  'clearing a mode-only day removes the empty row');

select public.portal_checkin_sync_write(
  '10000000-0000-4000-8000-000000000055', '2026-01-03',
  null, null, 2, true, null
);
select public.portal_checkin_mode_write(
  '10000000-0000-4000-8000-000000000054', '2026-01-03', null
);
select pg_temp.ok(
  (select sensory_load = 2 and day_mode is null
   from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-03'),
  'a late exact mode-clear retry does not delete a later content row');
select pg_temp.expect_error(
  $$select public.portal_checkin_mode_write(
    '10000000-0000-4000-8000-000000000054', '2026-01-03', 'full')$$,
  'key_conflict',
  'an altered mode retry is a key conflict');

select public.portal_checkin_mode_write(
  '10000000-0000-4000-8000-000000000056', '2026-01-02', 'low'
);
select public.portal_checkin_mode_write(
  '10000000-0000-4000-8000-000000000057', '2026-01-02', null
);
select pg_temp.ok(
  (select count(*) = 1 from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and day = '2026-01-02' and day_mode is null and note = 'Later words'),
  'clearing a mode on a content row preserves the content');

insert into public.portal_checkins
  (user_id, day, mood, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000d1', '2026-01-04', 3,
   '2001-01-01T00:00:00Z', '2999-01-01T00:00:00Z');
select pg_temp.ok(
  (select updated_at < '2999-01-01T00:00:00Z'::timestamptz
     and sync_revision is not null
   from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1' and day = '2026-01-04'),
  'a direct check-in write cannot supply update authority');

select pg_temp.expect_error(
  $$delete from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and day = '2026-01-04'$$,
  'checkin_delete_denied',
  'a member cannot hard-delete a check-in row');
select pg_temp.expect_error(
  $$select public.portal_checkin_sync_write(
    '10000000-0000-4000-8000-000000000058', '2026-01-05',
    6, null, null, true, null)$$,
  'bad_checkin',
  'a scale outside one to five is refused');

rollback;
