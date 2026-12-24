/* Disposable-PostgreSQL regression suite for migration
   0265_advisor_agent_proposal_authorization.sql. Uses synthetic ids only. */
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

create table public.organizations(
  id uuid primary key,
  name text not null,
  agent_ceiling jsonb not null default '{}'::jsonb
);
create table public.conversations(id uuid primary key, organization_id uuid);
create table public.organization_members(
  organization_id uuid not null,
  user_id uuid not null,
  role text not null,
  status text not null default 'active',
  granted_modules jsonb,
  access_expires_at timestamptz
);
create table public.compliance_tasks(id uuid primary key, organization_id uuid);
create table public.hr_communications(id uuid primary key, organization_id uuid);
create table public.hr_document_audit_events(id uuid primary key, organization_id uuid);
create or replace function public.is_org_member(check_org_id uuid, check_user_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.organization_members
    where organization_id = check_org_id and user_id = check_user_id and status = 'active')
$$;

\ir ../migrations/0265_advisor_agent_proposal_authorization.sql
\ir ../migrations/0298_advisor_execution_recovery.sql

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

insert into auth.users(id,email) values
  ('11111111-1111-4111-8111-111111111111','synthetic-admin@example.test'),
  ('22222222-2222-4222-8222-222222222222','synthetic-outsider@example.test');
insert into public.organizations(id,name) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Synthetic Org'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Other Synthetic Org');
insert into public.organization_members(organization_id,user_id,role) values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','admin');

set role service_role;
insert into public.advisor_agent_proposals(
  id,organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  '33333333-3333-4333-8333-333333333333',
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"Synthetic task"}',
  repeat('a',64),repeat('b',64)
);

do $$
begin
  assert (select expires_at > now() from public.advisor_agent_proposals where id = '33333333-3333-4333-8333-333333333333'),
    'proposal expiry default missing';
  assert (select status = 'pending' from public.advisor_agent_proposals where id = '33333333-3333-4333-8333-333333333333'),
    'proposal default status wrong';
end $$;

-- The exact pending payload identity is one row. Once consumed, a fresh
-- proposal of the same payload may be filed; the consumed row remains the receipt.
select pg_temp.expect_error($q$insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"Synthetic task"}',repeat('a',64),repeat('b',64)
)$q$);

update public.advisor_agent_proposals
   set status='consumed', consumed_at=now(), consumed_by_user_id='11111111-1111-4111-8111-111111111111'
 where id='33333333-3333-4333-8333-333333333333';
insert into public.advisor_agent_proposals(
  id,organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  '44444444-4444-4444-8444-444444444444',
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"Synthetic task"}',repeat('a',64),repeat('b',64)
);

-- An executing row is a recoverable claim, not a terminal receipt. It must
-- retain its execution start and actor; terminal rows remain consumed/failed.
select pg_temp.expect_error($q$insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision,
  status,consumed_at,consumed_by_user_id
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{}',repeat('9',64),repeat('8',64),
  'executing',now(),'11111111-1111-4111-8111-111111111111'
)$q$);
insert into public.advisor_agent_proposals(
  id,organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision,
  status,consumed_at,consumed_by_user_id,execution_started_at,execution_lease_at
) values (
  '66666666-6666-4666-8666-666666666666',
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"Recovery synthetic"}',repeat('7',64),repeat('6',64),
  'executing',now(),'11111111-1111-4111-8111-111111111111',now(),now()
);
insert into public.advisor_agent_execution_tokens(proposal_id,organization_id,user_id)
values ('66666666-6666-4666-8666-666666666666','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111');

-- Malformed identities are impossible even for the service role.
select pg_temp.expect_error($q$insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{}','not-a-digest',repeat('b',64)
)$q$);

reset role;
grant usage on schema public to authenticated;
grant select on public.organizations to authenticated;
set role authenticated;
select pg_temp.as_user('11111111-1111-4111-8111-111111111111');
do $$
declare n int;
begin
  select count(*) into n from public.advisor_agent_proposals;
  assert n >= 2, 'org member cannot read proposal receipts';
end $$;

select pg_temp.expect_error($q$insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{}',repeat('c',64),repeat('d',64)
)$q$);

select pg_temp.expect_error($q$update public.advisor_agent_proposals
  set payload='{"title":"altered"}'
 where organization_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'$q$);
select pg_temp.expect_error($q$select * from public.advisor_agent_execution_tokens$q$);

select pg_temp.as_user('22222222-2222-4222-8222-222222222222');
do $$
declare n int;
begin
  select count(*) into n from public.advisor_agent_proposals;
  assert n = 0, 'cross-organization proposal row visible';
end $$;

reset role;
grant select, update on public.organizations to service_role;
grant select, insert, update, delete on public.organization_members to service_role;
set role service_role;
-- A ceiling newly lowered to off withdraws only pending rows of that kind.
update public.advisor_agent_proposals set status='pending', consumed_at=null, consumed_by_user_id=null
 where id='44444444-4444-4444-8444-444444444444';
update public.organizations set agent_ceiling='{"record":"off"}'
 where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$
begin
  assert (select status from public.advisor_agent_proposals where id='44444444-4444-4444-8444-444444444444') = 'withdrawn',
    'ceiling-off withdrawal missing';
end $$;

-- Membership revocation withdraws pending proposals filed by that member.
insert into public.advisor_agent_proposals(
  id,organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  '55555555-5555-4555-8555-555555555555',
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"Revocation synthetic"}',repeat('e',64),repeat('f',64)
);
update public.organization_members set status='suspended'
 where organization_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
   and user_id='11111111-1111-4111-8111-111111111111';
do $$
begin
  assert (select status from public.advisor_agent_proposals where id='55555555-5555-4555-8555-555555555555') = 'withdrawn',
    'membership-revocation withdrawal missing';
end $$;

reset role;
do $$
begin
  assert exists (select 1 from pg_attribute where attrelid='public.compliance_tasks'::regclass
    and attname='agent_proposal_id' and not attisdropped), 'task provenance column missing';
  assert exists (select 1 from pg_attribute where attrelid='public.hr_communications'::regclass
    and attname='agent_proposal_id' and not attisdropped), 'communication provenance column missing';
  assert exists (select 1 from pg_attribute where attrelid='public.hr_document_audit_events'::regclass
    and attname='agent_proposal_id' and not attisdropped), 'document audit provenance column missing';
end $$;
select 'ADVISOR PROPOSALS PASSED' as result;
