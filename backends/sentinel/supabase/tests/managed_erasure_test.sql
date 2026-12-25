-- Account erasure across the inert managed-authority boundary. Uses its own
-- disposable organization so the main Maple fixtures remain untouched.
\set ON_ERROR_STOP on
reset role;
select pg_temp.as_user('');

\set mg_u1 '00000000-0000-0000-0000-000000000101'
\set mg_u2 '00000000-0000-0000-0000-000000000102'
insert into auth.users(id,email) values
  (:'mg_u1','managed-erasure-one@example.test'),
  (:'mg_u2','managed-erasure-two@example.test');
insert into public.profiles(id) values (:'mg_u1'),(:'mg_u2');
insert into public.organizations(name,created_by)
  values ('Managed erasure fixture',:'mg_u1') returning id as mg_org \gset
insert into public.organization_members(organization_id,user_id,role,invited_by) values
  (:'mg_org',:'mg_u1','owner',:'mg_u1'),
  (:'mg_org',:'mg_u2','owner',:'mg_u1');
insert into public.sentinel_assets(organization_id,kind,identifier,created_by)
  values (:'mg_org','host','198.51.100.88',:'mg_u1') returning id as mg_host \gset

-- u1 issues the invitation; the SQL-side consumption fixture stores only the
-- public key and binds the enrollment to the inviting member.
set role authenticated;
select pg_temp.as_user(:'mg_u1');
select (i->>'invitation') as mg_invitation,
  encode(extensions.digest(convert_to(i->>'token','UTF8'),'sha256'),'hex') as mg_digest
  from (select public.sentinel_managed_invite(:'mg_org',:'mg_host') i) s \gset
reset role;
select pg_temp.as_user('');
select public.sentinel_managed_consume_invite(:'mg_org',:'mg_host',:'mg_invitation',
  :'mg_digest',repeat('ab',1984)) as mg_enrollment \gset

-- Cancellation and rotation invitations carry personnel in both issuer and
-- first-withdrawal fields. Exercise those fields before erasure.
set role authenticated;
select pg_temp.as_user(:'mg_u1');
select (i->>'invitation') as mg_cancel_invitation
  from (select public.sentinel_managed_invite(:'mg_org',:'mg_host') i) s \gset
select pg_temp.eq(public.sentinel_managed_withdraw_invitation(:'mg_org',:'mg_host',:'mg_cancel_invitation'),
  true, 'fixture enrollment invitation cancellation is recorded before erasure');
select (i->>'invitation') as mg_rotation_invitation
  from (select public.sentinel_managed_invite_rotation(:'mg_org',:'mg_host',:'mg_enrollment') i) s \gset
select pg_temp.eq(public.sentinel_managed_withdraw_rotation_invitation(:'mg_org',:'mg_host',:'mg_enrollment',:'mg_rotation_invitation'),
  true, 'fixture rotation invitation cancellation is recorded before erasure');
reset role;
select pg_temp.as_user('');

-- A persistent chain where u1 is the issuer/approver/withdrawer but u2 is
-- the structural grantee and plan actor.
set role authenticated;
select pg_temp.as_user(:'mg_u1');
select public.sentinel_managed_issue_grant(:'mg_org',:'mg_host',:'mg_enrollment',
  :'mg_u2','host_firewall',1,now()+interval '1 hour') as mg_keep_grant \gset
select public.sentinel_managed_issue_grant(:'mg_org',:'mg_host',:'mg_enrollment',
  :'mg_u2','host_firewall',1,now()+interval '1 hour') as mg_revoked_grant \gset
select public.sentinel_managed_issue_grant(:'mg_org',:'mg_host',:'mg_enrollment',
  :'mg_u1','host_firewall',1,now()+interval '1 hour') as mg_erase_grant \gset

with payloads as (
  select pg_temp.managed_firewall_parameters(42001,42002) keep,
    pg_temp.managed_firewall_parameters(42101,42102) erase
)
select keep as mg_keep_parameters_hex,
  encode(extensions.digest(decode(keep,'hex'),'sha256'),'hex') as mg_keep_parameters_digest,
  erase as mg_erase_parameters_hex,
  encode(extensions.digest(decode(erase,'hex'),'sha256'),'hex') as mg_erase_parameters_digest
  from payloads \gset
select pg_temp.as_user(:'mg_u2');
select public.sentinel_managed_create_plan(:'mg_org',:'mg_host',:'mg_enrollment',:'mg_keep_grant',
  :'mg_keep_parameters_hex',:'mg_keep_parameters_digest',now()+interval '20 minutes') as mg_keep_plan \gset
select public.sentinel_managed_approve_plan(:'mg_org',:'mg_keep_plan',:'mg_keep_parameters_digest',
  now()+interval '10 minutes') as mg_keep_approval \gset
-- Command cancellation is personnel-bearing authority evidence. Admit one
-- command through the real inert boundary before approval withdrawal, then
-- cancel it as u1 below.
reset role;
select pg_temp.as_user('');
insert into public.sentinel_managed_signer_keys
  (organization_id,key_id,public_key_hex,key_fingerprint)
values (:'mg_org','erasure-cancel-signer',repeat('cd',1984),
  encode(extensions.digest(decode(repeat('cd',1984),'hex'),'sha256'),'hex'));
select encode(extensions.digest(decode(repeat('cd',1984),'hex'),'sha256'),'hex')
  as mg_cancel_signer_fingerprint \gset
select '00000000-0000-0000-0000-000000000801'::uuid as mg_cancel_command \gset
set role service_role;
select pg_temp.eq(public.sentinel_managed_reserve_review(:'mg_org',:'mg_keep_plan',:'mg_u2',:'mg_keep_parameters_digest'),
  'reserved_for_review', 'fixture command plan is reserved for review');
reset role;
set role sentinel_command_verifier;
select pg_temp.eq(public.sentinel_managed_admit_command(:'mg_org',:'mg_keep_plan',:'mg_cancel_command',
  :'mg_host',:'mg_enrollment',:'mg_u2',:'mg_keep_grant',:'mg_keep_approval',
  'host_firewall',1,:'mg_keep_parameters_digest','erasure-cancel-signer',repeat('f',64),
  repeat('f',64),repeat('f',6746),:'mg_cancel_signer_fingerprint',
  date_trunc('second',now()),date_trunc('second',now())+interval '5 minutes'),
  :'mg_cancel_command'::uuid, 'fixture command is admitted through the inert boundary');
reset role;
set role authenticated;
select pg_temp.as_user(:'mg_u1');
select pg_temp.eq(public.sentinel_managed_withdraw_approval(:'mg_org',:'mg_keep_plan'),
  true, 'fixture withdrawal is recorded before erasure');
select pg_temp.eq(public.sentinel_managed_revoke_grant(:'mg_org',:'mg_revoked_grant'),
  true, 'fixture revocation is recorded before erasure');

-- The already admitted command can still be cancelled after approval
-- withdrawal; cancellation records authority reduction, not device truth.
set role authenticated;
select pg_temp.as_user(:'mg_u1');
select pg_temp.eq(public.sentinel_managed_cancel_command(:'mg_org',:'mg_cancel_command'),
  true, 'fixture command cancellation is recorded before erasure');

select pg_temp.as_user(:'mg_u1');
select public.sentinel_managed_create_plan(:'mg_org',:'mg_host',:'mg_enrollment',:'mg_erase_grant',
  :'mg_erase_parameters_hex',:'mg_erase_parameters_digest',now()+interval '20 minutes') as mg_erase_plan \gset
select public.sentinel_managed_approve_plan(:'mg_org',:'mg_erase_plan',:'mg_erase_parameters_digest',
  now()+interval '10 minutes') as mg_erase_approval \gset

reset role;
select pg_temp.as_user('');
create trigger sentinel_managed_audit_events_test_block
  before insert on public.sentinel_managed_audit_events
  for each row execute function sentinel_private.sentinel_managed_audit_immutable();
set role service_role;
select pg_temp.eq(pg_temp.refused(format(
  'select public.sentinel_delete_account(%L)', :'mg_u1'),
  'managed audit events are immutable'), 'refused',
  'an audit-writer failure refuses account erasure');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from auth.users where id=:'mg_u1'),1,
  'an audit-writer failure rolls back auth identity deletion');
select pg_temp.eq((select enrolled_by from public.sentinel_managed_enrollments where id=:'mg_enrollment'),
  :'mg_u1'::uuid, 'an audit-writer failure rolls back managed-authority pseudonymization');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_grants where id=:'mg_erase_grant'),1,
  'an audit-writer failure rolls back managed-grant deletion');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),0,
  'an audit-writer failure leaves no partial erasure audit row');
drop trigger sentinel_managed_audit_events_test_block on public.sentinel_managed_audit_events;
set role service_role;
select pg_temp.eq(public.sentinel_delete_account(:'mg_u1'), '{}'::jsonb,
  'managed authority does not block verified account erasure');
select pg_temp.eq((select count(*)::int from auth.users where id=:'mg_u1'),0,
  'the managed member''s auth identity is gone');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_grants where id=:'mg_erase_grant'),0,
  'the erased grantee''s grant is deleted');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_plans where id=:'mg_erase_plan'),0,
  'and its inert plan cascades');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_grants where id=:'mg_keep_grant'),1,
  'another member''s grant is preserved');
select pg_temp.eq((select enrolled_by from public.sentinel_managed_enrollments where id=:'mg_enrollment'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the inviter is pseudonymized');
select pg_temp.eq((select granted_by from public.sentinel_managed_grants where id=:'mg_keep_grant'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the grant issuer is pseudonymized');
select pg_temp.eq((select withdrawn_by from public.sentinel_managed_approval_withdrawals
  where organization_id=:'mg_org' and plan_id=:'mg_keep_plan'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the withdrawer is pseudonymized');
select pg_temp.eq((select revoked_by from public.sentinel_managed_grant_revocations
  where organization_id=:'mg_org' and grant_id=:'mg_revoked_grant'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the revoker is pseudonymized');
reset role;
select pg_temp.eq((select count(*)::int from public.sentinel_managed_invitations where issued_by=:'mg_u1'),0,
  'no invitation still names the erased member');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_invitations where withdrawn_by=:'mg_u1'),0,
  'no invitation withdrawal still names the erased member');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_rotation_invitations where issued_by=:'mg_u1'),0,
  'no rotation invitation still names the erased member');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_rotation_invitations where withdrawn_by=:'mg_u1'),0,
  'no rotation invitation withdrawal still names the erased member');
select pg_temp.eq((select issued_by from public.sentinel_managed_rotation_invitations where id=:'mg_rotation_invitation'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the rotation inviter is pseudonymized');
select pg_temp.eq((select withdrawn_by from public.sentinel_managed_rotation_invitations where id=:'mg_rotation_invitation'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the rotation canceller is pseudonymized');
select pg_temp.eq((select cancelled_by from public.sentinel_managed_command_cancellations
  where organization_id=:'mg_org' and command_id=:'mg_cancel_command'),
  '00000000-0000-0000-0000-000000000000'::uuid,'the command canceller is pseudonymized');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_command_cancellations where cancelled_by=:'mg_u1'),0,
  'no command cancellation still names the erased member');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority' and outcome='applied'),1,
  'erasure-triggering managed-authority changes are audited once per tenant');
select pg_temp.eq((select actor_role from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),'service_role',
  'the erasure audit names the service actor class');
select pg_temp.eq((select detail->>'target_organization_id' from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),:'mg_org',
  'the erasure audit names its target organization');
select pg_temp.eq((select (detail->>'deleted_grant_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),1,
  'the erasure audit counts deleted grants');
select pg_temp.eq((select (detail->>'enrollments_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),1,
  'the erasure audit counts pseudonymized enrollments');
select pg_temp.eq((select (detail->>'grants_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),2,
  'the erasure audit counts pseudonymized grant issuers');
select pg_temp.eq((select (detail->>'approval_withdrawals_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),1,
  'the erasure audit counts pseudonymized approval withdrawals');
select pg_temp.eq((select (detail->>'review_reservations_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),0,
  'the erasure audit counts pseudonymized review reservations');
select pg_temp.eq((select (detail->>'invitations_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),2,
  'the erasure audit counts pseudonymized enrollment invitations');
select pg_temp.eq((select (detail->>'rotation_invitations_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),1,
  'the erasure audit counts pseudonymized rotation invitations');
select pg_temp.eq((select (detail->>'command_cancellations_pseudonymized_count')::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'),1,
  'the erasure audit counts pseudonymized command cancellations');
select pg_temp.eq((select count(*)::int from public.sentinel_managed_audit_events
  where organization_id=:'mg_org' and action='erase_managed_authority'
    and (detail::text like '%'||:'mg_u1'||'%' or detail::text like '%'||:'mg_u2'||'%'
      or detail::text like '%'||:'mg_keep_grant'||'%' or detail::text like '%'||:'mg_erase_grant'||'%')),0,
  'erasure audit detail never embeds user or authority-row identifiers');
select pg_temp.eq((select count(*)::int from (
  select enrolled_by as person from public.sentinel_managed_enrollments where organization_id=:'mg_org'
  union select actor_id from public.sentinel_managed_grants where organization_id=:'mg_org'
  union select granted_by from public.sentinel_managed_grants where organization_id=:'mg_org'
  union select actor_id from public.sentinel_managed_plans where organization_id=:'mg_org'
  union select approved_by from public.sentinel_managed_approvals where organization_id=:'mg_org'
  union select revoked_by from public.sentinel_managed_enrollment_revocations where organization_id=:'mg_org'
  union select revoked_by from public.sentinel_managed_grant_revocations where organization_id=:'mg_org'
  union select withdrawn_by from public.sentinel_managed_approval_withdrawals where organization_id=:'mg_org'
  union select actor_id from public.sentinel_managed_review_reservations where organization_id=:'mg_org'
  union select issued_by from public.sentinel_managed_invitations where organization_id=:'mg_org'
  union select withdrawn_by from public.sentinel_managed_invitations where organization_id=:'mg_org'
  union select issued_by from public.sentinel_managed_rotation_invitations where organization_id=:'mg_org'
  union select withdrawn_by from public.sentinel_managed_rotation_invitations where organization_id=:'mg_org'
  union select cancelled_by from public.sentinel_managed_command_cancellations where organization_id=:'mg_org'
) people where person=:'mg_u1'),0,'no managed authority field still names the erased member');
select pg_temp.as_user('');
