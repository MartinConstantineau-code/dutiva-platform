-- 0001_shared — shared AI/profile infrastructure for Dutiva Invest.
-- Per-holder profiles, ai_* model routing, telemetry, and usage claims.
-- Re-scoped from the portal's shared lineage: profiles is per-holder, and
-- the ai_* tables drop organization_id with the organization layer.

begin;

-- ---------- profiles: holder prefs -------------------------------------
create table if not exists public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  language_default text not null default 'en' check (language_default in ('en', 'fr')),
  theme_default text check (theme_default in ('dark', 'light')),
  -- holder toggles: tally.chartReads, cloudConsent, notification prefs
  prefs jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

create policy profiles_self on public.profiles
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- ---------- ai_model_providers: the provider chain ----------------------
-- self_hosted (Dutiva-operated OpenAI-compatible endpoint) and cloud
-- providers; route resolution is deployable data. Keys live in edge env.
create table if not exists public.ai_model_providers (
  id text primary key,                      -- 'self_hosted' | 'openai' | ...
  kind text not null,                       -- 'self_hosted' | 'cloud'
  endpoint text not null,                   -- OpenAI-compatible base URL
  model text not null,
  api_key_env text,                         -- name of the edge env var
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.ai_model_providers enable row level security;
-- service-role config, not holder data: no user policies.

-- ---------- ai_model_routes: route key -> ordered rungs -----------------
create table if not exists public.ai_model_routes (
  route text not null,                      -- 'invest_ai' | 'invest_ai_vision'
  rung int not null,                        -- 1 = tried first
  provider_id text not null references public.ai_model_providers (id),
  requires_consent boolean not null default false, -- cloud rung needs holder consent
  enabled boolean not null default true,
  primary key (route, rung)
);

alter table public.ai_model_routes enable row level security;

-- ---------- ai_telemetry_events ------------------------------------------
-- route, latency, tokens — never message bodies or PII.
create table if not exists public.ai_telemetry_events (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users (id) on delete set null,
  route text not null,
  provider_id text,
  rung int,
  latency_ms int,
  prompt_tokens int,
  completion_tokens int,
  outcome text,                             -- 'ok' | 'error' | 'refused' | 'throttled'
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.ai_telemetry_events enable row level security;

create index ai_telemetry_events_user_idx on public.ai_telemetry_events (user_id, created_at desc);

-- ---------- ai_usage_claims ----------------------------------------------
-- Claim before the model call, finalize after; fail closed; never refunded.
create table if not exists public.ai_usage_claims (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  route text not null,
  units int not null default 1,
  state text not null default 'claimed' check (state in ('claimed', 'finalized', 'denied')),
  created_at timestamptz not null default now(),
  finalized_at timestamptz
);

alter table public.ai_usage_claims enable row level security;

create index ai_usage_claims_user_idx on public.ai_usage_claims (user_id, created_at desc);

-- Claim helper: burst/daily ceilings; returns the claim id or null (denied).
create or replace function public.ai_claim_usage(
  p_user uuid, p_route text, p_units int,
  p_burst_limit int, p_daily_limit int
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_burst int;
  v_daily int;
begin
  select count(*) into v_burst from ai_usage_claims
    where user_id = p_user and created_at > now() - interval '1 minute';
  select count(*) into v_daily from ai_usage_claims
    where user_id = p_user and created_at > now() - interval '1 day';
  if v_burst >= p_burst_limit or v_daily >= p_daily_limit then
    return null;
  end if;
  insert into ai_usage_claims (user_id, route, units)
    values (p_user, p_route, p_units) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.ai_finalize_usage(p_id uuid) returns void
language sql security definer set search_path = public as $$
  update ai_usage_claims set state = 'finalized', finalized_at = now() where id = p_id;
$$;

commit;
