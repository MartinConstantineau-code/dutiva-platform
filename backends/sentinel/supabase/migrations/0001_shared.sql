/* 0001_shared — the schema every Dutiva edge surface runs on, for Sentinel's own
   project (DATA_MODEL.md; dutiva-platform ADR-0024, as Ops's 0001): the
   model routing (`ai_model_providers`, `ai_model_routes`, Vigil's route keys),
   the AI telemetry, the usage claim ledger (claim before a call, finalize
   after), a minimal `profiles`, and the shared trigger helper. Service-role
   config, not business data: no member reads or writes these, except their
   own profile. */

-- pgcrypto supplies managed-enrollment digests and invitation randomness.
-- Supabase keeps extensions in the extensions schema; move an existing
-- installation there rather than depending on whichever schema happened to
-- hold it. The managed migrations reference extensions.digest explicitly.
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

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ── Model routing ───────────────────────────────────────────────────────────

create table if not exists public.ai_model_providers (
  id uuid primary key default gen_random_uuid(),
  provider_key text not null unique,
  display_name text not null,
  provider_type text not null
    check (provider_type in ('openai','anthropic','mistral','huggingface','local','self_hosted','custom')),
  status text not null default 'inactive'
    check (status in ('active','inactive','error','archived')),
  -- The name of the edge-function secret holding the key; never the key.
  secret_ref text,
  base_url text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

/* Vigil's route keys (VIGIL.md, ADR-0024 decision 5): `sentinel_ai` (turns
   on `dutiva`, drafts and the sweep's insight pass), `sentinel_ai_vision`
   (image turns), and `sentinel_ai_local`, the seam for a Dutiva-operated
   local rung. `device` and `own` never route through here: they run on the
   member's side and never reach sentinel-ai. */
create table if not exists public.ai_model_routes (
  id uuid primary key default gen_random_uuid(),
  route_key text not null check (route_key in ('sentinel_ai','sentinel_ai_vision','sentinel_ai_local')),
  operation text not null
    check (operation in ('chat','draft','embed','classify','summarize','recommend','score','tool_call','vision')),
  provider_id uuid references public.ai_model_providers(id) on delete set null,
  model_name text not null,
  priority integer not null default 100,
  status text not null default 'inactive'
    check (status in ('active','inactive','fallback','archived')),
  config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists ai_model_routes_key_idx
  on public.ai_model_routes (route_key, status, priority);

create trigger ai_model_providers_updated_at before update on public.ai_model_providers
  for each row execute function public.set_updated_at();
create trigger ai_model_routes_updated_at before update on public.ai_model_routes
  for each row execute function public.set_updated_at();

-- ── Telemetry and the usage ledger ──────────────────────────────────────────

-- Route, latency, tokens: never a message body or PII (AGENTS.md).
create table if not exists public.ai_telemetry_events (
  id uuid primary key default gen_random_uuid(),
  org_id uuid,
  user_id uuid,
  provider text,
  model text,
  operation text not null,
  prompt_tokens integer check (prompt_tokens is null or prompt_tokens >= 0),
  completion_tokens integer check (completion_tokens is null or completion_tokens >= 0),
  total_tokens integer check (total_tokens is null or total_tokens >= 0),
  latency_ms integer check (latency_ms is null or latency_ms >= 0),
  estimated_cost_cents numeric(10,4),
  status text not null default 'completed'
    check (status in ('started','completed','failed','cancelled')),
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists ai_telemetry_events_created_idx
  on public.ai_telemetry_events (created_at desc);

-- One claim per model call: claimed before, finalized after (or released).
create table if not exists public.ai_usage_claims (
  id uuid primary key default gen_random_uuid(),
  org_id uuid,
  user_id uuid not null,
  operation text not null,
  route_key text not null,
  status text not null default 'claimed'
    check (status in ('claimed','finalized','released')),
  total_tokens integer check (total_tokens is null or total_tokens >= 0),
  claimed_at timestamptz not null default now(),
  finalized_at timestamptz
);

create index if not exists ai_usage_claims_user_day_idx
  on public.ai_usage_claims (user_id, claimed_at desc);

alter table public.ai_model_providers enable row level security;
alter table public.ai_model_routes enable row level security;
alter table public.ai_telemetry_events enable row level security;
alter table public.ai_usage_claims enable row level security;
revoke all on public.ai_model_providers, public.ai_model_routes,
  public.ai_telemetry_events, public.ai_usage_claims from anon, authenticated;

-- ── Profiles ────────────────────────────────────────────────────────────────

-- The one user-scoped table (DATA_MODEL.md): language, theme, prefs.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  language_default text not null default 'en' check (language_default in ('en','fr')),
  theme_default text not null default 'system' check (theme_default in ('system','light','dark')),
  prefs jsonb not null default '{}'::jsonb check (jsonb_typeof(prefs) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

alter table public.profiles enable row level security;
revoke all on public.profiles from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
create policy "A person reads their own profile" on public.profiles
  for select to authenticated using ((select auth.uid()) = id);
create policy "A person writes their own profile" on public.profiles
  for insert to authenticated with check ((select auth.uid()) = id);
create policy "A person updates their own profile" on public.profiles
  for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
