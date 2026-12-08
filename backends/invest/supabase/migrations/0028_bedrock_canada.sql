-- 0028_bedrock_canada — the Canadian managed rung (ADR-0005) and per-turn
-- cost with a monthly ceiling (ADR-0006). Everything lands switched off:
-- the provider row is enabled=false, so the serving chain is unchanged
-- until the founder flips a row after ADR acceptance, a privacy review
-- and a live eval pass.
--
-- The bedrock row's endpoint names the AWS Region (only ca-central-1 or
-- ca-west-1 validate — the edge refuses anything else at load); model is
-- the Canada cross-Region inference profile id ca.anthropic.claude-haiku-5-5
-- (AWS Bedrock model card, checked 2026-11-14), which routes only between
-- the two Canadian Regions. api_key_env names the edge-secret PREFIX the
-- SigV4 credentials live under (BEDROCK_CA_ACCESS_KEY_ID / _SECRET_ACCESS_KEY
-- / _SESSION_TOKEN) — no key material in the row.
--
-- Route rows are NOT seeded here: ai_model_routes is keyed (route, rung)
-- and live slots may already hold a provider, so an insert would either
-- collide or silently vanish. The proposed order is written in
-- docs/EXPERIENCE.md (D-row, Proposed); docs/TALLY.md's switch-on runbook
-- carries the exact SQL the founder runs after reading the live order.
--
-- Prices and ceilings are data: ai_model_prices carries the checked AWS
-- list price with its source and date; ai_monthly_budget is the founder's
-- ceiling per provider. Telemetry gains a nullable estimated cost and a
-- cost_state — a call with no price row logs 'unpriced', a call whose
-- usage never arrived logs 'unknown', and neither is summed as zero.
-- Month and day boundaries are America/Toronto — the calendar the
-- founder reads. All sums run in SQL functions the service role alone
-- can call: Postgres counts what the API's row cap would hide. Staff
-- notices are the founder's near/at-ceiling signal, admin-read only
-- like invite requests.

begin;

insert into public.ai_model_providers (id, kind, endpoint, model, api_key_env, enabled)
values
  ('bedrock_ca', 'bedrock', 'bedrock-runtime.ca-central-1.amazonaws.com',
   'ca.anthropic.claude-haiku-5-5', 'BEDROCK_CA', false)
on conflict (id) do nothing;

create table if not exists public.ai_model_prices (
  provider_id text primary key references public.ai_model_providers (id),
  input_per_mtok numeric(14, 6) not null,   -- per one million input tokens
  output_per_mtok numeric(14, 6) not null,  -- per one million output tokens
  ccy text not null default 'USD',
  checked_on date not null,
  source_url text not null
);
alter table public.ai_model_prices enable row level security;
-- Service-role config like ai_model_providers: no holder policies.

-- Claude Haiku 5.5 standard tier (<= 100k-token prompts), AWS Bedrock
-- pricing page checked 2026-11-14. Long-context (>100k) bills higher; the
-- chat prompt is bounded well under that, so the standard rate is the
-- honest estimate for Tally turns.
insert into public.ai_model_prices
  (provider_id, input_per_mtok, output_per_mtok, ccy, checked_on, source_url)
values
  ('bedrock_ca', 0.11, 0.55, 'USD', '2026-11-14', 'https://aws.amazon.com/bedrock/pricing/')
on conflict (provider_id) do nothing;

alter table public.ai_telemetry_events
  add column if not exists estimated_cost numeric(14, 6),
  add column if not exists cost_ccy text,
  add column if not exists cost_state text
    check (cost_state in ('ok', 'unpriced', 'unknown'));

-- Sums in SQL, not row reads — the API's row cap must never hide spend.
-- Toronto month/day boundaries throughout (S1: the founder's calendar).
create or replace function public.ai_cost_month_provider_spend()
returns table (
  provider_id text,
  spend numeric,
  unknown_calls bigint,
  unpriced_calls bigint
)
language sql stable security definer
set search_path = public
as $$
  select provider_id,
         coalesce(sum(estimated_cost), 0) as spend,
         count(*) filter (where cost_state = 'unknown') as unknown_calls,
         count(*) filter (where cost_state = 'unpriced') as unpriced_calls
    from ai_telemetry_events
   where created_at >= (date_trunc('month', now() at time zone 'America/Toronto')
                        at time zone 'America/Toronto')
     and (estimated_cost is not null or cost_state in ('unknown', 'unpriced'))
   group by provider_id;
$$;

create or replace function public.ai_cost_daily(p_days integer default 31)
returns table (
  day date,
  route text,
  cost_ccy text,
  cost numeric,
  unknown_calls bigint,
  unpriced_calls bigint
)
language sql stable security definer
set search_path = public
as $$
  select (created_at at time zone 'America/Toronto')::date as day,
         route,
         coalesce(cost_ccy, '?') as cost_ccy,
         coalesce(sum(estimated_cost), 0) as cost,
         count(*) filter (where cost_state = 'unknown') as unknown_calls,
         count(*) filter (where cost_state = 'unpriced') as unpriced_calls
    from ai_telemetry_events
   where created_at >= ((date_trunc('day', now() at time zone 'America/Toronto')
                         - make_interval(days => p_days)) at time zone 'America/Toronto')
     and (estimated_cost is not null or cost_state in ('unknown', 'unpriced'))
   group by 1, 2, 3
   order by 1;
$$;

revoke all on function public.ai_cost_month_provider_spend() from public, anon, authenticated;
revoke all on function public.ai_cost_daily(integer) from public, anon, authenticated;

create table if not exists public.ai_monthly_budget (
  provider_id text primary key references public.ai_model_providers (id),
  ceiling numeric(14, 2) not null check (ceiling > 0),
  ccy text not null default 'USD',
  near numeric(4, 3) not null default 0.9 check (near > 0 and near <= 1),
  updated_at timestamptz not null default now()
);
alter table public.ai_monthly_budget enable row level security;

-- The proposed starting ceiling (ADR-0006): the founder sets the real
-- figure when the row goes live. ~28M input-equivalent tokens a month.
insert into public.ai_monthly_budget (provider_id, ceiling, ccy)
values ('bedrock_ca', 25, 'USD')
on conflict (provider_id) do nothing;

create table if not exists public.ai_staff_notices (
  id bigint generated always as identity primary key,
  nkey text not null unique,                 -- 'spend_near:bedrock_ca:2026-11' (Toronto month)
  kind text not null,                        -- 'spend_near' | 'spend_reached'
  provider_id text,
  detail jsonb not null default '{}'::jsonb, -- spend/ceiling/ccy/month only — never bodies or ids
  created_at timestamptz not null default now()
);
alter table public.ai_staff_notices enable row level security;

revoke all on public.ai_staff_notices from anon, authenticated;
grant select (id, nkey, kind, provider_id, detail, created_at)
  on public.ai_staff_notices to authenticated;

drop policy if exists ai_staff_notices_admin on public.ai_staff_notices;
create policy ai_staff_notices_admin on public.ai_staff_notices
  for select
  using (exists (
    select 1 from public.invest_access a
    where a.user_id = auth.uid() and a.role = 'admin'
  ));

commit;
