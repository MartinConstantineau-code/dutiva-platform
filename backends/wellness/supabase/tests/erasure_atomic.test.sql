-- Atomic member erasure: rows, auth identity, schema-drift refusal and the
-- durable media-cleanup receipt.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, match text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like ('FAIL%') then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-4000-8000-00000000e701', 'wellness-erase@example.test',
   '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-00000000e702', 'wellness-gap@example.test',
   '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

insert into public.portal_journal_entries (user_id, body, local_day)
values ('00000000-0000-4000-8000-00000000e701', 'erase me', '2026-12-13');
insert into public.portal_habits (id, user_id, name)
values ('00000000-0000-4000-8000-00000000e711',
        '00000000-0000-4000-8000-00000000e701', 'erase habit');
insert into public.portal_habit_logs (habit_id, user_id, day)
values ('00000000-0000-4000-8000-00000000e711',
        '00000000-0000-4000-8000-00000000e701', '2026-12-13');
insert into public.portal_checkins (user_id, day, mood)
values ('00000000-0000-4000-8000-00000000e701', '2026-12-13', 3);

select pg_temp.ok(
  (select count(*) = 1 from public.portal_habit_log_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'habit-tick synchronization state exists before erasure');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_checkin_sync_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'check-in synchronization state exists before erasure');
select pg_temp.ok(
  (select count(*) = 4 from public.portal_journey_privacy_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'journey synchronization state exists before erasure');
insert into public.portal_member_sync_direct_write_counts
  (user_id, coll, write_kind, write_count)
values ('00000000-0000-4000-8000-00000000e701', 'portal_members', 'update', 1);
select pg_temp.ok(
  (select count(*) = 1 from public.portal_member_sync_direct_write_counts
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'direct-write measurement exists before erasure');

select public.erase_member(
  '00000000-0000-4000-8000-00000000e701',
  '00000000-0000-4000-8000-00000000e7aa'
);

select pg_temp.ok(
  (select count(*) = 0 from auth.users
    where id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes the auth identity in the same call');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_journal_entries
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes member journal rows');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_habit_log_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes habit-tick synchronization state');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_checkin_sync_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes check-in synchronization state');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_journey_privacy_states
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes journey synchronization state');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_member_sync_direct_write_counts
    where user_id = '00000000-0000-4000-8000-00000000e701'),
  'erase_member deletes direct-write measurement');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_erasure_cleanups
    where erased_user_id = '00000000-0000-4000-8000-00000000e701'
      and storage_prefix = 'member/00000000-0000-4000-8000-00000000e701'
      and sweep_until > now() + interval '47 hours'),
  'erase_member leaves the minimal media-cleanup receipt');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_erasure_operations
    where operation_id = '00000000-0000-4000-8000-00000000e7aa'
      and erased_user_id = '00000000-0000-4000-8000-00000000e701'
      and status = 'account_deleted'),
  'erase_member leaves the atomic operation receipt');

-- A future member-owned user_id table must fail erasure closed until the
-- boundary is deliberately updated.
create table public.erasure_gap_probe (user_id uuid);
select pg_temp.raises(
  $$select public.erase_member('00000000-0000-4000-8000-00000000e702')$$,
  'erasure_schema_gap',
  'erase_member refuses unknown user_id schema drift');
drop table public.erasure_gap_probe;

select pg_temp.ok(
  (select count(*) = 1 from auth.users
    where id = '00000000-0000-4000-8000-00000000e702'),
  'schema-drift refusal keeps the account intact');

rollback;
do $$ begin raise notice 'erasure_atomic: all assertions passed'; end $$;
