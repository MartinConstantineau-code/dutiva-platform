-- Final-state ADR-0037 inert managed-authority schema tests. Run in the same
-- disposable psql invocation after sentinel_test.sql has applied the complete
-- migration chain and created its Maple fixtures. No execution path is tested
-- or implied here.
\set ON_ERROR_STOP on
reset role;
select pg_temp.as_user('');

-- ── Final privilege boundary ────────────────────────────────────────────────

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public'
  and c.relname in ('sentinel_managed_enrollments','sentinel_managed_grants',
    'sentinel_managed_plans','sentinel_managed_approvals',
    'sentinel_managed_enrollment_revocations','sentinel_managed_grant_revocations',
    'sentinel_managed_approval_withdrawals','sentinel_managed_review_reservations',
    'sentinel_managed_invitations')
  and c.relrowsecurity), 9, 'every managed table enables row security');

select pg_temp.eq((select count(*)::int from pg_class c join pg_namespace n
  on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r'
  and c.relname like 'sentinel_managed%'
  and (has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
       or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'))),
  0, 'managed records have no direct client privileges');

select pg_temp.eq((select string_agg(c.relname, ' ' order by c.relname)
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r' and c.relname like 'sentinel_managed%'
   and has_table_privilege('service_role',c.oid,'INSERT,UPDATE,DELETE')),
  null::text,
  'the broad service role cannot directly fabricate or rewrite managed authority');

select pg_temp.eq(has_table_privilege('service_role','public.sentinel_managed_invitations','SELECT,INSERT'),
  false, 'even invitations are only written through the invitation RPC');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_invite(uuid,uuid)','execute'), true, 'an authenticated admin may request an invitation');
select pg_temp.eq(has_function_privilege('authenticated',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'a client cannot consume its own invitation proof');
select pg_temp.eq(has_function_privilege('service_role',
  'public.sentinel_managed_consume_invite(uuid,uuid,uuid,text,text)','execute'), false,
  'the broad service role cannot consume proof-bearing invitations');
select pg_temp.eq((select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.proname like 'sentinel\_managed\_%' and p.prosecdef
    and has_function_privilege('authenticated',p.oid,'execute')), 0,
  'managed public RPCs are narrow invoker wrappers over private implementations');

-- ── Enrollment invitation and proof-consumption boundary ────────────────────

-- Adam was removed while proving the team lifecycle above. Restore him as an
-- admin fixture so exact grantee/approver separation is tested with a live
-- membership; this is disposable fixture state, not production data.
set role service_role;
insert into public.organization_members (organization_id,user_id,role,invited_by)
values (:'maple',:'adam','admin',:'ada') on conflict (organization_id,user_id) do nothing;

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'), null::jsonb,
  'a foreign person cannot invite a managed device');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'host'), null::jsonb,
  'an ordinary member cannot invite a managed device');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_invite(:'maple',:'dom'), null::jsonb,
  'a domain cannot enroll as a managed host');

select (i->>'invitation') as managed_invitation,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as managed_token_digest
  from (select public.sentinel_managed_invite(:'maple',:'host') i) s \gset

-- The SQL boundary is exercised with the digest a trusted proof service would
-- derive after validating the V2 Ed25519 proof. SQL itself remains unable to
-- validate that signature.
reset role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  repeat('0',64),repeat('a',64)), null::uuid, 'the wrong invitation secret is refused');
select public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',64)) as managed_enrollment \gset
select pg_temp.eq(public.sentinel_managed_consume_invite(:'maple',:'host',:'managed_invitation',
  :'managed_token_digest',repeat('a',64)), null::uuid, 'an invitation cannot be replayed');
select pg_temp.eq((select public_key_hex from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  repeat('a',64), 'the enrollment stores only the public key');
select pg_temp.eq((select key_fingerprint from public.sentinel_managed_enrollments where id=:'managed_enrollment'),
  encode(extensions.digest(decode(repeat('a',64),'hex'),'sha256'),'hex'),
  'the key fingerprint is bound to that public key');

-- ── Authenticated grant, exact plan and approval ────────────────────────────

set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid, 'a foreign caller cannot issue a grant');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid, 'an ordinary member cannot issue a grant');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'mia','host_firewall',1,now()+interval '1 hour'), null::uuid, 'a grant cannot name a non-admin actor');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','arbitrary_shell',1,now()+interval '1 hour'), null::uuid, 'an arbitrary operation cannot be granted');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '25 hours'), null::uuid, 'the provisional 24 hour grant ceiling is enforced');
select public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour') as managed_grant \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select granted_by from public.sentinel_managed_grants where id=:'managed_grant'),
  :'ada'::uuid, 'the grant issuer is the authenticated caller');
set role authenticated;
select pg_temp.as_user(:'ada');

select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  'not-a-digest',now()+interval '20 minutes'), null::uuid, 'a malformed parameters digest is refused');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('e',64),now()+interval '2 hours'), null::uuid, 'a plan cannot outlive its grant');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('e',64),now()+interval '20 minutes'), null::uuid, 'another admin cannot create a plan in the grantee''s name');
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('e',64),now()+interval '20 minutes') as managed_plan \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select actor_id from public.sentinel_managed_plans where id=:'managed_plan'),
  :'ada'::uuid, 'the plan actor is derived from the grant');
select pg_temp.eq((select capability from public.sentinel_managed_plans where id=:'managed_plan'),
  'host_firewall'::text, 'the plan capability is derived from the grant');
set role authenticated;
select pg_temp.as_user(:'ada');

select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',repeat('f',64),
  now()+interval '10 minutes'), null::uuid, 'approval of the wrong parameter digest is refused');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',repeat('e',64),
  now()+interval '10 minutes'), null::uuid, 'an ordinary member cannot approve a managed plan');
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'managed_plan',repeat('e',64),
  now()+interval '10 minutes') as managed_approval \gset
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq((select approved_by from public.sentinel_managed_approvals where id=:'managed_approval'),
  :'adam'::uuid, 'the approver is the authenticated caller');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_approve_plan(:'maple',:'managed_plan',repeat('e',64),
  now()+interval '10 minutes'), null::uuid, 'a plan cannot carry a second approval');

-- A reservation is review evidence only. It is deliberately not execution
-- permission, but revocation and withdrawal must still supersede it.
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',repeat('e',64)),
  'reserved_for_review', 'an exact approved plan can be reserved once for review');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',repeat('e',64)),
  'already_reserved', 'the same plan is not reserved twice');

set role authenticated;
select pg_temp.as_user(:'ada');
select public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('f',64),now()+interval '20 minutes') as withdrawn_plan \gset
select pg_temp.as_user(:'adam');
select public.sentinel_managed_approve_plan(:'maple',:'withdrawn_plan',repeat('f',64),
  now()+interval '10 minutes') as withdrawn_approval \gset
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  true, 'an authenticated admin withdraws an approval');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'maple',:'withdrawn_plan'),
  true, 'approval withdrawal is idempotent');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'withdrawn_plan',:'ada',repeat('f',64)),
  'refused', 'a withdrawn approval cannot be reserved');
select pg_temp.eq((select withdrawn_by from public.sentinel_managed_approval_withdrawals
  where organization_id=:'maple' and plan_id=:'withdrawn_plan'), :'adam'::uuid,
  'the withdrawer is the authenticated caller');

-- Grant and enrollment revocation remain authenticated member acts and close
-- downstream authority without deleting the historical records.
set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  false, 'a foreign caller cannot revoke the grant');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  true, 'an owner revokes the grant');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'maple',:'managed_grant'),
  true, 'grant revocation is idempotent');
select pg_temp.eq(public.sentinel_managed_create_plan(:'maple',:'host',:'managed_enrollment',:'managed_grant',
  repeat('0',64),now()+interval '5 minutes'), null::uuid, 'a revoked grant cannot create another plan');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_managed_reserve_review(:'maple',:'managed_plan',:'ada',repeat('e',64)),
  'refused', 'grant revocation supersedes even an existing review reservation');

set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  false, 'an ordinary member cannot withdraw enrollment');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  true, 'an owner withdraws enrollment');
select pg_temp.eq(public.sentinel_managed_revoke_enrollment(:'maple',:'host',:'managed_enrollment'),
  true, 'enrollment withdrawal is idempotent');
select pg_temp.eq(public.sentinel_managed_issue_grant(:'maple',:'host',:'managed_enrollment',
  :'ada','host_firewall',1,now()+interval '1 hour'), null::uuid,
  'a withdrawn enrollment cannot receive new grants');
reset role;
select pg_temp.as_user('');
