-- Mira provider chain — the model layer becomes deployable data instead
-- of env pairs (same shape as the invest app's ai_model_* tables).
--
-- * portal_ai_providers: OpenAI-compatible endpoints, keyed by an env-var
--   NAME for the bearer key (keys stay in edge env, never in the row) and
--   optional Cloudflare Access service-token env names for gated origins.
-- * portal_ai_routes: route key -> ordered rungs. rung 1 = tried first.
--   Self-hosted first by seed; a cloud rung can be added later and is
--   skipped unless it lands below requires_consent handling (the request
--   can never assert consent — resolveProviders takes it server-side).
-- * portal_ai_telemetry: route, rung, latency, tokens, outcome — never
--   message bodies or PII.
--
-- All three are service-role config/state: no client policies at all.

create table if not exists public.portal_ai_providers (
  id text primary key,
  kind text not null,                        -- 'self_hosted' | 'cloud'
  endpoint text not null,                    -- OpenAI-compatible base URL
  model text not null,
  api_key_env text,                          -- name of the edge env var
  cf_id_env text,                            -- Cloudflare Access Client-ID env var
  cf_secret_env text,                        -- Cloudflare Access Client-Secret env var
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.portal_ai_providers enable row level security;

create table if not exists public.portal_ai_routes (
  route text not null,                       -- 'mira_chat' | 'mira_embed' | ...
  rung int not null,                         -- 1 = tried first
  provider_id text not null references public.portal_ai_providers (id),
  requires_consent boolean not null default false,
  enabled boolean not null default true,
  primary key (route, rung)
);
alter table public.portal_ai_routes enable row level security;

create table if not exists public.portal_ai_telemetry (
  id bigint generated always as identity primary key,
  user_id uuid references auth.users (id) on delete set null,
  route text not null,
  provider_id text,
  rung int,
  latency_ms int,
  prompt_tokens int,
  completion_tokens int,
  outcome text,                              -- 'ok' | 'error'
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table public.portal_ai_telemetry enable row level security;
create index if not exists portal_ai_telemetry_user_idx
  on public.portal_ai_telemetry (user_id, created_at desc);

-- Seed: the self-hosted rung — the founder's Ollama behind the
-- judge.dutiva.ca tunnel, same endpoint the env pairs pointed at.
-- api_key_env stays named so an endpoint key can land without a deploy;
-- the CF pair names the service-token envs the A1 runbook will set.
insert into public.portal_ai_providers (id, kind, endpoint, model, api_key_env, cf_id_env, cf_secret_env)
values
  ('self_hosted_chat', 'self_hosted', 'https://judge.dutiva.ca', 'dutiva-mira:style-v1', 'MIRA_MODEL_KEY', 'MIRA_MODEL_CF_ID', 'MIRA_MODEL_CF_SECRET'),
  ('self_hosted_embed', 'self_hosted', 'https://judge.dutiva.ca', 'nomic-embed-text', 'MIRA_EMBED_KEY', 'MIRA_EMBED_CF_ID', 'MIRA_EMBED_CF_SECRET');

insert into public.portal_ai_routes (route, rung, provider_id)
values
  ('mira_chat', 1, 'self_hosted_chat'),
  ('mira_embed', 1, 'self_hosted_embed');

comment on table public.portal_ai_providers is
  'Model provider chain registry — OpenAI-compatible endpoints. Keys live in edge env, named by api_key_env; cf_*_env name Cloudflare Access token envs for gated origins.';
comment on table public.portal_ai_routes is
  'Route key -> ordered provider rungs. rung 1 tried first; requires_consent rungs are skipped without the member consent flag (server-side read only).';
comment on table public.portal_ai_telemetry is
  'Provider-chain telemetry — route, rung, latency, tokens, outcome. Never message bodies or PII.';
