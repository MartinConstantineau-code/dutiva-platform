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
  ('00000000-0000-4000-8000-00000000a001'),
  ('00000000-0000-4000-8000-00000000a002'),
  ('00000000-0000-4000-8000-00000000a003');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000a010','Maple','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000a010','00000000-0000-4000-8000-00000000a001','admin','active'),
  ('00000000-0000-4000-8000-00000000a010','00000000-0000-4000-8000-00000000a002','member','active');
insert into public.candidate_profiles(id,user_id,name,email) values
  ('00000000-0000-4000-8000-00000000a011','00000000-0000-4000-8000-00000000a003','Ada','ada@example.ca');
insert into public.hr_job_postings(id,organization_id,title,department,location,type,description,work_sample_scenario,status)
 values ('00000000-0000-4000-8000-00000000a012','00000000-0000-4000-8000-00000000a010','Baker','Kitchen','Ottawa','Full-time','Bake','','active');
insert into public.candidate_applications(id,candidate_id,job_posting_id,submitted_resume,status)
 values ('00000000-0000-4000-8000-00000000a013','00000000-0000-4000-8000-00000000a011','00000000-0000-4000-8000-00000000a012','Resume','submitted');
select sync_revision as base_rev from public.candidate_applications where id='00000000-0000-4000-8000-00000000a013' \gset

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000a001';

select public.hr_application_status_write(
 '00000000-0000-4000-8000-00000000a101','00000000-0000-4000-8000-00000000a013',:'base_rev'::bigint,'under_review') as first \gset
select (:'first'::jsonb ->> 'revision')::bigint as rev1 \gset
select pg_temp.eq((:'rev1' > :'base_rev')::text, 'true', 'status revision advances');
select pg_temp.eq((select status from public.candidate_applications where id='00000000-0000-4000-8000-00000000a013'), 'under_review', 'status stored');

select public.hr_application_status_write(
 '00000000-0000-4000-8000-00000000a101','00000000-0000-4000-8000-00000000a013',:'base_rev'::bigint,'under_review') as retry \gset
select pg_temp.eq(:'retry'::jsonb ->> 'revision', :'rev1'::text, 'exact retry replays admission');
reset role;
select pg_temp.eq((select count(*)::text from hr_private.hr_row_sync_operations where operation_id='00000000-0000-4000-8000-00000000a101'), '1', 'one durable receipt');
set role authenticated;

select pg_temp.refused(format('select public.hr_application_status_write(''00000000-0000-4000-8000-00000000a101'', ''00000000-0000-4000-8000-00000000a013'', %s, ''interview'')', :'base_rev'), 'key_conflict');
select pg_temp.refused(format('select public.hr_application_status_write(''00000000-0000-4000-8000-00000000a102'', ''00000000-0000-4000-8000-00000000a013'', %s, ''interview'')', :'base_rev'), 'sync_conflict');
select pg_temp.eq((select status from public.candidate_applications where id='00000000-0000-4000-8000-00000000a013'), 'under_review', 'stale write does not overwrite');

select public.hr_application_status_write(
 '00000000-0000-4000-8000-00000000a103','00000000-0000-4000-8000-00000000a013',:'rev1'::bigint,'interview') as second \gset
select pg_temp.eq((select status from public.candidate_applications where id='00000000-0000-4000-8000-00000000a013'), 'interview', 'current write admitted');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000a002', true);
select pg_temp.refused(format('select public.hr_application_status_write(''00000000-0000-4000-8000-00000000a104'', ''00000000-0000-4000-8000-00000000a013'', %s, ''offered'')', :'rev1'), 'access_denied');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000a001', true);
select pg_temp.refused(format('select public.hr_application_status_write(''00000000-0000-4000-8000-00000000a105'', ''00000000-0000-4000-8000-00000000a013'', %s, ''withdrawn'')', :'rev1'), 'bad_sync_write');
select pg_temp.refused('update public.candidate_applications set status = ''offered'' where id = ''00000000-0000-4000-8000-00000000a013''', '42501');
rollback;

select 'hr application status sync passed' as result;
