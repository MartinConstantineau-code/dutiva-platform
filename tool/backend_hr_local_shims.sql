-- Local-only Supabase surface for replaying HR/Careers migrations on stock
-- PostgreSQL. Never deployed; used only by tool/backend_hr_apply_sql.py.

create schema if not exists extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists pgcrypto with schema extensions;

create schema if not exists auth;
create table if not exists auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  last_sign_in_at timestamptz,
  raw_app_meta_data jsonb not null default '{}'::jsonb,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  phone text,
  confirmed_at timestamptz,
  banned_until timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now()
);

-- Migration 0181 pins the already-existing production owner account. A
-- disposable replay has no hosted GoTrue seed data, so the documented
-- principal is represented explicitly here.
insert into auth.users (id, email)
values ('4054436f-51a9-493b-a679-226aaf548b4e', 'martin.constantineau@dutiva.ca')
on conflict (id) do nothing;

create or replace function auth.jwt() returns jsonb
language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;
create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(
    coalesce(
      nullif(current_setting('request.jwt.claim.sub', true), ''),
      nullif(auth.jwt() ->> 'sub', '')
    ),
    ''
  )::uuid
$$;
create or replace function auth.role() returns text
language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(auth.jwt() ->> 'role', ''), 'anon')
$$;
create or replace function auth.email() returns text
language sql stable as $$
  select nullif(auth.jwt() ->> 'email', '')
$$;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
alter role service_role bypassrls;
grant anon, authenticated, service_role to current_user;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;

-- Recovered pre-repository baseline. These objects existed in production
-- before supabase/migrations/0001; the source repo's ledger and migration
-- comments identify them as live-project lineage. The shapes here are the
-- minimum original columns needed by later migrations, which then alter
-- them in-place. This is archaeological replay scaffolding, not a new
-- deployment schema.
create table if not exists public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null,
  created_at timestamptz not null default timezone('utc', now())
);
create table if not exists public.admin_users (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  email text not null,
  role text not null default 'admin',
  granted_by uuid,
  granted_at timestamptz not null default now(),
  expires_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid,
  reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  legal_name text,
  website text,
  default_jurisdiction text not null default 'Ontario',
  default_language text not null default 'EN',
  plan text not null default 'free',
  subscription_status text not null default 'inactive',
  billing_period text not null default 'monthly',
  created_by uuid,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  signing_reminder_days integer not null default 3,
  stripe_customer_id text,
  stripe_subscription_id text,
  billing_owner_user_id uuid,
  advisor_overage_opt_in boolean not null default false,
  free_access_starts_at timestamptz,
  free_access_ends_at timestamptz,
  policy_review_days integer not null default 90,
  industry text,
  jurisdictions text[] not null default array[]::text[],
  finance_features jsonb not null default '{}'::jsonb,
  enabled_modules jsonb not null default '{}'::jsonb
);
create table if not exists public.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member',
  status text not null default 'active',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  granted_modules text[] default '{}'::text[],
  access_expires_at timestamptz
);
create table if not exists public.admin_beta_access (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  user_email text not null,
  status text not null default 'invited',
  rings text[] not null default array['ring_1_hr_documents']::text[],
  notes text,
  created_by uuid,
  updated_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.beta_signups (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  name text,
  company text,
  team_size text,
  province text,
  role text,
  hr_challenge text,
  source text,
  created_at timestamptz not null default timezone('utc', now()),
  status text not null default 'new',
  internal_notes text,
  language text,
  consent_granted boolean,
  consent_text text,
  consent_at timestamptz
);
create table if not exists public.ai_telemetry_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid,
  user_id uuid,
  provider text,
  model text,
  operation text not null,
  prompt_tokens integer,
  completion_tokens integer,
  total_tokens integer,
  latency_ms integer,
  estimated_cost_cents numeric(10,4),
  status text not null default 'completed',
  related_entity_table text,
  related_entity_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default timezone('utc', now())
);

create or replace function public.is_admin(check_user_id uuid) returns boolean
language sql stable security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.user_roles ur
    where ur.user_id = check_user_id and ur.role in ('owner','admin')
  ) or exists (
    select 1 from auth.users u
    where u.id = check_user_id and right(lower(u.email), 10) = '@dutiva.ca'
  );
$$;

create or replace function public.is_admin_user() returns boolean
language sql stable security definer
set search_path = ''
as $$
  select coalesce((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin', false)
    or coalesce((auth.jwt() ->> 'role') = 'admin', false)
    or exists (
      select 1 from public.admin_users au
      where au.user_id = auth.uid()
        and au.revoked_at is null
        and (au.expires_at is null or au.expires_at > now())
    )
    or right(lower(coalesce(auth.jwt() ->> 'email', '')), 10) = '@dutiva.ca'
    or exists (
      select 1 from auth.users u
      where u.id = auth.uid() and right(lower(u.email), 10) = '@dutiva.ca'
    );
$$;

create or replace function public.is_org_member(check_org_id uuid, check_user_id uuid) returns boolean
language sql stable security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id
      and om.user_id = check_user_id
      and om.status = 'active'
  );
$$;

create or replace function public.is_org_admin(check_org_id uuid, check_user_id uuid) returns boolean
language sql stable security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id
      and om.user_id = check_user_id
      and om.status = 'active'
      and om.role in ('owner','admin')
  );
$$;

alter default privileges in schema public grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;

-- Storage's migration-facing shape. Object bytes and the storage API are not
-- part of SQL replay; policies still compile and can be inspected.
create schema if not exists storage;
create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id) on delete cascade,
  name text,
  owner uuid,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table storage.objects enable row level security;
create or replace function storage.foldername(name text) returns text[]
language sql immutable as $$
  select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1]
$$;
grant usage on schema storage to anon, authenticated, service_role;
grant select on storage.buckets to anon, authenticated;
grant select, insert, update, delete on storage.objects to anon, authenticated;

-- pg_cron's catalog shape sufficient for migrations and static verification.
create schema if not exists cron;
create table if not exists cron.job (
  jobid bigserial primary key,
  jobname text unique,
  schedule text,
  command text,
  active boolean not null default true,
  username text not null default current_user
);
create or replace function cron.schedule(p_jobname text, p_schedule text, p_command text) returns bigint
language plpgsql as $$
declare id bigint;
begin
  insert into cron.job(jobname, schedule, command) values (p_jobname, p_schedule, p_command)
  on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command, active = true
  returning jobid into id;
  return id;
end $$;
create or replace function cron.unschedule(p_jobname text) returns boolean
language plpgsql as $$
begin
  update cron.job set active = false where cron.job.jobname = p_jobname;
  return found;
end $$;

-- pg_net enqueue-only surface. No network is ever performed by replay.
create schema if not exists net;
create table if not exists net._http_response (
  id bigserial primary key,
  status_code integer,
  content text,
  created timestamptz not null default now()
);
create or replace function net.http_post(
  url text,
  body jsonb default '{}'::jsonb,
  params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb,
  timeout_milliseconds integer default 5000
) returns bigint
language sql as $$
  select null::bigint
$$;

-- Vault's migration-facing catalog. Replay never stores a real secret.
create schema if not exists vault;
create table if not exists vault.secrets (
  id uuid primary key default gen_random_uuid(),
  name text unique,
  secret text,
  created_at timestamptz not null default now()
);
create or replace function vault.create_secret(secret text, name text) returns uuid
language plpgsql as $$
declare id uuid;
begin
  insert into vault.secrets(name, secret) values (create_secret.name, '[local-test-redacted]')
  on conflict (name) do update set secret = excluded.secret
  returning vault.secrets.id into id;
  return id;
end $$;
create or replace view vault.decrypted_secrets as
  select id, name, secret as decrypted_secret, created_at from vault.secrets;

grant usage on schema cron, net, vault to service_role;
