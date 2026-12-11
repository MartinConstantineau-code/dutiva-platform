/* Disposable-PostgreSQL regression suite for migration
   0268_hiring_rls_and_membership_expiry.sql. Uses synthetic ids only. */
\set ON_ERROR_STOP on

create schema if not exists auth;
create table if not exists auth.users(id uuid primary key, email text);
create or replace function auth.uid() returns uuid language sql stable as $$
  select case when nullif(current_setting('request.jwt.claims', true), '') is null then null
    else (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid end
$$;

do $$
declare r text;
begin
  foreach r in array array['anon','authenticated','service_role'] loop
    if not exists (select from pg_roles where rolname = r) then
      execute format('create role %I nologin', r);
    end if;
  end loop;
  alter role service_role bypassrls;
end $$;

-- Minimal production-shaped base. The migration under test supplies every
-- policy; these tables carry only the columns those policies/functions use.
create table public.organizations(
  id uuid primary key default gen_random_uuid(),
  name text not null,
  legal_name text,
  created_by uuid,
  created_at timestamptz not null default now(),
  deletion_requested_at timestamptz
);
create table public.organization_members(
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null,
  role text not null,
  status text not null default 'active',
  access_expires_at timestamptz,
  granted_modules text[]
);
create table public.platform_capacity_config(
  id integer primary key check (id = 1),
  capacity_limit integer not null default 100,
  capacity_enforcement_enabled boolean not null default false,
  capacity_mode text not null default 'unlimited'
);
insert into public.platform_capacity_config(id) values (1);
create table public.organization_admission_waitlist(
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  email text,
  requested_name text,
  status text not null default 'waiting',
  source text
);
create table public.organization_admission_log(
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  user_id uuid,
  details jsonb not null default '{}'::jsonb
);

create table public.hr_candidates(id uuid primary key default gen_random_uuid(), organization_id uuid not null);
create table public.hr_evidence_screening(id uuid primary key default gen_random_uuid(), candidate_id uuid not null);
create table public.hr_work_samples(id uuid primary key default gen_random_uuid(), candidate_id uuid not null);
create table public.hr_defense_interviews(id uuid primary key default gen_random_uuid(), candidate_id uuid not null, work_sample_id uuid not null);
create table public.hr_authenticity_scores(id uuid primary key default gen_random_uuid(), candidate_id uuid not null);
create table public.hr_job_postings(id uuid primary key default gen_random_uuid(), organization_id uuid not null);
create table public.candidate_applications(id uuid primary key default gen_random_uuid(), job_posting_id uuid not null, candidate_id uuid not null);
create table public.candidate_profiles(id uuid primary key default gen_random_uuid(), user_id uuid);

-- The invariant the policies are required to use: active, unexpired
-- membership in a non-closing organization; owner and admin administer.
create or replace function public.is_admin(check_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select false
$$;
create or replace function public.organization_is_closing(check_org_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.organizations o where o.id = check_org_id and o.deletion_requested_at is not null)
$$;
create or replace function public.is_org_member(check_org_id uuid, check_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select not public.organization_is_closing(check_org_id) and exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id and om.user_id = check_user_id
      and om.status = 'active'
      and (om.access_expires_at is null or om.access_expires_at > now()))
$$;
create or replace function public.is_org_admin(check_org_id uuid, check_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select not public.organization_is_closing(check_org_id) and exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id and om.user_id = check_user_id
      and om.status = 'active' and om.role in ('owner','admin')
      and (om.access_expires_at is null or om.access_expires_at > now()))
$$;

create or replace function public.org_member_has_module(check_org_id uuid, check_user_id uuid, check_module text)
returns boolean language sql stable security definer set search_path = public as $$
  select not public.organization_is_closing(check_org_id) and exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id and om.user_id = check_user_id
      and om.status = 'active'
      and (om.access_expires_at is null or om.access_expires_at > now())
      and (
        om.role not in ('consultant', 'viewer')
        or om.granted_modules is null
        or cardinality(om.granted_modules) = 0
        or check_module = any (om.granted_modules)
      ))
$$;

alter table public.candidate_profiles enable row level security;
alter table public.candidate_applications enable row level security;
create policy "Candidates can read own profiles"
  on public.candidate_profiles for select to authenticated
  using (user_id = (select auth.uid()));
create policy "Candidates can read own applications"
  on public.candidate_applications for select to authenticated
  using (candidate_id in (select id from public.candidate_profiles where user_id = (select auth.uid())));

-- Production's scoped-access restrictive policies from 0244 exist before
-- 0268. Mirror the two hiring table mappings so the module boundary is
-- exercised rather than assumed.
create policy member_module_scope
  on public.hr_candidates as restrictive for all to authenticated
  using (public.org_member_has_module(organization_id, (select auth.uid()), 'hiring'))
  with check (public.org_member_has_module(organization_id, (select auth.uid()), 'hiring'));
create policy member_module_scope
  on public.hr_job_postings as restrictive for all to authenticated
  using (public.org_member_has_module(organization_id, (select auth.uid()), 'hiring'))
  with check (public.org_member_has_module(organization_id, (select auth.uid()), 'hiring'));

\ir ../migrations/0268_hiring_rls_and_membership_expiry.sql

create or replace function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  execute format('set request.jwt.claims = %L', jsonb_build_object('sub', uid)::text);
end $$;

create or replace function pg_temp.expect_error(stmt text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    return;
  end;
  raise exception 'expected SQL error but statement succeeded: %', stmt;
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'hr_candidates','hr_evidence_screening','hr_work_samples',
    'hr_defense_interviews','hr_authenticity_scores','hr_job_postings'
  ] loop
    assert (select relrowsecurity from pg_class where oid = format('public.%I', t)::regclass),
      format('%s still has row security disabled', t);
  end loop;
end $$;

insert into auth.users(id,email) values
  ('11111111-1111-4111-8111-111111111111','synthetic-admin-a@example.test'),
  ('22222222-2222-4222-8222-222222222222','synthetic-member-a@example.test'),
  ('33333333-3333-4333-8333-333333333333','synthetic-expired-a@example.test'),
  ('44444444-4444-4444-8444-444444444444','synthetic-outsider@example.test'),
  ('55555555-5555-4555-8555-555555555555','synthetic-bootstrap@example.test'),
  ('66666666-6666-4666-8666-666666666666','synthetic-closing@example.test'),
  ('77777777-7777-4777-8777-777777777777','synthetic-scoped-no-hiring@example.test'),
  ('88888888-8888-4888-8888-888888888888','synthetic-scoped-hiring@example.test'),
  ('99999999-9999-4999-8999-999999999999','synthetic-expired-owner@example.test');

insert into public.organizations(id,name) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Synthetic Org A'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Synthetic Org B'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','Synthetic Closing Org'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','Synthetic Expired Owner Org');
update public.organizations set deletion_requested_at = now()
 where id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

insert into public.organization_members(organization_id,user_id,role,access_expires_at,granted_modules) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','admin',null,null),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','hr',null,null),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','hr',now() - interval '1 minute',null),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc','66666666-6666-4666-8666-666666666666','owner',null,null),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','77777777-7777-4777-8777-777777777777','consultant',null,'{finance}'),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','88888888-8888-4888-8888-888888888888','consultant',null,'{hiring}'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd','99999999-9999-4999-8999-999999999999','owner',now() - interval '1 minute',null);

insert into public.hr_candidates(id,organization_id) values
  ('aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.hr_evidence_screening(candidate_id) values
  ('aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.hr_work_samples(id,candidate_id) values
  ('aaaaaaa2-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb2-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.hr_defense_interviews(candidate_id,work_sample_id) values
  ('aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaa2-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbb2-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.hr_authenticity_scores(candidate_id) values
  ('aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.hr_job_postings(id,organization_id) values
  ('aaaaaaa3-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbb3-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.candidate_profiles(id) values
  ('ddddddd1-dddd-4ddd-8ddd-dddddddddddd'),
  ('eeeeeee1-eeee-4eee-8eee-eeeeeeeeeeee');
insert into public.candidate_applications(job_posting_id,candidate_id) values
  ('aaaaaaa3-aaaa-4aaa-8aaa-aaaaaaaaaaaa','ddddddd1-dddd-4ddd-8ddd-dddddddddddd'),
  ('bbbbbbb3-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeee1-eeee-4eee-8eee-eeeeeeeeeeee');

grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on function public.is_org_member(uuid, uuid) to authenticated;
grant execute on function public.is_org_admin(uuid, uuid) to authenticated;
grant execute on function public.org_member_has_module(uuid, uuid, text) to authenticated;

set role authenticated;
select pg_temp.as_user('22222222-2222-4222-8222-222222222222');
do $$
declare n int;
begin
  select count(*) into n from public.hr_candidates;
  assert n = 1, format('org member sees %s candidates, expected 1', n);
  select count(*) into n from public.hr_evidence_screening;
  assert n = 1, format('org member sees %s evidence rows, expected 1', n);
  select count(*) into n from public.hr_job_postings;
  assert n = 1, format('org member sees %s postings, expected 1', n);
  select count(*) into n from public.candidate_applications;
  assert n = 1, format('org member sees %s applications, expected 1', n);
  select count(*) into n from public.candidate_profiles;
  assert n = 1, format('org member sees %s applicant profiles, expected 1', n);
end $$;

select pg_temp.as_user('11111111-1111-4111-8111-111111111111');
insert into public.hr_evidence_screening(candidate_id)
values ('aaaaaaa1-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
select pg_temp.expect_error($q$insert into public.hr_evidence_screening(candidate_id)
values ('bbbbbbb1-bbbb-4bbb-8bbb-bbbbbbbbbbbb')$q$);

select pg_temp.as_user('33333333-3333-4333-8333-333333333333');
do $$
declare n int;
begin
  select count(*) into n from public.hr_candidates;
  assert n = 0, format('expired member sees %s candidates', n);
end $$;

select pg_temp.as_user('44444444-4444-4444-8444-444444444444');
do $$
declare n int;
begin
  select count(*) into n from public.hr_candidates;
  assert n = 0, format('outsider sees %s candidates', n);
  select count(*) into n from public.candidate_profiles;
  assert n = 0, format('outsider sees %s applicant profiles', n);
end $$;

select pg_temp.as_user('77777777-7777-4777-8777-777777777777');
do $$
declare n int;
begin
  select count(*) into n from public.hr_candidates;
  assert n = 0, format('scoped consultant without hiring sees %s candidates', n);
  select count(*) into n from public.hr_job_postings;
  assert n = 0, format('scoped consultant without hiring sees %s postings', n);
  select count(*) into n from public.candidate_applications;
  assert n = 0, format('scoped consultant without hiring sees %s applications', n);
  select count(*) into n from public.candidate_profiles;
  assert n = 0, format('scoped consultant without hiring sees %s applicant profiles', n);
end $$;

select pg_temp.as_user('88888888-8888-4888-8888-888888888888');
do $$
declare n int;
begin
  select count(*) into n from public.hr_candidates;
  assert n = 1, format('scoped hiring consultant sees %s candidates, expected 1', n);
  select count(*) into n from public.candidate_applications;
  assert n = 1, format('scoped hiring consultant sees %s applications, expected 1', n);
end $$;

-- Bootstrap duplicate guards ignore memberships that grant no access: an
-- expired row, and an active row in a closing organization.
select pg_temp.as_user('33333333-3333-4333-8333-333333333333');
do $$
declare created jsonb;
begin
  created := public.create_organization('Synthetic Fresh Org', null);
  assert created ->> 'id' <> 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    'expired duplicate membership blocked organization creation';
end $$;

select pg_temp.as_user('66666666-6666-4666-8666-666666666666');
do $$
declare created jsonb;
begin
  created := public.create_organization('Synthetic Post-closing Org', null);
  assert created ->> 'id' <> 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
    'closing duplicate membership blocked organization creation';
end $$;

select pg_temp.as_user('99999999-9999-4999-8999-999999999999');
do $$
declare r jsonb;
  n int;
begin
  r := public.leave_organization('dddddddd-dddd-4ddd-8ddd-dddddddddddd');
  assert r = '{}'::jsonb, format('expired owner could not leave: %s', r);
  select count(*) into n from public.organization_members
   where organization_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'
     and user_id = '99999999-9999-4999-8999-999999999999';
  assert n = 0, 'expired owner membership row remained after leave';
end $$;

select pg_temp.as_user('22222222-2222-4222-8222-222222222222');
do $$
declare created jsonb;
begin
  created := public.create_organization('Synthetic Duplicate Org', null);
  assert created ->> 'id' = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    'active usable membership did not return the existing organization';
end $$;

reset role;
select 'HIRING RLS AND MEMBERSHIP EXPIRY PASSED' as result;
