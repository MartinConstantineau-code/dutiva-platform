-- ADR-0037 migration 0015: inert managed-protection authority storage.
-- This migration alone has no authorization endpoint, authenticated writes or
-- execution path; the following migrations define the narrow RPC boundary.

-- Existing Sentinel projects may already have applied a pre-correction 0001
-- that installed pgcrypto outside the extensions schema. Reassert the schema
-- here before managed migrations create constraints and functions that resolve
-- extensions.digest explicitly.
create schema if not exists extensions;
do $$
declare
  v_ext_schema text;
begin
  select n.nspname into v_ext_schema
    from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace
   where e.extname = 'pgcrypto';
  if v_ext_schema is null then
    execute 'create extension pgcrypto with schema extensions';
  elsif v_ext_schema <> 'extensions' then
    execute 'alter extension pgcrypto set schema extensions';
  end if;
end $$;

create table public.sentinel_managed_enrollments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  -- A fingerprint, not private key material or a verified identity by itself.
  key_fingerprint text not null unique check (key_fingerprint ~ '^[0-9a-f]{64}$'),
  enrolled_by uuid not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  unique (organization_id, asset_id, id),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade,
  check (expires_at > created_at)
);

create table public.sentinel_managed_grants (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  actor_id uuid not null,
  granted_by uuid not null,
  capability text not null check (capability in (
    'host_firewall','disk_encryption','endpoint_protection','security_patch',
    'backup_protection','certificate_management','dns_filtering','endpoint_containment')),
  policy_version bigint not null check (policy_version > 0),
  -- This first tranche stores individual grants only; standing grants follow
  -- operation-specific bounds and native recovery verification.
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  unique (organization_id, asset_id, enrollment_id, id, actor_id, capability, policy_version),
  unique (organization_id, asset_id, enrollment_id, id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade,
  check (expires_at > created_at)
);

create table public.sentinel_managed_plans (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  grant_id uuid not null,
  actor_id uuid not null,
  capability text not null,
  policy_version bigint not null,
  parameters_digest text not null check (parameters_digest ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  unique (organization_id, asset_id, enrollment_id, id),
  foreign key (organization_id, asset_id, enrollment_id, grant_id, actor_id, capability, policy_version)
    references public.sentinel_managed_grants(organization_id, asset_id, enrollment_id, id, actor_id, capability, policy_version)
    on delete cascade,
  check (expires_at > created_at)
);

create table public.sentinel_managed_approvals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  plan_id uuid not null,
  approved_by uuid not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  unique (organization_id, plan_id),
  foreign key (organization_id, asset_id, enrollment_id, plan_id)
    references public.sentinel_managed_plans(organization_id, asset_id, enrollment_id, id)
    on delete cascade,
  check (expires_at > created_at)
);

-- Append-only revocation facts. Runtime admission must check these, current
-- roles, asset archival/deletion, all expiries and authenticated proof in
-- one transaction. These tables alone do not establish an active enrollment.
create table public.sentinel_managed_enrollment_revocations (
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  revoked_by uuid not null,
  created_at timestamptz not null default now(),
  primary key (organization_id, enrollment_id),
  foreign key (organization_id, asset_id, enrollment_id)
    references public.sentinel_managed_enrollments(organization_id, asset_id, id) on delete cascade
);

create table public.sentinel_managed_grant_revocations (
  organization_id uuid not null,
  asset_id uuid not null,
  enrollment_id uuid not null,
  grant_id uuid not null,
  revoked_by uuid not null,
  created_at timestamptz not null default now(),
  primary key (organization_id, grant_id),
  foreign key (organization_id, asset_id, enrollment_id, grant_id)
    references public.sentinel_managed_grants(organization_id, asset_id, enrollment_id, id) on delete cascade
);

-- Explicitly override Supabase defaults, including the service role's
-- ordinary full table privileges. Only the future trusted service may
-- append and read these records; there is no authenticated/anon policy.
do $$
declare t text;
begin
  foreach t in array array[
    'sentinel_managed_enrollments','sentinel_managed_grants',
    'sentinel_managed_plans','sentinel_managed_approvals',
    'sentinel_managed_enrollment_revocations','sentinel_managed_grant_revocations'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on table public.%I from public, anon, authenticated, service_role', t);
    execute format('grant select, insert on table public.%I to service_role', t);
  end loop;
end $$;

-- No functions, dispatch tables, policies or triggers on existing probes.
-- Actor IDs are historical references, not current membership proof.
-- Parent deletion follows existing estate retention/cascade semantics;
-- protected audit retention and approval withdrawal are later migrations.
