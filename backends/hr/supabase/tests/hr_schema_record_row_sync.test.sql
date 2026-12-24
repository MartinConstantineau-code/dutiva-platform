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
  ('00000000-0000-4000-8000-00000000a002');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000a010','Schema Records','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000a010','00000000-0000-4000-8000-00000000a001','admin','active'),
  ('00000000-0000-4000-8000-00000000a010','00000000-0000-4000-8000-00000000a002','member','active');
insert into public.employees(id,organization_id,name,jurisdiction,status) values
  ('00000000-0000-4000-8000-00000000a020','00000000-0000-4000-8000-00000000a010','Ada','Ontario','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000a001';

-- Every schema-driven mutable kind inserts through admission and receives a server revision.
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a101','hr_leaves','00000000-0000-4000-8000-00000000a111','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","leave_type":"Parental","is_protected":true,"start_date":"2026-12-01"}'::jsonb) as leave_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a102','hr_onboarding_tasks','00000000-0000-4000-8000-00000000a112','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","title":"Welcome","due_date":"2026-12-20","completed":false}'::jsonb) as onboarding_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a103','hr_performance_reviews','00000000-0000-4000-8000-00000000a113','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","review_date":"2026-12-01","rating":"meets"}'::jsonb) as review_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a104','hr_expiry_records','00000000-0000-4000-8000-00000000a114','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","name":"First aid","kind":"certification","expiry_date":"2027-01-01"}'::jsonb) as expiry_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a105','hr_compensation_records','00000000-0000-4000-8000-00000000a115','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","base_salary":"62400.50","effective_date":"2026-12-01"}'::jsonb) as compensation_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a106','hr_job_postings','00000000-0000-4000-8000-00000000a116','00000000-0000-4000-8000-00000000a010',null,'{"title":"Baker","department":"Operations","location":"Toronto","type":"full_time","status":"draft","description":"Bake bread","responsibilities":["Bake"],"requirements":["Experience"],"benefits":["Benefits"],"work_sample_scenario":"Scenario","salary_min":"50000.00","salary_max":"70000.00","salary_period":"year"}'::jsonb) as posting_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a107','hr_candidates','00000000-0000-4000-8000-00000000a117','00000000-0000-4000-8000-00000000a010',null,'{"name":"Grace","email":"grace@example.test","location":"Toronto","position":"Baker","current_role":"Baker","years_experience":5,"work_authorization":"authorized","status":"application","resume":"Bread"}'::jsonb) as candidate_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a108','hr_wellbeing_initiatives','00000000-0000-4000-8000-00000000a118','00000000-0000-4000-8000-00000000a010',null,'{"name":"EAP","kind":"eap","status":"active"}'::jsonb) as wellbeing_first \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a109','hr_communications','00000000-0000-4000-8000-00000000a119','00000000-0000-4000-8000-00000000a010',null,'{"title":"Policy update","audience":"All","channel":"email","status":"draft"}'::jsonb) as communication_first \gset

select pg_temp.eq((select (sync_revision is not null)::text from public.hr_leaves where id='00000000-0000-4000-8000-00000000a111'),'true','leave revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_onboarding_tasks where id='00000000-0000-4000-8000-00000000a112'),'true','onboarding revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_performance_reviews where id='00000000-0000-4000-8000-00000000a113'),'true','review revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_expiry_records where id='00000000-0000-4000-8000-00000000a114'),'true','expiry revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_compensation_records where id='00000000-0000-4000-8000-00000000a115'),'true','compensation revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_job_postings where id='00000000-0000-4000-8000-00000000a116'),'true','posting revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_candidates where id='00000000-0000-4000-8000-00000000a117'),'true','candidate revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_wellbeing_initiatives where id='00000000-0000-4000-8000-00000000a118'),'true','wellbeing revision assigned');
select pg_temp.eq((select (sync_revision is not null)::text from public.hr_communications where id='00000000-0000-4000-8000-00000000a119'),'true','communication revision assigned');

-- Exact retry, key conflict, base-compared update and stale conflict on a representative shared row.
select (:'leave_first'::jsonb ->> 'revision')::bigint as leave_rev1 \gset
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a101','hr_leaves','00000000-0000-4000-8000-00000000a111','00000000-0000-4000-8000-00000000a010',null,'{"employee_id":"00000000-0000-4000-8000-00000000a020","leave_type":"Parental","is_protected":true,"start_date":"2026-12-01"}'::jsonb) as leave_retry \gset
select pg_temp.eq(:'leave_retry'::jsonb ->> 'revision', :'leave_rev1'::text, 'leave exact retry replays revision');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000a101'', ''hr_leaves'', ''00000000-0000-4000-8000-00000000a111'', ''00000000-0000-4000-8000-00000000a010'', null, ''{"leave_type":"Different"}''::jsonb)', 'key_conflict');
select public.hr_row_sync_write('00000000-0000-4000-8000-00000000a110','hr_leaves','00000000-0000-4000-8000-00000000a111','00000000-0000-4000-8000-00000000a010',:'leave_rev1'::bigint,'{"employee_id":"00000000-0000-4000-8000-00000000a020","leave_type":"Parental","is_protected":true,"start_date":"2026-12-01","expected_return_date":"2027-01-01"}'::jsonb) as leave_update \gset
select (:'leave_update'::jsonb ->> 'revision')::bigint as leave_rev2 \gset
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000a120'', ''hr_leaves'', ''00000000-0000-4000-8000-00000000a111'', ''00000000-0000-4000-8000-00000000a010'', %s, ''{"ended_on":"2026-12-15"}''::jsonb)', :'leave_rev1'), 'sync_conflict');
select pg_temp.eq((select (ended_on is null)::text from public.hr_leaves where id='00000000-0000-4000-8000-00000000a111'), 'true', 'stale leave write does not overwrite');

-- Direct mutation is closed on every covered table.
select pg_temp.refused('insert into public.hr_leaves(organization_id,employee_id,leave_type) values (''00000000-0000-4000-8000-00000000a010'',''00000000-0000-4000-8000-00000000a020'',''x'')', '42501');
select pg_temp.refused('insert into public.hr_onboarding_tasks(organization_id,employee_id,title) values (''00000000-0000-4000-8000-00000000a010'',''00000000-0000-4000-8000-00000000a020'',''x'')', '42501');
select pg_temp.refused('insert into public.hr_performance_reviews(organization_id,employee_id,review_date) values (''00000000-0000-4000-8000-00000000a010'',''00000000-0000-4000-8000-00000000a020'',''2026-12-01'')', '42501');
select pg_temp.refused('insert into public.hr_expiry_records(organization_id,employee_id,kind,name,expiry_date) values (''00000000-0000-4000-8000-00000000a010'',''00000000-0000-4000-8000-00000000a020'',''certification'',''x'',''2027-01-01'')', '42501');
select pg_temp.refused('insert into public.hr_compensation_records(organization_id,employee_id,base_salary) values (''00000000-0000-4000-8000-00000000a010'',''00000000-0000-4000-8000-00000000a020'',1)', '42501');
select pg_temp.refused('insert into public.hr_job_postings(organization_id,title,department,location,type,description,work_sample_scenario) values (''00000000-0000-4000-8000-00000000a010'',''x'',''x'',''x'',''full_time'',''x'',''x'')', '42501');
select pg_temp.refused('insert into public.hr_candidates(organization_id,name,email,location,position,"current_role",years_experience,work_authorization,resume) values (''00000000-0000-4000-8000-00000000a010'',''x'',''x@example.test'',''x'',''x'',''x'',1,''authorized'',''x'')', '42501');
select pg_temp.refused('insert into public.hr_wellbeing_initiatives(organization_id,name) values (''00000000-0000-4000-8000-00000000a010'',''x'')', '42501');
select pg_temp.refused('insert into public.hr_communications(organization_id,title) values (''00000000-0000-4000-8000-00000000a010'',''x'')', '42501');
select pg_temp.refused('update public.hr_leaves set ended_on=''2026-12-15'' where id=''00000000-0000-4000-8000-00000000a111''', '42501');
select pg_temp.refused('delete from public.hr_leaves where id=''00000000-0000-4000-8000-00000000a111''', '42501');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000a121'', ''hr_job_postings'', ''00000000-0000-4000-8000-00000000a122'', ''00000000-0000-4000-8000-00000000a010'', null, ''{"title":"Bad","department":"x","location":"x","type":"full_time","description":"x","work_sample_scenario":"x","slug":"forged"}''::jsonb)', 'bad_sync_write');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000a002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000a123'', ''hr_leaves'', ''00000000-0000-4000-8000-00000000a111'', ''00000000-0000-4000-8000-00000000a010'', %s, ''{"ended_on":"2026-12-15"}''::jsonb)', :'leave_rev2'), 'access_denied');
rollback;

select 'hr schema record row sync passed' as result;
