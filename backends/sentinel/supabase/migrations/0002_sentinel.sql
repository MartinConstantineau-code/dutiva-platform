/* 0002_sentinel — the organization, its members, and the estate's tables
   (ENGINE.md and DATA_MODEL.md, as dutiva-platform ADR-0024 amends them).

   - The organization is the tenant. Every estate row keys
     `organization_id`; a child row's parent is in the same organization
     (composite foreign keys on `(organization_id, id)`), so no row can point
     into another organization even by a guessed id. v1 rows are
     organization-owned only (ADR-0024, decision 7: no personal register).
   - Three roles: `owner`, `admin`, `member`. Owners and admins set the scan
     ceiling and probe policies, enable a probing check, accept a risk and
     assess a control; every member registers, verifies, triages and attests.
   - The server writes verdicts (AGENTS.md rule 3): findings, severities,
     verification, address proofs, control evidence, posture marks, runs and
     the probe log are written by the sweep and the edge functions (service
     role) only. A member's write reaches only the columns granted to them,
     and guard triggers refuse what the rules refuse, with a code the apps
     turn into words (`raise exception 'code'`).
   - `resolved` is written only by a passing check: no member path reaches
     it. A probe target is always an asset row: no column anywhere holds a
     free-form target.
   - The intel feed and the control catalogue are the only shared tables:
     anyone in an organization reads them, the service role writes them. */

-- ── Organizations and membership ────────────────────────────────────────────

create table if not exists public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200),
  default_locale text not null default 'en' check (default_locale in ('en','fr')),
  -- The organization's probe ceiling (ENGINE.md: `scanPolicy.maxTier`):
  -- 0 passive, 1 fetch, 2 connect-scan. Owners and admins set it.
  scan_max_tier smallint not null default 1 check (scan_max_tier between 0 and 2),
  -- An owner's request to delete it; the sweep deletes it 30 days on.
  deletion_requested_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  invited_by uuid references auth.users(id) on delete set null,
  joined_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, user_id),
  unique (organization_id, id)
);

create index if not exists organization_members_user_idx on public.organization_members (user_id);

create trigger organizations_updated_at before update on public.organizations
  for each row execute function public.set_updated_at();
create trigger organization_members_updated_at before update on public.organization_members
  for each row execute function public.set_updated_at();

-- ── Reach ───────────────────────────────────────────────────────────────────

-- The caller's role in the organization; null when not a member.
create or replace function public.sentinel_role(p_org uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.role from public.organization_members m
   where m.organization_id = p_org and m.user_id = auth.uid();
$$;

create or replace function public.is_sentinel_member(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.sentinel_role(p_org) is not null;
$$;

create or replace function public.is_sentinel_admin(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.sentinel_role(p_org) in ('owner','admin'), false);
$$;

-- Whether the caller belongs to any organization: the shared tables' reader.
create or replace function public.sentinel_in_any_org()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.organization_members m where m.user_id = auth.uid());
$$;

/* Whether this write comes from the server's own code: the service role (the
   sweep, the edge functions) or a SECURITY DEFINER function of this schema,
   which runs as its owner. A member's statement runs as `authenticated`. */
create or replace function public.sentinel_trusted()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user not in ('authenticated', 'anon');
$$;

alter table public.organizations enable row level security;
revoke all on public.organizations from anon, authenticated;
grant select on public.organizations to authenticated;
grant update (name, default_locale, scan_max_tier) on public.organizations to authenticated;
create policy "Members read their organization" on public.organizations
  for select to authenticated using (public.is_sentinel_member(id));
create policy "Admins edit their organization" on public.organizations
  for update to authenticated using (public.is_sentinel_admin(id)) with check (public.is_sentinel_admin(id));
-- Created through sentinel_create_org (0003); deleted by the sweep.

alter table public.organization_members enable row level security;
revoke all on public.organization_members from anon, authenticated;
grant select on public.organization_members to authenticated;
create policy "Members see their organization's members" on public.organization_members
  for select to authenticated using (public.is_sentinel_member(organization_id));
-- Joined, changed and left through 0003's functions only.

-- ── Canonical identifiers and tiers (the core's rules, held here too) ───────

/* An asset's identifier in its canonical form (ENGINE.md: normalized once,
   dedupe-keyed). The core writes it so; this refuses anything else.
   - domain: lowercase labels, a dot, at most 253 characters
   - host: a domain name, an IPv4 address, or an IPv6 address as Postgres
     writes it
   - service, deploy: an origin, `https://host[:port]` or `http://…`, no path
   - repo: `host/path`, lowercase, no trailing slash
   - cloud_project, device, account: a trimmed label, 1–200 characters */
create or replace function public.sentinel_identifier_ok(p_kind text, p_id text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_dom constant text := '([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?';
  v_ip4 constant text := '((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])';
  v_inet inet;
begin
  if p_id is null or length(p_id) = 0 or length(p_id) > 300 then
    return false;
  end if;
  case p_kind
    when 'domain' then
      return length(p_id) <= 253 and p_id ~ ('^' || v_dom || '$');
    when 'host' then
      if p_id ~ ('^' || v_dom || '$') or p_id ~ ('^' || v_ip4 || '$') then
        return length(p_id) <= 253;
      end if;
      if position(':' in p_id) = 0 then
        return false;
      end if;
      begin
        v_inet := p_id::inet;
      exception when others then
        return false;
      end;
      return family(v_inet) = 6 and masklen(v_inet) = 128 and host(v_inet) = p_id;
    when 'service', 'deploy' then
      return p_id ~ ('^https?://(' || v_dom || '|' || v_ip4 || ')(:[1-9][0-9]{0,4})?$');
    when 'repo' then
      return p_id ~ ('^' || v_dom || '(/[a-z0-9._-]+)+$') and p_id !~ '/\.\.?(/|$)';
    when 'cloud_project', 'device', 'account' then
      return p_id = btrim(p_id) and length(p_id) <= 200 and p_id !~ '[[:cntrl:]]';
    else
      return false;
  end case;
end;
$$;

-- A check kind's probe tier (ENGINE.md, the consent ladder): its floor, which
-- params can't lower.
create or replace function public.sentinel_check_tier(p_kind text)
returns smallint
language sql
immutable
set search_path = ''
as $$
  select (case p_kind when 'http_surface' then 1 when 'port_surface' then 2 else 0 end)::smallint;
$$;

-- ── The estate ──────────────────────────────────────────────────────────────

create table if not exists public.sentinel_assets (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null
    check (kind in ('domain','host','service','repo','cloud_project','deploy','device','account')),
  identifier text not null,
  -- Server-written: `verify-asset` is the only path to `verified`.
  verification text not null default 'unverified'
    check (verification in ('unverified','pending','verified')),
  verification_method text check (verification_method in ('dns_txt','file_challenge')),
  verified_at timestamptz,
  criticality text not null default 'standard' check (criticality in ('standard','high','crown_jewel')),
  -- Declared inventory for vulnerability matching: [{ecosystem, name, version?}].
  stack jsonb not null default '[]'::jsonb
    check (jsonb_typeof(stack) = 'array' and jsonb_array_length(stack) <= 200),
  -- The asset's probe policy (`probePolicy`): admins widen it, anyone narrows.
  probe_max_tier smallint not null default 0 check (probe_max_tier between 0 and 2),
  probe_ports integer[] not null default '{}'
    check (cardinality(probe_ports) <= 64 and 1 <= all (probe_ports) and 65535 >= all (probe_ports)),
  -- An admin's declaration that this is not publicly reachable: never probed.
  internal boolean not null default false,
  tags text[] not null default '{}' check (cardinality(tags) <= 20),
  note text not null default '' check (length(note) <= 4000),
  source text not null default 'manual' check (source in ('manual','import')),
  archived_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, kind, identifier),
  unique (organization_id, id),
  check (not internal or probe_max_tier = 0),
  check ((verification = 'verified') = (verified_at is not null and verification_method is not null))
);

-- A verification challenge: the audit behind a `verified` badge.
create table if not exists public.sentinel_verifications (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  method text not null check (method in ('dns_txt','file_challenge')),
  token text not null check (token ~ '^[0-9a-f]{32,64}$'),
  issued_by uuid references auth.users(id) on delete set null,
  issued_at timestamptz not null default now(),
  -- VERIFY_TOKEN_TTL_HOURS: 48.
  expires_at timestamptz not null default now() + interval '48 hours',
  verified_at timestamptz,
  -- The last check's outcome: `not_found`, `mismatch`, `unreachable`…
  last_result text,
  checked_at timestamptz,
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  check (expires_at > issued_at)
);

create index if not exists sentinel_verifications_asset_idx
  on public.sentinel_verifications (asset_id, issued_at desc);

/* An address proof (ADR-0024, decision 6): the asset's file challenge
   answered when fetched directly from this address. Tier 2 contacts only an
   address proven here within 30 days and resolved for the asset at run time. */
create table if not exists public.sentinel_address_proofs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  address inet not null check (masklen(address) = case family(address) when 4 then 32 else 128 end),
  proven_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days',
  verification_id uuid references public.sentinel_verifications(id) on delete set null,
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  unique (asset_id, address),
  check (expires_at > proven_at and expires_at <= proven_at + interval '30 days')
);

-- ── Checks and findings ─────────────────────────────────────────────────────

create table if not exists public.sentinel_checks (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null check (kind in ('dns_record','tls_cert','http_surface','port_surface',
                                     'vuln_match','hygiene','attestation_due')),
  title text not null check (length(btrim(title)) between 1 and 200),
  -- {assetIds[], kinds[], tags[]}: an empty resolution leaves the check idle.
  scope jsonb not null default '{}'::jsonb check (jsonb_typeof(scope) = 'object'),
  params jsonb not null default '{}'::jsonb check (jsonb_typeof(params) = 'object'),
  -- A floor the engine respects: the check's misses never rank below it.
  severity text check (severity in ('critical','high','medium','low','info')),
  enabled boolean not null default false,
  cadence text not null default 'daily' check (cadence in ('manual','daily','weekly')),
  -- Provenance: `tpl:*`, `ai-draft` or ''.
  template text not null default '' check (length(template) <= 80),
  last_evaluated_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id)
);

-- The shared intel feed: NVD, CISA KEV and GitHub advisories in v1.
create table if not exists public.sentinel_intel (
  id uuid primary key default gen_random_uuid(),
  source text not null check (source in ('nvd','kev','ghsa','advisory')),
  external_id text not null check (length(external_id) between 1 and 200),
  kind text not null check (kind in ('cve','kev','advisory')),
  -- [{ecosystem, name, ranges: [{introduced?, fixed?, lastAffected?}]}].
  affects jsonb not null default '[]'::jsonb check (jsonb_typeof(affects) = 'array'),
  severity text not null default 'medium' check (severity in ('critical','high','medium','low','info')),
  cvss numeric(3,1) check (cvss is null or cvss between 0 and 10),
  exploited boolean not null default false,
  published_at timestamptz,
  url text not null default '' check (length(url) <= 2000),
  title_en text not null default '' check (length(title_en) <= 500),
  title_fr text not null default '' check (length(title_fr) <= 500),
  summary text not null default '' check (length(summary) <= 8000),
  ingested_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (source, external_id)
);

create index if not exists sentinel_intel_published_idx on public.sentinel_intel (published_at desc);

create table if not exists public.sentinel_findings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  asset_id uuid,
  check_id uuid,
  intel_id uuid references public.sentinel_intel(id) on delete set null,
  kind text not null check (kind in ('dns_record','tls_cert','http_surface','port_surface',
                                     'vuln_match','hygiene','attestation_due','import',
                                     'insight','control','alert')),
  severity text not null check (severity in ('critical','high','medium','low','info')),
  status text not null default 'new'
    check (status in ('new','acknowledged','dismissed','resolved','reopened')),
  -- The dedupe slot: `{kind}:{assetId|org}:{signature}`. The row IS the slot.
  signature text not null check (length(signature) between 1 and 300),
  dedupe_key text not null check (length(dedupe_key) between 1 and 400),
  -- Observed vs expected, camelCase, with bilingual `lineEn`/`lineFr`.
  eval_detail jsonb not null default '{}'::jsonb check (jsonb_typeof(eval_detail) = 'object'),
  title_en text not null check (length(btrim(title_en)) >= 1),
  title_fr text not null check (length(btrim(title_fr)) >= 1),
  body_en text not null default '',
  body_fr text not null default '',
  probe_run_id uuid,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  resolved_at timestamptz,
  dismissed_at timestamptz,
  -- A person's triage: the status above (acknowledged, dismissed) and a note.
  triage_note text not null default '' check (length(triage_note) <= 4000),
  triaged_by uuid references auth.users(id) on delete set null,
  triaged_at timestamptz,
  risk_accept_id uuid,
  in_feed boolean not null default true,
  updated_at timestamptz not null default now(),
  unique (organization_id, dedupe_key),
  unique (organization_id, id),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  foreign key (organization_id, check_id)
    references public.sentinel_checks(organization_id, id) on delete set null (check_id),
  check (status <> 'resolved' or resolved_at is not null),
  check (last_seen_at >= first_seen_at)
);

create index if not exists sentinel_findings_open_idx
  on public.sentinel_findings (organization_id, status, severity);

-- The audit line on a finding: every transition, written by a trigger.
create table if not exists public.sentinel_finding_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  finding_id uuid not null,
  at timestamptz not null default now(),
  from_status text,
  to_status text not null,
  actor text not null check (actor in ('sweep','user')),
  user_id uuid references auth.users(id) on delete set null,
  note text not null default '',
  foreign key (organization_id, finding_id)
    references public.sentinel_findings(organization_id, id) on delete cascade
);

create index if not exists sentinel_finding_events_finding_idx
  on public.sentinel_finding_events (finding_id, at);

-- A formal acceptance: reasoned, scoped to a finding, expiring.
create table if not exists public.sentinel_risk_accepts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  finding_id uuid not null,
  reason text not null check (length(btrim(reason)) between 1 and 4000),
  -- RISK_ACCEPT_MAX_DAYS: 365.
  expires_at timestamptz not null,
  revoked_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, finding_id)
    references public.sentinel_findings(organization_id, id) on delete cascade
);

alter table public.sentinel_findings
  add foreign key (organization_id, risk_accept_id)
  references public.sentinel_risk_accepts(organization_id, id) on delete set null (risk_accept_id);

-- A threat-intel watch item: feeds the intel-match pass.
create table if not exists public.sentinel_watch (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null check (kind in ('product','vendor','keyword','domain_lookalike')),
  value text not null check (length(btrim(value)) between 1 and 200 and value = btrim(value)),
  min_severity text not null default 'medium' check (min_severity in ('critical','high','medium','low','info')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, kind, value)
);

-- ── The compliance ledger ───────────────────────────────────────────────────

-- The shared catalogue (seeded below; the service role writes it).
create table if not exists public.sentinel_controls (
  id uuid primary key default gen_random_uuid(),
  framework text not null check (framework in ('cybersecure_ca','soc2','iso27001','cis','dutiva')),
  code text not null check (length(code) between 1 and 40),
  pillar text not null default '',
  title_en text not null,
  title_fr text not null,
  body_en text not null default '',
  body_fr text not null default '',
  -- What closes it: `check:<kind>` (a passing check of that kind), or
  -- `attestation:<claim>` (a current attestation).
  evidence_kinds text[] not null default '{}',
  -- [{checkKind, pass}] pairs that file evidence automatically.
  auto_map jsonb not null default '[]'::jsonb check (jsonb_typeof(auto_map) = 'array'),
  sort integer not null default 0,
  unique (framework, code)
);

create table if not exists public.sentinel_control_states (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  control_id uuid not null references public.sentinel_controls(id) on delete cascade,
  status text not null default 'unassessed'
    check (status in ('unassessed','met','partial','gap','not_applicable')),
  -- Server-written: refs to findings, checks and attestations.
  evidence jsonb not null default '[]'::jsonb check (jsonb_typeof(evidence) = 'array'),
  assessed_by text not null default 'sweep' check (assessed_by in ('sweep','user')),
  assessor uuid references auth.users(id) on delete set null,
  assessed_at timestamptz,
  note text not null default '' check (length(note) <= 4000),
  updated_at timestamptz not null default now(),
  unique (organization_id, control_id)
);

-- A person's declared fact; claims decay (ATTESTATION_TTL_DAYS 90).
create table if not exists public.sentinel_attestations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  asset_id uuid,
  subject text not null default '' check (length(subject) <= 200),
  claim text not null check (claim in ('mfa','patch_current','disk_encrypted','screen_lock',
                                       'firewall','backup_tested','review_done','training_done')),
  attested_until timestamptz not null default now() + interval '90 days',
  note text not null default '' check (length(note) <= 4000),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  check (asset_id is not null or length(btrim(subject)) > 0)
);

-- ── What the sweep writes ───────────────────────────────────────────────────

-- One mark per organization per day; later sweeps refresh the day's row.
create table if not exists public.sentinel_posture_marks (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  mark_date date not null,
  score smallint not null check (score between 0 and 100),
  band text not null check (band in ('strong','guarded','exposed','critical')),
  -- {exposure, vulnerabilities, hygiene, compliance}, each 0–100.
  components jsonb not null default '{}'::jsonb check (jsonb_typeof(components) = 'object'),
  -- {critical, high, medium, low, info}: what the score was computed from.
  severity_counts jsonb not null default '{}'::jsonb check (jsonb_typeof(severity_counts) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, mark_date)
);

-- The run log: one row per organization pass, and a heartbeat (no org).
create table if not exists public.sentinel_sweep_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete cascade,
  trigger text not null default 'schedule' check (trigger in ('schedule','manual')),
  started_at timestamptz not null default now(),
  checks_evaluated integer not null default 0 check (checks_evaluated >= 0),
  findings_new integer not null default 0 check (findings_new >= 0),
  findings_resolved integer not null default 0 check (findings_resolved >= 0),
  -- [{code, detail}]: feed_stalled, probe_refused, no_targets…
  warning_details jsonb not null default '[]'::jsonb check (jsonb_typeof(warning_details) = 'array'),
  duration_ms integer check (duration_ms is null or duration_ms >= 0),
  summary text not null default '',
  status text not null default 'ok' check (status in ('ok','partial','failed')),
  created_at timestamptz not null default now()
);

create index if not exists sentinel_sweep_runs_org_idx
  on public.sentinel_sweep_runs (organization_id, created_at desc);

/* The probe audit: every attempt, refused ones included. `target` is the
   asset's identifier as stored, never an input; `addresses` what was
   contacted (none on a refusal). */
create table if not exists public.sentinel_probe_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  check_id uuid,
  asset_id uuid not null,
  tier smallint not null check (tier between 0 and 2),
  target text not null,
  addresses inet[] not null default '{}',
  ports integer[] not null default '{}',
  actor text not null check (actor in ('sweep','user')),
  requested_by uuid references auth.users(id) on delete set null,
  status text not null check (status in ('ok','partial','failed','refused')),
  -- On a refusal, why: not_verified, over_policy, no_proof, private_address,
  -- internal, rate_limited, daily_ceiling, no_ports.
  reason text,
  detail jsonb not null default '{}'::jsonb check (jsonb_typeof(detail) = 'object'),
  duration_ms integer check (duration_ms is null or duration_ms >= 0),
  ran_at timestamptz not null default now(),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  check ((status = 'refused') = (reason is not null)),
  check (status <> 'refused' or cardinality(addresses) = 0)
);

create index if not exists sentinel_probe_runs_asset_idx
  on public.sentinel_probe_runs (asset_id, ran_at desc);
create index if not exists sentinel_probe_runs_org_idx
  on public.sentinel_probe_runs (organization_id, ran_at desc);

-- An imported scan report (nmap XML): what it held and what it filed.
create table if not exists public.sentinel_imports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  format text not null check (format in ('nmap_xml')),
  file_name text not null default '' check (length(file_name) <= 300),
  status text not null check (status in ('ok','failed')),
  -- {hosts, ports, findings, assets, errors[]}.
  report jsonb not null default '{}'::jsonb check (jsonb_typeof(report) = 'object'),
  imported_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

-- ── The review queue and Vigil ──────────────────────────────────────────────

create table if not exists public.sentinel_suggestions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null check (kind in ('check_add','check_tune','watch_add','remediation',
                                     'control_map','control_note','risk_accept',
                                     'attestation_nudge','memory','extraction','vigil_action')),
  title_en text not null,
  title_fr text not null,
  payload jsonb not null default '{}'::jsonb check (jsonb_typeof(payload) = 'object'),
  dedupe_key text not null check (length(dedupe_key) between 1 and 400),
  status text not null default 'pending' check (status in ('pending','accepted','dismissed','expired')),
  -- Who filed it: the sweep's planner, or Vigil for this member.
  filed_by text not null default 'sweep' check (filed_by in ('sweep','vigil')),
  requested_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id) on delete set null,
  check ((status = 'pending') = (resolved_at is null))
);

create unique index if not exists sentinel_suggestions_pending_uniq
  on public.sentinel_suggestions (organization_id, dedupe_key) where status = 'pending';

-- The member's own, in the organization: memories and conversations.
create table if not exists public.sentinel_memories (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('preference','context','decision','exception')),
  asset_id uuid,
  text text not null check (length(btrim(text)) between 1 and 2000),
  source text not null default 'manual' check (source in ('manual','vigil')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade
);

create table if not exists public.sentinel_chat_threads (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default '' check (length(title) <= 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id)
);

create table if not exists public.sentinel_chat_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  thread_id uuid not null,
  role text not null check (role in ('user','assistant')),
  content text not null default '' check (length(content) <= 40000),
  action jsonb check (action is null or jsonb_typeof(action) = 'object'),
  sources jsonb not null default '[]'::jsonb check (jsonb_typeof(sources) = 'array'),
  feedback text check (feedback in ('up','down')),
  created_at timestamptz not null default now(),
  foreign key (organization_id, thread_id)
    references public.sentinel_chat_threads(organization_id, id) on delete cascade
);

create table if not exists public.sentinel_chat_attachments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  storage_key text not null check (length(storage_key) between 1 and 500),
  mime text not null check (length(mime) between 1 and 100),
  size_bytes integer not null check (size_bytes between 1 and 20000000),
  extraction text not null default 'none' check (extraction in ('none','pending','done','failed')),
  created_at timestamptz not null default now()
);

-- ── Guards: what a member's write may change ────────────────────────────────

-- created_by is the caller, never typed; the organization never changes.
create or replace function public.sentinel_stamp()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.created_by := auth.uid();
    end if;
    new.created_at := now();
    new.updated_at := now();
  else
    if new.organization_id is distinct from old.organization_id then
      raise exception 'organization_fixed';
    end if;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

/* An asset: its identifier canonical and fixed once written; verification
   the server's alone; its probe policy widened only by an admin. */
create or replace function public.sentinel_asset_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_admin boolean;
begin
  if not public.sentinel_identifier_ok(new.kind, new.identifier) then
    raise exception 'bad_identifier';
  end if;
  if public.sentinel_trusted() then
    return new;
  end if;
  v_admin := public.is_sentinel_admin(new.organization_id);
  if tg_op = 'INSERT' then
    new.verification := 'unverified';
    new.verification_method := null;
    new.verified_at := null;
    new.source := 'manual';
    if not v_admin and (new.probe_max_tier > 0 or cardinality(new.probe_ports) > 0 or new.internal) then
      raise exception 'admin_only';
    end if;
  else
    if new.kind is distinct from old.kind or new.identifier is distinct from old.identifier then
      raise exception 'identifier_fixed';
    end if;
    new.verification := old.verification;
    new.verification_method := old.verification_method;
    new.verified_at := old.verified_at;
    new.source := old.source;
    if not v_admin and (new.probe_max_tier > old.probe_max_tier
                        or not (new.probe_ports <@ old.probe_ports)
                        or new.internal is distinct from old.internal) then
      raise exception 'admin_only';
    end if;
  end if;
  return new;
end;
$$;

/* A check: its kind fixed; `last_evaluated_at` the sweep's; a probing check
   (tier 1 or 2) arrives disabled unless an admin enables it. */
create or replace function public.sentinel_check_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.sentinel_trusted() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.last_evaluated_at := null;
  else
    if new.kind is distinct from old.kind then
      raise exception 'kind_fixed';
    end if;
    new.last_evaluated_at := old.last_evaluated_at;
  end if;
  if new.enabled and public.sentinel_check_tier(new.kind) >= 1
     and (tg_op = 'INSERT' or not old.enabled)
     and not public.is_sentinel_admin(new.organization_id) then
    raise exception 'admin_only';
  end if;
  return new;
end;
$$;

/* A finding, from a member: acknowledged or dismissed, with a note; never
   resolved, new or reopened (a passing check's, the sweep's), never once
   resolved. Who and when are stamped here. */
create or replace function public.sentinel_finding_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.sentinel_trusted() then
    new.updated_at := now();
    return new;
  end if;
  if new.status is distinct from old.status then
    if old.status = 'resolved' then
      raise exception 'resolved';
    end if;
    if new.status not in ('acknowledged','dismissed') then
      raise exception 'bad_status';
    end if;
    new.triaged_by := auth.uid();
    new.triaged_at := now();
    new.dismissed_at := case when new.status = 'dismissed' then now() end;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

-- Every transition lands in the finding's history.
create or replace function public.sentinel_finding_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status then
    return null;
  end if;
  insert into public.sentinel_finding_events
    (organization_id, finding_id, from_status, to_status, actor, user_id, note)
  values (new.organization_id, new.id,
          case when tg_op = 'UPDATE' then old.status end, new.status,
          case when auth.uid() is null then 'sweep' else 'user' end, auth.uid(),
          case when tg_op = 'UPDATE' and new.risk_accept_id is distinct from old.risk_accept_id
                 and new.risk_accept_id is not null then 'risk_accepted'
               when auth.uid() is not null then new.triage_note
               else '' end);
  return null;
end;
$$;

-- A risk-accept: within 365 days, on a finding still open; it dismisses it.
create or replace function public.sentinel_risk_accept_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_status text;
begin
  if tg_op = 'UPDATE' then
    if public.sentinel_trusted() then
      return new;
    end if;
    if new.finding_id is distinct from old.finding_id or new.reason is distinct from old.reason
       or new.expires_at is distinct from old.expires_at then
      raise exception 'risk_accept_fixed';
    end if;
    if old.revoked_at is not null and new.revoked_at is distinct from old.revoked_at then
      raise exception 'revoked';
    end if;
    return new;
  end if;
  if new.expires_at <= now() or new.expires_at > now() + interval '365 days' then
    raise exception 'bad_expiry';
  end if;
  select status into v_status from public.sentinel_findings
   where organization_id = new.organization_id and id = new.finding_id;
  if v_status = 'resolved' then
    raise exception 'resolved';
  end if;
  return new;
end;
$$;

create or replace function public.sentinel_risk_accept_apply()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.sentinel_findings
     set status = 'dismissed', dismissed_at = now(), risk_accept_id = new.id,
         triaged_by = auth.uid(), triaged_at = now()
   where organization_id = new.organization_id and id = new.finding_id
     and status <> 'resolved';
  return null;
end;
$$;

-- A person's assessment of a control: stamped as theirs; evidence untouched.
create or replace function public.sentinel_control_state_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.sentinel_trusted() then
    new.updated_at := now();
    return new;
  end if;
  new.assessed_by := 'user';
  new.assessor := auth.uid();
  new.assessed_at := now();
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.evidence := '[]'::jsonb;
  else
    if new.control_id is distinct from old.control_id then
      raise exception 'control_fixed';
    end if;
    new.evidence := old.evidence;
  end if;
  return new;
end;
$$;

-- An attestation lasts at most 90 days from when it is written.
create or replace function public.sentinel_attestation_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.sentinel_trusted() then
    return new;
  end if;
  if tg_op = 'INSERT' or new.attested_until is distinct from old.attested_until then
    if new.attested_until <= now() or new.attested_until > now() + interval '90 days' then
      raise exception 'bad_expiry';
    end if;
  end if;
  return new;
end;
$$;

-- A suggestion, from a member: dismissed only (accepting is sentinel-ai's).
create or replace function public.sentinel_suggestion_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.sentinel_trusted() then
    return new;
  end if;
  if old.status <> 'pending' or new.status <> 'dismissed' then
    raise exception 'bad_status';
  end if;
  new.resolved_at := now();
  new.resolved_by := auth.uid();
  return new;
end;
$$;

-- The member's own rows: theirs, in an organization they belong to.
create or replace function public.sentinel_own_stamp()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.sentinel_trusted() then
    new.user_id := auth.uid();
  end if;
  if tg_op = 'UPDATE' and (new.organization_id is distinct from old.organization_id
                           or new.user_id is distinct from old.user_id) then
    raise exception 'owner_fixed';
  end if;
  return new;
end;
$$;

create trigger sentinel_assets_stamp before insert or update on public.sentinel_assets
  for each row execute function public.sentinel_stamp();
create trigger sentinel_assets_guard before insert or update on public.sentinel_assets
  for each row execute function public.sentinel_asset_guard();
create trigger sentinel_checks_stamp before insert or update on public.sentinel_checks
  for each row execute function public.sentinel_stamp();
create trigger sentinel_checks_guard before insert or update on public.sentinel_checks
  for each row execute function public.sentinel_check_guard();
create trigger sentinel_findings_guard before update on public.sentinel_findings
  for each row execute function public.sentinel_finding_guard();
create trigger sentinel_findings_event after insert or update on public.sentinel_findings
  for each row execute function public.sentinel_finding_event();
create trigger sentinel_risk_accepts_stamp before insert or update on public.sentinel_risk_accepts
  for each row execute function public.sentinel_stamp();
create trigger sentinel_risk_accepts_guard before insert or update on public.sentinel_risk_accepts
  for each row execute function public.sentinel_risk_accept_guard();
create trigger sentinel_risk_accepts_apply after insert on public.sentinel_risk_accepts
  for each row execute function public.sentinel_risk_accept_apply();
create trigger sentinel_watch_stamp before insert or update on public.sentinel_watch
  for each row execute function public.sentinel_stamp();
create trigger sentinel_control_states_guard before insert or update on public.sentinel_control_states
  for each row execute function public.sentinel_control_state_guard();
create trigger sentinel_attestations_stamp before insert or update on public.sentinel_attestations
  for each row execute function public.sentinel_stamp();
create trigger sentinel_attestations_guard before insert or update on public.sentinel_attestations
  for each row execute function public.sentinel_attestation_guard();
create trigger sentinel_suggestions_guard before update on public.sentinel_suggestions
  for each row execute function public.sentinel_suggestion_guard();
create trigger sentinel_intel_updated_at before update on public.sentinel_intel
  for each row execute function public.set_updated_at();
create trigger sentinel_posture_marks_updated_at before update on public.sentinel_posture_marks
  for each row execute function public.set_updated_at();
do $$
declare t text;
begin
  foreach t in array array['sentinel_memories','sentinel_chat_threads','sentinel_chat_messages',
                           'sentinel_chat_attachments']
  loop
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.sentinel_own_stamp()',
      t || '_own', t);
  end loop;
  foreach t in array array['sentinel_memories','sentinel_chat_threads']
  loop
    execute format('create trigger %I before update on public.%I for each row execute function public.set_updated_at()',
      t || '_updated_at', t);
  end loop;
end
$$;

-- ── Row security and grants ─────────────────────────────────────────────────

do $$
declare t text;
begin
  foreach t in array array['sentinel_assets','sentinel_verifications','sentinel_address_proofs',
    'sentinel_checks','sentinel_intel','sentinel_findings','sentinel_finding_events',
    'sentinel_risk_accepts','sentinel_watch','sentinel_controls','sentinel_control_states',
    'sentinel_attestations','sentinel_posture_marks','sentinel_sweep_runs','sentinel_probe_runs',
    'sentinel_imports','sentinel_suggestions','sentinel_memories','sentinel_chat_threads',
    'sentinel_chat_messages','sentinel_chat_attachments']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  -- What every member reads: the organization's estate and what the server
  -- wrote about it.
  foreach t in array array['sentinel_assets','sentinel_verifications','sentinel_address_proofs',
    'sentinel_checks','sentinel_findings','sentinel_finding_events','sentinel_risk_accepts',
    'sentinel_watch','sentinel_control_states','sentinel_attestations','sentinel_posture_marks',
    'sentinel_probe_runs','sentinel_imports','sentinel_suggestions']
  loop
    execute format('create policy "Members read" on public.%I for select to authenticated using (public.is_sentinel_member(organization_id))', t);
  end loop;
  -- The member's own.
  foreach t in array array['sentinel_memories','sentinel_chat_threads','sentinel_chat_messages',
                           'sentinel_chat_attachments']
  loop
    execute format('create index if not exists %I on public.%I (user_id, created_at desc)', t || '_user_idx', t);
    execute format('create policy "A member keeps their own" on public.%I for all to authenticated using ((select auth.uid()) = user_id and public.is_sentinel_member(organization_id)) with check ((select auth.uid()) = user_id and public.is_sentinel_member(organization_id))', t);
    execute format('grant insert, update, delete on public.%I to authenticated', t);
  end loop;
end
$$;

-- The shared tables: anyone in an organization reads.
create policy "Members of any organization read the feed" on public.sentinel_intel
  for select to authenticated using (public.sentinel_in_any_org());
create policy "Members of any organization read the catalogue" on public.sentinel_controls
  for select to authenticated using (public.sentinel_in_any_org());
-- The sweep's heartbeat (no organization) is the server's.
create policy "Members read their organization's runs" on public.sentinel_sweep_runs
  for select to authenticated using (organization_id is not null and public.is_sentinel_member(organization_id));

-- Assets: members register and edit; the guard keeps the rest. Admins delete.
grant insert (id, organization_id, kind, identifier, criticality, stack, probe_max_tier, probe_ports,
              internal, tags, note, archived_at, created_by)
  on public.sentinel_assets to authenticated;
grant update (id, organization_id, kind, identifier, criticality, stack, probe_max_tier, probe_ports,
              internal, tags, note, archived_at, created_by)
  on public.sentinel_assets to authenticated;
grant delete on public.sentinel_assets to authenticated;
create policy "Members register assets" on public.sentinel_assets
  for insert to authenticated with check (public.is_sentinel_member(organization_id));
create policy "Members edit assets" on public.sentinel_assets
  for update to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));
create policy "Admins delete assets" on public.sentinel_assets
  for delete to authenticated using (public.is_sentinel_admin(organization_id));

-- Checks: members write; the guard keeps probing ones admin-enabled. Admins delete.
grant insert (id, organization_id, kind, title, scope, params, severity, enabled, cadence, template,
              created_by)
  on public.sentinel_checks to authenticated;
grant update (id, organization_id, kind, title, scope, params, severity, enabled, cadence, template,
              created_by)
  on public.sentinel_checks to authenticated;
grant delete on public.sentinel_checks to authenticated;
create policy "Members write checks" on public.sentinel_checks
  for insert to authenticated with check (public.is_sentinel_member(organization_id));
create policy "Members edit checks" on public.sentinel_checks
  for update to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));
create policy "Admins delete checks" on public.sentinel_checks
  for delete to authenticated using (public.is_sentinel_admin(organization_id));

-- Findings: a member triages (status and a note); the server writes the rest.
grant update (status, triage_note) on public.sentinel_findings to authenticated;
create policy "Members triage findings" on public.sentinel_findings
  for update to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));

-- Risk-accepts: admins file and revoke.
grant insert (id, organization_id, finding_id, reason, expires_at, created_by)
  on public.sentinel_risk_accepts to authenticated;
grant update (revoked_at) on public.sentinel_risk_accepts to authenticated;
create policy "Admins accept risks" on public.sentinel_risk_accepts
  for insert to authenticated with check (public.is_sentinel_admin(organization_id));
create policy "Admins revoke risk-accepts" on public.sentinel_risk_accepts
  for update to authenticated using (public.is_sentinel_admin(organization_id))
  with check (public.is_sentinel_admin(organization_id));

-- Watch items: every member.
grant insert, update, delete on public.sentinel_watch to authenticated;
create policy "Members keep the watch list" on public.sentinel_watch
  for all to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));

-- Control states: admins assess (status and a note).
grant insert (id, organization_id, control_id, status, note) on public.sentinel_control_states to authenticated;
grant update (id, organization_id, control_id, status, note) on public.sentinel_control_states to authenticated;
create policy "Admins assess controls" on public.sentinel_control_states
  for insert to authenticated with check (public.is_sentinel_admin(organization_id));
create policy "Admins reassess controls" on public.sentinel_control_states
  for update to authenticated using (public.is_sentinel_admin(organization_id))
  with check (public.is_sentinel_admin(organization_id));

-- Attestations: every member records; its maker or an admin removes one.
grant insert (id, organization_id, asset_id, subject, claim, attested_until, note, created_by)
  on public.sentinel_attestations to authenticated;
grant update (id, organization_id, asset_id, subject, claim, attested_until, note, created_by)
  on public.sentinel_attestations to authenticated;
grant delete on public.sentinel_attestations to authenticated;
create policy "Members attest" on public.sentinel_attestations
  for insert to authenticated with check (public.is_sentinel_member(organization_id));
create policy "Members edit attestations" on public.sentinel_attestations
  for update to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));
create policy "Makers and admins remove attestations" on public.sentinel_attestations
  for delete to authenticated using (
    public.is_sentinel_admin(organization_id)
    or (created_by = (select auth.uid()) and public.is_sentinel_member(organization_id)));

-- The review queue: dismissed by a member; accepted through sentinel-ai.
grant update (status) on public.sentinel_suggestions to authenticated;
create policy "Members dismiss suggestions" on public.sentinel_suggestions
  for update to authenticated using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));

-- ── The control catalogue ───────────────────────────────────────────────────

/* CyberSecure Canada's thirteen baseline control areas (the Canadian Centre
   for Cyber Security's baseline controls for small and medium organizations,
   the basis of CAN/CIOSC 104), in Sentinel's own words, and Dutiva's own
   set. French self-authored. SOC 2, ISO 27001 and CIS seeds wait. */
insert into public.sentinel_controls
  (framework, code, pillar, title_en, title_fr, body_en, body_fr, evidence_kinds, auto_map, sort)
values
  ('cybersecure_ca', 'BC.1', 'Respond', 'An incident response plan',
   'Un plan de réponse aux incidents',
   'A written plan says who does what when something goes wrong, and it has been reviewed.',
   'Un plan écrit dit qui fait quoi en cas de problème, et il a été revu.',
   '{attestation:review_done}', '[]', 10),
  ('cybersecure_ca', 'BC.2', 'Protect', 'Systems and applications kept patched',
   'Systèmes et applications tenus à jour',
   'Operating systems and applications get their updates, and no known vulnerability in the declared stack stays open.',
   'Les systèmes d''exploitation et les applications reçoivent leurs mises à jour, et aucune vulnérabilité connue de la pile déclarée ne reste ouverte.',
   '{check:vuln_match,attestation:patch_current}',
   '[{"checkKind":"vuln_match","pass":true}]', 20),
  ('cybersecure_ca', 'BC.3', 'Protect', 'Security software enabled',
   'Logiciels de sécurité activés',
   'Anti-malware and the platform''s own protections are on where they apply.',
   'Les logiciels anti-maliciels et les protections de la plateforme sont actifs là où ils s''appliquent.',
   '{}', '[]', 30),
  ('cybersecure_ca', 'BC.4', 'Protect', 'Devices configured securely',
   'Appareils configurés de façon sécuritaire',
   'Devices have disk encryption, a screen lock and a firewall.',
   'Les appareils ont le chiffrement du disque, un verrouillage d''écran et un pare-feu.',
   '{check:hygiene}', '[{"checkKind":"hygiene","pass":true}]', 40),
  ('cybersecure_ca', 'BC.5', 'Protect', 'Strong user authentication',
   'Authentification forte des utilisateurs',
   'Important accounts use multi-factor authentication.',
   'Les comptes importants utilisent l''authentification multifacteur.',
   '{attestation:mfa}', '[]', 50),
  ('cybersecure_ca', 'BC.6', 'Prepare', 'Employee awareness training',
   'Formation de sensibilisation des employés',
   'People have had security awareness training recently.',
   'Les personnes ont suivi une formation de sensibilisation à la sécurité récemment.',
   '{attestation:training_done}', '[]', 60),
  ('cybersecure_ca', 'BC.7', 'Recover', 'Data backed up and encrypted',
   'Données sauvegardées et chiffrées',
   'Backups exist, are encrypted, and a restore has been tested.',
   'Des sauvegardes existent, sont chiffrées, et une restauration a été testée.',
   '{attestation:backup_tested}', '[]', 70),
  ('cybersecure_ca', 'BC.8', 'Protect', 'Mobile devices secured',
   'Appareils mobiles sécurisés',
   'Phones and laptops that hold the organization''s data are encrypted and locked.',
   'Les téléphones et les portables qui contiennent les données de l''organisation sont chiffrés et verrouillés.',
   '{attestation:disk_encrypted,attestation:screen_lock}', '[]', 80),
  ('cybersecure_ca', 'BC.9', 'Protect', 'Basic perimeter defences',
   'Défenses de base du périmètre',
   'Only the services meant to be reachable answer from the internet.',
   'Seuls les services censés être joignables répondent depuis Internet.',
   '{check:port_surface}', '[{"checkKind":"port_surface","pass":true}]', 90),
  ('cybersecure_ca', 'BC.10', 'Protect', 'Cloud and outsourced IT secured',
   'Infonuagique et TI impartie sécurisées',
   'Cloud services and providers are reviewed for their security commitments.',
   'Les services infonuagiques et les fournisseurs sont examinés quant à leurs engagements de sécurité.',
   '{attestation:review_done}', '[]', 100),
  ('cybersecure_ca', 'BC.11', 'Protect', 'Websites secured',
   'Sites Web sécurisés',
   'Websites use current certificates and send the expected security headers.',
   'Les sites Web utilisent des certificats valides et envoient les en-têtes de sécurité attendus.',
   '{check:tls_cert,check:http_surface}',
   '[{"checkKind":"tls_cert","pass":true},{"checkKind":"http_surface","pass":true}]', 110),
  ('cybersecure_ca', 'BC.12', 'Protect', 'Access control and authorization',
   'Contrôle d''accès et autorisation',
   'Who can reach what is reviewed, and access follows need.',
   'Qui peut accéder à quoi est revu, et l''accès suit le besoin.',
   '{attestation:review_done}', '[]', 120),
  ('cybersecure_ca', 'BC.13', 'Protect', 'Portable media secured',
   'Supports amovibles sécurisés',
   'USB keys and other portable media holding the organization''s data are encrypted or not used.',
   'Les clés USB et autres supports amovibles contenant les données de l''organisation sont chiffrés ou ne sont pas utilisés.',
   '{attestation:disk_encrypted}', '[]', 130),
  ('dutiva', 'DUT.1', 'Email', 'Mail domains authenticated',
   'Domaines de courriel authentifiés',
   'Every domain the organization sends mail from publishes SPF and DMARC.',
   'Chaque domaine d''où l''organisation envoie du courriel publie SPF et DMARC.',
   '{check:dns_record}', '[{"checkKind":"dns_record","pass":true}]', 10),
  ('dutiva', 'DUT.2', 'Estate', 'What is owned is proven',
   'Ce qui est possédé est prouvé',
   'Every domain and service in the register is verified.',
   'Chaque domaine et service du registre est vérifié.',
   '{}', '[]', 20),
  ('dutiva', 'DUT.3', 'Estate', 'Every asset is watched',
   'Chaque actif est surveillé',
   'Every verified asset is in the scope of at least one enabled check.',
   'Chaque actif vérifié est dans la portée d''au moins une vérification activée.',
   '{}', '[]', 30),
  ('dutiva', 'DUT.4', 'Triage', 'Critical findings answered',
   'Constats critiques traités',
   'No critical finding stays new for more than seven days.',
   'Aucun constat critique ne reste nouveau plus de sept jours.',
   '{}', '[]', 40)
on conflict (framework, code) do nothing;
