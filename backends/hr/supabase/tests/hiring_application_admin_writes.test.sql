-- Employer-side application status writes are owner/admin only and enter
-- through compare-and-write admission; direct table mutation is closed.
begin;
set local request.jwt.claim.role = 'authenticated';

create or replace function pg_temp.refused(stmt text, want text)
returns void language plpgsql as $$
begin
  begin execute stmt;
  exception when others then
    if sqlstate = want or sqlerrm = want then return; end if;
    raise exception 'FAIL refusal: got % % want %', sqlstate, sqlerrm, want;
  end;
  raise exception 'FAIL refusal ran';
end $$;

do $$
declare
  v_admin uuid := 'eeeeeeee-0000-4000-8000-000000000301';
  v_member uuid := 'eeeeeeee-0000-4000-8000-000000000302';
  v_viewer uuid := 'eeeeeeee-0000-4000-8000-000000000303';
  v_candidate_user uuid := 'eeeeeeee-0000-4000-8000-000000000304';
  v_org uuid := 'eeeeeeee-0000-4000-8000-000000000305';
  v_candidate uuid := 'eeeeeeee-0000-4000-8000-000000000306';
  v_posting uuid := 'eeeeeeee-0000-4000-8000-000000000307';
begin
  insert into auth.users(id, email) values
    (v_admin, 'hiring-admin@example.test'),
    (v_member, 'hiring-member@example.test'),
    (v_viewer, 'hiring-viewer@example.test'),
    (v_candidate_user, 'hiring-candidate@example.test');
  insert into public.organizations(id, name, plan, subscription_status)
    values (v_org, 'Hiring Org', 'pro', 'active');
  insert into public.organization_members(organization_id, user_id, role, status) values
    (v_org, v_admin, 'admin', 'active'),
    (v_org, v_member, 'member', 'active'),
    (v_org, v_viewer, 'viewer', 'active');
  insert into public.candidate_profiles(id, user_id, name, email)
    values (v_candidate, v_candidate_user, 'Candidate', 'candidate@example.test');
  insert into public.hr_job_postings(
    id, organization_id, title, department, location, type, description,
    work_sample_scenario, status
  ) values (
    v_posting, v_org, 'Role', 'Operations', 'Toronto', 'full_time', 'Description',
    'Scenario', 'active'
  );
  insert into public.candidate_applications(candidate_id, job_posting_id)
    values (v_candidate, v_posting);
end $$;

set role authenticated;

select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-4000-8000-000000000302', true);
do $$
declare n integer;
begin
  select count(*) into n from public.candidate_applications;
  if n <> 1 then raise exception 'workspace member cannot read the application'; end if;
end $$;
select pg_temp.refused($q$update public.candidate_applications set status = 'interview'$q$, '42501');

select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-4000-8000-000000000303', true);
select pg_temp.refused($q$update public.candidate_applications set status = 'interview'$q$, '42501');

select set_config('request.jwt.claim.sub', 'eeeeeeee-0000-4000-8000-000000000301', true);
select pg_temp.refused($q$update public.candidate_applications set status = 'interview'$q$, '42501');

select sync_revision as base_rev from public.candidate_applications \gset
select public.hr_application_status_write(
  'eeeeeeee-0000-4000-8000-000000000308',
  (select id from public.candidate_applications),
  :'base_rev'::bigint,
  'interview'
) as admitted \gset
do $$
declare n integer;
begin
  select count(*) into n from public.candidate_applications where status = 'interview';
  if n <> 1 then raise exception 'admin admission did not apply'; end if;
end $$;

rollback;

select 'hiring application admin writes passed' as result;
