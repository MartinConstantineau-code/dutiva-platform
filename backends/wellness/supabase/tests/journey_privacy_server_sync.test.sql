-- journey_privacy_server_sync — consent-switch writes admit once, carry
-- server ordering, and a late retry cannot reverse a newer consent choice.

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
  ('00000000-0000-4000-8000-0000000000f1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000f1';

select public.portal_journey_privacy_write(
  '20000000-0000-4000-8000-000000000071', 'mood_chart', false);
select pg_temp.ok(
  (select not journey_mood_chart and journey_sync_revision is not null
      and journey_updated_at is not null
     from public.portal_members
      where user_id = '00000000-0000-4000-8000-0000000000f1'),
  'the first consent admission writes and server-stamps the member row');

select public.portal_journey_privacy_write(
  '20000000-0000-4000-8000-000000000072', 'mood_chart', true);
select public.portal_journey_privacy_write(
  '20000000-0000-4000-8000-000000000071', 'mood_chart', false);
select pg_temp.ok(
  (select journey_mood_chart
     from public.portal_members
      where user_id = '00000000-0000-4000-8000-0000000000f1'),
  'a late exact withdrawal retry does not reverse the later consent choice');
select pg_temp.expect_error(
  $$select public.portal_journey_privacy_write(
      '20000000-0000-4000-8000-000000000071', 'mood_chart', true)$$,
  'key_conflict',
  'an altered consent retry is a key conflict');

select public.portal_journey_privacy_write(
  '20000000-0000-4000-8000-000000000073', 'journal', false);
select public.portal_journey_privacy_write(
  '20000000-0000-4000-8000-000000000074', 'journal', false);
select pg_temp.ok(
  (select count(*) = 2 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000f1'
      and coll = 'portal_members' and row_id = 'journey:journal'),
  'identical admitted states still use distinct durable operation receipts');

select pg_temp.expect_error(
  $$select public.portal_journey_privacy_write(
      '20000000-0000-4000-8000-000000000075', 'square', true)$$,
  'invalid_journey_privacy',
  'an unknown journey part is rejected');

select pg_temp.expect_error(
  $$select public.portal_journey_privacy_write(
      '20000000-0000-4000-8000-000000000076', 'journal', null)$$,
  'invalid_journey_privacy',
  'an unknown consent value is rejected');

update public.portal_members
   set journey_patterns = false
 where user_id = '00000000-0000-4000-8000-0000000000f1';
select pg_temp.ok(
  (select not journey_patterns and journey_sync_revision > 1
      and journey_updated_at > '2000-01-01T00:00:00Z'
     from public.portal_members
      where user_id = '00000000-0000-4000-8000-0000000000f1'),
  'legacy direct writes are server-stamped during client cutover');

rollback;
