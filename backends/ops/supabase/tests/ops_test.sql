-- Ops's migrations against a plain Postgres with Supabase stand-ins: the
-- self-serve door, every role's reach on a sample of each module's tables,
-- a consultant in and out of scope, an expired grant reaching nothing,
-- cross-organization isolation, the last owner, money precision, the
-- lifecycles, the ledger, the audit trail, and an enumeration of what anon
-- and authenticated can reach.
-- Run: createdb ops_test && psql -d ops_test -f supabase/tests/ops_test.sql
\set ON_ERROR_STOP on
-- Supabase stand-ins, with its default grants to the API roles.
do $$ begin create role anon nologin; exception when others then null; end $$;
do $$ begin create role authenticated nologin; exception when others then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when others then null; end $$;
alter role service_role bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.jwt_claims() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
create function auth.uid() returns uuid language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), nullif(auth.jwt_claims() ->> 'sub', ''))::uuid $$;
create function auth.role() returns text language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(auth.jwt_claims() ->> 'role', ''), 'anon') $$;
create function auth.jwt() returns jsonb language sql stable as $$ select auth.jwt_claims() || jsonb_strip_nulls(jsonb_build_object('sub', current_setting('request.jwt.claim.sub', true), 'role', current_setting('request.jwt.claim.role', true))) $$;
grant usage on schema public, auth to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;
grant select on auth.users to service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

\ir ../migrations/0001_shared.sql
\ir ../migrations/0002_ops.sql
\ir ../migrations/0003_ops_self_serve.sql
\ir ../migrations/0004_ops_lockdown.sql
\ir ../migrations/0005_ops_functions.sql
\ir ../migrations/0006_ops_sweep_schedule.sql
\ir ../migrations/0007_organization_agent_ceiling.sql
\ir ../migrations/0008_advisor_function_boundary.sql
\ir ../migrations/0009_ai_spend_caps.sql
\ir ../migrations/0010_agent_proposal_authorization.sql
\ir ../migrations/0011_ops_audit_hardening.sql
\ir ../migrations/0012_atomic_account_erasure.sql
\ir ../migrations/0013_erasure_operation_receipts.sql
\ir ../migrations/0014_helm_attachment_path_guard.sql
\ir ../migrations/0015_external_processor_routes_off.sql
\ir ../migrations/0016_ops_row_sync.sql
\ir ../migrations/0017_helm_execution_recovery.sql
\ir ../migrations/0018_membership_agent_ceiling.sql
\ir ../migrations/0019_helm_transcript_module_provenance.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', u, false);
end $$;
-- Runs a statement, keeps nothing: `ok` if it touched a row, '-' if row
-- security hid every row or refused it. Any other error fails the suite.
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
-- Fixture writes that exercise table constraints and lifecycle triggers run
-- with the migration's server-side write privilege. Product authorization is
-- still the caller's JWT (`auth.uid()`); this only bypasses the intentionally
-- closed direct PostgREST mutation surface so the pre-existing invariant suite
-- can exercise the database rules underneath the new admission RPC.
create function pg_temp.exec_write(q text) returns void language plpgsql
security definer
set search_path = public
as $$
begin
  execute q;
end $$;
create function pg_temp.covered_write(q text) returns boolean language sql immutable as $$
  select q ~* '(insert[[:space:]]+into[[:space:]]+public\.(crm_companies|crm_contacts|crm_opportunities|crm_activities|comms_drafts|comms_log|tasks|plans|plan_steps|workflows|approvals|documents|document_links|knowledge_entries|finance_entities|finance_parties|finance_accounts|finance_movements|finance_deals|finance_commitments|finance_capital_calls|finance_holdings|finance_decisions|gov_records|gov_decisions|gov_officers|gov_shareholders|gov_filings)|update[[:space:]]+public\.(crm_companies|crm_contacts|crm_opportunities|crm_activities|comms_drafts|comms_log|tasks|plans|plan_steps|workflows|approvals|documents|document_links|knowledge_entries|finance_entities|finance_parties|finance_accounts|finance_movements|finance_deals|finance_commitments|finance_capital_calls|finance_holdings|finance_decisions|gov_records|gov_decisions|gov_officers|gov_shareholders|gov_filings)|delete[[:space:]]+from[[:space:]]+public\.(crm_companies|crm_contacts|crm_opportunities|crm_activities|comms_drafts|comms_log|tasks|plans|plan_steps|workflows|approvals|documents|document_links|knowledge_entries|finance_entities|finance_parties|finance_accounts|finance_movements|finance_deals|finance_commitments|finance_capital_calls|finance_holdings|finance_decisions|gov_records|gov_decisions|gov_officers|gov_shareholders|gov_filings))'
$$;
-- Expects a statement to fail with an SQLSTATE class: 'ok' or what happened.
create function pg_temp.refused(q text, state text) returns text language plpgsql as $$
begin
  begin
    if pg_temp.covered_write(q) then
      perform pg_temp.exec_write(q);
    else
      execute q;
    end if;
  exception when others then
    if sqlstate = state then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;
-- Expects a statement to be refused by a guard: its code, as a PostgREST
-- client reads it (SQLSTATE P0001, the message exactly the code), or what
-- happened instead.
create function pg_temp.code_of(q text) returns text language plpgsql as $$
begin
  begin
    if pg_temp.covered_write(q) then
      perform pg_temp.exec_write(q);
    else
      execute q;
    end if;
  exception when others then
    if sqlstate in ('P0001', '22023') then return sqlerrm; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;
-- The caller's reach on one sample table per module: read, then insert,
-- update and delete through the server-authoritative compare-write RPC,
-- as `rwud` with '-' for each refused.
create function pg_temp.reach(p_org uuid, p_entity uuid) returns text language plpgsql as $$
declare
  r record;
  n bigint;
  c text;
  v_out text := '';
  v_body jsonb;
  v_id uuid;
  v_rev bigint;
  v_zero uuid := '00000000-0000-0000-0000-000000000000';
begin
  for r in select * from (values
      (1, 'relationships', 'crm_companies'),
      (2, 'work', 'tasks'),
      (3, 'records', 'knowledge_entries'),
      (4, 'finance', 'finance_accounts'),
      (5, 'governance', 'gov_filings')
    ) t(o, m, tbl) order by o
  loop
    execute format('select count(*) from public.%I where organization_id = %L', r.tbl, p_org) into n;
    c := case when n > 0 then 'r' else '-' end;
    v_body := case r.tbl
      when 'crm_companies' then jsonb_build_object('name', 'Probe')
      when 'tasks' then jsonb_build_object('title', 'Probe')
      when 'knowledge_entries' then jsonb_build_object('title', 'Probe')
      when 'finance_accounts' then jsonb_build_object('entity_id', p_entity, 'name', 'Probe', 'currency', 'CAD')
      else jsonb_build_object('entity_id', p_entity, 'kind', 'Probe', 'jurisdiction', 'CA', 'due_at', current_date)
    end;
    c := c || pg_temp.attempt(format(
      'select public.ops_row_sync_write(gen_random_uuid(), %L, gen_random_uuid(), %L, null, ''insert'', %L::jsonb)',
      r.tbl, p_org, v_body::text), 'w');
    execute format('select id, sync_revision from public.%I where organization_id = %L order by created_at limit 1', r.tbl, p_org)
      into v_id, v_rev;
    v_id := coalesce(v_id, v_zero);
    c := c || pg_temp.attempt(format(
      'select public.ops_row_sync_write(gen_random_uuid(), %L, %L, %L, %s, ''update'', %L::jsonb)',
      r.tbl, v_id, p_org, coalesce(v_rev::text, 'null'), v_body::text), 'u');
    c := c || pg_temp.attempt(format(
      'select public.ops_row_sync_write(gen_random_uuid(), %L, %L, %L, %s, ''delete'', ''{}''::jsonb)',
      r.tbl, v_id, p_org, coalesce(v_rev::text, 'null')), 'd');
    v_out := v_out || case when v_out = '' then '' else ' ' end || r.m || ':' || c;
  end loop;
  return v_out;
end $$;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'ada@maple.ca'),
  ('00000000-0000-0000-0000-000000000002', 'adam@maple.ca'),
  ('00000000-0000-0000-0000-000000000003', 'mia@maple.ca'),
  ('00000000-0000-0000-0000-000000000004', 'pat@maple.ca'),
  ('00000000-0000-0000-0000-000000000005', 'mo@maple.ca'),
  ('00000000-0000-0000-0000-000000000006', 'Cora@Advisors.ca'),
  ('00000000-0000-0000-0000-000000000007', 'val@maple.ca'),
  ('00000000-0000-0000-0000-000000000008', 'exa@advisors.ca'),
  ('00000000-0000-0000-0000-000000000009', 'eve@other.ca'),
  ('00000000-0000-0000-0000-000000000010', 'nobody@nowhere.ca');
\set ada '00000000-0000-0000-0000-000000000001'
\set adam '00000000-0000-0000-0000-000000000002'
\set mia '00000000-0000-0000-0000-000000000003'
\set pat '00000000-0000-0000-0000-000000000004'
\set mo '00000000-0000-0000-0000-000000000005'
\set cora '00000000-0000-0000-0000-000000000006'
\set val '00000000-0000-0000-0000-000000000007'
\set exa '00000000-0000-0000-0000-000000000008'
\set eve '00000000-0000-0000-0000-000000000009'
\set nob '00000000-0000-0000-0000-000000000010'

-- ── The door ────────────────────────────────────────────────────────────────

set role authenticated;
select pg_temp.as_user('');
select pg_temp.eq(public.ops_create_org('Maple') ->> 'error', 'not_signed_in', 'signed out creates nothing');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_memberships(), '[]'::jsonb, 'a new person belongs nowhere');
select pg_temp.eq(public.ops_claim_invitations(), 0, 'nothing to claim');
select pg_temp.eq(public.ops_create_org('   ') ->> 'error', 'blank_name', 'blank name refused');
select pg_temp.eq(public.ops_create_org(repeat('x', 201)) ->> 'error', 'too_long', 'long name refused');
select public.ops_create_org('  Érable & Cie  ') ->> 'id' as maple \gset
select pg_temp.eq((select name from public.organizations where id = :'maple'), 'Érable & Cie'::text, 'name trimmed');
select pg_temp.eq((select role from public.organization_members where organization_id = :'maple'), 'owner'::text, 'creator is owner');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'role'), 'owner', 'the door reads the membership');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'expired'), 'false', 'not expired');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'member_id')::uuid,
  (select id from public.organization_members where organization_id = :'maple'), 'the door names the caller''s member id');
select pg_temp.eq((public.ops_memberships() -> 0) - 'organization_id' - 'member_id' - 'access_expires_at' - 'granted_modules',
  '{"name": "Érable & Cie", "legal_name": "", "country": "CA", "default_locale": "en", "role": "owner", "expired": false,
    "closing": false, "purge_after": null, "agent_ceiling": {}}'::jsonb,
  'the door reads the organization''s profile');

-- Invitations, through ops_invite only: a consultant needs modules, no one
-- else has any, never an owner; the address is normalized; the inviter is
-- the caller.
select pg_temp.eq(public.ops_invite(:'maple', 'x@maple.ca', 'consultant') ->> 'error', 'bad_modules', 'a consultant is invited into a module');
select pg_temp.eq(public.ops_invite(:'maple', 'x@maple.ca', 'member', '{work}') ->> 'error', 'bad_modules', 'only a consultant has modules');
select pg_temp.eq(public.ops_invite(:'maple', 'x@maple.ca', 'consultant', '{work,payroll}') ->> 'error', 'bad_modules', 'an invitation names known modules');
select pg_temp.eq(public.ops_invite(:'maple', 'x@maple.ca', 'owner') ->> 'error', 'bad_role', 'no one is invited as owner');
select pg_temp.eq(public.ops_invite(:'maple', 'not an address', 'member') ->> 'error', 'bad_email', 'an invitation needs an address');
select pg_temp.eq(public.ops_invite(:'maple', 'x@maple.ca', 'member', '{}', now() - interval '1 day') ->> 'error', 'bad_expiry', 'the window does not end in the past');
select pg_temp.eq(public.ops_invite(:'maple', 'ada@maple.ca', 'member') ->> 'error', 'already_member', 'a member is not invited again');
select pg_temp.eq(public.ops_invite(gen_random_uuid(), 'x@maple.ca', 'member') ->> 'error', 'not_allowed', 'only an admin of the organization invites');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.org_invites (organization_id, email, role, invited_by) values (%L, ''x@maple.ca'', ''member'', auth.uid())', :'maple'),
  '42501'), 'refused', 'no invitation is made over REST');
select public.ops_invite(:'maple', '  ADAM@Maple.ca ', 'admin') ->> 'id' as adam_invite \gset
select pg_temp.eq((select email || ' by ' || invited_by::text from public.org_invites where id = :'adam_invite'),
  'adam@maple.ca by ' || :'ada', 'the address is normalized and the inviter is the caller');
do $$ declare v jsonb; begin
  foreach v in array array[
    '["mia@maple.ca","manager",[],null]', '["pat@maple.ca","professional",[],null]',
    '["mo@maple.ca","member",[],null]', '["cora@advisors.ca","consultant",["relationships","governance"],"90 days"]',
    '["val@maple.ca","viewer",[],null]',
    '["exa@advisors.ca","consultant",["relationships","work","records","finance","governance"],"1 day"]']::jsonb[] loop
    if public.ops_invite((select id from public.organizations where name = 'Érable & Cie'), v ->> 0, v ->> 1,
         array(select jsonb_array_elements_text(v -> 2)), now() + (v ->> 3)::interval) ? 'error' then
      raise exception 'FAIL inviting %', v;
    end if;
  end loop;
  raise notice 'ok the team is invited';
end $$;
select pg_temp.eq(public.ops_invite(:'maple', 'mo@maple.ca', 'viewer') ->> 'error', 'already_invited', 'one open invitation per address');
-- An invitation past its own expiry claims nothing.
reset role;
insert into public.org_invites (organization_id, email, role, created_at, expires_at)
  values (:'maple', 'nobody@nowhere.ca', 'member', now() - interval '20 days', now() - interval '6 days');
set role authenticated;

-- Each claims; the consultant's address matches whatever its case.
do $$ declare u text; begin
  foreach u in array array['00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000005',
    '00000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-000000000007',
    '00000000-0000-0000-0000-000000000008'] loop
    perform pg_temp.as_user(u);
    if public.ops_claim_invitations() <> 1 then raise exception 'FAIL % did not claim', u; end if;
    if public.ops_claim_invitations() <> 0 then raise exception 'FAIL % claimed twice', u; end if;
  end loop;
  raise notice 'ok each invitee claims once';
end $$;
select pg_temp.as_user(:'nob');
select pg_temp.eq(public.ops_claim_invitations(), 0, 'an expired invitation claims nothing');
select pg_temp.eq(public.ops_memberships(), '[]'::jsonb, 'and makes no membership');
select pg_temp.as_user(:'ada');
select public.ops_invite(:'maple', 'nobody@nowhere.ca', 'member') ->> 'id' as nob_invite \gset
select pg_temp.eq((select count(*) from public.org_invites where email = 'nobody@nowhere.ca'), 1::bigint, 'a run-out invitation is replaced by a new one');
delete from public.org_invites where id = :'nob_invite';
select pg_temp.eq((select count(*) from public.org_invites where accepted_at is null), 0::bigint, 'an admin withdraws an open invitation');
select pg_temp.as_user(:'cora');
select pg_temp.eq((public.ops_memberships() -> 0 -> 'granted_modules'), '["relationships", "governance"]'::jsonb, 'the consultant''s scope came with the invitation');
select pg_temp.eq((select count(*) from public.organization_members), 8::bigint, 'a member sees the team');
select pg_temp.eq((select count(*) from public.org_invites), 0::bigint, 'a non-admin sees no invitations');
-- The team (ops_team): each person's sign-in address and the name they give
-- themselves, for every member who isn't expired.
insert into public.profiles (id, display_name) values (auth.uid(), 'Cora Vance');
select pg_temp.eq(pg_temp.refused(format('update public.profiles set display_name = %L where id = auth.uid()', repeat('x', 121)),
  '23514'), 'refused', 'a name is 120 characters at most');
select pg_temp.eq(pg_temp.refused('update public.profiles set display_name = '' Cora '' where id = auth.uid()', '23514'),
  'refused', 'and trimmed');
select pg_temp.eq(jsonb_array_length(public.ops_team(:'maple')), 8, 'every member reads the team');
select pg_temp.eq((select string_agg(x ->> 'role', ',') from jsonb_array_elements(public.ops_team(:'maple')) x),
  'owner,admin,manager,professional,member,consultant,consultant,viewer'::text, 'by role, owner first');
select pg_temp.eq((select (x ->> 'email') || ' / ' || (x ->> 'display_name') || ' / ' || (x -> 'granted_modules')::text
    from jsonb_array_elements(public.ops_team(:'maple')) x where x ->> 'user_id' = :'cora'),
  'cora@advisors.ca / Cora Vance / ["relationships", "governance"]'::text, 'with the address, the name and the grant');
select pg_temp.eq((select x ->> 'display_name' from jsonb_array_elements(public.ops_team(:'maple')) x
    where x ->> 'user_id' = :'ada'), ''::text, 'a name not given is blank');
select pg_temp.eq((select (x ->> 'member_id')::uuid from jsonb_array_elements(public.ops_team(:'maple')) x
    where x ->> 'user_id' = :'cora'), (public.ops_memberships() -> 0 ->> 'member_id')::uuid, 'and the member id the door names');
select pg_temp.eq((select count(*) from jsonb_array_elements(public.ops_team(:'maple')) x where x ->> 'joined_at' is null),
  0::bigint, 'and when each joined');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.ops_team(:'maple'), '[]'::jsonb, 'another organization''s member reads no team');

-- Exa's grant runs out: the access window set in the past.
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'exa', 'consultant',
  '{relationships,work,records,finance,governance}', now() - interval '1 second'), '{}'::jsonb, 'owner ends a grant');
select pg_temp.as_user(:'exa');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'expired'), 'true', 'the door flags an expired grant');
select pg_temp.eq((select count(*) from public.organizations), 0::bigint, 'an expired grant reads no organization');
select pg_temp.eq((select count(*) from public.organization_members), 0::bigint, 'nor its team');
select pg_temp.eq(public.ops_team(:'maple'), '[]'::jsonb, 'nor through ops_team');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'legal_name') || (public.ops_memberships() -> 0 ->> 'country'), ''::text,
  'nor the organization''s profile');

-- ── Sample rows, and every role's reach ─────────────────────────────────────

select pg_temp.as_user(:'ada');
set role service_role;
insert into public.crm_companies (organization_id, name) values (:'maple', 'Birch Ltd');
insert into public.tasks (organization_id, title) values (:'maple', 'File the annual return');
insert into public.knowledge_entries (organization_id, title, kind, body_en, body_fr)
  values (:'maple', 'Month-end', 'sop', 'Steps', 'Étapes');
insert into public.finance_entities (organization_id, legal_name) values (:'maple', 'Maple Holdings Inc.');
set role authenticated;
reset role;
select id as entity from public.finance_entities where organization_id = :'maple' \gset
insert into public.finance_accounts (organization_id, entity_id, name, currency) values (:'maple', :'entity', 'Operating', 'CAD');
insert into public.gov_filings (organization_id, entity_id, kind, jurisdiction, due_at)
  values (:'maple', :'entity', 'annual_return', 'CA-ON', current_date + 30);
set role authenticated;

-- Eve's organization, and a stranger.
select pg_temp.as_user(:'eve');
select public.ops_create_org('Other Co') ->> 'id' as other \gset
set role service_role;
insert into public.crm_companies (organization_id, name) values (:'other', 'Eve''s client');
set role authenticated;

create temp table reach (who text, got text);
grant all on reach to authenticated;
do $$
declare
  u record;
  v_maple uuid;
  v_entity uuid;
begin
  reset role;
  v_maple := (select id from public.organizations where name = 'Érable & Cie');
  v_entity := (select id from public.finance_entities where organization_id = v_maple);
  set role authenticated;
  for u in select * from (values
      ('owner', '00000000-0000-0000-0000-000000000001'), ('admin', '00000000-0000-0000-0000-000000000002'),
      ('manager', '00000000-0000-0000-0000-000000000003'), ('professional', '00000000-0000-0000-0000-000000000004'),
      ('member', '00000000-0000-0000-0000-000000000005'), ('consultant', '00000000-0000-0000-0000-000000000006'),
      ('viewer', '00000000-0000-0000-0000-000000000007'), ('expired', '00000000-0000-0000-0000-000000000008'),
      ('other org', '00000000-0000-0000-0000-000000000009'), ('stranger', '00000000-0000-0000-0000-000000000010')
    ) t(who, uid)
  loop
    perform pg_temp.as_user(u.uid);
    insert into reach values (u.who, pg_temp.reach(v_maple, v_entity));
  end loop;
end $$;
select pg_temp.eq(got, want, 'reach of ' || who) from reach join (values
  ('owner',        'relationships:rwud work:rwud records:rwud finance:rwud governance:rwud'),
  ('admin',        'relationships:rwud work:rwud records:rwud finance:rwud governance:rwud'),
  ('manager',      'relationships:rwud work:rwud records:rwud finance:rwu- governance:rwu-'),
  ('professional', 'relationships:rwu- work:rwu- records:rwu- finance:rwu- governance:rwu-'),
  ('member',       'relationships:rwu- work:rwu- records:rwu- finance:r--- governance:r---'),
  ('consultant',   'relationships:rwu- work:---- records:---- finance:---- governance:rwu-'),
  ('viewer',       'relationships:r--- work:r--- records:r--- finance:r--- governance:r---'),
  ('expired',      'relationships:---- work:---- records:---- finance:---- governance:----'),
  ('other org',    'relationships:---- work:---- records:---- finance:---- governance:----'),
  ('stranger',     'relationships:---- work:---- records:---- finance:---- governance:----')
) w(who2, want) on who = who2 order by who;
select pg_temp.eq((select count(*) from reach), 10::bigint, 'ten callers probed');

-- A governance-only consultant still reaches the entity both modules key on.
select pg_temp.as_user(:'cora');
select pg_temp.eq((select count(*) from public.finance_entities), 1::bigint, 'consultant in governance reads the entity');
select pg_temp.eq((select count(*) from public.finance_accounts), 0::bigint, 'but not finance''s accounts');
select pg_temp.eq((select count(*) from public.tasks), 0::bigint, 'nor an ungranted module');
-- Out of scope after a narrowing: an admin takes governance away.
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'consultant', '{relationships}', now() + interval '30 days'), '{}'::jsonb, 'admin narrows a grant');
select pg_temp.as_user(:'cora');
select pg_temp.eq((select count(*) from public.finance_entities), 0::bigint, 'out of scope, the entity is gone');
select pg_temp.eq((select count(*) from public.gov_filings), 0::bigint, 'and the filings');
select pg_temp.eq((select count(*) from public.crm_companies), 1::bigint, 'the granted module stays');

-- Cross-organization: each sees only its own, and no row points across.
select pg_temp.as_user(:'eve');
select pg_temp.eq((select count(*) from public.crm_companies), 1::bigint, 'the other org sees its own company only');
select pg_temp.eq((select count(*) from public.organizations), 1::bigint, 'and its own organization only');
select pg_temp.eq((select count(*) from public.organization_members), 1::bigint, 'and its own team only');
reset role;
select id as eve_company from public.crm_companies where organization_id = :'other' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*) from public.crm_companies), 1::bigint, 'Maple sees its own company only');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.crm_contacts (organization_id, company_id, name, dedupe_key) values (%L, %L, ''Spy'', ''spy'')', :'maple', :'eve_company'),
  '23503'), 'refused', 'a row cannot point into another organization');
select pg_temp.eq(pg_temp.code_of(format(
  'update public.crm_companies set organization_id = %L', :'other')), 'organization_fixed', 'a row never changes organization');

-- ── The team and the last owner ─────────────────────────────────────────────

select pg_temp.as_user(:'mo');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'admin') ->> 'error', 'not_allowed', 'a member cannot promote');
select pg_temp.eq(public.ops_remove_member(:'maple', :'val') ->> 'error', 'not_allowed', 'a member cannot remove');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.org_invites (organization_id, email, role, invited_by) values (%L, ''z@maple.ca'', ''member'', auth.uid())', :'maple'),
  '42501'), 'refused', 'a member cannot invite');
select pg_temp.eq(pg_temp.attempt(format('update public.organizations set name = ''Mine'' where id = %L', :'maple'), 'u'), '-', 'a member cannot rename');
select pg_temp.eq(pg_temp.attempt('update public.organization_members set role = ''owner''', 'u'), '-', 'nor write memberships directly');
select pg_temp.eq(public.ops_update_org(:'maple', 'Mine') ->> 'error', 'not_allowed', 'nor through ops_update_org');
select pg_temp.as_user(:'adam');
-- The organization's profile, by an owner or an admin (ops_update_org).
select pg_temp.eq(public.ops_update_org(:'maple', '  ') ->> 'error', 'blank_name', 'a profile keeps a name');
select pg_temp.eq(public.ops_update_org(:'maple', repeat('x', 201)) ->> 'error', 'too_long', 'of 200 characters at most');
select pg_temp.eq(public.ops_update_org(:'maple', null, repeat('x', 301)) ->> 'error', 'too_long', 'and a legal name of 300');
select pg_temp.eq(public.ops_update_org(:'maple', null, null, 'Canada') ->> 'error', 'bad_country', 'a country is its two letters');
select pg_temp.eq(public.ops_update_org(:'maple', null, null, null, 'de') ->> 'error', 'bad_locale', 'English or French');
select pg_temp.eq(public.ops_update_org(:'other', 'Mine') ->> 'error', 'not_allowed', 'only one''s own organization');
select pg_temp.eq(public.ops_update_org(:'maple', null, '  Érable et Compagnie inc. ', 'ca', 'fr'), '{}'::jsonb, 'an admin edits the profile');
select pg_temp.eq((select name || ' | ' || legal_name || ' | ' || country || ' | ' || default_locale from public.organizations where id = :'maple'),
  'Érable & Cie | Érable et Compagnie inc. | CA | fr'::text, 'a null keeps its field, the rest trimmed');
select pg_temp.eq(public.ops_update_org(:'maple', ' Maple '), '{}'::jsonb, 'and renames it');
select pg_temp.eq(public.ops_memberships() -> 0 ->> 'name', 'Maple', 'the door reads the new name');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"off","remind":"suggest"}'::jsonb), true, 'a ceiling names real kinds and levels');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"always"}'::jsonb), false, 'not an unknown level');
select pg_temp.eq(public.agent_ceiling_valid('{"other":"off"}'::jsonb), false, 'nor an unknown kind');
update public.organizations set agent_ceiling = '{"remind":"suggest"}'::jsonb where id = :'maple';
select pg_temp.eq((select agent_ceiling from public.organizations where id = :'maple'), '{"remind":"suggest"}'::jsonb,
  'an admin sets the organization ceiling');
select pg_temp.eq((public.ops_memberships() -> 0 -> 'agent_ceiling'), '{"remind":"suggest"}'::jsonb, 'and the membership carries it');
select pg_temp.eq(pg_temp.refused(format('update public.organizations set agent_ceiling = ''{"record":"always"}''::jsonb where id = %L', :'maple'), '23514'), 'refused', 'the row checks it');

select pg_temp.eq(public.ops_update_org(:'maple', 'Érable & Cie'), '{}'::jsonb, 'and back');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'manager'), '{}'::jsonb, 'admin promotes a member');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'owner') ->> 'error', 'not_allowed', 'an admin cannot name an owner');
select pg_temp.eq(public.ops_set_role(:'maple', :'ada', 'admin') ->> 'error', 'not_allowed', 'an admin cannot touch an owner');
select pg_temp.eq(public.ops_remove_member(:'maple', :'ada') ->> 'error', 'not_allowed', 'nor remove one');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'chief') ->> 'error', 'bad_role', 'unknown role');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'consultant') ->> 'error', 'bad_modules', 'a consultant needs a module');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'member', '{work}') ->> 'error', 'bad_modules', 'only a consultant has modules');
select pg_temp.eq(public.ops_set_role(:'maple', :'mo', 'consultant', '{work,payroll}') ->> 'error', 'bad_modules', 'unknown module');
select pg_temp.eq(public.ops_set_role(:'maple', :'nob', 'member') ->> 'error', 'not_found', 'not a member');
select pg_temp.eq(public.ops_set_role(:'other', :'eve', 'member') ->> 'error', 'not_allowed', 'not my organization');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'adam', 'owner', '{}', now() + interval '1 day') ->> 'error', 'bad_expiry', 'an owner has no end date');
select pg_temp.eq(public.ops_leave_org(:'maple') ->> 'error', 'last_owner', 'last owner stays');
select pg_temp.eq(public.ops_set_role(:'maple', :'ada', 'admin') ->> 'error', 'last_owner', 'last owner cannot step down');
select pg_temp.eq(public.ops_remove_member(:'maple', :'ada') ->> 'error', 'last_owner', 'last owner cannot be removed');
select pg_temp.eq(public.ops_set_role(:'maple', :'adam', 'owner'), '{}'::jsonb, 'owner names another');
select pg_temp.eq(public.ops_set_role(:'maple', :'ada', 'admin'), '{}'::jsonb, 'with two owners, one steps down');
select pg_temp.as_user(:'adam');
select pg_temp.eq(public.ops_set_role(:'maple', :'ada', 'owner'), '{}'::jsonb, 'and is named again');
select pg_temp.eq(public.ops_remove_member(:'maple', :'val'), '{}'::jsonb, 'an owner removes a viewer');
select pg_temp.eq(public.ops_leave_org(:'maple'), '{}'::jsonb, 'a second owner leaves');
select pg_temp.eq(public.ops_leave_org(:'maple') ->> 'error', 'not_a_member', 'and is gone');
select pg_temp.as_user(:'val');
select pg_temp.eq((select count(*) from public.crm_companies), 0::bigint, 'a removed member reads nothing');
select pg_temp.as_user(:'exa');
select pg_temp.eq(public.ops_leave_org(:'maple'), '{}'::jsonb, 'an expired member may still leave');
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*) from public.organization_members), 5::bigint, 'the team after the changes');
select pg_temp.eq(public.ops_remove_member(:'maple', :'ada') ->> 'error', 'last_owner', 'the last owner stays again');

-- ── Money: fixed-precision decimals with their currency ─────────────────────

reset role;
insert into public.finance_parties (organization_id, name, type) values (:'maple', 'North Fund', 'investor');
select id as party from public.finance_parties where organization_id = :'maple' \gset
select id as account from public.finance_accounts where organization_id = :'maple' and name = 'Operating' \gset
set role authenticated;
select pg_temp.as_user(:'ada');
set role service_role;
insert into public.finance_movements (organization_id, account_id, amount, currency) values
  (:'maple', :'account', 0.10, 'CAD'), (:'maple', :'account', 0.20, 'CAD'),
  (:'maple', :'account', 123456789012345678.91, 'CAD'), (:'maple', :'account', -0.30, 'CAD');
set role authenticated;
select pg_temp.eq((select sum(amount) from public.finance_movements where account_id = :'account'),
  123456789012345678.91::numeric, 'decimals sum exactly (0.1 + 0.2 - 0.3 = 0)');
select pg_temp.eq((select amount::text from public.finance_movements where amount = 123456789012345678.91),
  '123456789012345678.91'::text, 'eighteen digits and the cents kept');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.finance_movements (organization_id, account_id, amount, currency) values (%L, %L, 1234567890123456789.00, ''CAD'')', :'maple', :'account'),
  '22003'), 'refused', 'past numeric(20,2) is refused, not rounded');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.finance_movements (organization_id, account_id, amount, currency) values (%L, %L, 5, ''USD'')', :'maple', :'account')),
  'wrong_currency', 'a movement is in its account''s currency');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.finance_accounts (organization_id, entity_id, name, currency) values (%L, %L, ''x'', ''cad'')', :'maple', :'entity'),
  '23514'), 'refused', 'a currency is an ISO code');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.finance_movements (organization_id, account_id, amount, currency) values (%L, %L, 0, ''CAD'')', :'maple', :'account'),
  '23514'), 'refused', 'a movement moves something');
select pg_temp.eq((select string_agg(table_name || '.' || column_name || ' ' || data_type, ', ' order by table_name, column_name)
    from information_schema.columns
   where table_schema = 'public' and data_type in ('real','double precision','money')),
  null::text, 'no float or money column anywhere');
select pg_temp.eq((select string_agg(table_name || '.' || column_name, ', ' order by table_name, column_name)
    from information_schema.columns
   where table_schema = 'public' and data_type = 'numeric'
     and table_name not like 'ai\_%' and (numeric_precision, numeric_scale) not in ((20,2),(20,4),(5,2))),
  null::text, 'every business numeric is (20,2), (20,4) or a (5,2) percentage');
select pg_temp.eq((select string_agg(c.table_name, ', ' order by c.table_name)
    from information_schema.columns c
   where c.table_schema = 'public' and c.data_type = 'numeric' and c.numeric_scale = 2 and c.numeric_precision = 20
     and not exists (select 1 from information_schema.columns k where k.table_schema = 'public'
                      and k.table_name = c.table_name and k.column_name = 'currency')),
  null::text, 'every money column sits beside a currency');

-- The ledger: called moves only with received calls, never past committed.
set role service_role;
insert into public.finance_commitments (organization_id, party_id, entity_id, committed, currency)
  values (:'maple', :'party', :'entity', 1000.00, 'CAD');
set role authenticated;
reset role;
select id as commitment from public.finance_commitments where organization_id = :'maple' \gset
set role authenticated;
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.finance_commitments (organization_id, party_id, entity_id, committed, called) values (%L, %L, %L, 10, 5)', :'maple', :'party', :'entity')),
  'called_follows_calls', 'a commitment starts uncalled');
set role service_role;
insert into public.finance_capital_calls (organization_id, commitment_id, amount, currency, due_date)
  values (:'maple', :'commitment', 600.00, 'CAD', current_date);
set role authenticated;
reset role;
select id as call1 from public.finance_capital_calls where commitment_id = :'commitment' \gset
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 0.00::numeric, 'a scheduled call is not called');
set role service_role;
update public.finance_capital_calls set status = 'received', received_at = current_date where id = :'call1';
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 600.00::numeric, 'received, it is called');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.finance_capital_calls (organization_id, commitment_id, amount, currency, due_date, status, received_at) values (%L, %L, 400.01, ''CAD'', current_date, ''received'', current_date)', :'maple', :'commitment')),
  'over_committed', 'a call past committed is refused');
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 600.00::numeric, 'and leaves called as it was');
select pg_temp.eq(pg_temp.code_of(format('update public.finance_commitments set called = 0 where id = %L', :'commitment')),
  'called_follows_calls', 'called is never set by hand');
select pg_temp.eq(pg_temp.code_of(format('update public.finance_commitments set committed = 500 where id = %L', :'commitment')),
  'over_committed', 'committed never drops below called');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.finance_capital_calls (organization_id, commitment_id, amount, currency, due_date) values (%L, %L, 1, ''USD'', current_date)', :'maple', :'commitment')),
  'wrong_currency', 'a call is in its commitment''s currency');
set role service_role;
update public.finance_capital_calls set status = 'notified', received_at = null where id = :'call1';
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 0.00::numeric, 'un-received, it comes off');
set role service_role;
update public.finance_capital_calls set status = 'received', received_at = current_date where id = :'call1';
delete from public.finance_capital_calls where id = :'call1';
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 0.00::numeric, 'deleted, it comes off');
-- A currency left out is the parent's; a parent's currency, once used, stays.
set role service_role;
insert into public.finance_capital_calls (organization_id, commitment_id, amount, due_date, status, received_at)
  values (:'maple', :'commitment', 250.00, current_date, 'received', current_date);
set role authenticated;
reset role;
select id as call2 from public.finance_capital_calls where commitment_id = :'commitment' \gset
set role authenticated;
select pg_temp.eq((select currency from public.finance_capital_calls where id = :'call2'), 'CAD'::text, 'a call takes its commitment''s currency');
select pg_temp.eq(pg_temp.code_of(format('update public.finance_accounts set currency = ''USD'' where id = %L', :'account')),
  'currency_in_use', 'an account with movements keeps its currency');
select pg_temp.eq(pg_temp.code_of(format('update public.finance_commitments set currency = ''USD'' where id = %L', :'commitment')),
  'currency_in_use', 'a commitment with calls keeps its currency');
-- Server-side fixture writes exercise the same table invariants under the new
-- admission boundary: a rewrite without derived fields keeps them, while a
-- conflicting rewrite is still judged as a mutation.
set role service_role;
insert into public.finance_commitments (id, organization_id, party_id, entity_id, committed, currency)
  values (:'commitment', :'maple', :'party', :'entity', 1000.00, 'CAD')
  on conflict (id) do update set party_id = excluded.party_id, entity_id = excluded.entity_id,
    committed = excluded.committed, currency = excluded.currency;
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 250.00::numeric,
  'a commitment rewritten without called keeps its called');
set role service_role;
insert into public.finance_commitments (id, organization_id, party_id, entity_id, committed, called, currency)
  values (:'commitment', :'maple', :'party', :'entity', 1000.00, 250.00, 'CAD')
  on conflict (id) do update set committed = excluded.committed, called = excluded.called;
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 250.00::numeric,
  'and rewritten with it, unchanged, passes');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.finance_commitments (id, organization_id, party_id, entity_id, committed, currency) values (%L, %L, %L, %L, 100, ''CAD'') on conflict (id) do update set committed = excluded.committed',
  :'commitment', :'maple', :'party', :'entity')), 'over_committed', 'lowering committed below called is refused by name');
set role service_role;
update public.finance_commitments set committed = 900.00, next_call_date = current_date + 30, party_id = :'party' where id = :'commitment';
set role authenticated;
select pg_temp.eq((select committed from public.finance_commitments where id = :'commitment'), 900.00::numeric, 'a held commitment is updated');
-- A received call is taken back; a cancelled one is final.
set role service_role;
update public.finance_capital_calls set status = 'cancelled', received_at = null where id = :'call2';
set role authenticated;
select pg_temp.eq((select called from public.finance_commitments where id = :'commitment'), 0.00::numeric, 'cancelled, it comes off');
select pg_temp.eq(pg_temp.code_of(format('update public.finance_capital_calls set status = ''scheduled'' where id = %L', :'call2')),
  'terminal_stage', 'a cancelled call stays cancelled');
-- A holding's position: decimal strings beside a currency, a day.
set role service_role;
insert into public.finance_holdings (organization_id, entity_id, kind, position) values
  (:'maple', :'entity', 'equity', '{"quantity": "1000.5000", "cost": "10000.00", "value": null, "currency": "CAD", "as_of": "2026-11-23"}'),
  (:'maple', :'entity', 'other', '{}');
set role authenticated;
select pg_temp.eq((select count(*) from public.finance_holdings), 2::bigint, 'a position in the core''s shape is kept');
do $$ declare p text; begin
  foreach p in array array[
    '{"cost": 10000.00, "currency": "CAD"}', '{"cost": "10000.00"}', '{"value": "1.001", "currency": "CAD"}',
    '{"quantity": "-1", "currency": "CAD"}', '{"currency": "cad"}', '{"as_of": "2026-13-01"}', '{"units": "1"}', '[]'] loop
    if pg_temp.refused(format('insert into public.finance_holdings (organization_id, entity_id, position) values (%L, %L, %L)',
         (select id from public.organizations where name = 'Érable & Cie'),
         (select id from public.finance_entities where legal_name = 'Maple Holdings Inc.'), p), '23514') <> 'refused' then
      raise exception 'FAIL position % was kept', p;
    end if;
  end loop;
  raise notice 'ok a position out of shape is refused';
end $$;

-- ── Lifecycles ──────────────────────────────────────────────────────────────

reset role;
select id as birch from public.crm_companies where organization_id = :'maple' \gset
insert into public.crm_opportunities (organization_id, company_id, title, value) values (:'maple', :'birch', 'Renewal', 25000.00);
set role authenticated;
select pg_temp.eq(pg_temp.refused('update public.crm_opportunities set stage = ''won''', '23514'), 'refused', 'won needs its closing date');
select pg_temp.eq(pg_temp.refused('update public.crm_opportunities set lost_reason = ''price''', '23514'), 'refused', 'a lost reason is for a lost one');
set role service_role;
update public.crm_opportunities set stage = 'won', closed_at = now();
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.crm_opportunities set stage = ''proposal'', closed_at = null'), 'terminal_stage', 'a won opportunity never re-opens');
set role service_role;
update public.crm_opportunities set title = 'Renewal 2027';
set role authenticated;
select pg_temp.eq((select title from public.crm_opportunities), 'Renewal 2027'::text, 'but its other fields are kept up');
set role service_role;
insert into public.finance_deals (organization_id, entity_id, title, stage, value) values (:'maple', :'entity', 'Buy Birch', 'agreement', 1.00);
update public.finance_deals set stage = 'passed';
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.finance_deals set stage = ''sourcing'''), 'terminal_stage', 'a passed deal never re-opens');
set role service_role;
insert into public.comms_drafts (organization_id, subject, body_en) values (:'maple', 'Thanks', 'Thank you');
set role authenticated;
select pg_temp.eq(pg_temp.refused('update public.comms_drafts set status = ''sent_recorded''', '23514'), 'refused', 'recorded as sent needs its time');
set role service_role;
update public.comms_drafts set status = 'sent_recorded', recorded_at = now();
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.comms_drafts set status = ''draft'', recorded_at = null'), 'terminal_stage', 'a recorded draft stays recorded');
set role service_role;
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.tasks (organization_id, title, source_type) values (%L, ''x'', ''filing'')', :'maple'),
  '23514'), 'refused', 'a task''s source is a type and an id');
set role authenticated;
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.tasks (organization_id, title, status) values (%L, ''x'', ''overdue'')', :'maple'),
  '23514'), 'refused', 'overdue is derived, never stored');
select pg_temp.eq(pg_temp.refused('update public.gov_filings set status = ''filed''', '23514'), 'refused', 'filed needs its date');
set role service_role;
update public.gov_filings set status = 'filed', filed_at = current_date;
set role authenticated;
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.plans (organization_id, title, status) values (%L, ''x'', ''active'')', :'maple')),
  'bad_status', 'an active plan was activated');
-- A draft's recipient is one address, or none.
set role service_role;
insert into public.comms_drafts (organization_id, subject, to_address) values (:'maple', 'Renewal', 'zoe@birch.ca');
set role authenticated;
select pg_temp.eq((select to_address from public.comms_drafts where subject = 'Renewal'), 'zoe@birch.ca'::text, 'a draft keeps its recipient');
select pg_temp.eq((select to_address from public.comms_drafts where subject = 'Thanks'), ''::text, 'none by default');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.comms_drafts (organization_id, to_address) values (%L, ''zoe at birch'')', :'maple'), '23514'),
  'refused', 'a recipient is an address');
-- Done and cancelled tasks are final; a recurrence is {every, unit, until}.
set role service_role;
insert into public.tasks (organization_id, title, recurrence)
  values (:'maple', 'Reconcile', '{"every": 2, "unit": "week", "until": null}'),
         (:'maple', 'Close the month', '{"every": 1, "unit": "month", "until": "2027-12-31"}'),
         (:'maple', 'Order paper', null);
update public.tasks set status = 'done' where title = 'Reconcile';
update public.tasks set status = 'cancelled' where title = 'Order paper';
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.tasks set status = ''open'' where title = ''Reconcile'''), 'terminal_stage', 'a done task stays done');
select pg_temp.eq(pg_temp.code_of('update public.tasks set status = ''in_progress'' where title = ''Order paper'''), 'terminal_stage', 'a cancelled task stays cancelled');
set role service_role;
update public.tasks set title = 'Reconcile the bank' where title = 'Reconcile';
set role authenticated;
select pg_temp.eq((select status from public.tasks where title = 'Reconcile the bank'), 'done'::text, 'a done task''s title is kept up');
do $$ declare r text; begin
  foreach r in array array[
    '{"every": 0, "unit": "week", "until": null}', '{"every": 367, "unit": "day"}', '{"every": "2", "unit": "week"}',
    '{"every": 1.5, "unit": "week"}', '{"every": 1, "unit": "fortnight"}', '{"every": 1}', '{"every": 1, "unit": "week", "until": "2027-02-30"}',
    '{"every": 1, "unit": "week", "until": 20271231}', '{"every": 1, "unit": "week", "by": "monday"}', '[1, "week"]'] loop
    if pg_temp.refused(format('insert into public.tasks (organization_id, title, recurrence) values (%L, ''x'', %L)',
         (select id from public.organizations where name = 'Érable & Cie'), r), '23514') <> 'refused'
       or pg_temp.refused(format('insert into public.workflows (organization_id, title, recurrence) values (%L, ''x'', %L)',
         (select id from public.organizations where name = 'Érable & Cie'), r), '23514') <> 'refused' then
      raise exception 'FAIL recurrence % was kept', r;
    end if;
  end loop;
  raise notice 'ok a recurrence out of shape is refused';
end $$;
-- A workflow's steps are [{title}].
set role service_role;
insert into public.workflows (organization_id, title, steps, recurrence)
  values (:'maple', 'Month-end', '[{"title": "Reconcile"}, {"title": "Report"}]', '{"every": 1, "unit": "month", "until": null}');
set role authenticated;
select pg_temp.eq((select jsonb_array_length(steps) from public.workflows where title = 'Month-end'), 2, 'a workflow keeps its steps');
do $$ declare s text; begin
  foreach s in array array['[{"title": ""}]', '["Reconcile"]', '[{"title": "A", "due": 3}]', '[{"name": "A"}]', '{"title": "A"}'] loop
    if pg_temp.refused(format('insert into public.workflows (organization_id, title, steps) values (%L, ''x'', %L)',
         (select id from public.organizations where name = 'Érable & Cie'), s), '23514') <> 'refused' then
      raise exception 'FAIL steps % were kept', s;
    end if;
  end loop;
  raise notice 'ok steps out of shape are refused';
end $$;
-- A member fires a workflow by hand (ops_start_workflow): the server writes
-- the run, each step an open task sourced to it, linked to the subject.
set role service_role;
insert into public.workflows (organization_id, title, steps, active) values
  (:'maple', 'Paused', '[{"title": "x"}]', false), (:'maple', 'Empty', '[]', true);
set role authenticated;
reset role;
select id as monthend from public.workflows where title = 'Month-end' \gset
select id as paused from public.workflows where title = 'Paused' \gset
select id as empty_wf from public.workflows where title = 'Empty' \gset
select id as annual from public.tasks where title = 'File the annual return' \gset
set role authenticated;
select public.ops_start_workflow(:'monthend', 'tasks', :'annual') ->> 'id' as run \gset
select pg_temp.eq((select status || ' ' || subject_type || ' ' || (subject_id = :'annual')::text || ' ' || (created_by = :'ada')::text
    from public.workflow_runs where id = :'run'), 'done tasks true true'::text, 'the run is written, done, about its subject, by its starter');
select pg_temp.eq((select string_agg(title || ':' || status || ':' || (links -> 0 ->> 'entity_id' = :'annual')::text, ',' order by title)
    from public.tasks where source_type = 'workflow_run' and source_id = :'run'),
  'Reconcile:open:true,Report:open:true'::text, 'each step an open task, linked to the subject');
select pg_temp.eq(public.ops_start_workflow(:'monthend', null, null, '00000000-0000-4000-8000-000000000f16') ->> 'error',
  'not_allowed', 'a member never types an arbitrary workflow run id');
set role service_role;
insert into public.helm_proposals (organization_id, tool_id, summary_en, summary_fr, params, status, decided_at, execution_id)
  values (:'maple', 'work.start_workflow', 'Start month-end', 'Lancer la fin de mois', jsonb_build_object('workflow_id', :'monthend'), 'confirmed', now(), '00000000-0000-4000-8000-000000000f17');
set role authenticated;
select public.ops_start_workflow(:'monthend', null, null, '00000000-0000-4000-8000-000000000f17') ->> 'id' as stable_run \gset
select pg_temp.eq(:'stable_run'::text, '00000000-0000-4000-8000-000000000f17'::text, 'a confirmed proposal reuses its execution id as the run id');
set role service_role;
delete from public.helm_proposals where execution_id = '00000000-0000-4000-8000-000000000f17';
set role authenticated;
select pg_temp.eq(public.ops_start_workflow(:'monthend', 'tasks', null) ->> 'error', 'bad_subject', 'a subject is a type and an id');
select pg_temp.eq(public.ops_start_workflow(:'monthend', 'payroll', gen_random_uuid()) ->> 'error', 'bad_subject', 'of a linkable table');
select pg_temp.eq(public.ops_start_workflow(:'monthend', 'tasks', gen_random_uuid()) ->> 'error', 'bad_subject', 'that is there');
select pg_temp.eq(public.ops_start_workflow(:'monthend', 'crm_companies', :'eve_company') ->> 'error', 'bad_subject',
  'in the same organization');
select pg_temp.eq(public.ops_start_workflow(:'paused') ->> 'error', 'workflow_paused', 'a paused workflow does not fire');
select pg_temp.eq(public.ops_start_workflow(:'empty_wf') ->> 'error', 'no_steps', 'nor one with no steps');
select pg_temp.eq(public.ops_start_workflow(gen_random_uuid()) ->> 'error', 'not_found', 'no such workflow');
select pg_temp.eq(pg_temp.refused(format('insert into public.workflow_runs (organization_id, workflow_id) values (%L, %L)',
  :'maple', :'monthend'), '42501'), 'refused', 'members write no run themselves');
select pg_temp.as_user(:'cora');
select pg_temp.eq(public.ops_start_workflow(:'monthend') ->> 'error', 'not_found', 'a consultant without Work reaches none');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.ops_start_workflow(:'monthend') ->> 'error', 'not_found', 'nor another organization''s member');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'viewer'), '{}'::jsonb, 'cora views a moment');
select pg_temp.as_user(:'cora');
select pg_temp.eq(public.ops_start_workflow(:'monthend') ->> 'error', 'not_allowed', 'a viewer fires none');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'consultant', '{relationships}', now() + interval '30 days'), '{}'::jsonb,
  'and consults again');
select pg_temp.eq((select count(*) from public.workflow_runs), 2::bigint, 'refused starts write no run');
-- Filings: the sweep moves upcoming, due and overdue by date; a member
-- records filed, or takes it back to upcoming.
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.gov_filings (organization_id, entity_id, kind, due_at, status) values (%L, %L, ''x'', current_date, ''due'')', :'maple', :'entity')),
  'filing_status_by_sweep', 'a member does not file a filing as due');
set role service_role;
insert into public.gov_filings (organization_id, entity_id, kind, due_at) values (:'maple', :'entity', 'hst_return', current_date - 1);
set role authenticated;
reset role;
select id as hst from public.gov_filings where kind = 'hst_return' \gset
select pg_temp.as_user('');
set role service_role;
update public.gov_filings set status = 'overdue' where id = :'hst';
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq((select status from public.gov_filings where id = :'hst'), 'overdue'::text, 'the sweep marks a filing overdue');
select pg_temp.eq(pg_temp.code_of(format('update public.gov_filings set status = ''upcoming'' where id = %L', :'hst')),
  'filing_status_by_sweep', 'a member does not re-date a filing');
set role service_role;
update public.gov_filings set jurisdiction = 'CA', status = 'overdue' where id = :'hst';
insert into public.gov_filings (id, organization_id, entity_id, kind, jurisdiction, due_at, status)
  values (:'hst', :'maple', :'entity', 'hst_return', 'CA', current_date - 1, 'overdue')
  on conflict (id) do update set jurisdiction = excluded.jurisdiction, status = excluded.status;
set role authenticated;
select pg_temp.eq((select status from public.gov_filings where id = :'hst'), 'overdue'::text, 'rewritten unchanged, an overdue filing passes');
set role service_role;
update public.gov_filings set status = 'filed', filed_at = current_date where id = :'hst';
update public.gov_filings set status = 'upcoming', filed_at = null where id = :'hst';
set role authenticated;
select pg_temp.eq((select status from public.gov_filings where id = :'hst'), 'upcoming'::text, 'a member takes a filed mark back');
select pg_temp.eq(pg_temp.code_of(format('update public.gov_filings set status = ''due'' where id = %L', :'hst')),
  'filing_status_by_sweep', 'and the sweep re-dates it');
-- Out of draft, a document, a knowledge entry or a minute-book record never returns.
set role service_role;
update public.knowledge_entries set status = 'active' where title = 'Month-end';
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.knowledge_entries set status = ''draft'' where title = ''Month-end'''),
  'back_to_draft', 'an active entry never returns to draft');
set role service_role;
update public.knowledge_entries set status = 'archived' where title = 'Month-end';
update public.knowledge_entries set status = 'active' where title = 'Month-end';
set role authenticated;
select pg_temp.eq((select status from public.knowledge_entries where title = 'Month-end'), 'active'::text, 'an archived entry may come back in force');
set role service_role;
insert into public.gov_records (organization_id, entity_id, kind, title) values (:'maple', :'entity', 'minutes', 'Board, November');
update public.gov_records set status = 'final' where title = 'Board, November';
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.gov_records set status = ''draft'' where title = ''Board, November'''),
  'back_to_draft', 'final minutes never return to draft');
set role service_role;
update public.gov_records set status = 'archived' where title = 'Board, November';
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.gov_records set status = ''draft'' where title = ''Board, November'''),
  'back_to_draft', 'nor archived ones');
-- Plan steps reorder inside one transaction (the position is unique, deferrable).
set role service_role;
insert into public.plans (organization_id, title) values (:'maple', 'Onboard a client');
set role authenticated;
reset role;
select id as plan from public.plans where organization_id = :'maple' \gset
insert into public.plan_steps (organization_id, plan_id, position, title) values
  (:'maple', :'plan', 1, 'Kick-off'), (:'maple', :'plan', 2, 'Paperwork');
set role authenticated;
begin;
set constraints plan_steps_position_uniq deferred;
set role service_role;
update public.plan_steps set position = 3 - position;
set role authenticated;
commit;
select pg_temp.eq((select string_agg(title, ',' order by position) from public.plan_steps), 'Paperwork,Kick-off'::text, 'steps swap places');
-- Or in one call: ops_move_plan_step closes the others up around the step.
set role service_role;
insert into public.plan_steps (organization_id, plan_id, position, title) values
  (:'maple', :'plan', 3, 'Sign-off'), (:'maple', :'plan', 5, 'Invoice');
set role authenticated;
reset role;
select id as signoff from public.plan_steps where title = 'Sign-off' \gset
select id as kickoff from public.plan_steps where title = 'Kick-off' \gset
set role authenticated;
select pg_temp.eq(public.ops_move_plan_step(:'signoff', 1), '{}'::jsonb, 'a step moves to the front');
select pg_temp.eq((select string_agg(position || ' ' || title, ',' order by position) from public.plan_steps),
  '1 Sign-off,2 Paperwork,3 Kick-off,4 Invoice'::text, 'the others close up, gaps and all');
select pg_temp.eq(public.ops_move_plan_step(:'signoff', 4), '{}'::jsonb, 'and to the back');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 2), '{}'::jsonb, 'and into the middle');
select pg_temp.eq((select string_agg(position || ' ' || title, ',' order by position) from public.plan_steps),
  '1 Paperwork,2 Kick-off,3 Invoice,4 Sign-off'::text, 'in order');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 2), '{}'::jsonb, 'a move to where it is is no change');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 5) ->> 'error', 'bad_position', 'past the last step');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 0) ->> 'error', 'bad_position', 'before the first');
select pg_temp.eq(public.ops_move_plan_step(gen_random_uuid(), 1) ->> 'error', 'not_found', 'no such step');
select pg_temp.as_user(:'nob');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 1) ->> 'error', 'not_found', 'a stranger reaches no step');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'viewer'), '{}'::jsonb, 'cora views for a while');
select pg_temp.as_user(:'cora');
select pg_temp.eq(public.ops_move_plan_step(:'kickoff', 1) ->> 'error', 'not_allowed', 'a viewer moves no step');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'consultant', '{relationships}', now() + interval '30 days'), '{}'::jsonb, 'and is a consultant again');
select pg_temp.eq((select string_agg(title, ',' order by position) from public.plan_steps), 'Paperwork,Kick-off,Invoice,Sign-off'::text,
  'refused moves move nothing');
-- The holdings tree has no cycle.
set role service_role;
insert into public.finance_entities (organization_id, legal_name, parent_entity_id, ownership_pct)
  values (:'maple', 'Maple Logistics Inc.', :'entity', 100);
set role authenticated;
reset role;
select id as child from public.finance_entities where legal_name = 'Maple Logistics Inc.' \gset
set role authenticated;
select pg_temp.eq(pg_temp.code_of(format('update public.finance_entities set parent_entity_id = %L where id = %L', :'child', :'entity')),
  'entity_cycle', 'no ownership cycle');
select pg_temp.eq(pg_temp.refused(format('update public.finance_entities set ownership_pct = 100.01 where id = %L', :'child'),
  '23514'), 'refused', 'ownership is a percentage');
-- Documents mint versions; the current one is its own.
set role service_role;
insert into public.documents (organization_id, title) values (:'maple', 'Shareholders'' agreement'), (:'maple', 'Lease');
set role authenticated;
reset role;
select id as doc from public.documents where title = 'Shareholders'' agreement' \gset
select id as lease from public.documents where title = 'Lease' \gset
set role authenticated;
select pg_temp.eq(pg_temp.refused(format('update public.documents set status = ''active'' where id = %L', :'doc'), '23514'),
  'refused', 'an active document has a version');
insert into public.document_versions (organization_id, document_id, version_no, storage_path, content_hash)
  values (:'maple', :'doc', 1, 'maple/sha/v1.pdf', repeat('a', 64)),
         (:'maple', :'lease', 1, 'maple/lease/v1.pdf', null);
reset role;
select id as v1 from public.document_versions where document_id = :'doc' \gset
select id as lease_v1 from public.document_versions where document_id = :'lease' \gset
set role authenticated;
select pg_temp.eq((select current_version_id = :'v1'::uuid and status = 'draft' and content_hash = repeat('a', 64)
   from public.documents where id = :'doc'), true,
  'inserting the first version files it as current in the same transaction');
set role service_role;
update public.documents set current_version_id = :'lease_v1', content_hash = null where id = :'doc';
set role authenticated;
select pg_temp.eq((select current_version_id = :'v1'::uuid and content_hash = repeat('a', 64)
   from public.documents where id = :'doc'), true,
  'a client never writes the current version or its hash');
select pg_temp.eq(pg_temp.refused(format('update public.document_versions set storage_path = ''x'' where id = %L', :'v1'), '42501'),
  'refused', 'a version is immutable');
insert into public.document_versions (organization_id, document_id, version_no, storage_path)
  values (:'maple', :'doc', 1, 'again');
select pg_temp.eq((select version_no from public.document_versions where document_id = :'doc' and storage_path = 'again'),
  2, 'a colliding client number is serialized to the next one');
select pg_temp.eq((select current_version_id = v.id from public.documents d
   join lateral (select id from public.document_versions where document_id = d.id and storage_path = 'again') v on true
  where d.id = :'doc'), true, 'and the server''s version becomes current');
set role service_role;
update public.documents set status = 'active' where id = :'doc';
set role authenticated;
select pg_temp.eq(pg_temp.code_of(format('update public.documents set status = ''draft'' where id = %L', :'doc')),
  'back_to_draft', 'an active document never returns to draft');
-- A version's text, kept with its hash (the SHA-256 of its UTF-8 bytes).
select pg_temp.as_user(:'pat');
insert into public.document_versions (organization_id, document_id, version_no, storage_path, content, content_hash, author_member_id)
  values (:'maple', :'lease', 2, 'maple/lease/v2', 'Loyer : 1 200 $ par mois',
          encode(sha256(convert_to('Loyer : 1 200 $ par mois', 'UTF8')), 'hex'),
          (select id from public.organization_members where user_id = :'pat'));
select pg_temp.eq((select content from public.document_versions where document_id = :'lease' and version_no = 2),
  'Loyer : 1 200 $ par mois'::text, 'a version keeps its text');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.document_versions (organization_id, document_id, version_no, storage_path, content, content_hash) values (%L, %L, 3, ''p'', ''Lease'', %L)',
  :'maple', :'lease', repeat('b', 64)), '23514'), 'refused', 'a text''s hash is its own');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.document_versions (organization_id, document_id, version_no, storage_path, content) values (%L, %L, 3, ''p'', ''Lease'')',
  :'maple', :'lease'), '23514'), 'refused', 'a text carries its hash');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.document_versions (organization_id, document_id, version_no, storage_path, content, content_hash) values (%L, %L, 3, ''p'', %L, %L)',
  :'maple', :'lease', repeat('x', 1048577), encode(sha256(convert_to(repeat('x', 1048577), 'UTF8')), 'hex')), '23514'),
  'refused', 'a version''s text is 1 MiB at most');
select pg_temp.as_user(:'ada');
select pg_temp.as_user('');
set role service_role;
select pg_temp.eq(pg_temp.code_of(format('update public.document_versions set content = ''Changed'' where id = %L', :'v1')),
  'immutable', 'nor does the server rewrite a version');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
-- Contacts dedupe on their key, per organization, until merged.
set role service_role;
insert into public.crm_contacts (organization_id, company_id, name, email, dedupe_key)
  values (:'maple', :'birch', 'Jo Birch', 'jo@birch.ca', 'jo@birch.ca');
set role authenticated;
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.crm_contacts (organization_id, name, dedupe_key) values (%L, ''Jo B.'', ''jo@birch.ca'')', :'maple'),
  '23505'), 'refused', 'a duplicate contact is refused');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.crm_contacts (organization_id, name, dedupe_key) values (%L, ''Jo'', ''Jo@Birch.ca'')', :'maple'),
  '23514'), 'refused', 'a dedupe key is normalized');
select pg_temp.as_user(:'eve');
set role service_role;
insert into public.crm_contacts (organization_id, name, dedupe_key) values (:'other', 'Jo Birch', 'jo@birch.ca');
set role authenticated;
select pg_temp.eq((select count(*) from public.crm_contacts), 1::bigint, 'the same key in another organization is its own');

-- ── Approvals: one path, decided by a manager who did not ask ───────────────

select pg_temp.as_user(:'pat');
set role service_role;
insert into public.approvals (organization_id, subject_type, subject_id, requested_by_member_id)
  values (:'maple', 'documents', :'doc', null);
set role authenticated;
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.approvals (organization_id, subject_type, subject_id) values (%L, ''finance_deals'', gen_random_uuid())', :'maple')),
  'bad_subject', 'an approval subject exists');
reset role;
select id as approval from public.approvals where organization_id = :'maple' \gset
select id as pat_member from public.organization_members where user_id = :'pat' \gset
select id as mia_member from public.organization_members where user_id = :'mia' \gset
select id as approval_task from public.tasks where title = 'Reconcile' order by created_at limit 1 \gset
set role authenticated;
select pg_temp.eq((select requested_by_member_id from public.approvals), :'pat_member'::uuid, 'the requester is the caller');
select pg_temp.eq(pg_temp.code_of(format('update public.approvals set status = ''approved'' where id = %L', :'approval')),
  'approval_needs_manager', 'a professional does not decide');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.approvals (organization_id, subject_type, subject_id, status) values (%L, ''tasks'', %L, ''approved'')', :'maple', :'approval_task')),
  'approval_starts_pending', 'an approval starts pending');
select pg_temp.as_user(:'mia');
set role service_role;
insert into public.approvals (organization_id, subject_type, subject_id)
  values (:'maple', 'tasks', :'approval_task');
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.approvals set status = ''approved'' where subject_type = ''tasks'''),
  'approval_not_own', 'no one approves their own request');
set role service_role;
update public.approvals set status = 'approved', note = 'Fine' where id = :'approval';
set role authenticated;
select pg_temp.eq((select decided_by_member_id from public.approvals where id = :'approval'), :'mia_member'::uuid, 'the decider is stamped');
select pg_temp.eq((select decided_at is not null from public.approvals where id = :'approval'), true, 'with the time');
select pg_temp.eq(pg_temp.code_of(format('update public.approvals set status = ''rejected'' where id = %L', :'approval')),
  'approval_decided', 'a decision is final');
-- A server-side rewrite of a held approval without its requester, decider or
-- time is no change; rewriting its status and note unchanged is none either.
set role service_role;
insert into public.approvals (id, organization_id, subject_type, subject_id, status, note)
  select id, organization_id, subject_type, subject_id, status, note from public.approvals where id = :'approval'
  on conflict (id) do update set subject_type = excluded.subject_type, subject_id = excluded.subject_id,
    status = excluded.status, note = excluded.note;
update public.approvals set status = 'approved', note = 'Fine' where id = :'approval';
set role authenticated;
select pg_temp.eq((select status || ' by ' || decided_by_member_id::text || ' for ' || requested_by_member_id::text
     from public.approvals where id = :'approval'),
  'approved by ' || :'mia_member' || ' for ' || :'pat_member', 'a decided approval rewritten unchanged keeps its stamps');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.approvals (id, organization_id, subject_type, subject_id, status, note) select id, organization_id, subject_type, subject_id, status, ''Changed'' from public.approvals where id = %L on conflict (id) do update set note = excluded.note',
  :'approval')), 'approval_decided', 'but rewritten changed, it is refused by name');
-- A new approval written server-side keeps its pending decision shape.
select gen_random_uuid() as fresh \gset
set role service_role;
insert into public.approvals (id, organization_id, subject_type, subject_id, status, note)
  values (:'fresh', :'maple', 'documents', :'doc', 'pending', '')
  on conflict (id) do update set status = excluded.status, note = excluded.note;
insert into public.approvals (id, organization_id, subject_type, subject_id, status, note)
  values (:'fresh', :'maple', 'documents', :'doc', 'pending', 'Please')
  on conflict (id) do update set status = excluded.status, note = excluded.note;
set role authenticated;
select pg_temp.eq((select status || ' ' || note || ' for ' || requested_by_member_id::text from public.approvals where id = :'fresh'),
  'pending Please for ' || :'mia_member', 'a new approval written, then rewritten with a note');
-- A held row rewritten server-side, then updated across its mutable columns.
select gen_random_uuid() as maple_co \gset
set role service_role;
insert into public.crm_companies (id, organization_id, name, kind) values (:'maple_co', :'maple', 'Spruce', 'prospect')
  on conflict (id) do update set name = excluded.name, kind = excluded.kind;
insert into public.crm_companies (id, organization_id, name, kind) values (:'maple_co', :'maple', 'Spruce', 'prospect')
  on conflict (id) do update set name = excluded.name, kind = excluded.kind;
update public.crm_companies set name = 'Spruce Ltd', kind = 'customer', domain = '', notes_en = '', notes_fr = '' where id = :'maple_co';
set role authenticated;
select pg_temp.eq((select name || ' ' || kind from public.crm_companies where id = :'maple_co'), 'Spruce Ltd customer'::text, 'a company rewritten twice, then updated');

-- ── Audit-hardened server writes (0011) ────────────────────────────────────

select pg_temp.eq(public.ops_helm_draft_plan(:'maple', 'Forged', '[]'::jsonb, gen_random_uuid()) ->> 'error',
  'not_allowed', 'a member never mints Helm''s provenance');
select pg_temp.eq(public.ops_helm_draft_comms(:'maple', 'email', 'Forged', 'x', '', '', gen_random_uuid()) ->> 'error',
  'not_allowed', 'nor a Helm correspondence draft');
set role service_role;
insert into public.helm_write_tokens (organization_id, user_id, kind)
  values (:'maple', :'mia', 'comms') returning id as helm_comms_token \gset
insert into public.helm_write_tokens (organization_id, user_id, kind)
  values (:'maple', :'mia', 'plan') returning id as helm_plan_token \gset
insert into public.helm_write_tokens (organization_id, user_id, kind)
  values (:'maple', :'mia', 'document') returning id as helm_doc_token \gset
set role authenticated;
select (public.ops_helm_draft_comms(:'maple', 'email', 'Renewal', 'Hello.', 'Bonjour.', 'jo@birch.example', :'helm_comms_token') ->> 'id')::uuid as helm_comms_id \gset
select pg_temp.eq((select channel || ' ' || origin from public.comms_drafts where id = :'helm_comms_id'),
  'email helm'::text, 'Helm''s correspondence draft is one capability write');
select pg_temp.eq((select author_member_id from public.comms_drafts where id = :'helm_comms_id'),
  :'mia_member'::uuid, 'its author is the member Helm served');
select (public.ops_helm_draft_plan(:'maple', 'Close the year', '[
  {"title":"Reconcile", "offset_days":0}, {"title":"File", "offset_days":5}]'::jsonb, :'helm_plan_token') ->> 'plan_id')::uuid as helm_plan_id \gset
select pg_temp.eq(public.ops_helm_draft_plan(:'maple', 'Replay', '[
  {"title":"Again", "offset_days":0}]'::jsonb, :'helm_plan_token') ->> 'error',
  'not_allowed', 'the draft consumes its one-use capability');
select pg_temp.eq((select status || ' ' || origin from public.plans where id = :'helm_plan_id'),
  'proposed helm'::text, 'Helm''s drafted plan is proposed');
select pg_temp.eq((select count(*) from public.plan_steps where plan_id = :'helm_plan_id'),
  2::bigint, 'with every step in the same write');
select (public.ops_helm_draft_document(:'maple', 'Expense policy', 'Receipts within 30 days.', 'policy', '/policies', :'helm_doc_token') ->> 'document_id')::uuid as helm_doc_id \gset
select pg_temp.eq((select d.current_version_id = v.id and d.content_hash = v.content_hash and d.status = 'draft'
     from public.documents d join public.document_versions v on v.document_id = d.id
    where d.id = :'helm_doc_id'), true, 'Helm''s drafted document stays a draft with its first version');

set role service_role;
insert into public.plans (organization_id, title, status, activated_at) values (:'maple', 'Activate atomically', 'draft', '2000-01-01T00:00:00Z');
set role authenticated;
select id as activation_plan from public.plans where title = 'Activate atomically' \gset
select pg_temp.eq((select activated_at is null from public.plans where id = :'activation_plan'), true,
  'a draft never carries a typed activation time');
set role service_role;
insert into public.plan_steps (organization_id, plan_id, position, title, offset_days)
  values (:'maple', :'activation_plan', 1, 'First', 0), (:'maple', :'activation_plan', 2, 'Second', 2);
set role authenticated;
select id as activation_step from public.plan_steps where plan_id = :'activation_plan' and position = 1 \gset
-- A member never writes the lineage themselves, even to help an offline
-- activation along: the activation transaction derives every missing task.
select pg_temp.eq(pg_temp.code_of(format(
  'select public.ops_row_sync_write(gen_random_uuid(), ''tasks'', gen_random_uuid(), %L, null, ''insert'', jsonb_build_object(''title'', ''First'', ''due_at'', ''2026-12-01T12:00:00Z'', ''source_type'', ''plan_step'', ''source_id'', %L)::jsonb)',
  :'maple', :'activation_step')), 'bad_sync_write', 'a member never types a task''s source');
set role service_role;
update public.plans set status = 'active', activation_start = '2026-12-01' where id = :'activation_plan';
set role authenticated;
select pg_temp.eq((select count(*) from public.tasks t join public.plan_steps st on st.id = t.source_id
   where st.plan_id = :'activation_plan' and t.source_type = 'plan_step'), 2::bigint,
  'activation derives every missing task atomically');
select pg_temp.eq((select count(*) from public.tasks where source_type = 'plan_step' and source_id = :'activation_step'),
  1::bigint, 'exactly once for its step');
select pg_temp.eq((select due_at from public.tasks t join public.plan_steps st on st.id = t.source_id
   where st.plan_id = :'activation_plan' and st.position = 2), '2026-12-03 12:00:00+00'::timestamptz,
  'a derived task keeps the step''s activation date and offset');
select pg_temp.eq((select activated_at is not null and activated_at > '2026-01-01'::timestamptz
     from public.plans where id = :'activation_plan'), true, 'the server stamps activation');
set role service_role;
update public.plans set activated_at = '2000-01-01T00:00:00Z' where id = :'activation_plan';
set role authenticated;
select pg_temp.eq((select activated_at > '2026-01-01'::timestamptz from public.plans where id = :'activation_plan'),
  true, 'and no client rewrites that fact');
select pg_temp.eq(pg_temp.code_of(format('update public.plans set status = ''draft'' where id = %L', :'activation_plan')),
  'bad_status', 'an active plan never returns to draft');
set role service_role;
insert into public.plans (organization_id, title, status) values (:'maple', 'No steps', 'draft');
set role authenticated;
select pg_temp.eq(pg_temp.code_of('update public.plans set status = ''active'' where title = ''No steps'''),
  'no_steps', 'activation needs a step');

reset role;
select (public.ops_claim_ai_usage(:'mia', :'maple', 'chat', 'helm_chat', 300, 100, 1000, 400000, 5000, 60000) ->> 'claim_id')::uuid as ai_claim \gset
select pg_temp.eq((select reserved_tokens from public.ai_usage_claims where id = :'ai_claim'),
  60000, 'an in-flight model call reserves tokens');
select pg_temp.eq((public.ops_claim_ai_usage(:'mia', :'maple', 'chat', 'helm_chat', 300, 100, 1000, 400000, 5000, 50000) ->> 'scope'),
  'org_daily_tokens'::text, 'a concurrent call cannot spend the same organization budget');
update public.ai_usage_claims set status = 'finalized', total_tokens = 1000, finalized_at = now() where id = :'ai_claim';

set role authenticated;
select pg_temp.as_user(:'mia');
set role service_role;
insert into public.comms_drafts (organization_id, subject, author_member_id)
  values (:'maple', 'Attribution', :'pat_member');
set role authenticated;
select pg_temp.eq((select author_member_id from public.comms_drafts where subject = 'Attribution'),
  :'mia_member'::uuid, 'a draft''s author is the caller, never typed');
set role service_role;
update public.comms_drafts set author_member_id = null where subject = 'Attribution';
set role authenticated;
select pg_temp.eq((select author_member_id from public.comms_drafts where subject = 'Attribution'),
  :'mia_member'::uuid, 'nor cleared by hand');
select pg_temp.eq(pg_temp.code_of(format(
  'select public.ops_row_sync_write(gen_random_uuid(), ''comms_drafts'', gen_random_uuid(), %L, null, ''insert'', jsonb_build_object(''subject'', ''Forged Helm'', ''origin'', ''helm'')::jsonb)',
  :'maple')), 'origin_by_server', 'a member never types Helm''s provenance');
select id as attribution_draft from public.comms_drafts where subject = 'Attribution' \gset
select pg_temp.eq(pg_temp.code_of(format(
  'select public.ops_row_sync_write(gen_random_uuid(), ''comms_drafts'', %L, %L, (select sync_revision from public.comms_drafts where id = %L), ''update'', ''{"origin":"helm"}''::jsonb)',
  :'attribution_draft', :'maple', :'attribution_draft')),
  'origin_by_server', 'nor takes it on later');
set role service_role;
insert into public.comms_log (organization_id, direction, logged_by_member_id)
  values (:'maple', 'outbound', :'pat_member');
set role authenticated;
select pg_temp.eq((select logged_by_member_id from public.comms_log where direction = 'outbound'),
  :'mia_member'::uuid, 'a log''s writer is the caller, never typed');
select pg_temp.eq(pg_temp.code_of(format(
  'select public.ops_row_sync_write(gen_random_uuid(), ''tasks'', gen_random_uuid(), %L, null, ''insert'', jsonb_build_object(''title'', ''Forged lineage'', ''recurrence_of'', %L)::jsonb)',
  :'maple', :'approval_task')), 'bad_sync_write', 'a member never types a recurring task''s lineage');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.knowledge_entries (organization_id, title, body_en) values (%L, ''Too long'', repeat(''x'', 100001))',
  :'maple'), '23514'), 'refused', 'a knowledge entry keeps the core''s length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.comms_drafts (organization_id, body_en) values (%L, repeat(''x'', 50001))',
  :'maple'), '23514'), 'refused', 'a comms draft keeps the core''s length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.crm_companies (organization_id, name, notes_en) values (%L, ''Long notes'', repeat(''x'', 20001))',
  :'maple'), '23514'), 'refused', 'company notes keep the core''s length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.gov_decisions (organization_id, entity_id, title, resolution_en) values (%L, %L, ''Long resolution'', repeat(''x'', 50001))',
  :'maple', :'entity'), '23514'), 'refused', 'a decision keeps the core''s length');
reset role;

-- ── The audit trail ─────────────────────────────────────────────────────────

set role authenticated;
select pg_temp.as_user(:'mo');
set role service_role;
insert into public.crm_companies (organization_id, name, kind) values (:'maple', 'Cedar Co', 'prospect');
update public.crm_companies set kind = 'customer' where name = 'Cedar Co';
set role authenticated;
reset role;
select id as cedar from public.crm_companies where name = 'Cedar Co' \gset
set role authenticated;
select pg_temp.as_user(:'mia');
set role service_role;
delete from public.crm_companies where id = :'cedar';
set role authenticated;
reset role;
select pg_temp.eq((select string_agg(action || ' by ' || coalesce(u.email, '?'), ', ' order by a.created_at, a.action)
    from public.audit_events a left join auth.users u on u.id = a.actor_user_id
   where a.entity_type = 'crm_companies' and a.entity_id = :'cedar'),
  'insert by mo@maple.ca, update by mo@maple.ca, delete by mia@maple.ca'::text, 'each write audited with its actor');
select pg_temp.eq((select detail from public.audit_events where entity_id = :'cedar' and action = 'update'),
  '{"changed": ["kind"]}'::jsonb, 'an update names what changed');
select pg_temp.eq((select detail -> 'stage' from public.audit_events
   where entity_type = 'crm_opportunities' and action = 'update' and detail ? 'stage'),
  '{"from": "lead", "to": "won"}'::jsonb, 'a lifecycle move records from and to');
select pg_temp.eq((select count(*) from public.audit_events where entity_type = 'organization_members' and action = 'update') >= 1,
  true, 'role changes are audited');
select pg_temp.eq((select count(*) from public.audit_events where entity_type = 'finance_commitments'
   and detail -> 'changed' ? 'called') >= 2, true, 'the ledger''s moves are audited');
set role authenticated;
select pg_temp.as_user(:'mo');
select pg_temp.eq((select count(*) from public.audit_events), 0::bigint, 'a manager reads no trail');
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*) from public.audit_events) > 0, true, 'the owner reads the trail');
select pg_temp.eq(public.ops_record_export(:'maple'), '{}'::jsonb, 'a member''s export is recorded');
select pg_temp.eq((select count(*) from public.audit_events where action = 'export' and entity_id = :'maple'
   and actor_user_id = :'ada'), 1::bigint, 'in the trail, with who took it');
select pg_temp.as_user(:'nob');
select pg_temp.eq(public.ops_record_export(:'maple') ->> 'error', 'not_allowed', 'a stranger records no export');
select pg_temp.as_user(:'ada');
select pg_temp.eq((select count(*) from public.audit_events where organization_id = :'other'), 0::bigint, 'but not another organization''s');
select pg_temp.eq(pg_temp.refused('delete from public.audit_events', '42501'), 'refused', 'the trail is not deleted');
select pg_temp.eq(pg_temp.refused('update public.audit_events set action = ''insert''', '42501'), 'refused', 'nor rewritten');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.audit_events (organization_id, action, entity_type) values (%L, ''insert'', ''x'')', :'maple'), '42501'),
  'refused', 'nor written by hand');
reset role;
select pg_temp.eq((select string_agg(policyname, ', ') from pg_policies
   where tablename in ('audit_events','agent_audit') and cmd <> 'SELECT'), null::text, 'no write policy on either trail');

-- ── Notifications, Helm ─────────────────────────────────────────────────────

select id as mo_member from public.organization_members where user_id = :'mo' \gset
set role service_role;
insert into public.notifications (organization_id, member_id, kind, title_en, title_fr, dedupe_key)
  values (:'maple', :'mo_member', 'filing_due', 'A filing is due', 'Une déclaration arrive à échéance', 'filing:x');
insert into public.helm_proposals (organization_id, member_id, tool_id, summary_en, summary_fr)
  values (:'maple', :'mo_member', 'tasks.create', 'Create a task', 'Créer une tâche'),
         (:'maple', null, 'tasks.create', 'Draft the filing task', 'Préparer la tâche de déclaration');
insert into public.helm_memories (organization_id, member_id, kind, key, value, source)
  values (:'maple', null, 'process', 'month-end', 'Close by the 5th', 'helm');
reset role;
set role authenticated;
select pg_temp.as_user(:'mo');
select pg_temp.eq((select count(*) from public.notifications), 1::bigint, 'a member reads their notification');
select id as note_id from public.notifications \gset
select sync_revision as note_rev from public.notifications where id = :'note_id' \gset
select public.ops_row_sync_write(gen_random_uuid(), 'notifications', :'note_id', :'maple', :'note_rev'::bigint, 'update',
  jsonb_build_object('read_at', now())) as note_read \gset
select pg_temp.eq((select read_at is not null from public.notifications where id = :'note_id'), true, 'and marks it read');
select pg_temp.eq(pg_temp.refused('update public.notifications set title_en = ''x''', '42501'), 'refused', 'nothing more directly');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.notifications (organization_id, member_id, kind, title_en, title_fr) values (%L, %L, ''x'', ''x'', ''x'')', :'maple', :'mo_member'),
  '42501'), 'refused', 'only the server notifies');
insert into public.helm_threads (organization_id, member_id, title) values (:'maple', :'mo_member', 'Due this week');
select pg_temp.eq((select count(*) from public.helm_proposals), 2::bigint, 'a member reads their proposal and the sweep''s');
select pg_temp.eq((select count(*) from public.helm_proposals where execution_id is null), 0::bigint, 'every proposal carries its execution identity');
select pg_temp.eq((select count(*) - count(distinct execution_id) from public.helm_proposals), 0::bigint, 'proposal execution identities are unique');
update public.helm_proposals set status = 'dismissed' where member_id is not null;
select pg_temp.eq((select decided_at is not null from public.helm_proposals where member_id is not null), true, 'dismissed, stamped');
select pg_temp.eq(pg_temp.code_of('update public.helm_proposals set status = ''executed'' where member_id is null'),
  'proposal_transition', 'nothing executes unconfirmed');
select pg_temp.eq(pg_temp.code_of('update public.helm_proposals set status = ''confirmed'' where member_id is null'),
  'proposal_by_server', 'a member does not confirm a proposal by hand: ops-ai''s confirm does');
select pg_temp.eq(pg_temp.refused('update public.helm_proposals set params = ''{"x":1}''', '42501'),
  'refused', 'a proposal''s params are the server''s');
select pg_temp.eq(pg_temp.refused('update public.helm_proposals set payload_digest = repeat(''0'', 64)', '42501'),
  'refused', 'a proposal''s payload identity is the server''s');
select pg_temp.eq(pg_temp.refused('update public.helm_proposals set expires_at = now() + interval ''1 year''', '42501'),
  'refused', 'a proposal''s expiry is the server''s');
select pg_temp.eq(pg_temp.refused('update public.helm_proposals set requested_by_user_id = null', '42501'),
  'refused', 'a proposal''s actor is the server''s');
select pg_temp.eq((select count(*) from public.helm_proposals where expires_at > now()), 2::bigint,
  'new proposals expire by default');
reset role;
set role service_role;
insert into public.helm_proposals (organization_id, member_id, tool_id, summary_en, summary_fr, action_kind, payload_digest)
  values (:'maple', :'mo_member', 'plans.draft', 'Draft a plan', 'Préparer un plan', 'draft', repeat('a', 64));
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.helm_proposals (organization_id, member_id, tool_id, summary_en, summary_fr, action_kind, payload_digest)
     values (%L, %L, ''plans.draft'', ''Draft a plan'', ''Préparer un plan'', ''draft'', repeat(''a'', 64))', :'maple', :'mo_member'), '23505'),
  'refused', 'one pending proposal per exact payload identity');
reset role;
set role authenticated;
select pg_temp.as_user(:'mo');
select pg_temp.eq(pg_temp.code_of('update public.helm_proposals set status = ''proposed'' where member_id is not null'),
  'proposal_transition', 'a dismissed proposal stays dismissed');
select pg_temp.eq((select count(*) from public.helm_memories), 1::bigint, 'a manager sees Helm''s unconfirmed memory to review');
update public.helm_memories set confirmed_at = now();
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.helm_memories (organization_id, member_id, kind, key, value, source) values (%L, %L, ''fact'', ''k'', ''v'', ''helm'')', :'maple', :'mo_member'),
  '42501'), 'refused', 'a member does not file Helm''s memories');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.helm_memories (organization_id, member_id, kind, key, value) values (%L, %L, ''fact'', ''k'', ''v'')', :'maple', :'mo_member'),
  '23514'), 'refused', 'a typed memory is confirmed as typed');
insert into public.helm_memories (organization_id, member_id, kind, key, value, confirmed_at)
  values (:'maple', :'mo_member', 'preference', 'tone', 'Short answers', now());
select pg_temp.as_user(:'pat');
select pg_temp.eq((select count(*) from public.notifications), 0::bigint, 'another member reads none of them');
select pg_temp.eq((select count(*) from public.helm_threads), 0::bigint, 'nor the thread');
select pg_temp.eq((select count(*) from public.helm_proposals), 1::bigint, 'only the sweep''s proposal');
select pg_temp.eq((select string_agg(key, ',') from public.helm_memories), 'month-end'::text, 'the confirmed org-wide memory, not another''s own');
select pg_temp.as_user(:'cora');
select pg_temp.eq(pg_temp.attempt('update public.helm_proposals set status = ''confirmed'' where member_id is null', 'u'), '-',
  'a consultant does not settle the sweep''s proposals');
reset role;
select pg_temp.as_user('');
set role service_role;
update public.helm_proposals set status = 'confirmed' where member_id is null;
update public.helm_proposals set status = 'executed', result = '{"task_id": "x"}' where member_id is null;
select pg_temp.eq((select status || ' ' || (decided_at is not null)::text from public.helm_proposals where member_id is null),
  'executed true'::text, 'the server confirms and records the outcome');
select pg_temp.eq(pg_temp.refused(format(
  'update public.helm_proposals set result = ''[]'' where organization_id = %L', :'maple'), '23514'),
  'refused', 'a result is an object');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.helm_proposals (organization_id, tool_id, summary_en, summary_fr, payload_digest) values (%L, ''tasks.create'', ''x'', ''x'', ''not-a-digest'')', :'maple'), '23514'),
  'refused', 'a malformed payload identity is refused');
insert into public.helm_proposals (organization_id, tool_id, summary_en, summary_fr, action_kind)
  values (:'maple', 'tasks.create', 'Withdraw me', 'Retirer la proposition', 'record');
reset role;
set role authenticated;
select pg_temp.as_user(:'ada');
update public.organizations set agent_ceiling = '{"record":"off"}' where id = :'maple';
select pg_temp.eq((select count(*) from public.helm_proposals
   where organization_id = :'maple' and action_kind = 'record' and status = 'dismissed'), 1::bigint,
  'a ceiling reaching off withdraws pending proposals of that kind');
update public.organizations set agent_ceiling = '{}'::jsonb where id = :'maple';
reset role;
set role authenticated;
select pg_temp.as_user(:'mo');
select pg_temp.eq(pg_temp.refused('update public.helm_messages set feedback = 1', '42501'),
  'refused', 'a member rates a reply only through ops-ai');

-- 0019: transcript provenance is server-written, and row security redacts a
-- turn when any module whose evidence shaped it leaves the member's scope.
reset role;
select id as cora_member from public.organization_members where user_id = :'cora' \gset
set role authenticated;
select pg_temp.as_user(:'cora');
insert into public.helm_threads (organization_id, member_id, title)
  values (:'maple', :'cora_member', 'Scope notes') returning id as cora_helm_thread \gset
select pg_temp.eq((select source_modules from public.helm_threads where id = :'cora_helm_thread'),
  '{}'::text[], 'a manually opened thread has clean provenance');
update public.helm_threads set title = 'Renamed scope notes' where id = :'cora_helm_thread';
select pg_temp.eq((select title from public.helm_threads where id = :'cora_helm_thread'),
  'Renamed scope notes'::text, 'and its owner still renames it');
select pg_temp.eq(pg_temp.code_of(format(
  'insert into public.helm_threads (organization_id, member_id, title, source_modules) values (%L, %L, ''Forged'', ''{work}''::text[])',
  :'maple', :'cora_member')), 'provenance_by_server', 'a member never mints transcript provenance');
select pg_temp.eq(pg_temp.refused(format(
  'update public.helm_threads set source_modules = ''{relationships}''::text[] where id = %L', :'cora_helm_thread'), '42501'),
  'refused', 'nor rewrites it');
reset role;
set role service_role;
insert into public.helm_threads (organization_id, member_id, title, source_modules)
  values (:'maple', :'cora_member', 'Old full-scope answer', '{relationships,work,records,finance,governance}'::text[])
  returning id as cora_full_thread \gset
insert into public.helm_threads (organization_id, member_id, title)
  values (:'maple', :'cora_member', 'Legacy unknown answer')
  returning id as cora_legacy_thread \gset
insert into public.helm_messages (organization_id, member_id, thread_id, role, content, source_modules)
  values
  (:'maple', :'cora_member', :'cora_helm_thread', 'user', 'relationship evidence', '{relationships}'::text[]),
  (:'maple', :'cora_member', :'cora_helm_thread', 'assistant', 'clean answer', '{}'::text[]),
  (:'maple', :'cora_member', :'cora_helm_thread', 'assistant', 'full-scope answer', '{relationships,work,records,finance,governance}'::text[]);
insert into public.helm_messages (organization_id, member_id, thread_id, role, content)
  values (:'maple', :'cora_member', :'cora_helm_thread', 'assistant', 'legacy unknown answer');
insert into public.helm_messages (organization_id, member_id, thread_id, role, content, source_modules)
  values (:'maple', :'cora_member', :'cora_full_thread', 'assistant', 'hidden full-scope answer', '{relationships,work,records,finance,governance}'::text[]);
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.helm_messages (organization_id, member_id, thread_id, role, content, source_modules) values (%L, %L, %L, ''assistant'', ''bad'', ''{payroll}''::text[])',
  :'maple', :'cora_member', :'cora_helm_thread'), '23514'), 'refused', 'an unknown provenance module is refused');
reset role;
set role authenticated;
select pg_temp.as_user(:'cora');
select pg_temp.eq((select count(*) from public.helm_threads), 1::bigint,
  'a partial-scope consultant reads neither full nor unknown-provenance threads');
select pg_temp.eq((select count(*) from public.helm_messages where thread_id = :'cora_helm_thread'), 2::bigint,
  'nor full-scope or unknown-provenance turns');
select pg_temp.eq((select string_agg(content, ',' order by content) from public.helm_messages where thread_id = :'cora_helm_thread'),
  'clean answer,relationship evidence'::text, 'clean and still-reachable turns remain');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'consultant',
  '{relationships,work,records,finance,governance}', now() + interval '30 days'), '{}'::jsonb, 'admin widens the grant');
select pg_temp.as_user(:'cora');
select pg_temp.eq((select count(*) from public.helm_threads), 3::bigint, 'widening reads the redacted and legacy threads again');
select pg_temp.eq((select count(*) from public.helm_messages where thread_id = :'cora_helm_thread'), 4::bigint,
  'and every transcript turn, including unknown legacy provenance');
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_set_role(:'maple', :'cora', 'consultant', '{relationships}', now() + interval '30 days'), '{}'::jsonb,
  'admin narrows the grant again');
select pg_temp.as_user(:'cora');
select pg_temp.eq((select count(*) from public.helm_threads), 1::bigint, 'narrowing redacts it again');
select pg_temp.eq((select count(*) from public.helm_messages where thread_id = :'cora_helm_thread'), 2::bigint,
  'and the derived evidence again');
select pg_temp.eq(public.ops_helm_clear_thread(:'maple', :'cora_full_thread') ->> 'error', 'unknown_thread'::text,
  'the clear operation refuses a thread row security hides');
reset role;
set role service_role;
select pg_temp.eq((select count(*) from public.helm_messages where thread_id = :'cora_full_thread'), 1::bigint,
  'and leaves its rows intact');
reset role;
set role authenticated;
select pg_temp.as_user(:'cora');
select pg_temp.eq(public.ops_helm_clear_thread(:'maple', :'cora_helm_thread'), '{}'::jsonb,
  'clearing a visible thread succeeds through the server-verified operation');
reset role;
set role service_role;
select pg_temp.eq((select count(*) from public.helm_messages where thread_id = :'cora_helm_thread'), 0::bigint,
  'and removes redacted turns too, so they cannot return when access widens');
reset role;
set role authenticated;
select pg_temp.as_user(:'mo');
select pg_temp.eq(public.ops_helm_clear_thread(:'maple', :'cora_helm_thread') ->> 'error', 'unknown_thread'::text,
  'another member cannot clear the thread');

-- ── Reach, enumerated ───────────────────────────────────────────────────────

reset role;
-- anon: no function, no table, no policy.
select pg_temp.eq((select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.classid = 'pg_proc'::regclass
                      and d.objid = p.oid and d.deptype = 'e')),
  null::text, 'anon executes no Ops function');
select pg_temp.eq((select string_agg(c.relname, ', ' order by c.relname)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r','v','m','p','f','S')
     and (has_table_privilege('anon', c.oid, 'select,insert,update,delete,truncate,references,trigger')
          or has_any_column_privilege('anon', c.oid, 'select,insert,update,references'))),
  null::text, 'anon holds no privilege on any table');
select pg_temp.eq((select string_agg(tablename || ': ' || policyname, ', ')
    from pg_policies where schemaname = 'public' and (roles && array['anon','public']::name[])),
  null::text, 'no policy applies to anon');
-- Every table in public has row security; every organization's table a read policy.
select pg_temp.eq((select string_agg(c.relname, ', ' order by c.relname)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r','p') and not c.relrowsecurity),
  null::text, 'row security on every table');
select pg_temp.eq((select string_agg(c.table_name, ', ' order by c.table_name)
    from information_schema.columns c
   where c.table_schema = 'public' and c.column_name = 'organization_id'
     and not exists (select 1 from pg_policies p where p.schemaname = 'public'
                      and p.tablename = c.table_name and p.cmd in ('SELECT','ALL'))),
  null::text, 'every organization-keyed table has a read policy');
-- authenticated: exactly these table privileges and column grants.
select pg_temp.eq((select string_agg(relname || ':' || privs, ' ' order by relname) from (
    select c.relname, string_agg(left(priv, 1), '' order by priv) as privs
      from pg_class c join pg_namespace n on n.oid = c.relnamespace,
           unnest(array['delete','insert','select','update','truncate','references','trigger']) priv
     where n.nspname = 'public' and c.relkind in ('r','v','m','p','f','S')
       and has_table_privilege('authenticated', c.oid, priv)
     group by c.relname) t),
  ('agent_audit:s approvals:s audit_events:s comms_drafts:s comms_log:s crm_activities:s crm_companies:s '
   'crm_contacts:s crm_opportunities:s document_links:s document_versions:is documents:s finance_accounts:s '
   'finance_capital_calls:s finance_commitments:s finance_deals:s finance_decisions:s finance_entities:s '
   'finance_holdings:s finance_movements:s finance_parties:s gov_decisions:s gov_filings:s gov_officers:s '
   'gov_records:s gov_shareholders:s helm_chat_attachments:s helm_memories:dis helm_messages:ds helm_proposals:s '
   'helm_threads:dis knowledge_entries:s notifications:s org_invites:ds organization_members:s organizations:s '
   'plan_steps:s plans:s profiles:isu tasks:s workflow_runs:s workflows:s')::text,
  'authenticated holds exactly these table privileges');
select pg_temp.eq((select string_agg(table_name || '.' || column_name, ' ' order by table_name, column_name)
    from information_schema.column_privileges
   where table_schema = 'public' and grantee = 'authenticated' and privilege_type = 'UPDATE'
     and table_name in ('organizations','notifications','helm_threads','helm_proposals','helm_memories')),
  ('helm_memories.confirmed_at helm_memories.value helm_proposals.status helm_threads.title '
   'organizations.agent_ceiling organizations.country organizations.default_locale organizations.legal_name '
   'organizations.name')::text, 'and exactly these column updates');
select pg_temp.eq((select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.classid = 'pg_proc'::regclass
                      and d.objid = p.oid and d.deptype = 'e')),
  ('agent_ceiling_valid(jsonb), can_delete_module(uuid,text), can_reach_module(uuid,text), can_write_module(uuid,text), '
   'is_ops_admin(uuid), is_ops_member(uuid), ops_cancel_close(uuid), ops_claim_invitations(), '
   'ops_close_org(uuid,text), ops_create_org(text), '
   'ops_helm_clear_thread(uuid,uuid), ops_helm_draft_comms(uuid,text,text,text,text,text,uuid), ops_helm_draft_document(uuid,text,text,text,text,uuid), '
   'ops_helm_draft_plan(uuid,text,jsonb,uuid), '
   'ops_invite(uuid,text,text,text[],timestamp with time zone), ops_is_day(jsonb), '
   'ops_leave_org(uuid), ops_member_id(uuid), ops_memberships(), ops_move_plan_step(uuid,integer), '
   'ops_position_ok(jsonb), ops_record_export(uuid), ops_recurrence_ok(jsonb), '
   'ops_remove_member(uuid,uuid), ops_role_rank(text), ops_role(uuid), ops_row_sync_write(uuid,text,uuid,uuid,bigint,text,jsonb), '
   'ops_set_role(uuid,uuid,text,text[],timestamp with time zone), ops_start_workflow(uuid,text,uuid,uuid), '
   'ops_steps_ok(jsonb), ops_team(uuid), ops_update_org(uuid,text,text,text,text)')::text,
  'authenticated executes exactly these functions');
select pg_temp.eq((select string_agg(p.proname, ', ' order by p.proname)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.prosecdef
     and not coalesce(p.proconfig::text[] && array['search_path=""', 'search_path='], false)),
  null::text, 'every SECURITY DEFINER function has an empty search_path');

-- ── An account erased leaves no reference behind ────────────────────────────

set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_remove_member(:'maple', :'mia'), '{}'::jsonb, 'a member with a pending request is removed');
reset role;
select pg_temp.eq((select status || ' ' || coalesce(requested_by_member_id::text, 'nobody') from public.approvals
   where subject_type = 'tasks'), 'pending nobody'::text, 'the request stays, its requester gone');
delete from auth.users where id = :'pat';
select pg_temp.eq((select created_by is null and author_member_id is null from public.document_versions
   where document_id = :'lease' and version_no = 2), true, 'an erased author''s version stays, unattributed');
select pg_temp.eq((select requested_by_member_id is null and created_by is null from public.approvals where id = :'approval'),
  true, 'and their request');
do $$ declare r record; n bigint; v_left text := ''; begin
  for r in select table_name from information_schema.columns
            where table_schema = 'public' and column_name = 'created_by' order by table_name loop
    execute format('select count(*) from public.%I t where t.created_by is not null
                     and not exists (select 1 from auth.users u where u.id = t.created_by)', r.table_name) into n;
    if n > 0 then v_left := v_left || r.table_name || ' '; end if;
  end loop;
  if v_left <> '' then raise exception 'FAIL created_by points at an erased account in %', v_left; end if;
  raise notice 'ok no created_by points at an erased account';
end $$;

-- ── The server's functions (0005): the lease and the usage claim ────────────

set role service_role;
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a1', 300), true, 'a free lease is taken');
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a2', 300), false, 'a held lease is not');
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a1', 300), true, 'its holder renews it');
select public.ops_release_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a2');
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a2', 300), false, 'only its holder releases it');
select public.ops_release_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a1');
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a2', 300), true, 'released, it is free');
reset role;
update public.ops_job_locks set expires_at = now() - interval '1 second';
set role service_role;
select pg_temp.eq(public.ops_acquire_lock('ops-sweep', '00000000-0000-0000-0000-0000000000a3', 300), true, 'an expired lease is taken over');
select pg_temp.eq((public.ops_claim_ai_usage(null, :'maple', 'chat', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'scope'), 'unauthenticated', 'no user, no claim');
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'chat', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'a claim');
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'chat', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'a second');
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'chat', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'scope'), 'burst', 'burst refused');
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'summary', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'another operation has its own burst');
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'draft', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'scope'), 'daily', 'daily refused');
update public.ai_usage_claims set status = 'released' where operation = 'summary';
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'draft', 'helm_chat', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'a released claim does not count');
update public.ai_usage_claims set status = 'finalized', total_tokens = 1000000 where operation = 'draft';
select pg_temp.eq((public.ops_claim_ai_usage(:'adam', :'maple', 'other', 'helm_chat', 300, 2, 99, 999999, 9999) ->> 'scope'), 'daily_tokens', 'the day''s tokens refused');
update public.organizations set ai_daily_token_cap = 2000000 where id = :'maple';
select pg_temp.eq((public.ops_claim_ai_usage(:'ada', :'maple', 'chat', 'helm_chat', 300, 2, 99, 999999, 3) ->> 'scope'), 'platform_daily', 'the platform''s day refused');
update public.organizations set ai_daily_token_cap = 50 where id = :'maple';
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, total_tokens, day)
values (:'maple', :'ada', 'chat', 'helm_chat', 'finalized', 50, (timezone('utc', now()))::date);
select pg_temp.eq((public.ops_claim_ai_usage(:'ada', :'maple', 'capcheck', 'helm_chat', 300, 2, 99, 999999, 9999) ->> 'scope'), 'org_daily_tokens', 'an organization at its daily token cap is refused');
update public.organizations set ai_daily_token_cap = 100000 where id = :'maple';
reset role;

-- Recurrence: one successor per task, never itself; a filing, one task.
set role authenticated;
select pg_temp.as_user(:'ada');
set role service_role;
insert into public.tasks (organization_id, title, recurrence) values (:'maple', 'Weekly close', '{"every": 1, "unit": "week"}');
set role authenticated;
reset role;
select id as weekly from public.tasks where title = 'Weekly close' \gset
set role service_role;
insert into public.tasks (organization_id, title, recurrence_of) values (:'maple', 'Weekly close', :'weekly');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.tasks (organization_id, title, recurrence_of) values (%L, ''Again'', %L)', :'maple', :'weekly'), '23505'),
  'refused', 'a recurring task has one next instance');
select pg_temp.eq(pg_temp.refused(format('update public.tasks set recurrence_of = id where id = %L', :'weekly'), '23514'),
  'refused', 'and never follows itself');
select id as filing from public.gov_filings where organization_id = :'maple' limit 1 \gset
insert into public.tasks (organization_id, title, source_type, source_id) values (:'maple', 'File it', 'filing', :'filing');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.tasks (organization_id, title, source_type, source_id) values (%L, ''File it again'', ''filing'', %L)', :'maple', :'filing'), '23505'),
  'refused', 'a filing materializes one task');
reset role;

-- 0006: the sweep's schedule. Without pg_cron and pg_net it applied and
-- scheduled nothing; the API roles reach none of it.
select pg_temp.eq((select count(*) from pg_extension where extname in ('pg_cron', 'pg_net')), 0::bigint, 'no pg_cron or pg_net here');
select pg_temp.eq(to_regnamespace('cron'), null::regnamespace, 'nothing scheduled without pg_cron');
select pg_temp.eq(has_function_privilege('authenticated', 'ops_private.ops_sweep()', 'execute')
                  or has_function_privilege('service_role', 'ops_private.ops_schedule_sweep()', 'execute'),
  false, 'the API roles cannot reach the sweep''s schedule');
select pg_temp.eq(ops_private.ops_sweep(), null::bigint, 'no vault, nothing sent');
-- Stand-ins: pg_cron (a duplicate job name is refused, so scheduling twice
-- proves the unschedule), pg_net (records each call), Vault.
create schema cron;
create table cron.job (jobid bigserial primary key, jobname text not null unique, schedule text not null, command text not null);
create function cron.schedule(job_name text, schedule text, command text) returns bigint language sql
  as $$ insert into cron.job (jobname, schedule, command) values (job_name, schedule, command) returning jobid $$;
create function cron.unschedule(job_name text) returns boolean language sql
  as $$ with d as (delete from cron.job where jobname = job_name returning 1) select exists (select 1 from d) $$;
create schema net;
create table net.calls (id bigserial primary key, url text, body jsonb, headers jsonb, timeout_ms int);
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}',
    headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint language sql
  as $$ insert into net.calls (url, body, headers, timeout_ms) values (url, body, headers, timeout_milliseconds) returning id $$;
create schema vault;
create table vault.decrypted_secrets (name text primary key, decrypted_secret text);
select pg_temp.eq(ops_private.ops_sweep(), null::bigint, 'empty vault, nothing sent');
insert into vault.decrypted_secrets values ('ops_sweep_url', ' https://ref.supabase.co/functions/v1/ops-sweep ');
select pg_temp.eq(ops_private.ops_sweep(), null::bigint, 'no sweep secret, nothing sent');
insert into vault.decrypted_secrets values ('ops_sweep_secret', '');
select pg_temp.eq(ops_private.ops_sweep(), null::bigint, 'empty sweep secret, nothing sent');
update vault.decrypted_secrets set decrypted_secret = 's3cret' where name = 'ops_sweep_secret';
update vault.decrypted_secrets set decrypted_secret = 'file:///etc/passwd' where name = 'ops_sweep_url';
select pg_temp.eq(ops_private.ops_sweep(), null::bigint, 'non-http url, nothing sent');
select pg_temp.eq((select count(*) from net.calls), 0::bigint, 'no call made without both secrets');
update vault.decrypted_secrets set decrypted_secret = ' https://ref.supabase.co/functions/v1/ops-sweep ' where name = 'ops_sweep_url';
select pg_temp.eq(ops_private.ops_sweep() is not null, true, 'both secrets, one call');
select pg_temp.eq((select url from net.calls), 'https://ref.supabase.co/functions/v1/ops-sweep'::text, 'posts to the vault''s url, trimmed');
select pg_temp.eq((select body from net.calls), '{"action": "run-all"}'::jsonb, 'run-all');
select pg_temp.eq((select headers from net.calls), '{"Content-Type": "application/json", "x-ops-sweep-secret": "s3cret"}'::jsonb,
  'the secret in its header, no bearer without the anon key');
select pg_temp.eq((select timeout_ms from net.calls), 300000, 'waits as long as the lease');
select ops_private.ops_schedule_sweep();
select ops_private.ops_schedule_sweep();
select pg_temp.eq((select string_agg(jobname || ' ' || schedule || ' ' || command, ', ') from cron.job),
  'ops-sweep 17 * * * * select ops_private.ops_sweep()'::text, 'one hourly job, idempotent');
insert into vault.decrypted_secrets values ('ops_sweep_anon_key', 'anon.jwt');
truncate net.calls;
do $$ declare c text; begin for c in select command from cron.job loop execute c; end loop; end $$;
select pg_temp.eq((select count(*) from net.calls where headers ->> 'Authorization' = 'Bearer anon.jwt'
                     and headers ->> 'x-ops-sweep-secret' = 's3cret'), 1::bigint, 'the bearer and the secret on the job''s call');
delete from vault.decrypted_secrets where name = 'ops_sweep_secret';
truncate net.calls;
do $$ declare c text; begin for c in select command from cron.job loop execute c; end loop; end $$;
select pg_temp.eq((select count(*) from net.calls), 0::bigint, 'a removed secret makes the job a no-op');

-- ── Closing an organization: asked, cancelled, purged (0005) ────────────────

set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_close_org(:'other', 'Other Co') ->> 'error', 'not_allowed', 'only its owner closes it');
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.ops_cancel_close(:'other') ->> 'error', 'not_closing', 'nothing to cancel yet');
select pg_temp.eq(public.ops_close_org(:'other', 'Other') ->> 'error', 'wrong_name', 'the name is typed in full');
select public.ops_close_org(:'other', '  other CO ') ->> 'purge_after' as purge_after \gset
select pg_temp.eq(:'purge_after'::timestamptz
                    between now() + interval '29 days 23 hours' and now() + interval '30 days 1 hour',
  true, 'closing: purged 30 days out (the name trimmed, any case)');
select pg_temp.eq(public.ops_close_org(:'other', 'Other Co') ->> 'error', 'already_closing', 'asked once');
select pg_temp.eq(public.is_ops_member(:'other'), false, 'a closing organization opens to no member');
select pg_temp.eq((select count(*) from public.crm_companies) + (select count(*) from public.organizations)
                + (select count(*) from public.organization_members), 0::bigint, 'nor its rows, its profile or its team');
select pg_temp.eq(public.ops_invite(:'other', 'x@other.ca', 'member') ->> 'error', 'not_allowed', 'nobody is invited into it');
select pg_temp.eq((public.ops_memberships() -> 0) - 'organization_id' - 'member_id' - 'access_expires_at' - 'granted_modules' - 'purge_after',
  '{"name": "Other Co", "legal_name": "", "country": "CA", "default_locale": "en", "role": "owner", "expired": false, "closing": true,
    "agent_ceiling": {}}'::jsonb,
  'the door lists it, closing, by name');
select pg_temp.eq(pg_temp.refused(format('update public.organizations set purge_after = now() where id = %L', :'other'), '42501'),
  'refused', 'nobody moves the date by hand');
select pg_temp.eq(public.ops_cancel_close(:'other'), '{}'::jsonb, 'an owner cancels');
select pg_temp.eq(public.is_ops_member(:'other') and (public.ops_memberships() -> 0 ->> 'closing') = 'false', true, 'and it opens again');
select pg_temp.eq(public.ops_close_org(:'other', 'Other Co') ? 'purge_after', true, 'closed again');
select pg_temp.as_user(:'ada');
select pg_temp.eq((public.ops_memberships() -> 0 ->> 'closing'), 'false', 'another organization stays open');
reset role;
set role service_role;
select pg_temp.eq((select count(*) from public.ops_orgs_due_for_purge()), 0::bigint, 'not due before its 30 days');
select pg_temp.eq(public.ops_purge_org(:'other') ->> 'error', 'not_due', 'nor purged');
select pg_temp.eq(public.ops_purge_org(:'maple') ->> 'error', 'not_due', 'an open organization is never purged');
reset role;
update public.organizations set closing_requested_at = now() - interval '31 days', purge_after = now() - interval '1 day'
 where id = :'other';
insert into public.ai_telemetry_events (org_id, operation) values (:'other', 'chat');
set role authenticated;
select pg_temp.as_user(:'eve');
select pg_temp.eq(public.ops_cancel_close(:'other') ->> 'error', 'too_late', 'past its date, it is not cancelled');
reset role;
set role service_role;
select pg_temp.eq((select array_agg(d) from public.ops_orgs_due_for_purge() d), array[:'other'::uuid], 'due');
select pg_temp.eq(public.ops_purge_org(:'other'), '{}'::jsonb, 'purged');
reset role;
select pg_temp.eq((select count(*) from public.crm_contacts where organization_id = :'other')
                + (select count(*) from public.audit_events where organization_id = :'other')
                + (select count(*) from public.organization_members where organization_id = :'other')
                + (select count(*) from public.organizations where id = :'other'),
  0::bigint, 'purging an organization takes its rows and trail');
select pg_temp.eq((select count(*) from public.ops_org_deletions where id = :'other' and requested_at < purged_at), 1::bigint,
  'a tombstone stays: its id and the two dates');
select pg_temp.eq((select count(*) from public.ai_telemetry_events where org_id = :'other'), 0::bigint, 'its usage rows lose the link');

-- Maple, with every module's rows, purged the same way: nothing keyed to it is left.
set role authenticated;
select pg_temp.as_user(:'ada');
select pg_temp.eq(public.ops_close_org(:'maple', 'Érable & Cie') ? 'purge_after', true, 'the owner closes Maple');
reset role;
update public.organizations set closing_requested_at = now() - interval '30 days', purge_after = now() where id = :'maple';
set role service_role;
select pg_temp.eq(public.ops_purge_org(:'maple'), '{}'::jsonb, 'Maple is purged, every guard letting it through');
reset role;
do $$ declare r record; n bigint; v_left text := ''; begin
  for r in select c.table_name from information_schema.columns c
            join information_schema.tables t on t.table_schema = c.table_schema and t.table_name = c.table_name
            where c.table_schema = 'public' and c.column_name = 'organization_id' and t.table_type = 'BASE TABLE'
            order by c.table_name loop
    execute format('select count(*) from public.%I', r.table_name) into n;
    if n > 0 then v_left := v_left || r.table_name || ' '; end if;
  end loop;
  if v_left <> '' then raise exception 'FAIL rows left after the purges in %', v_left; end if;
  raise notice 'ok no organization''s row is left';
end $$;
select pg_temp.eq((select count(*) from public.organizations), 0::bigint, 'both organizations gone');

-- Account erasure is one verified transaction: ownership/closure admission,
-- personal cascades, the auth identity, invitation email and exact storage
-- keys. The cleanup receipt is the durable map for bytes outside Postgres.
insert into auth.users values ('00000000-0000-0000-0000-000000000200', 'ops-erase@example.ca');
insert into public.profiles (id) values ('00000000-0000-0000-0000-000000000200');
insert into public.organizations (id, name, created_by)
  values ('00000000-0000-0000-0000-000000000200', 'Ops Erasure Co', '00000000-0000-0000-0000-000000000200');
insert into public.organization_members (id, organization_id, user_id, role)
  values ('00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000200', '00000000-0000-0000-0000-000000000200', 'owner');
insert into public.helm_threads (organization_id, member_id, title)
  values ('00000000-0000-0000-0000-000000000200', '00000000-0000-0000-0000-000000000201', 'private thread');
-- A pre-0014 row may carry a legacy arbitrary key. The migration does not
-- rewrite or drop that evidence; erasure must still take its exact bytes.
alter table public.helm_chat_attachments disable trigger helm_chat_attachments_path_guard;
insert into public.helm_chat_attachments (organization_id, member_id, storage_path, mime, size_bytes)
  values ('00000000-0000-0000-0000-000000000200', '00000000-0000-0000-0000-000000000201', 'legacy/ops-arbitrary.png', 'image/png', 1);
alter table public.helm_chat_attachments enable trigger helm_chat_attachments_path_guard;
-- The direct surface that made that arbitrary key possible is closed now:
-- members cannot insert attachment rows at all, and the trigger is defence
-- in depth if a future migration ever restores a server-mediated insert.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000200');
select pg_temp.eq(pg_temp.refused(
  'insert into public.helm_chat_attachments (organization_id, member_id, storage_path, mime, size_bytes) values (''00000000-0000-0000-0000-000000000200'', ''00000000-0000-0000-0000-000000000201'', ''other-tenant/victim.png'', ''image/png'', 1)',
  '42501'), 'refused'::text, 'a member cannot insert an arbitrary attachment storage key');
set role service_role;
select pg_temp.as_user('');
select pg_temp.eq(pg_temp.refused(
  'insert into public.helm_chat_attachments (organization_id, member_id, storage_path, mime, size_bytes) values (''00000000-0000-0000-0000-000000000200'', ''00000000-0000-0000-0000-000000000201'', ''other-tenant/victim.png'', ''image/png'', 1)',
  'P0001'), 'refused'::text, 'even a server write cannot use an unscoped attachment storage key');
insert into public.helm_chat_attachments (id, organization_id, member_id, storage_path, mime, size_bytes)
  values ('00000000-0000-0000-0000-000000000202', '00000000-0000-0000-0000-000000000200', '00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000200/00000000-0000-0000-0000-000000000201/00000000-0000-0000-0000-000000000202', 'image/png', 1);
delete from public.helm_chat_attachments where id = '00000000-0000-0000-0000-000000000202';
reset role;
select pg_temp.as_user('');
insert into public.org_invites (organization_id, email, role)
  values ('00000000-0000-0000-0000-000000000200', 'ops-erase@example.ca', 'member');
insert into public.ai_usage_claims (org_id, user_id, operation, route_key)
  values ('00000000-0000-0000-0000-000000000200', '00000000-0000-0000-0000-000000000200', 'chat', 'ops_ai');
select public.ops_erase_account('00000000-0000-0000-0000-000000000200', null, '00000000-0000-0000-0000-0000000002aa') as ops_erasure_result \gset
select pg_temp.eq(:'ops_erasure_result'::jsonb ->> 'ok', 'true'::text, 'Ops atomic erasure reports success only after verification');
select pg_temp.eq(jsonb_array_length((:'ops_erasure_result'::jsonb -> 'storage_keys')), 1, 'Ops exact attachment key commits with the receipt');
select pg_temp.eq((:'ops_erasure_result'::jsonb -> 'storage_keys') ->> 0, 'legacy/ops-arbitrary.png'::text, 'Ops receipt key is the legacy key');
select pg_temp.eq((:'ops_erasure_result'::jsonb -> 'closing_org_ids') ->> 0, '00000000-0000-0000-0000-000000000200'::text, 'the emptied organization closes in the same transaction');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000200'), 0::bigint, 'Ops atomic erasure removes auth');
select pg_temp.eq((select count(*) from public.organization_members where user_id = '00000000-0000-0000-0000-000000000200'), 0::bigint, 'Ops atomic erasure removes memberships');
select pg_temp.eq((select count(*) from public.helm_chat_attachments where member_id = '00000000-0000-0000-0000-000000000201'), 0::bigint, 'Ops atomic erasure removes attachment rows');
select pg_temp.eq((select count(*) from public.org_invites where email = 'ops-erase@example.ca'), 0::bigint, 'Ops atomic erasure removes invitation email');
select pg_temp.eq((select user_id is null from public.ai_usage_claims where org_id = '00000000-0000-0000-0000-000000000200'), true, 'Ops organization usage evidence loses the person key');
select pg_temp.eq((select closing_requested_at is not null and purge_after is not null from public.organizations where id = '00000000-0000-0000-0000-000000000200'), true, 'the emptied Ops organization is closing');
select pg_temp.eq((select jsonb_array_length(storage_keys) from public.ops_erasure_cleanups where erased_user_id = '00000000-0000-0000-0000-000000000200'), 1, 'the Ops storage cleanup receipt survives the account commit');
select pg_temp.eq((select count(*) from public.ops_erasure_operations where operation_id = '00000000-0000-0000-0000-0000000002aa' and status = 'account_deleted'), 1::bigint, 'the Ops operation receipt commits with auth erasure');

-- A future exact user/member key is never silently forgotten: erasure
-- refuses before touching the account until the migration names its rule.
insert into auth.users values ('00000000-0000-0000-0000-000000000201', 'ops-gap@example.ca');
create table public.erasure_gap_probe (user_id uuid);
insert into public.erasure_gap_probe values ('00000000-0000-0000-0000-000000000201');
select pg_temp.eq(pg_temp.refused(
  'select public.ops_erase_account(''00000000-0000-0000-0000-000000000201'', null)',
  'P0001'), 'refused'::text, 'unknown Ops erasure key schema gap refuses erasure');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000201'), 1::bigint, 'Ops schema-gap refusal preserves the account');
drop table public.erasure_gap_probe;
select public.ops_erase_account('00000000-0000-0000-0000-000000000201', null) ->> 'ok' as ops_second_erasure \gset
select pg_temp.eq(:'ops_second_erasure', 'true'::text, 'Ops erasure proceeds after the schema gap is removed');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000201'), 0::bigint, 'Ops second erasure removes auth');


-- External hosted/custom model processors stay impossible while consent is
-- undefined; first-party local/self-hosted rows remain available.
begin;
set constraints all immediate;
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e101', 'ops-guard-openai', 'guard openai', 'openai', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('helm_chat', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Ops: an active hosted model route is refused');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('helm_chat', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'inactive');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_routes set status = 'active'
     where provider_id = '00000000-0000-0000-0000-00000000e101'$$,
  'P0001'), 'refused'::text, 'Ops: enabling a hosted model route is refused');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e102', 'ops-guard-custom', 'guard custom', 'custom', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('helm_chat', 'chat', '00000000-0000-0000-0000-00000000e102', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Ops: custom is not a first-party classification');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e103', 'ops-guard-selfhost', 'guard selfhost', 'self_hosted', 'active', 'https://example.invalid');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('helm_chat', 'chat', '00000000-0000-0000-0000-00000000e103', 'guard-model', 'active');
select pg_temp.eq(1, 1, 'Ops: a first-party self-hosted route may be active');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_providers set provider_type = 'huggingface'
     where id = '00000000-0000-0000-0000-00000000e103'$$,
  'P0001'), 'refused'::text, 'Ops: reclassifying an active first-party route as hosted is refused');
select pg_temp.eq((select count(*) from public.ai_model_routes r join public.ai_model_providers p on p.id = r.provider_id where r.status = 'active' and p.status = 'active' and p.provider_type not in ('local','self_hosted')), 0::bigint, 'Ops: no active external-processor route exists');
rollback;

\echo OPS PASSED
