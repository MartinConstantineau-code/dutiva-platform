-- Same psql session after sentinel_test.sql and managed_protection_test.sql.
-- Both candidate migrations are rolled back at the end.
\set ON_ERROR_STOP on
reset role;
begin;
\ir ../migrations/0012_managed_protection_foundation.sql
\ir ../migrations/0013_managed_review_reservation.sql

select pg_temp.eq(has_function_privilege('anon',
  'public.sentinel_managed_reserve_review(uuid,uuid,uuid,text)','execute'),false,'anon cannot reserve');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_reserve_review(uuid,uuid,uuid,text)','execute'),false,'client cannot reserve');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_review_reservations','INSERT'),
  false,'service cannot bypass reservation function');
select pg_temp.eq(has_table_privilege('authenticated','public.sentinel_managed_approval_withdrawals','SELECT,INSERT'),
  false,'client cannot inspect or append withdrawals');

set role service_role;
insert into public.sentinel_managed_enrollments
  (organization_id,asset_id,key_fingerprint,enrolled_by,expires_at)
values (:'maple',:'host',repeat('d',64),:'ada',now()+interval '1 day')
returning id as review_enrollment \gset
insert into public.sentinel_managed_grants
  (organization_id,asset_id,enrollment_id,actor_id,granted_by,capability,policy_version,expires_at)
values (:'maple',:'host',:'review_enrollment',:'ada',:'ada','host_firewall',1,now()+interval '1 hour')
returning id as review_grant \gset
insert into public.sentinel_managed_plans
  (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,policy_version,parameters_digest,expires_at)
values (:'maple',:'host',:'review_enrollment',:'review_grant',:'ada','host_firewall',1,repeat('e',64),now()+interval '10 minutes')
returning id as review_plan \gset
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'ada',repeat('e',64)),
  'refused','missing approval refused');
insert into public.sentinel_managed_approvals
  (organization_id,asset_id,enrollment_id,plan_id,approved_by,expires_at)
values (:'maple',:'host',:'review_enrollment',:'review_plan',:'ada',now()+interval '5 minutes');
select pg_temp.eq(public.sentinel_managed_reserve_review(gen_random_uuid(),:'review_plan',:'ada',repeat('e',64)),
  'refused','wrong organization refused');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'eve',repeat('e',64)),
  'refused','wrong actor refused');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'ada',repeat('f',64)),
  'refused','wrong digest refused');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'ada',repeat('e',64)),
  'reserved_for_review','exact plan reserved only for review');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'ada',repeat('e',64)),
  'already_reserved','one reservation per plan');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_review_reservations
  where organization_id=:'maple' and plan_id=:'review_plan'),1,'exactly one reservation record');

insert into public.sentinel_managed_approval_withdrawals(organization_id,plan_id,withdrawn_by)
values (:'maple',:'review_plan',:'ada');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'review_plan',:'ada',repeat('e',64)),
  'refused','withdrawal supersedes reservation');
reset role;
rollback;
