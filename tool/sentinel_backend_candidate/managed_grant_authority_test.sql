-- Run after the existing Sentinel test suite and prior candidate tests.
\set ON_ERROR_STOP on
reset role;
begin;
\ir ../migrations/0012_managed_protection_foundation.sql
\ir ../migrations/0013_managed_review_reservation.sql
\ir ../migrations/0014_managed_grant_authority.sql

select pg_temp.eq(has_function_privilege('anon',
  'public.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz)','execute'),
  false,'anon cannot issue a grant');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_grants','INSERT'),
  false,'ordinary service role cannot bypass grant RPC');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_grants','INSERT'),
  false,'client cannot directly issue a grant');

set role service_role;
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,key_fingerprint,enrolled_by,expires_at)
values (:'maple',:'host',repeat('a',64),:'ada',now()+interval '2 days')
returning id as authority_enrollment \gset

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'),null::uuid,'foreign caller refused');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'),null::uuid,'member cannot issue grant');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'dom',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'),null::uuid,'wrong asset refused');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'eve','host_firewall',1,now()+interval '1 hour'),null::uuid,'foreign grantee refused');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','arbitrary_shell',1,now()+interval '1 hour'),null::uuid,'unsupported operation refused');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '25 hours'),null::uuid,'excessive grant lifetime refused');

select public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour') as authority_grant \gset
set role service_role;
select pg_temp.eq((select granted_by from public.sentinel_managed_grants where id=:'authority_grant'),
  :'ada'::uuid,'issuer derived from authenticated caller');

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'authority_grant'),
  false,'foreign caller cannot revoke');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'authority_grant'),
  true,'owner revokes grant');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'authority_grant'),
  true,'revocation is idempotent');
set role service_role;
select pg_temp.eq((select count(*)::int from public.sentinel_managed_grant_revocations
  where grant_id=:'authority_grant'),1,'one withdrawal record');
select pg_temp.eq((select revoked_by from public.sentinel_managed_grant_revocations
  where grant_id=:'authority_grant'),:'ada'::uuid,'revoker derived from caller');

insert into public.sentinel_managed_enrollment_revocations
  (organization_id,asset_id,enrollment_id,revoked_by)
values (:'maple',:'host',:'authority_enrollment',:'ada');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'authority_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'),null::uuid,'revoked enrollment refused');
reset role;
rollback;
