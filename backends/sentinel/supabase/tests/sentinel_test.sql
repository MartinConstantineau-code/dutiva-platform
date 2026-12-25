-- Sentinel's migrations against a plain Postgres with Supabase stand-ins: the
-- self-serve door, every role's reach on every table (owner, admin, member,
-- a member of another organization, a person in none), cross-organization
-- isolation, the last owner, the estate's rules (canonical identifiers,
-- verification the server's, probe policy and probing checks admin-only,
-- triage never reaching `resolved`, risk-accepts, the finding history,
-- assessments, attestations, the review queue), and an enumeration of what
-- anon and authenticated can reach.
-- Run: createdb sentinel_test && psql -d sentinel_test -f supabase/tests/sentinel_test.sql
\set ON_ERROR_STOP on
\ir supabase_standin.sql

\ir ../migrations/0001_shared.sql
\ir ../migrations/0002_sentinel.sql
\ir ../migrations/0003_sentinel_self_serve.sql
\ir ../migrations/0004_sentinel_lockdown.sql
\ir ../migrations/0005_sentinel_functions.sql
\ir ../migrations/0006_sentinel_sweep_schedule.sql
\ir ../migrations/0007_organization_agent_ceiling.sql
\ir ../migrations/0008_advisor_function_boundary.sql
\ir ../migrations/0009_sentinel_watch_policy_split.sql
\ir ../migrations/0010_ai_spend_caps.sql
\ir ../migrations/0011_agent_suggestion_authorization.sql
\ir ../migrations/0012_sentinel_audit_hardening.sql
\ir ../migrations/0013_verified_account_erasure.sql
\ir ../migrations/0014_erasure_operation_receipts.sql
\ir ../migrations/0015_managed_protection_foundation.sql
\ir ../migrations/0016_managed_review_reservation.sql
\ir ../migrations/0017_managed_grant_authority.sql
\ir ../migrations/0018_managed_enrollment.sql
\ir ../migrations/0019_managed_plan_approval_authority.sql
\ir ../migrations/0020_managed_erasure.sql
\ir ../migrations/0021_risk_accept_operation_admission.sql
\ir ../migrations/0022_external_processor_routes_off.sql
\ir ../migrations/0023_row_sync_concurrency.sql
\ir ../migrations/0024_managed_command_admission.sql
\ir ../migrations/0025_managed_receipt_device_key.sql
\ir ../migrations/0026_managed_enrollment_verifier.sql
\ir ../migrations/0027_managed_plan_parameters.sql
\ir ../migrations/0028_managed_receipt_verifier.sql
\ir ../migrations/0029_managed_policy_definitions.sql
\ir ../migrations/0030_verifier_rate_limits.sql
\ir ../migrations/0031_enrollment_renewal.sql
\ir ../migrations/0032_enrollment_key_rotation.sql
\ir ../migrations/0033_invitation_cancellation.sql
\ir ../migrations/0034_command_cancellation.sql
\ir ../migrations/0035_dispatch_claims.sql
\ir ../migrations/0036_execution_rechecks.sql
\ir ../migrations/0037_dispatch_work.sql
\ir ../migrations/0038_dispatcher_rate_limits.sql
\ir ../migrations/0039_managed_dispatch_audit.sql
\ir ../migrations/0040_managed_audit_export.sql
\ir ../migrations/0041_managed_grant_audit.sql
\ir ../migrations/0042_managed_approval_audit.sql
\ir ../migrations/0043_managed_plan_creation_audit.sql
\ir ../migrations/0044_managed_plan_exact_retry.sql
\ir ../migrations/0045_managed_review_audit.sql
\ir ../migrations/0046_managed_pause_audit.sql
\ir ../migrations/0047_command_cancellation_audit.sql
\ir ../migrations/0048_receipt_audit.sql
\ir ../migrations/0049_command_admission_audit.sql
\ir ../migrations/0050_invitation_audit.sql
\ir ../migrations/0051_enrollment_consumption_audit.sql
\ir ../migrations/0052_enrollment_renewal_audit.sql
\ir ../migrations/0053_enrollment_rotation_audit.sql
\ir ../migrations/0054_enrollment_withdrawal_audit.sql
\ir ../migrations/0055_erasure_authority_audit.sql
\ir ../migrations/0056_audit_export_rate_limits.sql
\ir ../migrations/0057_internal_role_hardening.sql
\ir ../migrations/0058_audit_export_anchor.sql
\ir ../migrations/0059_managed_asset_offboarding.sql
\ir ../migrations/0060_managed_enrollment_status.sql
\ir ../migrations/0061_managed_status_enrollable.sql
\ir ../migrations/0062_managed_status_offboarded.sql
\ir ../migrations/0063_managed_plan_read_model.sql
\ir ../migrations/0064_managed_review_authenticated.sql
\ir ../migrations/0065_managed_execution_status.sql
\ir ../migrations/0066_enrollment_expiry_verifier.sql
\ir ../migrations/0067_receipt_rotation_exact_retry.sql
\ir ../migrations/0068_loopback_rollback_policy.sql
\ir ../migrations/0069_execution_channel_recheck.sql
\ir ../migrations/0070_enrollment_status_verifier.sql
\ir ../migrations/0071_membership_agent_ceiling.sql
\ir ../migrations/0072_command_signer_hybrid.sql
\ir ../migrations/0073_device_chain_hybrid.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
select pg_temp.eq((select n.nspname from pg_extension e
  join pg_namespace n on n.oid=e.extnamespace
  where e.extname='pgcrypto'), 'extensions',
  'pgcrypto is installed in the extensions schema');
create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', u, false);
end $$;
-- Runs a statement, keeps nothing: `ok` if it touched a row, '-' if row
-- security hid every row or a privilege refused it. Any other error fails
-- the suite.
create function pg_temp.attempt(q text, ok text) returns text language plpgsql as $$
declare n bigint;
begin
  begin
    execute q;
    get diagnostics n = row_count;
    raise exception using errcode = 'P0099', message = n::text;
  exception
    when sqlstate 'P0099' then return case when sqlerrm::bigint > 0 then ok else '-' end;
    when insufficient_privilege then return '-';
  end;
end $$;
-- Expects a statement to fail with this message (a rule's code) or SQLSTATE.
create function pg_temp.refused(q text, want text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlerrm = want or sqlstate = want then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

-- Ordinary post-cutover estate writes go through compare-and-write admission.
-- This helper uses a fresh operation id for a semantic edit; the concurrency
-- regression below uses fixed ids to prove exact retry and stale-base refusal.
create function pg_temp.sync_edit(p_table text, p_row uuid, p_org uuid, p_base bigint, p_body jsonb)
returns jsonb language sql as $$
  select public.sentinel_row_sync_write(gen_random_uuid(), p_table, p_row, p_org, p_base, p_body, false)
$$;

create function pg_temp.sync_refused(p_table text, p_row uuid, p_org uuid, p_base bigint, p_body jsonb, p_deleted boolean, want text)
returns text language plpgsql as $$
begin
  begin
    perform public.sentinel_row_sync_write(gen_random_uuid(), p_table, p_row, p_org, p_base, p_body, p_deleted);
  exception when others then
    if sqlerrm = want or sqlstate = want then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

create function pg_temp.sync_refused_op(p_op uuid, p_table text, p_row uuid, p_org uuid, p_base bigint, p_body jsonb, p_deleted boolean, want text)
returns text language plpgsql as $$
begin
  begin
    perform public.sentinel_row_sync_write(p_op, p_table, p_row, p_org, p_base, p_body, p_deleted);
  exception when others then
    if sqlerrm = want or sqlstate = want then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'ada@maple.ca'),
  ('00000000-0000-0000-0000-000000000002', 'adam@maple.ca'),
  ('00000000-0000-0000-0000-000000000003', 'Mia@Maple.ca'),
  ('00000000-0000-0000-0000-000000000009', 'eve@other.ca'),
  ('00000000-0000-0000-0000-000000000010', 'nobody@nowhere.ca');
\set ada '00000000-0000-0000-0000-000000000001'
\set adam '00000000-0000-0000-0000-000000000002'
\set mia '00000000-0000-0000-0000-000000000003'
\set eve '00000000-0000-0000-0000-000000000009'
\set nob '00000000-0000-0000-0000-000000000010'

-- ── The door ────────────────────────────────────────────────────────────────

set role authenticated;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_create_org('Maple') ->> 'error', 'not_signed_in', 'signed out creates nothing');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_memberships(), '[]'::jsonb, 'a new person belongs nowhere');
select pg_temp.eq(public.sentinel_claim_invitations(), 0, 'nothing to claim');
select pg_temp.eq(public.sentinel_create_org('   ') ->> 'error', 'blank_name', 'blank name refused');
select pg_temp.eq(public.sentinel_create_org(repeat('x', 201)) ->> 'error', 'too_long', 'long name refused');
select public.sentinel_create_org('  Érable & Cie  ') ->> 'id' as maple \gset
select pg_temp.eq((select name from public.organizations where id = :'maple'), 'Érable & Cie'::text, 'name trimmed');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"off","verdict":"suggest"}'::jsonb), true, 'a ceiling names real kinds and levels');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"always"}'::jsonb), false, 'not an unknown level');
select pg_temp.eq(public.agent_ceiling_valid('{"other":"off"}'::jsonb), false, 'nor an unknown kind');
select pg_temp.eq(pg_temp.attempt(format('update public.organizations set agent_ceiling = ''{"record":"off"}''::jsonb where id = %L', :'maple'), 'u'), 'u', 'an owner sets the organization ceiling');
select pg_temp.eq(pg_temp.refused(format('update public.organizations set agent_ceiling = ''{"record":"always"}''::jsonb where id = %L', :'maple'), '23514'), 'refused', 'the row checks it');

select pg_temp.eq((select role from public.organization_members where organization_id = :'maple'), 'owner'::text, 'creator is owner');
select pg_temp.eq((public.sentinel_memberships() -> 0 ->> 'role'), 'owner', 'the door reads the membership');
select pg_temp.eq((public.sentinel_memberships() -> 0 ->> 'scan_max_tier'), '1', 'the scan ceiling starts at fetch');

-- Invitations: never an owner; only admins invite.
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.org_invites (organization_id, email, role, invited_by) values (%L, ''x@maple.ca'', ''owner'', auth.uid())', :'maple'),
  '23514'), 'refused', 'no one is invited as owner');
insert into public.org_invites (organization_id, email, role, invited_by) values (:'maple', 'adam@maple.ca', 'admin', :'ada');
insert into public.org_invites (organization_id, email, role, invited_by) values (:'maple', 'mia@maple.ca', 'member', :'ada');
insert into public.org_invites (organization_id, email, role, invited_by, created_at, expires_at)
  values (:'maple', 'nobody@nowhere.ca', 'member', :'ada', now() - interval '20 days', now() - interval '6 days');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_claim_invitations(), 1, 'adam claims his invitation');
select pg_temp.eq(public.sentinel_claim_invitations(), 0, 'an invitation claims once');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_claim_invitations(), 1, 'the address matches case-blind');
select pg_temp.as_user(:'nob');
select pg_temp.eq(public.sentinel_claim_invitations(), 0, 'an expired invitation claims nothing');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.org_invites (organization_id, email, role, invited_by) values (%L, ''z@maple.ca'', ''member'', auth.uid())', :'maple'),
  'w'), '-', 'a member does not invite');
select pg_temp.as_user(:'eve');
select public.sentinel_create_org('Other') ->> 'id' as other \gset

-- The team: the last owner stays; an admin does not touch an owner.
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_set_role(:'maple', :'ada', 'member') ->> 'error', 'not_allowed', 'an admin does not demote an owner');
select pg_temp.eq(public.sentinel_set_role(:'maple', :'mia', 'owner') ->> 'error', 'not_allowed', 'an admin names no owner');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_set_role(:'maple', :'ada', 'admin') ->> 'error', 'last_owner', 'the last owner stays');
select pg_temp.eq(public.sentinel_leave_org(:'maple') ->> 'error', 'last_owner', 'the last owner cannot leave');
select pg_temp.eq(public.sentinel_set_role(:'maple', :'mia', 'manager') ->> 'error', 'bad_role', 'three roles only');
select pg_temp.eq(public.sentinel_remove_member(:'maple', :'eve') ->> 'error', 'not_found', 'no such member');
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_remove_member(:'maple', :'adam') ->> 'error', 'not_allowed', 'a member manages no one');

-- The team: members see each other's sign-in email; no one else does.
select pg_temp.as_user(:'mia');
select pg_temp.eq((select string_agg(x ->> 'email' || ':' || (x ->> 'role'), ' ')
                     from jsonb_array_elements(public.sentinel_team(:'maple')) x),
  'ada@maple.ca:owner adam@maple.ca:admin mia@maple.ca:member', 'the team, owners first');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_team(:'maple'), '[]'::jsonb, 'a stranger sees no team');

-- Deleting an organization: an owner, by its name.
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_request_deletion(:'maple', 'Érable & Cie') ->> 'error', 'not_allowed', 'an admin does not delete');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_request_deletion(:'maple', 'Maple') ->> 'error', 'name_mismatch', 'the name must be typed');
select pg_temp.eq(public.sentinel_request_deletion(:'maple', 'Érable & Cie'), '{}'::jsonb, 'an owner asks');
select pg_temp.eq((public.sentinel_memberships() -> 0 ->> 'deletion_requested_at') is not null, true, 'the door shows it');
select pg_temp.eq(public.sentinel_cancel_deletion(:'maple'), '{}'::jsonb, 'and takes it back');
select pg_temp.eq(public.sentinel_cancel_deletion(:'maple') ->> 'error', 'not_requested', 'once');

-- ── The estate's rules ──────────────────────────────────────────────────────

-- Canonical identifiers, as the core writes them.
select pg_temp.eq(public.sentinel_identifier_ok('domain', 'maple.ca'), true, 'a domain');
select pg_temp.eq(public.sentinel_identifier_ok('domain', 'Maple.ca'), false, 'a domain is lowercase');
select pg_temp.eq(public.sentinel_identifier_ok('domain', 'maple'), false, 'a domain has a dot');
select pg_temp.eq(public.sentinel_identifier_ok('host', '203.0.113.7'), true, 'an IPv4 host');
select pg_temp.eq(public.sentinel_identifier_ok('host', '2001:db8::7'), true, 'an IPv6 host');
select pg_temp.eq(public.sentinel_identifier_ok('host', '2001:DB8::7'), false, 'an IPv6 host as Postgres writes it');
select pg_temp.eq(public.sentinel_identifier_ok('host', '203.0.113.7/24'), false, 'a host is one address');
select pg_temp.eq(public.sentinel_identifier_ok('service', 'https://app.maple.ca'), true, 'a service origin');
select pg_temp.eq(public.sentinel_identifier_ok('service', 'https://app.maple.ca:8443'), true, 'with a port');
select pg_temp.eq(public.sentinel_identifier_ok('service', 'https://app.maple.ca/login'), false, 'an origin has no path');
select pg_temp.eq(public.sentinel_identifier_ok('repo', 'gitlab.com/maple/site'), true, 'a repo');
select pg_temp.eq(public.sentinel_identifier_ok('repo', 'gitlab.com/maple/../x'), false, 'no dot segments');
select pg_temp.eq(public.sentinel_identifier_ok('device', ' Ada''s laptop'), false, 'a label is trimmed');
select pg_temp.eq(public.sentinel_identifier_ok('email', 'a@maple.ca'), false, 'no personal register in v1');

-- A member registers; the server decides verification.
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier) values (%L, ''domain'', ''Maple.CA'')', :'maple'),
  'bad_identifier'), 'refused', 'a non-canonical identifier is refused');
insert into public.sentinel_assets (organization_id, kind, identifier, created_by)
  values (:'maple', 'domain', 'maple.ca', :'eve') returning id as dom \gset
select pg_temp.eq((select created_by from public.sentinel_assets where id = :'dom'), :'mia'::uuid, 'created_by is the caller');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier) values (%L, ''domain'', ''maple.ca'')', :'maple'),
  '23505'), 'refused', 'an identifier is kept once per organization');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.sentinel_assets set verification = ''verified'' where id = %L', :'dom'), 'u'), '-',
  'a member does not write verification');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_assets set identifier = ''victim.ca'' where id = %L', :'dom'), '42501'),
  'refused', 'an identifier is fixed once written');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, probe_max_tier) values (%L, ''host'', ''203.0.113.7'', 2)', :'maple'),
  'admin_only'), 'refused', 'a member sets no probe policy');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, internal) values (%L, ''host'', ''10.0.0.4'', true)', :'maple'),
  'admin_only'), 'refused', 'a member declares nothing internal');
select pg_temp.as_user(:'adam');
insert into public.sentinel_assets (organization_id, kind, identifier, probe_max_tier, probe_ports)
  values (:'maple', 'host', '203.0.113.7', 2, '{22,443}') returning id as host \gset
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, probe_max_tier, probe_ports) values (%L, ''host'', ''203.0.113.8'', 2, ''{0}'')', :'maple'),
  'bad_port'), 'refused', 'a port is 1–65535');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, internal, probe_max_tier) values (%L, ''host'', ''10.0.0.4'', true, 1)', :'maple'),
  '23514'), 'refused', 'an internal asset is never probed');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.sync_edit('sentinel_assets', :'host', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'host'),
  jsonb_build_object('probe_ports', '{443}'::integer[])) ->> 'result', 'ok', 'member port narrowing is admitted');
select pg_temp.eq((select probe_ports from public.sentinel_assets where id = :'host'), '{443}'::integer[], 'a member narrows the ports');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_assets set probe_ports = ''{22,443}'' where id = %L', :'host'), '42501'),
  'refused', 'a member does not widen them');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_assets set probe_max_tier = 2 where id = %L', :'dom'), '42501'),
  'refused', 'or raise the tier');
select pg_temp.eq(pg_temp.sync_edit('sentinel_assets', :'host', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'host'),
  jsonb_build_object('probe_max_tier', 1)) ->> 'result', 'ok', 'member tier lowering is admitted');
select pg_temp.eq((select probe_max_tier from public.sentinel_assets where id = :'host'), 1::smallint, 'a member lowers the tier');

-- Verification: a challenge minted on the server; only the server verifies.
select pg_temp.eq(public.sentinel_start_verification(:'dom', 'file_challenge') ->> 'error', 'bad_method', 'a domain proves by DNS');
select public.sentinel_start_verification(:'dom', 'dns_txt') as ch \gset
select pg_temp.eq((:'ch'::jsonb ->> 'record_name'), '_sentinel-verify.maple.ca', 'the record to publish');
select pg_temp.eq(length(:'ch'::jsonb ->> 'token'), 40, 'a 160-bit token');
select pg_temp.eq((select verification from public.sentinel_assets where id = :'dom'), 'pending'::text, 'the asset is pending');
select pg_temp.eq(public.sentinel_start_verification(:'host', 'file_challenge') ->> 'file_path',
  '/.well-known/sentinel-verify.txt', 'a host proves by file');
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.sentinel_address_proofs (organization_id, asset_id, address) values (%L, %L, ''203.0.113.7'')', :'maple', :'host'), 'w'),
  '-', 'a member writes no address proof');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.sentinel_verifications set verified_at = now() where asset_id = %L', :'dom'), 'u'),
  '-', 'nor marks a challenge met');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.sentinel_start_verification(:'dom', 'dns_txt') ->> 'error', 'not_found', 'a stranger starts nothing');

-- The server (sentinel-bot, service role) verifies and proves addresses.
reset role;
select pg_temp.as_user('');
update public.sentinel_verifications set verified_at = now() where asset_id = :'dom' and verified_at is null;
update public.sentinel_assets set verification = 'verified', verification_method = 'dns_txt', verified_at = now() where id = :'dom';
update public.sentinel_assets set verification = 'verified', verification_method = 'file_challenge', verified_at = now() where id = :'host';
insert into public.sentinel_address_proofs (organization_id, asset_id, address) values (:'maple', :'host', '203.0.113.7');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_address_proofs (organization_id, asset_id, address, expires_at) values (%L, %L, ''203.0.113.9'', now() + interval ''31 days'')', :'maple', :'host'),
  '23514'), 'refused', 'a proof lasts 30 days at most');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_address_proofs (organization_id, asset_id, address) values (%L, %L, ''203.0.113.0/24'')', :'maple', :'host'),
  '23514'), 'refused', 'a proof is for one address');
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_start_verification(:'dom', 'dns_txt') ->> 'error', 'verified', 'a verified domain stays verified');
select pg_temp.eq(public.sentinel_start_verification(:'host', 'file_challenge') ? 'token', true, 'a host re-proves its addresses');
select pg_temp.eq(pg_temp.sync_edit('sentinel_assets', :'dom', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'dom'),
  jsonb_build_object('note', 'apex')) ->> 'result', 'ok', 'member note edit is admitted');
select pg_temp.eq((select verification from public.sentinel_assets where id = :'dom'), 'verified'::text, 'an edit keeps verification');

-- Checks: a probing one arrives disabled unless an admin enables it.
insert into public.sentinel_checks (organization_id, kind, title, enabled, params)
  values (:'maple', 'dns_record', 'Mail auth', true, '{"assert":"dmarc_present","expected":[]}'::jsonb) returning id as chk \gset
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_checks (organization_id, kind, title, enabled, params) values (%L, ''port_surface'', ''Ports'', true, ''{"allowedPorts":[]}''::jsonb)', :'maple'),
  'admin_only'), 'refused', 'a member enables no probing check');
insert into public.sentinel_checks (organization_id, kind, title, params) values (:'maple', 'port_surface', 'Ports', '{"allowedPorts":[]}'::jsonb) returning id as pchk \gset
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_checks set enabled = true where id = %L', :'pchk'), '42501'),
  'refused', 'nor turns one on');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_checks set kind = ''port_surface'' where id = %L', :'chk'), '42501'),
  'refused', 'a check keeps its kind');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.sentinel_checks set last_evaluated_at = now() where id = %L', :'chk'), 'u'),
  '-', 'the sweep keeps the clock');
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.sync_edit('sentinel_checks', :'pchk', :'maple',
  (select sync_revision from public.sentinel_checks where id = :'pchk'),
  jsonb_build_object('enabled', true)) ->> 'result', 'ok', 'admin probing-check enablement is admitted');
select pg_temp.eq((select enabled from public.sentinel_checks where id = :'pchk'), true, 'an admin enables it');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.sync_edit('sentinel_checks', :'pchk', :'maple',
  (select sync_revision from public.sentinel_checks where id = :'pchk'),
  jsonb_build_object('enabled', false)) ->> 'result', 'ok', 'member probing-check disablement is admitted');
select pg_temp.eq((select enabled from public.sentinel_checks where id = :'pchk'), false, 'anyone turns one off');

-- Findings: the server files; a member triages, never resolves.
reset role;
select pg_temp.as_user('');
insert into public.sentinel_findings (organization_id, asset_id, check_id, kind, severity, signature, dedupe_key, title_en, title_fr)
  values (:'maple', :'dom', :'chk', 'dns_record', 'medium', 'dmarc_missing', 'dns_record:' || :'dom' || ':dmarc_missing',
          'DMARC is missing', 'DMARC est absent') returning id as f1 \gset
insert into public.sentinel_findings (organization_id, asset_id, kind, severity, signature, dedupe_key, title_en, title_fr)
  values (:'maple', :'host', 'port_surface', 'high', 'open:23', 'port_surface:' || :'host' || ':open:23',
          'Port 23 answers', 'Le port 23 répond') returning id as f2 \gset
insert into public.sentinel_findings (organization_id, kind, severity, signature, dedupe_key, title_en, title_fr)
  values (:'maple', 'insight', 'info', 'obs', 'insight:org:obs', 'An observation', 'Une observation') returning id as f3 \gset
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_findings (organization_id, kind, severity, signature, dedupe_key, title_en, title_fr) values (%L, ''insight'', ''info'', ''obs'', ''insight:org:obs'', ''x'', ''x'')', :'maple'),
  '23505'), 'refused', 'one row per dedupe slot');
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.sentinel_findings (organization_id, kind, severity, signature, dedupe_key, title_en, title_fr) values (%L, ''insight'', ''info'', ''s'', ''k'', ''x'', ''x'')', :'maple'), 'w'),
  '-', 'a member files no finding');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_findings set status = ''resolved'' where id = %L', :'f1'), '42501'),
  'refused', 'a member never resolves');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_findings set status = ''reopened'' where id = %L', :'f1'), '42501'),
  'refused', 'nor reopens');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.sentinel_findings set severity = ''info'' where id = %L', :'f1'), 'u'),
  '-', 'nor writes a severity');
select pg_temp.eq(pg_temp.sync_edit('sentinel_findings', :'f1', :'maple',
  (select sync_revision from public.sentinel_findings where id = :'f1'),
  jsonb_build_object('status', 'acknowledged', 'triage_note', 'On it')) ->> 'result', 'ok', 'member triage acknowledgement is admitted');
select pg_temp.eq((select triaged_by from public.sentinel_findings where id = :'f1'), :'mia'::uuid, 'triage is stamped');
select pg_temp.eq(pg_temp.sync_edit('sentinel_findings', :'f1', :'maple',
  (select sync_revision from public.sentinel_findings where id = :'f1'),
  jsonb_build_object('status', 'dismissed', 'triage_note', 'Staging box')) ->> 'result', 'ok', 'member triage dismissal is admitted');
select pg_temp.eq((select dismissed_at is not null from public.sentinel_findings where id = :'f1'), true, 'a dismissal is dated');
select pg_temp.eq((select string_agg(coalesce(from_status, '·') || '>' || to_status || ':' || actor, ' ' order by at, to_status)
                     from public.sentinel_finding_events where finding_id = :'f1'),
  '·>new:sweep new>acknowledged:user acknowledged>dismissed:user', 'every transition is history');
select pg_temp.eq((select note from public.sentinel_finding_events where finding_id = :'f1' and to_status = 'dismissed'),
  'Staging box', 'with the triage note');
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.sentinel_finding_events (organization_id, finding_id, to_status, actor) values (%L, %L, ''resolved'', ''sweep'')', :'maple', :'f1'), 'w'),
  '-', 'no one writes history by hand');
-- The sweep resolves (a passing check); a resolved finding stays out of triage.
reset role;
select pg_temp.as_user('');
update public.sentinel_findings set status = 'resolved', resolved_at = now() where id = :'f1';
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_findings set status = ''acknowledged'' where id = %L', :'f1'), '42501'),
  'refused', 'a resolved finding is the check''s');

-- Risk-accepts: admins, within a year, on an open finding; it dismisses it.
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.sentinel_risk_accepts (organization_id, finding_id, reason, expires_at) values (%L, %L, ''x'', now() + interval ''30 days'')', :'maple', :'f2'), 'w'),
  '-', 'a member accepts no risk');
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_risk_accepts (organization_id, finding_id, reason, expires_at) values (%L, %L, ''x'', now() + interval ''400 days'')', :'maple', :'f2'),
  'bad_expiry'), 'refused', 'a direct legacy risk-accept still lasts a year at most');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_risk_accepts (organization_id, finding_id, reason, expires_at) values (%L, %L, ''x'', now() + interval ''30 days'')', :'maple', :'f1'),
  'resolved'), 'refused', 'nor lands on a resolved finding');
select pg_temp.eq(public.sentinel_admit_risk_accept(
    :'maple', '66666666-6666-4666-8666-666666666660', :'f2', 'x', now() + interval '400 days') ->> 'error',
  'bad_expiry', 'a risk-accept lasts a year at most');
select pg_temp.eq(public.sentinel_admit_risk_accept(
    :'maple', '66666666-6666-4666-8666-666666666661', :'f1', 'x', now() + interval '30 days') ->> 'error',
  'resolved', 'not on a resolved finding');
create temp table risk_admission_input as
select '66666666-6666-4666-8666-666666666662'::uuid as operation_id,
       clock_timestamp() + interval '90 days' as expires_at;
create temp table risk_admission_result as
select public.sentinel_admit_risk_accept(
  :'maple', (select operation_id from risk_admission_input), :'f2',
  'Legacy device, isolated VLAN', (select expires_at from risk_admission_input)) as result;
select pg_temp.eq((select result ->> 'error' from risk_admission_result), null::text,
  'the admission is accepted');
select (result ->> 'risk_accept_id')::uuid as ra from risk_admission_result \gset
select pg_temp.eq((select status || ':' || (risk_accept_id = :'ra')::text from public.sentinel_findings where id = :'f2'),
  'dismissed:true', 'the accept dismisses the finding');
create temp table risk_admission_replay as
select public.sentinel_admit_risk_accept(
  :'maple', (select operation_id from risk_admission_input), :'f2',
  'Legacy device, isolated VLAN', (select expires_at from risk_admission_input)) as result;
select pg_temp.eq((select (result ->> 'replayed')::boolean from risk_admission_replay), true,
  'an exact retry replays without a second mutation');
select pg_temp.eq((select count(*)::int from public.sentinel_risk_accepts where id = :'ra'), 1,
  'and the row exists once');
reset role;
select pg_temp.eq((select count(*)::int from public.sentinel_risk_accept_operations where operation_id = :'ra'), 1,
  'with one durable receipt');
set role authenticated;
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.sentinel_admit_risk_accept(
    :'maple', (select operation_id from risk_admission_input), :'f2',
    'Different words', (select expires_at from risk_admission_input)) ->> 'error',
  'key_conflict', 'the same operation cannot carry different facts');
reset role;
select pg_temp.as_user('');
update public.sentinel_findings set status = 'resolved', resolved_at = now() where id = :'f2';
set role authenticated;
select pg_temp.as_user(:'adam');
create temp table risk_replay_after_resolution as
select public.sentinel_admit_risk_accept(
  :'maple', (select operation_id from risk_admission_input), :'f2',
  'Legacy device, isolated VLAN', (select expires_at from risk_admission_input)) as result;
select pg_temp.eq((select (result ->> 'replayed')::boolean from risk_replay_after_resolution), true,
  'a later resolution does not erase an already admitted operation');
drop table risk_replay_after_resolution;
drop table risk_admission_replay;
drop table risk_admission_result;
drop table risk_admission_input;

-- A pre-RPC client row is receipted too, so an updated client can reconcile
-- its exact retry instead of treating the first write as lost forever.
create temp table legacy_risk_input as
select '66666666-6666-4666-8666-666666666663'::uuid as operation_id,
       clock_timestamp() + interval '30 days' as expires_at;
insert into public.sentinel_risk_accepts (id, organization_id, finding_id, reason, expires_at)
select (select operation_id from legacy_risk_input), :'maple', :'f3',
       'Legacy direct insert', (select expires_at from legacy_risk_input);
create temp table legacy_risk_replay as
select public.sentinel_admit_risk_accept(
  :'maple', (select operation_id from legacy_risk_input), :'f3',
  'Legacy direct insert', (select expires_at from legacy_risk_input)) as result;
select pg_temp.eq((select (result ->> 'replayed')::boolean from legacy_risk_replay), true,
  'a legacy direct insert replays through the admission receipt');
drop table legacy_risk_replay;
drop table legacy_risk_input;
select pg_temp.eq((select note || ':' || actor from public.sentinel_finding_events where finding_id = :'f2' and to_status = 'dismissed'),
  'risk_accepted:user', 'and says so in its history');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_risk_accepts set reason = ''y'' where id = %L', :'ra'), '42501'),
  'refused', 'its reason stands');
update public.sentinel_risk_accepts set revoked_at = now() where id = :'ra';
select pg_temp.eq((select revoked_at is not null from public.sentinel_risk_accepts where id = :'ra'), true, 'an admin revokes it');

-- Control assessments: admins; stamped as a person's; evidence the sweep's.
select id as ctl from public.sentinel_controls where framework = 'cybersecure_ca' and code = 'BC.5' \gset
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.attempt(format(
  'insert into public.sentinel_control_states (organization_id, control_id, status) values (%L, %L, ''met'')', :'maple', :'ctl'), 'w'),
  '-', 'a member assesses no control');
select pg_temp.as_user(:'adam');
insert into public.sentinel_control_states (organization_id, control_id, status, note)
  values (:'maple', :'ctl', 'met', 'MFA everywhere');
select pg_temp.eq((select assessed_by || ':' || (assessor = :'adam')::text from public.sentinel_control_states where control_id = :'ctl'),
  'user:true', 'an assessment is the person''s');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.sentinel_control_states set evidence = ''[{"x":1}]'' where control_id = %L', :'ctl'), 'u'),
  '-', 'evidence is the sweep''s');
select pg_temp.eq((select count(*)::int from public.sentinel_controls where framework = 'cybersecure_ca'), 13, 'thirteen baseline controls');

-- Attestations decay in 90 days.
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_attestations (organization_id, subject, claim, attested_until) values (%L, ''Google Workspace'', ''mfa'', now() + interval ''120 days'')', :'maple'),
  'bad_expiry'), 'refused', 'an attestation lasts 90 days at most');
insert into public.sentinel_attestations (organization_id, subject, claim) values (:'maple', 'Google Workspace', 'mfa');
select pg_temp.eq((select attested_until::date from public.sentinel_attestations where subject = 'Google Workspace'),
  (now() + interval '90 days')::date, 'by default, 90 days');

-- The review queue: the server files; a member dismisses; accepting is sentinel-ai's.
reset role;
select pg_temp.as_user('');
insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, payload, dedupe_key)
  values (:'maple', 'check_add', 'Watch the certificate', 'Surveiller le certificat', '{"kind":"tls_cert"}', 'check_add:tls_cert:' || :'dom')
  returning id as sg \gset
insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, dedupe_key)
  values (:'maple', 'watch_add', 'Watch nginx', 'Surveiller nginx', 'watch_add:product:nginx') returning id as sg2 \gset
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_suggestions set status = ''accepted'' where id = %L', :'sg'), '42501'),
  'refused', 'a member does not accept by hand');
select pg_temp.eq(pg_temp.sync_edit('sentinel_suggestions', :'sg2', :'maple',
  (select sync_revision from public.sentinel_suggestions where id = :'sg2'),
  jsonb_build_object('status', 'dismissed')) ->> 'result', 'ok', 'member suggestion dismissal is admitted');
select pg_temp.eq((select resolved_by from public.sentinel_suggestions where id = :'sg2'), :'mia'::uuid, 'a dismissal is stamped');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_suggestions set status = ''dismissed'' where id = %L', :'sg2'), '42501'),
  'refused', 'once');

-- The audit hardening rules hold server-side, under the caller's own role.
select pg_temp.eq(public.sentinel_identifier_ok('service', 'https://app.maple.ca:443'), false, 'a service writes a default port away');
select pg_temp.eq(public.sentinel_identifier_ok('deploy', 'http://app.maple.ca:8080'), true, 'a non-default port stays');
insert into public.sentinel_assets (organization_id, kind, identifier)
  values (:'maple', 'host', '203.0.113.10') returning id as shape_asset \gset
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, probe_ports) values (%L, ''host'', ''203.0.113.11'', ''{443,22,443}'')', :'maple'),
  'bad_port'), 'refused', 'duplicate or unsorted probe ports are refused');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, tags) values (%L, ''host'', ''203.0.113.12'', ''{Edge,edge}'')', :'maple'),
  'bad_tag'), 'refused', 'non-canonical or duplicate tags are refused');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_assets (organization_id, kind, identifier, stack) values (%L, ''service'', ''https://shape.maple.ca'', ''[{"ecosystem":"npm","name":"x","version":1}]''::jsonb)', :'maple'),
  'bad_stack'), 'refused', 'a malformed dependency is refused');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_checks (organization_id, kind, title, scope) values (%L, ''tls_cert'', ''Bad scope'', ''{"assetIds":["00000000-0000-0000-0000-000000000000"]}''::jsonb)', :'maple'),
  'bad_scope'), 'refused', 'a scope names only assets of the organization');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_checks (organization_id, kind, title, params) values (%L, ''dns_record'', ''Bad params'', ''{"assert":"mx_present","unexpected":true}''::jsonb)', :'maple'),
  'bad_params'), 'refused', 'check parameters keep their exact shape');

-- The member's own: memories and conversations.
insert into public.sentinel_memories (organization_id, user_id, kind, text, source) values (:'maple', :'ada', 'context', 'Port 8443 is the staging box', 'vigil');
select pg_temp.eq((select user_id from public.sentinel_memories), :'mia'::uuid, 'a memory is its writer''s');
select pg_temp.eq((select source from public.sentinel_memories), 'manual'::text, 'a person cannot claim vigil provenance');
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*)::int from public.sentinel_memories), 0, 'an org-mate reads none of it');
reset role;
select pg_temp.as_user('');
insert into public.sentinel_chat_threads (organization_id, user_id, title) values (:'maple', :'ada', 'Ada') returning id as ada_thread \gset
set role authenticated;
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_chat_messages (organization_id, user_id, thread_id, role, content) values (%L, %L, %L, ''user'', ''injected'')', :'maple', :'mia', :'ada_thread'),
  'thread_owner'), 'refused', 'a member cannot write into an org-mate conversation');

-- ── Reach: every role on every table ────────────────────────────────────────

reset role;
select pg_temp.as_user('');
insert into public.sentinel_watch (organization_id, kind, value) values (:'maple', 'product', 'nginx');
select pg_temp.eq(pg_temp.refused(
  'insert into public.sentinel_watch (organization_id, kind, value) values (' || quote_literal(:'maple') || ', ''product'', ''NGINX'')',
  '23505'), 'refused', 'a watch value is unique without regard to case');

-- ── Server-authoritative row synchronization ───────────────────────────────
-- A mutable estate row carries the server revision it was read at. Exact
-- retry replays its receipt; a stale base or direct mutation cannot overwrite
-- a newer server row. The same admission path still runs the estate guards as
-- a member write, even though the private receipt writer is security-definer.
insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, dedupe_key)
  values (:'maple', 'watch_add', 'Watch caddy', 'Surveiller caddy', 'watch_add:product:caddy')
  returning id as sg3, sync_revision as sg3_rev \gset
set role authenticated;
select pg_temp.as_user(:'mia');
insert into public.sentinel_watch (organization_id, kind, value)
  values (:'maple', 'keyword', 'row sync probe')
  returning id as syncw, sync_revision as syncw_rev \gset
select public.sentinel_row_sync_write(
  '00000000-0000-0000-0000-000000000501', 'sentinel_watch', :'syncw', :'maple',
  :'syncw_rev'::bigint, jsonb_build_object('min_severity', 'high'), false) as sync_first \gset
select pg_temp.eq(:'sync_first'::jsonb ->> 'result', 'ok', 'compare-and-write admits a current row');
select public.sentinel_row_sync_write(
  '00000000-0000-0000-0000-000000000501', 'sentinel_watch', :'syncw', :'maple',
  :'syncw_rev'::bigint, jsonb_build_object('min_severity', 'high'), false) as sync_retry \gset
select pg_temp.eq((:'sync_retry'::jsonb ->> 'revision')::bigint,
  (:'sync_first'::jsonb ->> 'revision')::bigint, 'exact retry replays the same revision');
select pg_temp.eq(pg_temp.sync_refused_op('00000000-0000-0000-0000-000000000501',
  'sentinel_watch', :'syncw', :'maple', :'syncw_rev'::bigint,
  jsonb_build_object('min_severity', 'low'), false, 'key_conflict'),
  'refused', 'the same operation id with different facts conflicts');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_row_sync_operations
                    where operation_id = '00000000-0000-0000-0000-000000000501'),
  1, 'one durable receipt serves the retry');
set role authenticated;
select pg_temp.as_user(:'mia');
select sync_revision as syncw_rev2 from public.sentinel_watch where id = :'syncw' \gset
select public.sentinel_row_sync_write(
  '00000000-0000-0000-0000-000000000502', 'sentinel_watch', :'syncw', :'maple',
  :'syncw_rev2'::bigint, jsonb_build_object('min_severity', 'critical'), false) as sync_second \gset
select pg_temp.eq((select min_severity from public.sentinel_watch where id = :'syncw'),
  'critical'::text, 'a correct base advances the row');
select pg_temp.eq(pg_temp.sync_refused('sentinel_watch', :'syncw', :'maple',
  :'syncw_rev'::bigint, jsonb_build_object('min_severity', 'info'), false, 'sync_conflict'),
  'refused', 'a stale base conflicts instead of overwriting');
select pg_temp.eq((select min_severity from public.sentinel_watch where id = :'syncw'),
  'critical'::text, 'the newer server row survives');
select pg_temp.eq(pg_temp.refused(format(
  'update public.sentinel_watch set min_severity = ''info'' where id = %L', :'syncw'), '42501'),
  'refused', 'direct member mutation is closed');
select pg_temp.eq(pg_temp.sync_refused('sentinel_watch', :'syncw', :'maple',
  (select sync_revision from public.sentinel_watch where id = :'syncw'),
  jsonb_build_object('verification', 'verified'), false, 'bad_sync_write'),
  'refused', 'an unknown or server-only field is refused');
select sync_revision as syncw_rev3 from public.sentinel_watch where id = :'syncw' \gset
select public.sentinel_row_sync_write(
  '00000000-0000-0000-0000-000000000504', 'sentinel_watch', :'syncw', :'maple',
  :'syncw_rev3'::bigint, '{}'::jsonb, true) as sync_delete \gset
select pg_temp.eq((select count(*)::int from public.sentinel_watch where id = :'syncw'),
  0, 'compare-and-write deletes the row');
select public.sentinel_row_sync_write(
  '00000000-0000-0000-0000-000000000504', 'sentinel_watch', :'syncw', :'maple',
  :'syncw_rev3'::bigint, '{}'::jsonb, true) as sync_delete_retry \gset
select pg_temp.eq((:'sync_delete_retry'::jsonb ->> 'revision')::bigint,
  (:'sync_delete'::jsonb ->> 'revision')::bigint, 'delete retry replays its receipt');

-- Estate invariants are enforced inside admission, not bypassed by its
-- private security-definer receipt writer.
select pg_temp.eq(pg_temp.sync_refused('sentinel_assets', :'dom', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'dom'),
  jsonb_build_object('verification', 'verified'), false, 'bad_sync_write'),
  'refused', 'admission does not write verification');
select pg_temp.eq(pg_temp.sync_refused('sentinel_assets', :'dom', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'dom'),
  jsonb_build_object('identifier', 'victim.ca'), false, 'identifier_fixed'),
  'refused', 'admission keeps an identifier fixed');
select pg_temp.eq(pg_temp.sync_refused('sentinel_assets', :'host', :'maple',
  (select sync_revision from public.sentinel_assets where id = :'host'),
  jsonb_build_object('probe_ports', '{22,443}'::integer[]), false, 'admin_only'),
  'refused', 'a member does not widen probe ports through admission');
select pg_temp.eq(pg_temp.sync_refused('sentinel_checks', :'chk', :'maple',
  (select sync_revision from public.sentinel_checks where id = :'chk'),
  jsonb_build_object('kind', 'port_surface'), false, 'kind_fixed'),
  'refused', 'admission keeps a check kind fixed');
select pg_temp.eq(pg_temp.sync_refused('sentinel_checks', :'pchk', :'maple',
  (select sync_revision from public.sentinel_checks where id = :'pchk'),
  jsonb_build_object('enabled', true), false, 'admin_only'),
  'refused', 'a member enables no probing check through admission');
select pg_temp.eq(pg_temp.sync_refused('sentinel_findings', :'f3', :'maple',
  (select sync_revision from public.sentinel_findings where id = :'f3'),
  jsonb_build_object('status', 'resolved'), false, 'bad_status'),
  'refused', 'admission never resolves a finding');
select pg_temp.eq(pg_temp.sync_refused('sentinel_findings', :'f3', :'maple',
  (select sync_revision from public.sentinel_findings where id = :'f3'),
  jsonb_build_object('severity', 'info'), false, 'bad_sync_write'),
  'refused', 'admission writes no finding severity');
select pg_temp.eq(pg_temp.sync_refused('sentinel_control_states', :'ctl', :'maple',
  (select sync_revision from public.sentinel_control_states where control_id = :'ctl'),
  jsonb_build_object('note', 'member override'), false, 'access_denied'),
  'refused', 'a member assesses no control through admission');
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.sync_edit('sentinel_control_states', :'ctl', :'maple',
  (select sync_revision from public.sentinel_control_states where control_id = :'ctl'),
  jsonb_build_object('note', 'MFA everywhere, reviewed')) ->> 'result', 'ok', 'an admin assessment is admitted');
select pg_temp.eq((select assessor = :'adam' from public.sentinel_control_states where control_id = :'ctl'),
  true, 'the assessment remains person-stamped');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.sync_refused('sentinel_suggestions', :'sg3', :'maple',
  :'sg3_rev'::bigint, jsonb_build_object('status', 'accepted'), false, 'bad_status'),
  'refused', 'a member accepts no suggestion through admission');
select pg_temp.eq(pg_temp.sync_edit('sentinel_suggestions', :'sg3', :'maple',
  :'sg3_rev'::bigint, jsonb_build_object('status', 'dismissed')) ->> 'result', 'ok', 'a member dismisses it');
select pg_temp.eq(pg_temp.sync_refused('sentinel_suggestions', :'sg3', :'maple',
  (select sync_revision from public.sentinel_suggestions where id = :'sg3'),
  jsonb_build_object('status', 'dismissed'), false, 'bad_status'),
  'refused', 'and never dismisses it twice');

-- Insert admission uses the same RPC and applies each table's defaults and
-- guards; the client never has to invent server fields for a new row.
select public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_assets',
  '00000000-0000-0000-0000-000000000601', :'maple', null,
  jsonb_build_object('kind', 'host', 'identifier', '198.51.100.21'), false) as sync_insert_asset \gset
select pg_temp.eq(:'sync_insert_asset'::jsonb ->> 'result', 'ok', 'asset insert is admitted');
select pg_temp.eq((select verification || ':' || (created_by = :'mia')::text from public.sentinel_assets
                    where id = '00000000-0000-0000-0000-000000000601'),
  'unverified:true', 'its server fields and writer are correct');
select public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_checks',
  '00000000-0000-0000-0000-000000000602', :'maple', null,
  jsonb_build_object('kind', 'dns_record', 'title', 'Inserted check'), false) as sync_insert_check \gset
select pg_temp.eq(:'sync_insert_check'::jsonb ->> 'result', 'ok', 'check insert is admitted');
select public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_attestations',
  '00000000-0000-0000-0000-000000000603', :'maple', null,
  jsonb_build_object('subject', 'Inserted provider', 'claim', 'backup_tested'), false) as sync_insert_att \gset
select pg_temp.eq(:'sync_insert_att'::jsonb ->> 'result', 'ok', 'attestation insert is admitted');
select public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_memories',
  '00000000-0000-0000-0000-000000000604', :'maple', null,
  jsonb_build_object('kind', 'context', 'text', 'Inserted memory'), false) as sync_insert_mem \gset
select pg_temp.eq(:'sync_insert_mem'::jsonb ->> 'result', 'ok', 'memory insert is admitted');
select pg_temp.eq((select user_id from public.sentinel_memories where id = '00000000-0000-0000-0000-000000000604'),
  :'mia'::uuid, 'memory ownership is server-written');
select pg_temp.as_user(:'adam');
select id as ctl_sync from public.sentinel_controls where framework = 'cybersecure_ca' and code = 'BC.8' \gset
select public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_control_states',
  :'ctl_sync', :'maple', null,
  jsonb_build_object('status', 'gap', 'note', 'Inserted assessment'), false) as sync_insert_state \gset
select pg_temp.eq(:'sync_insert_state'::jsonb ->> 'result', 'ok', 'control-state insert is admitted');
select pg_temp.eq((select status || ':' || (assessor = :'adam')::text from public.sentinel_control_states
                    where organization_id = :'maple' and control_id = :'ctl_sync'),
  'gap:true', 'its key and person stamp are correct');
select pg_temp.eq(public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_assets',
  '00000000-0000-0000-0000-000000000601', :'maple',
  (:'sync_insert_asset'::jsonb ->> 'revision')::bigint, '{}'::jsonb, true) ->> 'result',
  'ok', 'the insert-fixture asset leaves again');
select pg_temp.as_user(:'mia');

-- Deletion keeps its table-specific authority; memories stay member-owned.
select pg_temp.as_user(:'adam');
insert into public.sentinel_assets (organization_id, kind, identifier)
  values (:'maple', 'host', '198.51.100.20')
  returning id as syncasset, sync_revision as syncasset_rev \gset
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.sync_refused('sentinel_assets', :'syncasset', :'maple',
  :'syncasset_rev'::bigint, '{}'::jsonb, true, 'access_denied'),
  'refused', 'a member deletes no asset');
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.sync_edit('sentinel_assets', :'syncasset', :'maple',
  :'syncasset_rev'::bigint, jsonb_build_object('note', 'admin note')) ->> 'result', 'ok', 'an admin asset edit is admitted');
select sync_revision as syncasset_rev2 from public.sentinel_assets where id = :'syncasset' \gset
select pg_temp.eq(public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_assets', :'syncasset', :'maple',
  :'syncasset_rev2'::bigint, '{}'::jsonb, true) ->> 'result', 'ok', 'an admin deletes the asset');
select pg_temp.eq((select count(*)::int from public.sentinel_assets where id = :'syncasset'),
  0, 'and it is gone');
select pg_temp.as_user(:'mia');
insert into public.sentinel_memories (organization_id, user_id, kind, text)
  values (:'maple', :'mia', 'context', 'Mia row-sync memory')
  returning id as syncmem, sync_revision as syncmem_rev \gset
select pg_temp.eq(pg_temp.sync_edit('sentinel_memories', :'syncmem', :'maple',
  :'syncmem_rev'::bigint, jsonb_build_object('text', 'Mia row-sync memory, updated')) ->> 'result', 'ok', 'the writer updates her memory');
select sync_revision as syncmem_rev2 from public.sentinel_memories where id = :'syncmem' \gset
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.sync_refused('sentinel_memories', :'syncmem', :'maple',
  :'syncmem_rev2'::bigint,
  jsonb_build_object('text', 'not mine'), false, 'access_denied'),
  'refused', 'an org-mate does not rewrite it');
select pg_temp.as_user(:'eve');
select pg_temp.eq(pg_temp.sync_refused('sentinel_memories', :'syncmem', :'maple',
  :'syncmem_rev2'::bigint,
  jsonb_build_object('text', 'cross tenant'), false, 'access_denied'),
  'refused', 'a stranger does not write through admission');
select pg_temp.as_user(:'mia');
insert into public.sentinel_attestations (organization_id, subject, claim)
  values (:'maple', 'Row sync provider', 'backup_tested')
  returning id as syncatt, sync_revision as syncatt_rev \gset
select pg_temp.eq(public.sentinel_row_sync_write(gen_random_uuid(), 'sentinel_attestations', :'syncatt', :'maple',
  :'syncatt_rev'::bigint, '{}'::jsonb, true) ->> 'result', 'ok', 'the maker deletes her attestation');
select pg_temp.eq((select count(*)::int from public.sentinel_attestations where id = :'syncatt'),
  0, 'and it is gone');
reset role;
select pg_temp.as_user('');
insert into public.sentinel_posture_marks (organization_id, mark_date, score, band) values (:'maple', current_date, 80, 'guarded');
insert into public.sentinel_sweep_runs (organization_id) values (:'maple');
insert into public.sentinel_sweep_runs (organization_id, summary) values (null, 'sweep — nothing due');
insert into public.sentinel_probe_runs (organization_id, asset_id, tier, target, actor, status, reason)
  values (:'maple', :'dom', 2, 'maple.ca', 'sweep', 'refused', 'no_proof');
insert into public.sentinel_imports (organization_id, format, status) values (:'maple', 'nmap_xml', 'ok');
insert into public.sentinel_intel (source, external_id, kind, title_en, title_fr) values ('kev', 'CVE-2026-0001', 'kev', 'x', 'x');
insert into public.sentinel_chat_threads (organization_id, user_id, title) values (:'maple', :'ada', 'Mine');

-- read, write (insert), update, delete, as `rwud` with '-' for each refused.
create function pg_temp.reach(p_org uuid, p_dom uuid, p_f uuid, p_ctl uuid) returns text language plpgsql as $$
declare
  r record;
  n bigint;
  c text;
  v_out text := '';
begin
  for r in select * from (values
      (1, 'assets', 'sentinel_assets', 'note',
       format('insert into public.sentinel_assets (organization_id, kind, identifier) values (%L, ''domain'', ''probe.maple.ca'')', p_org)),
      (2, 'checks', 'sentinel_checks', 'title',
       format('insert into public.sentinel_checks (organization_id, kind, title) values (%L, ''tls_cert'', ''Probe'')', p_org)),
      (3, 'findings', 'sentinel_findings', 'triage_note',
       format('insert into public.sentinel_findings (organization_id, kind, severity, signature, dedupe_key, title_en, title_fr) values (%L, ''insight'', ''info'', ''p'', ''p'', ''p'', ''p'')', p_org)),
      (4, 'events', 'sentinel_finding_events', 'note',
       format('insert into public.sentinel_finding_events (organization_id, finding_id, to_status, actor) values (%L, %L, ''new'', ''sweep'')', p_org, p_f)),
      (5, 'accepts', 'sentinel_risk_accepts', 'revoked_at',
       format('insert into public.sentinel_risk_accepts (organization_id, finding_id, reason, expires_at) values (%L, %L, ''p'', now() + interval ''9 days'')', p_org, p_f)),
      (6, 'watch', 'sentinel_watch', 'value',
       format('insert into public.sentinel_watch (organization_id, kind, value) values (%L, ''vendor'', ''Probe'')', p_org)),
      (7, 'states', 'sentinel_control_states', 'note',
       format('insert into public.sentinel_control_states (organization_id, control_id, status) values (%L, %L, ''gap'')', p_org, p_ctl)),
      (8, 'attest', 'sentinel_attestations', 'note',
       format('insert into public.sentinel_attestations (organization_id, subject, claim) values (%L, ''Probe'', ''firewall'')', p_org)),
      (9, 'verif', 'sentinel_verifications', 'last_result',
       format('insert into public.sentinel_verifications (organization_id, asset_id, method, token) values (%L, %L, ''dns_txt'', repeat(''a'', 40))', p_org, p_dom)),
      (10, 'proofs', 'sentinel_address_proofs', 'expires_at',
       format('insert into public.sentinel_address_proofs (organization_id, asset_id, address) values (%L, %L, ''198.51.100.1'')', p_org, p_dom)),
      (11, 'marks', 'sentinel_posture_marks', 'score',
       format('insert into public.sentinel_posture_marks (organization_id, mark_date, score, band) values (%L, current_date - 1, 1, ''critical'')', p_org)),
      (12, 'runs', 'sentinel_sweep_runs', 'summary',
       format('insert into public.sentinel_sweep_runs (organization_id) values (%L)', p_org)),
      (13, 'probes', 'sentinel_probe_runs', 'detail',
       format('insert into public.sentinel_probe_runs (organization_id, asset_id, tier, target, actor, status) values (%L, %L, 1, ''maple.ca'', ''user'', ''ok'')', p_org, p_dom)),
      (14, 'imports', 'sentinel_imports', 'file_name',
       format('insert into public.sentinel_imports (organization_id, format, status) values (%L, ''nmap_xml'', ''ok'')', p_org)),
      (15, 'suggest', 'sentinel_suggestions', 'status',
       format('insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, dedupe_key) values (%L, ''memory'', ''p'', ''p'', ''p'')', p_org)),
      (16, 'org', 'organizations', 'name',
       'insert into public.organizations (name) values (''Probe'')'),
      (17, 'members', 'organization_members', 'role',
       format('insert into public.organization_members (organization_id, user_id) values (%L, %L)', p_org, '00000000-0000-0000-0000-000000000010')),
      (18, 'invites', 'org_invites', 'email',
       format('insert into public.org_invites (organization_id, email, invited_by) values (%L, ''probe@maple.ca'', auth.uid())', p_org))
    ) t(o, label, tbl, col, ins) order by o
  loop
    if r.tbl = 'organizations' then
      execute format('select count(*) from public.organizations where id = %L', p_org) into n;
    else
      execute format('select count(*) from public.%I where organization_id = %L', r.tbl, p_org) into n;
    end if;
    c := case when n > 0 then 'r' else '-' end;
    c := c || pg_temp.attempt(r.ins, 'w');
    -- A suggestion's one member write is a dismissal; the rest set a column to itself.
    if r.tbl = 'sentinel_suggestions' then
      c := c || pg_temp.attempt(format('update public.sentinel_suggestions set status = ''dismissed'' where organization_id = %L and status = ''pending''', p_org), 'u');
    elsif r.tbl = 'organizations' then
      c := c || pg_temp.attempt(format('update public.organizations set name = name where id = %L', p_org), 'u');
    else
      c := c || pg_temp.attempt(format('update public.%I set %I = %I where organization_id = %L', r.tbl, r.col, r.col, p_org), 'u');
    end if;
    if r.tbl = 'organizations' then
      c := c || pg_temp.attempt(format('delete from public.organizations where id = %L', p_org), 'd');
    else
      c := c || pg_temp.attempt(format('delete from public.%I where organization_id = %L', r.tbl, p_org), 'd');
    end if;
    v_out := v_out || case when v_out = '' then '' else ' ' end || r.label || ':' || c;
  end loop;
  return v_out;
end $$;

-- An open finding and an unassessed control to aim the writes at.
select id as ctl2 from public.sentinel_controls where framework = 'cybersecure_ca' and code = 'BC.9' \gset
set role authenticated;

select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.reach(:'maple', :'dom', :'f3', :'ctl2'),
  'assets:rw-- checks:rw-- findings:r--- events:r--- accepts:rwu- watch:rw-- states:rw-- attest:rw-- verif:r--- proofs:r--- marks:r--- runs:r--- probes:r--- imports:r--- suggest:r--- org:r-u- members:r--- invites:rw-d',
  'an owner''s reach');
select pg_temp.as_user(:'adam');
select pg_temp.eq(pg_temp.reach(:'maple', :'dom', :'f3', :'ctl2'),
  'assets:rw-- checks:rw-- findings:r--- events:r--- accepts:rwu- watch:rw-- states:rw-- attest:rw-- verif:r--- proofs:r--- marks:r--- runs:r--- probes:r--- imports:r--- suggest:r--- org:r-u- members:r--- invites:rw-d',
  'an admin''s reach');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.reach(:'maple', :'dom', :'f3', :'ctl2'),
  'assets:rw-- checks:rw-- findings:r--- events:r--- accepts:r--- watch:rw-- states:r--- attest:rw-- verif:r--- proofs:r--- marks:r--- runs:r--- probes:r--- imports:r--- suggest:r--- org:r--- members:r--- invites:----',
  'a member''s reach');
select pg_temp.as_user(:'eve');
select pg_temp.eq(pg_temp.reach(:'maple', :'dom', :'f3', :'ctl2'),
  'assets:---- checks:---- findings:---- events:---- accepts:---- watch:---- states:---- attest:---- verif:---- proofs:---- marks:---- runs:---- probes:---- imports:---- suggest:---- org:---- members:---- invites:----',
  'another organization''s owner reaches nothing');
select pg_temp.as_user(:'nob');
select pg_temp.eq(pg_temp.reach(:'maple', :'dom', :'f3', :'ctl2'),
  'assets:---- checks:---- findings:---- events:---- accepts:---- watch:---- states:---- attest:---- verif:---- proofs:---- marks:---- runs:---- probes:---- imports:---- suggest:---- org:---- members:---- invites:----',
  'a person in no organization reaches nothing');

-- The shared tables: anyone in an organization reads; no one writes.
select pg_temp.as_user(:'eve');
select pg_temp.eq((select count(*)::int > 0 from public.sentinel_intel), true, 'any member reads the feed');
select pg_temp.eq((select count(*)::int from public.sentinel_controls), 17, 'and the catalogue');
select pg_temp.eq(pg_temp.attempt('update public.sentinel_intel set exploited = exploited', 'u'), '-', 'no member writes the feed');
select pg_temp.eq(pg_temp.attempt('delete from public.sentinel_controls', 'd'), '-', 'nor the catalogue');
select pg_temp.as_user(:'nob');
select pg_temp.eq((select count(*)::int from public.sentinel_intel), 0, 'a person in none reads no feed');
select pg_temp.eq((select count(*)::int from public.sentinel_sweep_runs), 0, 'nor any run');
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*)::int from public.sentinel_sweep_runs), 1, 'the heartbeat is the server''s');
select pg_temp.eq(pg_temp.refused('select count(*) from public.ai_model_routes', '42501'), 'refused', 'model routing is the server''s');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.organizations set scan_max_tier = 2 where id = %L', :'maple'), 'u'), 'u', 'an owner raises the scan ceiling');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.organizations set deletion_requested_at = now() where id = %L', :'maple'), 'u'), '-', 'deletion goes through its function');
select pg_temp.as_user(:'mia');
select pg_temp.eq(pg_temp.attempt(format(
  'update public.organizations set scan_max_tier = 2 where id = %L', :'maple'), 'u'), '-', 'a member does not');

-- A row can't point into another organization, even by a guessed id.
select pg_temp.as_user(:'eve');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.sentinel_attestations (organization_id, asset_id, claim) values (%L, %L, ''mfa'')', :'other', :'dom'),
  '23503'), 'refused', 'an attestation stays in its organization');

-- Leaving takes the member's own rows with them.
select pg_temp.as_user(:'mia');
select pg_temp.eq(public.sentinel_leave_org(:'maple'), '{}'::jsonb, 'a member leaves');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.sentinel_memories where user_id = :'mia'), 0, 'with their memories');
select pg_temp.eq((select count(*)::int from public.sentinel_assets where created_by = :'mia'), 2, 'the estate stays');
insert into public.sentinel_memories (organization_id, user_id, kind, text) values (:'maple', :'adam', 'context', 'Admin note');
insert into public.sentinel_chat_threads (organization_id, user_id, title) values (:'maple', :'adam', 'Admin thread') returning id as adam_thread \gset
insert into public.sentinel_chat_messages (organization_id, user_id, thread_id, role, content) values (:'maple', :'adam', :'adam_thread', 'user', 'Admin words');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.sentinel_remove_member(:'maple', :'adam'), '{}'::jsonb, 'an owner removes a member');
reset role;
select pg_temp.as_user('');
select pg_temp.eq((select count(*)::int from public.organization_members where organization_id = :'maple' and user_id = :'adam'), 0, 'the membership ends');
select pg_temp.eq((select count(*)::int from public.sentinel_memories where user_id = :'adam'), 0, 'and removal takes their memories');
select pg_temp.eq((select count(*)::int from public.sentinel_chat_messages where user_id = :'adam'), 0, 'and their conversations');

-- ── What anon and authenticated can reach ───────────────────────────────────

select pg_temp.eq((select count(*)::int from pg_class t
                    where t.relnamespace = 'public'::regnamespace and t.relkind = 'r'
                      and (has_table_privilege('anon', t.oid, 'select')
                        or has_table_privilege('anon', t.oid, 'insert')
                        or has_table_privilege('anon', t.oid, 'update')
                        or has_table_privilege('anon', t.oid, 'delete'))),
  0, 'anon reaches no table');
select pg_temp.eq((select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')),
  0, 'anon executes no function');
select pg_temp.eq((select count(*)::int from pg_policies where schemaname = 'public' and 'anon' = any (roles)),
  0, 'no policy names anon');
select pg_temp.eq((select count(*)::int from pg_class t
                    where t.relnamespace = 'public'::regnamespace and t.relkind = 'r' and not t.relrowsecurity),
  0, 'every table has row security');
select pg_temp.eq((select string_agg(p.proname, ' ' order by p.proname)
                     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.prosecdef
                      and has_function_privilege('authenticated', p.oid, 'execute')),
  null::text,
  'a member calls no security-definer function in the exposed schema');
select pg_temp.eq((select string_agg(distinct p.proname, ' ' order by p.proname)
                     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public'
                      and has_function_privilege('authenticated', p.oid, 'execute')),
  'agent_ceiling_valid is_sentinel_admin is_sentinel_member sentinel_admit_risk_accept sentinel_cancel_deletion sentinel_check_tier sentinel_claim_invitations sentinel_create_org sentinel_identifier_ok sentinel_in_any_org sentinel_leave_org sentinel_managed_approve_plan sentinel_managed_audit_export sentinel_managed_cancel_command sentinel_managed_create_plan sentinel_managed_enrollment_status sentinel_managed_execution_status sentinel_managed_invite sentinel_managed_invite_rotation sentinel_managed_issue_grant sentinel_managed_offboard_asset sentinel_managed_plan_page sentinel_managed_reserve_review sentinel_managed_revoke_enrollment sentinel_managed_revoke_grant sentinel_managed_set_execution_paused sentinel_managed_withdraw_approval sentinel_managed_withdraw_invitation sentinel_managed_withdraw_rotation_invitation sentinel_memberships sentinel_remove_member sentinel_request_deletion sentinel_role sentinel_row_sync_write sentinel_set_role sentinel_start_verification sentinel_team sentinel_trusted',
  'the authenticated exposed-function allowlist is exact');
select pg_temp.eq((select string_agg(t.relname || ':' ||
                     case when has_table_privilege('authenticated', t.oid, 'insert') then 'w' else '-' end ||
                     case when has_table_privilege('authenticated', t.oid, 'update') then 'u' else '-' end ||
                     case when has_table_privilege('authenticated', t.oid, 'delete') then 'd' else '-' end,
                     ' ' order by t.relname)
                     from pg_class t where t.relnamespace = 'public'::regnamespace and t.relkind = 'r'
                      and (has_table_privilege('authenticated', t.oid, 'insert')
                        or has_table_privilege('authenticated', t.oid, 'update')
                        or has_table_privilege('authenticated', t.oid, 'delete'))),
  'org_invites:w-d profiles:wu- sentinel_chat_attachments:wud sentinel_chat_messages:wud sentinel_chat_threads:wud sentinel_memories:w-- sentinel_watch:w--',
  'the tables a member writes whole (column grants aside)');
select pg_temp.eq((select string_agg(table_name || '.' || privilege_type, ' ' order by table_name, privilege_type)
                     from (select distinct table_name, privilege_type from information_schema.column_privileges
                            where grantee = 'authenticated' and table_schema = 'public'
                              and privilege_type in ('INSERT','UPDATE')
                              and not has_table_privilege('authenticated', format('%I.%I', table_schema, table_name)::regclass, privilege_type)) x),
  'organizations.UPDATE sentinel_assets.INSERT sentinel_attestations.INSERT sentinel_checks.INSERT sentinel_control_states.INSERT sentinel_risk_accepts.INSERT sentinel_risk_accepts.UPDATE',
  'and the ones it writes column by column');
select pg_temp.eq((select string_agg(column_name, ' ' order by column_name)
                     from information_schema.column_privileges
                    where grantee = 'authenticated' and table_schema = 'public'
                      and table_name = 'sentinel_findings' and privilege_type = 'UPDATE'),
  null::text, 'a finding has no direct member columns; triage enters through admission');

-- ── The server's functions (0005) ───────────────────────────────────────────

reset role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_delete_account(:'ada') ->> 'error', 'last_owner', 'a last owner is never deleted');
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, reserved_tokens, day)
values (null, :'nob', 'chat', 'sentinel_ai', 'claimed', 1, (timezone('utc', now()))::date);
select pg_temp.eq(public.sentinel_delete_account(:'nob', '00000000-0000-0000-0000-0000000003aa'), '{}'::jsonb, 'an account outside every organization deletes atomically');
select pg_temp.eq((select count(*) from public.sentinel_erasure_operations where operation_id = '00000000-0000-0000-0000-0000000003aa' and status = 'account_deleted'), 1::bigint, 'the Sentinel operation receipt commits with auth erasure');
select pg_temp.eq((select count(*) from auth.users where id = :'nob'), 0::bigint, 'verified erasure removes auth');
select pg_temp.eq((select count(*) from public.org_invites where lower(email) = 'nobody@nowhere.ca'), 0::bigint, 'verified erasure removes the invitation address');
select pg_temp.eq((select user_id is null from public.ai_usage_claims where user_id = :'nob' or (user_id is null and operation = 'chat' and reserved_tokens = 1) limit 1), true, 'verified erasure unkeys usage evidence');
insert into auth.users values ('00000000-0000-0000-0000-000000000011', 'sentinel-gap@example.ca');
create table public.erasure_gap_probe (user_id uuid);
insert into public.erasure_gap_probe values ('00000000-0000-0000-0000-000000000011');
select pg_temp.eq(pg_temp.refused(
  'select public.sentinel_delete_account(''00000000-0000-0000-0000-000000000011'')',
  'P0001'), 'refused'::text, 'unknown Sentinel user_id schema gap refuses erasure');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000011'), 1::bigint, 'Sentinel schema-gap refusal preserves the account');
drop table public.erasure_gap_probe;
select pg_temp.eq(public.sentinel_delete_account('00000000-0000-0000-0000-000000000011'), '{}'::jsonb, 'Sentinel erasure proceeds after the schema gap is removed');
select pg_temp.eq((public.sentinel_claim_run(:'maple', :'ada') ->> 'allowed'), 'true', 'a run is claimed');
select pg_temp.eq((public.sentinel_claim_run(:'maple', :'ada') ->> 'scope'), 'member', 'one run in ten minutes per member');
select pg_temp.eq((public.sentinel_probe_budget(:'maple', :'dom', 1::smallint) ->> 'asset_hour'), '0', 'a refusal spends no probe budget');
select pg_temp.eq(public.sentinel_acquire_lock('sweep', '00000000-0000-0000-0000-0000000000aa', 300), true, 'the sweep takes its lease');
select pg_temp.eq(public.sentinel_acquire_lock('sweep', '00000000-0000-0000-0000-0000000000bb', 300), false, 'and holds it');
update public.organizations set ai_daily_token_cap = 50 where id = :'maple';
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, total_tokens, day)
values (:'maple', :'ada', 'chat', 'sentinel_ai', 'finalized', 50, (timezone('utc', now()))::date);
select pg_temp.eq((public.sentinel_claim_ai_usage(:'ada', :'maple', 'capcheck', 'sentinel_ai', 300, 2, 99, 999999, 9999, 1) ->> 'scope'), 'org_daily_tokens', 'an organization at its daily token cap is refused');
update public.organizations set ai_daily_token_cap = 60 where id = :'maple';
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, reserved_tokens, day)
values (:'maple', :'mia', 'chat', 'sentinel_ai', 'claimed', 10, (timezone('utc', now()))::date);
select pg_temp.eq((public.sentinel_claim_ai_usage(:'mia', :'maple', 'capcheck', 'sentinel_ai', 300, 2, 99, 999999, 9999, 1) ->> 'scope'), 'org_daily_tokens', 'an in-flight token reservation spends the organization cap');
update public.organizations set ai_daily_token_cap = 100000 where id = :'maple';
-- Vigil's server authority metadata: exact payload identity is unique while
-- pending, expires by default, and is outside the member's writable columns.
set role service_role;
select pg_temp.as_user('');
insert into public.sentinel_suggestions
  (organization_id, kind, title_en, title_fr, payload, dedupe_key, filed_by, requested_by,
   action_kind, payload_digest)
values (:'maple', 'vigil_action', 'Register host', 'Inscrire l''hôte',
        '{"type":"register_asset","kind":"host","identifier":"198.51.100.10"}'::jsonb,
        'authority-fixture', 'vigil', :'ada', 'record', repeat('a', 64));
select pg_temp.eq((select expires_at > now() from public.sentinel_suggestions where dedupe_key = 'authority-fixture'),
  true, 'a proposal expires by default');
select pg_temp.eq(pg_temp.refused(
  'insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, payload, dedupe_key, filed_by, requested_by, action_kind, payload_digest) values (' ||
  quote_literal(:'maple') || ', ''vigil_action'', ''Again'', ''Encore'', ''{}''::jsonb, ''authority-fixture-2'', ''vigil'', ' ||
  quote_literal(:'ada') || ', ''record'', repeat(''a'', 64))', '23505'), 'refused',
  'one pending row per exact payload identity');
select pg_temp.eq(pg_temp.refused(
  'insert into public.sentinel_suggestions (organization_id, kind, title_en, title_fr, payload, dedupe_key, filed_by, requested_by, action_kind, payload_digest) values (' ||
  quote_literal(:'maple') || ', ''vigil_action'', ''Bad'', ''Mauvais'', ''{}''::jsonb, ''bad-digest'', ''vigil'', ' ||
  quote_literal(:'ada') || ', ''record'', ''not-a-digest'')', '23514'), 'refused',
  'a malformed payload digest is refused');
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(pg_temp.attempt(
  'update public.sentinel_suggestions set payload_digest = repeat(''b'', 64) where dedupe_key = ''authority-fixture''', 'u'),
  '-', 'a member cannot rewrite the payload identity');
select pg_temp.eq(pg_temp.attempt(
  'update public.sentinel_suggestions set expires_at = now() + interval ''30 days'' where dedupe_key = ''authority-fixture''', 'u'),
  '-', 'nor extend its expiry');
select pg_temp.eq(pg_temp.attempt(
  'update public.sentinel_suggestions set requested_by = null where dedupe_key = ''authority-fixture''', 'u'),
  '-', 'nor rewrite its actor');
select pg_temp.eq(pg_temp.refused(
  'update public.sentinel_suggestions set status = ''accepted'' where dedupe_key = ''authority-fixture''', '42501'),
  'refused', 'a member cannot accept it directly');
update public.organizations set agent_ceiling = '{}'::jsonb where id = :'maple';
update public.organizations set agent_ceiling = '{"record":"off"}'::jsonb where id = :'maple';
select pg_temp.eq((select status from public.sentinel_suggestions where dedupe_key = 'authority-fixture'),
  'dismissed'::text, 'ceiling off withdraws a pending proposal');
select pg_temp.eq((select resolved_by is null from public.sentinel_suggestions where dedupe_key = 'authority-fixture'),
  true, 'withdrawal is the organization''s, not a person''s');
update public.organizations set agent_ceiling = '{}'::jsonb where id = :'maple';

-- The atomic claim checks fresh authority, ceiling, expiry and pending state
-- in the database, not only in edge code.
set role service_role;
select pg_temp.as_user('');
insert into public.sentinel_suggestions
  (organization_id, kind, title_en, title_fr, payload, dedupe_key, filed_by, requested_by,
   action_kind, payload_digest, expires_at)
values (:'maple', 'vigil_action', 'Claim host', 'Revendiquer l''hôte',
        '{"type":"register_asset","kind":"host","identifier":"198.51.100.11"}'::jsonb,
        'claim-fixture', 'vigil', :'ada', 'record', repeat('c', 64), now() + interval '1 hour')
  returning id as claimsg \gset
insert into public.sentinel_suggestions
  (organization_id, kind, title_en, title_fr, payload, dedupe_key, filed_by, requested_by,
   action_kind, payload_digest, expires_at)
values (:'maple', 'vigil_action', 'Old host', 'Ancien hôte',
        '{"type":"register_asset","kind":"host","identifier":"198.51.100.12"}'::jsonb,
        'expired-claim-fixture', 'vigil', :'ada', 'record', repeat('d', 64), now() - interval '1 second')
  returning id as expiredsg \gset
set role authenticated;
select pg_temp.as_user(:'ada');
update public.organizations set agent_ceiling = '{"record":"prepare"}'::jsonb where id = :'maple';
select pg_temp.eq(pg_temp.attempt('select public.sentinel_claim_suggestion(''00000000-0000-0000-0000-000000000000'', ''00000000-0000-0000-0000-000000000000'', ''owner'', ''{}''::jsonb, null)', 'x'),
  '-', 'a member cannot call the claim machinery directly');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(public.sentinel_claim_suggestion(:'claimsg', :'ada', 'member', '{"record":"prepare"}'::jsonb, null) ->> 'error',
  'stale_authority', 'a claim cannot lie about the caller role');
select pg_temp.eq(public.sentinel_claim_suggestion(:'expiredsg', :'ada', 'owner', '{"record":"prepare"}'::jsonb, null) ->> 'error',
  'stale_authority', 'an expired proposal cannot be claimed');
select pg_temp.eq(public.sentinel_claim_suggestion(:'claimsg', :'ada', 'owner', '{"record":"prepare"}'::jsonb, null) -> 'suggestion' ->> 'status',
  'accepted', 'fresh exact authority claims once');
select pg_temp.eq(public.sentinel_claim_suggestion(:'claimsg', :'ada', 'owner', '{"record":"prepare"}'::jsonb, null) ->> 'error',
  'not_found', 'never twice');
set role service_role;
select pg_temp.as_user('');
update public.organizations set agent_ceiling = '{"record":"off"}'::jsonb where id = :'maple';
update public.sentinel_suggestions set status = 'pending', resolved_at = null, resolved_by = null where id = :'claimsg';
select pg_temp.eq(public.sentinel_claim_suggestion(:'claimsg', :'ada', 'owner', '{"record":"off"}'::jsonb, null) ->> 'error',
  'org_ceiling', 'the claim itself enforces the organization ceiling');
update public.organizations set agent_ceiling = '{}'::jsonb where id = :'maple';
reset role;
select pg_temp.as_user('');

update public.organizations set deletion_requested_at = now() - interval '31 days' where id = :'other';
select pg_temp.eq(public.sentinel_purge_deleted_orgs(), 1, 'an organization goes 30 days after the ask');
select pg_temp.eq((select count(*)::int from public.organizations where id = :'other'), 0, 'with everything in it');
select pg_temp.eq((select string_agg(p.proname, ' ' order by p.proname)
                     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.proname in ('sentinel_claim_run', 'sentinel_probe_budget',
                      'sentinel_purge_deleted_orgs', 'sentinel_acquire_lock', 'sentinel_claim_ai_usage')
                      and has_function_privilege('authenticated', p.oid, 'execute')), null::text,
  'no member executes the server''s functions');

-- ADR-0037 inert managed-authority schema, final migration state.
\ir managed_protection_test.sql
\ir managed_erasure_test.sql

-- External hosted/custom model processors stay impossible while consent is
-- undefined; first-party local/self-hosted rows remain available.
begin;
set constraints all immediate;
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e101', 'sentinel-guard-openai', 'guard openai', 'openai', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('sentinel_ai', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Sentinel: an active hosted model route is refused');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('sentinel_ai', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'inactive');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_routes set status = 'active'
     where provider_id = '00000000-0000-0000-0000-00000000e101'$$,
  'P0001'), 'refused'::text, 'Sentinel: enabling a hosted model route is refused');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e102', 'sentinel-guard-custom', 'guard custom', 'custom', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('sentinel_ai', 'chat', '00000000-0000-0000-0000-00000000e102', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Sentinel: custom is not a first-party classification');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e103', 'sentinel-guard-selfhost', 'guard selfhost', 'self_hosted', 'active', 'https://example.invalid');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('sentinel_ai', 'chat', '00000000-0000-0000-0000-00000000e103', 'guard-model', 'active');
select pg_temp.eq(1, 1, 'Sentinel: a first-party self-hosted route may be active');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_providers set provider_type = 'huggingface'
     where id = '00000000-0000-0000-0000-00000000e103'$$,
  'P0001'), 'refused'::text, 'Sentinel: reclassifying an active first-party route as hosted is refused');
select pg_temp.eq((select count(*) from public.ai_model_routes r join public.ai_model_providers p on p.id = r.provider_id where r.status = 'active' and p.status = 'active' and p.provider_type not in ('local','self_hosted')), 0::bigint, 'Sentinel: no active external-processor route exists');
rollback;
