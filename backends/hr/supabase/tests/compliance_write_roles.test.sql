-- Migration 0274: compliance's collaborative writes are for workspace
-- members, not viewer or consultant seats. Synthetic rows only; run after
-- the full replay.
\set ON_ERROR_STOP on

begin;

insert into auth.users(id, email) values
  ('12121212-1212-4212-8212-121212121212', 'writer@example.test'),
  ('34343434-3434-4344-8434-343434343434', 'viewer@example.test'),
  ('56565656-5656-4566-8566-565656565656', 'consultant@example.test');

insert into public.organizations(id, name, plan, subscription_status)
values ('abababab-abab-4bab-8bab-abababababab', 'Compliance write roles', 'pro', 'active');

insert into public.organization_members(organization_id, user_id, role, status, granted_modules)
values
  ('abababab-abab-4bab-8bab-abababababab', '12121212-1212-4212-8212-121212121212', 'member', 'active', null),
  ('abababab-abab-4bab-8bab-abababababab', '34343434-3434-4344-8434-343434343434', 'viewer', 'active', '{compliance}'),
  ('abababab-abab-4bab-8bab-abababababab', '56565656-5656-4566-8566-565656565656', 'consultant', 'active', '{compliance}');

create or replace function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  execute format('set request.jwt.claims = %L', jsonb_build_object('sub', uid)::text);
end $$;

create or replace function pg_temp.expect_write_error(stmt text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception
    when insufficient_privilege or check_violation or raise_exception then return;
    when others then
      if sqlerrm ilike '%row-level security%' or sqlerrm ilike '%row violates%' then
        return;
      end if;
      raise;
  end;
  raise exception 'write unexpectedly succeeded: %', stmt;
end $$;

set role authenticated;

select pg_temp.as_user('34343434-3434-4344-8434-343434343434');
-- Seed the read fixture as a workspace member first.
select pg_temp.as_user('12121212-1212-4212-8212-121212121212');
insert into public.compliance_tasks(organization_id,title,created_by)
values ('abababab-abab-4bab-8bab-abababababab','Readable task','12121212-1212-4212-8212-121212121212');
select pg_temp.as_user('34343434-3434-4344-8434-343434343434');
do $$
declare n int;
begin
  select count(*) into n from public.compliance_tasks where title = 'Readable task';
  assert n = 1, format('viewer reads %s compliance tasks, expected 1', n);
end $$;
select pg_temp.expect_write_error($q$insert into public.compliance_tasks(organization_id,title) values ('abababab-abab-4bab-8bab-abababababab','Viewer task')$q$);
select pg_temp.expect_write_error($q$insert into public.compliance_findings(organization_id,title) values ('abababab-abab-4bab-8bab-abababababab','Viewer finding')$q$);

select pg_temp.as_user('56565656-5656-4566-8566-565656565656');
select pg_temp.expect_write_error($q$insert into public.compliance_tasks(organization_id,title) values ('abababab-abab-4bab-8bab-abababababab','Consultant task')$q$);
select pg_temp.expect_write_error($q$insert into public.compliance_findings(organization_id,title) values ('abababab-abab-4bab-8bab-abababababab','Consultant finding')$q$);

select pg_temp.as_user('12121212-1212-4212-8212-121212121212');
insert into public.compliance_tasks(organization_id,title)
values ('abababab-abab-4bab-8bab-abababababab','Member task');
insert into public.compliance_findings(organization_id,title)
values ('abababab-abab-4bab-8bab-abababababab','Member finding');

rollback;

select 'compliance write roles passed' as result;
