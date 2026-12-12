begin;
set local request.jwt.claim.role = 'service_role';

do $$
declare
  v_org uuid := gen_random_uuid();
begin
  insert into public.organizations(id, name) values (v_org, 'Salary checks');

  begin
    insert into public.hr_job_postings(
      organization_id, title, department, location, type, description,
      work_sample_scenario, salary_min
    ) values (
      v_org, 'Role', 'Operations', 'Toronto', 'full_time', 'Description',
      'Scenario', -1
    );
    raise exception 'negative salary_min accepted';
  exception when check_violation then null;
  end;

  begin
    insert into public.hr_job_postings(
      organization_id, title, department, location, type, description,
      work_sample_scenario, salary_min, salary_max
    ) values (
      v_org, 'Role', 'Operations', 'Toronto', 'full_time', 'Description',
      'Scenario', 90000, 80000
    );
    raise exception 'reversed salary range accepted';
  exception when check_violation then null;
  end;

  insert into public.hr_job_postings(
    organization_id, title, department, location, type, description,
    work_sample_scenario, salary_min, salary_max
  ) values (
    v_org, 'Role', 'Operations', 'Toronto', 'full_time', 'Description',
    'Scenario', 80000, 90000
  );
end $$;

select 'job posting salary checks passed' as result;
rollback;
