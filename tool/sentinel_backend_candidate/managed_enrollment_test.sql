-- Run after earlier candidate tests, same disposable psql session.
\set ON_ERROR_STOP on
reset role;
begin;
\ir ../migrations/0012_managed_protection_foundation.sql
\ir ../migrations/0013_managed_review_reservation.sql
\ir ../migrations/0014_managed_grant_authority.sql
\ir ../migrations/0015_managed_enrollment.sql

select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'),
  false,'client cannot consume invite directly');
select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_enrollments','INSERT'),
  false,'ordinary service cannot insert enrollment directly');
set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'),
  null::jsonb,'foreign invite refused');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'),
  null::jsonb,'member invite refused');
select pg_temp.as_user(:'ada');
-- Capture only digest and invitation id in psql variables.
select (i->>'invitation') as first_invite,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as first_digest
  from (select public.sentinel_managed_invite(:'maple',:'host') i) s \gset
select (i->>'invitation') as second_invite,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as second_digest
  from (select public.sentinel_managed_invite(:'maple',:'host') i) s \gset

-- This simulates the trusted service boundary; SQL does not verify Ed25519.
set role service_role;
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host', :'first_invite',
  :'first_digest',repeat('a',64)),null::uuid,'superseded invite refused');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'second_invite',
  repeat('0',64),repeat('a',64)),null::uuid,'wrong token refused');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'dom',:'second_invite',
  :'second_digest',repeat('a',64)),null::uuid,'wrong asset refused');
select public.sentinel_managed_consume_invite(:'maple',:'host',:'second_invite',
  :'second_digest',repeat('a',64)) as device_enrollment \gset
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'second_invite',
  :'second_digest',repeat('b',64)),null::uuid,'invite replay refused');
set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'device_enrollment'),
  false,'foreign withdrawal refused');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'device_enrollment'),
  true,'owner withdrawal recorded');
set role service_role;
select pg_temp.eq((select count(*)::int from public.sentinel_managed_enrollment_revocations
  where enrollment_id=:'device_enrollment'),1,'one revocation');
reset role;
rollback;
