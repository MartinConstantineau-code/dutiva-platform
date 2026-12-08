-- Run in the SAME psql invocation after the backend's sentinel_test.sql.
-- Copy this file into supabase/tests and the migration into supabase/migrations.
-- Uses its test helpers and existing Maple fixtures. No production database.
\set ON_ERROR_STOP on
reset role;
begin;
\ir ../migrations/0012_managed_protection_foundation.sql

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public'
  and c.relname in ('sentinel_managed_enrollments','sentinel_managed_grants',
    'sentinel_managed_plans','sentinel_managed_approvals',
    'sentinel_managed_enrollment_revocations','sentinel_managed_grant_revocations')
  and c.relrowsecurity), 6, 'all managed tables enable RLS');

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r'
  and c.relname like 'sentinel_managed_%'
  and (has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_table_privilege('service_role',c.oid,'UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))),
  0, 'no direct client privileges or service rewrite privileges');

-- Separate organization to test foreign asset rejection.
insert into public.organizations(name) values ('Managed candidate foreign fixture')
  returning id as managed_other \gset
set role service_role;
insert into public.sentinel_managed_enrollments
  (organization_id, asset_id, key_fingerprint, enrolled_by, expires_at)
values (:'maple', :'host', repeat('a',64), :'ada', now()+interval '1 day')
returning id as managed_enrollment \gset

select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_managed_enrollments (organization_id,asset_id,key_fingerprint,enrolled_by,expires_at)
   values (%L,%L,repeat(''b'',64),%L,now()+interval ''1 day'')',
  :'managed_other', :'host', :'ada'), '23503'), 'refused', 'foreign asset refused');

insert into public.sentinel_managed_grants
  (organization_id,asset_id,enrollment_id,actor_id,granted_by,capability,policy_version,expires_at)
values (:'maple',:'host',:'managed_enrollment',:'ada',:'ada','host_firewall',1,now()+interval '1 hour')
returning id as managed_grant \gset

select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_managed_grants
  (organization_id,asset_id,enrollment_id,actor_id,granted_by,capability,policy_version,expires_at)
  values (%L,%L,%L,%L,%L,''host_firewall'',1,now()+interval ''1 hour'')',
  :'maple', :'dom', :'managed_enrollment', :'ada', :'ada'), '23503'),
  'refused', 'different asset cannot inherit enrollment');

insert into public.sentinel_managed_plans
  (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,policy_version,parameters_digest,expires_at)
values (:'maple',:'host',:'managed_enrollment',:'managed_grant',:'ada','host_firewall',1,repeat('c',64),now()+interval '10 minutes')
returning id as managed_plan \gset

select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_managed_plans
   (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,policy_version,parameters_digest,expires_at)
   values (%L,%L,%L,%L,%L,''disk_encryption'',1,repeat(''c'',64),now()+interval ''10 minutes'')',
  :'maple',:'host',:'managed_enrollment',:'managed_grant',:'ada'), '23503'),
  'refused', 'grant capability cannot be substituted');

insert into public.sentinel_managed_approvals
  (organization_id,asset_id,enrollment_id,plan_id,approved_by,expires_at)
values (:'maple',:'host',:'managed_enrollment',:'managed_plan',:'ada',now()+interval '5 minutes');

select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_managed_approvals
   (organization_id,asset_id,enrollment_id,plan_id,approved_by,expires_at)
   values (%L,%L,%L,%L,%L,now()+interval ''5 minutes'')',
  :'maple',:'host',:'managed_enrollment',:'managed_plan',:'ada'), '23505'),
  'refused', 'one approval record per plan');

insert into public.sentinel_managed_grant_revocations
  (organization_id,asset_id,enrollment_id,grant_id,revoked_by)
values (:'maple',:'host',:'managed_enrollment',:'managed_grant',:'ada');
select pg_temp.eq(pg_temp.refused('delete from public.sentinel_managed_grant_revocations', '42501'),
  'refused', 'ordinary service role cannot delete revocation');

set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.refused('select * from public.sentinel_managed_plans', '42501'),
  'refused', 'even owner cannot directly read private management records');
reset role;
rollback;
