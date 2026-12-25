-- Synthetic fixtures only. Apply all migrations to a disposable local DB,
-- then psql -v ON_ERROR_STOP=1 -f this file. Never run on production.
begin;
create function pg_temp.eq(got text, want text, label text) returns void language plpgsql as $$
begin if got is distinct from want then raise exception 'FAIL %: got % want %', label, got, want; end if; end $$;
create function pg_temp.refused(q text, want text) returns void language plpgsql as $$
begin
  begin execute q;
  exception when others then
    if sqlerrm = want or sqlstate = want then return; end if;
    raise exception 'FAIL refusal: got % % want %', sqlstate, sqlerrm, want;
  end;
  raise exception 'FAIL refusal ran';
end $$;

insert into auth.users(id) values
  ('00000000-0000-4000-8000-00000000c001'),
  ('00000000-0000-4000-8000-00000000c002');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000c010','Settings Org','pro','active'),
  ('00000000-0000-4000-8000-00000000c011','Other Org','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000c010','00000000-0000-4000-8000-00000000c001','admin','active'),
  ('00000000-0000-4000-8000-00000000c011','00000000-0000-4000-8000-00000000c001','admin','active'),
  ('00000000-0000-4000-8000-00000000c010','00000000-0000-4000-8000-00000000c002','member','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000c001';

select sync_revision as base_revision from public.organizations where id='00000000-0000-4000-8000-00000000c010' \gset
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000c101','organizations','00000000-0000-4000-8000-00000000c010',
  '00000000-0000-4000-8000-00000000c010',:'base_revision'::bigint,
  '{"name":"Settings Org","legal_name":"Settings Org Inc.","website":"https://first.example","industry":"Manufacturing","default_jurisdiction":"Ontario","default_language":"EN","jurisdictions":["Ontario"],"enabled_modules":{"employees":true},"policy_review_days":90,"signing_reminder_days":3}'::jsonb
) as first \gset
select (:'first'::jsonb ->> 'revision')::bigint as rev1 \gset
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000c101','organizations','00000000-0000-4000-8000-00000000c010',
  '00000000-0000-4000-8000-00000000c010',:'base_revision'::bigint,
  '{"name":"Settings Org","legal_name":"Settings Org Inc.","website":"https://first.example","industry":"Manufacturing","default_jurisdiction":"Ontario","default_language":"EN","jurisdictions":["Ontario"],"enabled_modules":{"employees":true},"policy_review_days":90,"signing_reminder_days":3}'::jsonb
) as retry \gset
select pg_temp.eq(:'retry'::jsonb ->> 'revision', :'rev1'::text, 'organization exact retry replays revision');
select pg_temp.eq((select website from public.organizations where id='00000000-0000-4000-8000-00000000c010'),'https://first.example','organization update stored');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c101'', ''organizations'', ''00000000-0000-4000-8000-00000000c010'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"website":"https://different.example"}''::jsonb)', :'base_revision'), 'key_conflict');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c102'', ''organizations'', ''00000000-0000-4000-8000-00000000c010'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"website":"https://stale.example"}''::jsonb)', :'base_revision'), 'sync_conflict');
select pg_temp.eq((select website from public.organizations where id='00000000-0000-4000-8000-00000000c010'),'https://first.example','stale organization write does not overwrite');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c103'', ''organizations'', ''00000000-0000-4000-8000-00000000c012'', ''00000000-0000-4000-8000-00000000c012'', null, ''{"name":"client authored"}''::jsonb)', 'access_denied');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c104'', ''organizations'', ''00000000-0000-4000-8000-00000000c010'', ''00000000-0000-4000-8000-00000000c011'', %s, ''{"website":"https://wrong.example"}''::jsonb)', :'rev1'), 'bad_sync_write');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c105'', ''organizations'', ''00000000-0000-4000-8000-00000000c010'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"plan":"enterprise"}''::jsonb)', :'rev1'), 'bad_sync_write');
select pg_temp.refused('insert into public.organizations(name,created_by) values (''direct'',''00000000-0000-4000-8000-00000000c001'')', '42501');
select pg_temp.refused('update public.organizations set website=''https://direct.example'' where id=''00000000-0000-4000-8000-00000000c010''', '42501');
select pg_temp.refused('delete from public.organizations where id=''00000000-0000-4000-8000-00000000c010''', '42501');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000c002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c106'', ''organizations'', ''00000000-0000-4000-8000-00000000c010'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"website":"https://member.example"}''::jsonb)', :'rev1'), 'access_denied');
rollback;

select 'hr organization row sync passed' as result;
