-- 0002_invest — the Dutiva Invest domain: tables, RLS, trigger functions.
-- Every personal table keys user_id with auth.uid() = user_id RLS; shared
-- market tables are the only exception (grant-holders read, service role
-- writes — manual snapshot rows excepted, they stay owner-scoped).

begin;

-- ---------- access gate --------------------------------------------------
create table if not exists public.invest_access (
  user_id uuid primary key references auth.users (id) on delete cascade,
  role text not null default 'client' check (role in ('client', 'admin')),
  granted_by text,
  note text,
  created_at timestamptz not null default now()
);

alter table public.invest_access enable row level security;

-- a user reads only their own grant row
create policy invest_access_self on public.invest_access
  for select using (auth.uid() = user_id);

-- owner email holds a permanent admin grant, re-asserted on future signups
create or replace function public.invest_grant_owner_access()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email = 'martin@dutiva.ca' then
    insert into public.invest_access (user_id, role, granted_by, note)
    values (new.id, 'admin', 'system', 'owner')
    on conflict (user_id) do update set role = 'admin';
  end if;
  return new;
end;
$$;

drop trigger if exists invest_grant_owner_access on auth.users;
create trigger invest_grant_owner_access
  after insert on auth.users
  for each row execute function public.invest_grant_owner_access();

create or replace function public.invest_has_access() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.invest_access where user_id = auth.uid());
$$;

-- ---------- book of record ------------------------------------------------
create table if not exists public.invest_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  kind text not null check (kind in ('paper', 'live', 'external')),
  base_currency text not null default 'CAD',
  cash_balance numeric not null default 0,
  status text not null default 'active' check (status in ('active', 'archived')),
  created_at timestamptz not null default now()
);

create table if not exists public.invest_positions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid not null references public.invest_accounts (id) on delete cascade,
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  quantity numeric not null,
  avg_cost numeric not null,
  currency text not null,
  target_weight_pct numeric,
  last_price numeric,
  last_price_at timestamptz,
  created_at timestamptz not null default now(),
  unique (account_id, asset_class, symbol)
);

create table if not exists public.invest_watchlist (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  created_at timestamptz not null default now(),
  unique (user_id, asset_class, symbol)
);

-- ---------- shared market data --------------------------------------------
-- feed rows key (asset_class, symbol); manual rows key (user_id, asset_class, symbol)
create table if not exists public.invest_market_snapshots (
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  user_id uuid references auth.users (id) on delete cascade, -- set on 'manual' only
  price numeric not null,
  as_of timestamptz not null,
  prev_close numeric,
  ma50 numeric,
  ma200 numeric,
  rsi14 numeric,
  return_7d numeric,
  return_30d numeric,
  vol_30d numeric,
  week_52_high numeric,
  week_52_low numeric,
  fundamentals jsonb,
  closes_30d jsonb,
  source text not null,
  quote_name text,
  created_at timestamptz not null default now(),
  primary key (asset_class, symbol, source)
);
create unique index if not exists invest_market_snapshots_manual_key
  on public.invest_market_snapshots (user_id, asset_class, symbol)
  where source = 'manual';
create unique index if not exists invest_market_snapshots_feed_key
  on public.invest_market_snapshots (asset_class, symbol)
  where source <> 'manual';

alter table public.invest_market_snapshots enable row level security;

-- manual rows stay owner-scoped; feed rows are grant-holder readable
create policy snapshots_manual_self on public.invest_market_snapshots
  for all using (source <> 'manual' and public.invest_has_access()
                 or source = 'manual' and auth.uid() = user_id)
  with check (source = 'manual' and auth.uid() = user_id);

create table if not exists public.invest_market_news (
  id uuid primary key default gen_random_uuid(),
  symbol text not null default '',          -- '' = general market
  title text not null,
  url text not null,
  source text,
  published_at timestamptz,
  via_theme text,
  kind text check (kind in ('event','news','view','move','filing')),
  created_at timestamptz not null default now(),
  unique (symbol, url)
);

alter table public.invest_market_news enable row level security;

create policy market_news_read on public.invest_market_news
  for select using (public.invest_has_access());

create table if not exists public.invest_news_source_mutes (
  user_id uuid not null references auth.users (id) on delete cascade,
  source text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, source)
);

-- ---------- fx: shared rates, one conversion path -------------------------
create table if not exists public.fx_rates (
  from_ccy text not null,
  to_ccy text not null,
  rate numeric not null,
  as_of timestamptz not null,
  created_at timestamptz not null default now(),
  primary key (from_ccy, to_ccy)
);

alter table public.fx_rates enable row level security;

create policy fx_rates_read on public.fx_rates
  for select using (public.invest_has_access());

create table if not exists public.invest_benchmark_marks (
  symbol text not null,
  mark_date date not null,
  close numeric not null,
  created_at timestamptz not null default now(),
  primary key (symbol, mark_date)
);

alter table public.invest_benchmark_marks enable row level security;

create policy benchmark_marks_read on public.invest_benchmark_marks
  for select using (public.invest_has_access());

-- ---------- strategies / signals / orders ---------------------------------
create table if not exists public.invest_strategies (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  description text not null default '',
  rules jsonb not null default '[]'::jsonb,          -- camelCase StrategyRule[]
  enabled boolean not null default false,
  cadence text not null default 'manual' check (cadence in ('manual','daily','weekly','monthly')),
  scope jsonb not null default '{"watchlist":true,"symbols":[]}'::jsonb,
  notify jsonb not null default '{"inApp":true}'::jsonb,
  multi_match text not null default 'each' check (multi_match in ('each','summary')),
  template text not null default '',
  last_evaluated_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_signals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('screen','insight','alert','thesis','goal','scan')),
  status text not null default 'new' check (status in ('new','acknowledged','dismissed')),
  symbol text,
  asset_class text check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  strategy_id uuid references public.invest_strategies (id) on delete set null,
  rule_id text,
  title text not null,
  body text,
  title_fr text,
  body_fr text,
  score numeric,
  eval_detail jsonb,                                 -- camelCase payload
  dismissed_at timestamptz,
  in_feed boolean not null default true,
  dedupe_key text not null,
  created_at timestamptz not null default now()
);
create index if not exists invest_signals_user_idx
  on public.invest_signals (user_id, created_at desc);
create unique index if not exists invest_signals_dedupe_idx
  on public.invest_signals (dedupe_key);

create table if not exists public.invest_orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid not null references public.invest_accounts (id) on delete cascade,
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  side text not null check (side in ('buy','sell')),
  quantity numeric not null,
  mode text not null check (mode in ('paper','live')),
  order_type text not null default 'market' check (order_type in ('market','limit')),
  limit_price numeric,
  status text not null default 'draft'
    check (status in ('draft','queued','executed','cancelled','failed','expired')),
  signal_id uuid,
  rule_id text,
  strategy_id uuid,
  requested_price numeric,
  executed_price numeric,
  executed_at timestamptz,
  note text,
  error text,
  dedupe_key text,
  created_at timestamptz not null default now()
);
create index if not exists invest_orders_user_idx
  on public.invest_orders (user_id, created_at desc);

create table if not exists public.invest_order_fills (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.invest_orders (id) on delete set null,
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid,
  asset_class text,
  symbol text,
  side text check (side in ('buy','sell')),
  quantity numeric not null,
  price numeric not null,
  avg_cost_at_fill numeric,
  applied_book boolean not null default true,
  filled_at timestamptz not null default now()
);
create index if not exists invest_order_fills_order_idx
  on public.invest_order_fills (order_id);

create table if not exists public.invest_bot_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  strategy_id uuid,
  symbols_scanned jsonb not null default '[]'::jsonb,
  rule_hits jsonb not null default '{}'::jsonb,
  warning_details jsonb not null default '[]'::jsonb,
  duration_ms int not null default 0,
  summary text not null default '',
  status text not null check (status in ('ok','partial','failed')),
  created_at timestamptz not null default now()
);
create index if not exists invest_bot_runs_user_idx
  on public.invest_bot_runs (user_id, created_at desc);

-- ---------- theses / goals / scan / memory ---------------------------------
create table if not exists public.invest_theses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  thesis text not null,
  intent text not null default 'core' check (intent in ('core','growth','income','speculative')),
  break_rules jsonb not null default '[]'::jsonb,
  drift_rules jsonb not null default '[]'::jsonb,
  status text not null default 'healthy' check (status in ('healthy','drifting','broken')),
  eval_detail jsonb,
  last_evaluated_at timestamptz,
  swot jsonb,
  reaffirmed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, asset_class, symbol)
);

create table if not exists public.invest_goals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  metric text not null check (metric in
    ('book_value','cash_pct','max_weight_pct','unrealized_gain_pct','thesis_coverage','position_count')),
  op text not null check (op in ('gte','lte')),
  target numeric not null,
  baseline numeric,
  deadline date,
  status text not null default 'on_track'
    check (status in ('on_track','behind','achieved','missed')),
  eval_detail jsonb,
  last_evaluated_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_scan_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  theme text not null check (theme in ('economy','policy','sector','currency','geopolitical','company')),
  direction text not null check (direction in ('tailwind','headwind','monitor')),
  symbols jsonb not null default '[]'::jsonb,
  note text,
  last_reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_memories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('preference','plan','fact','philosophy')),
  symbol text,
  source text not null check (source in ('manual','tally')),
  text text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_user_profile (
  user_id uuid primary key references auth.users (id) on delete cascade,
  risk text,
  horizon text,
  goal text,
  mandate text,
  plan_objective text,
  plan_notes text,
  plan_reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- bookkeeping ----------------------------------------------------
create table if not exists public.invest_book_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid references public.invest_accounts (id) on delete cascade,
  value numeric not null,
  currency text not null,
  mark_date date not null,
  created_at timestamptz not null default now(),
  unique (user_id, account_id, mark_date)
);
create unique index if not exists invest_book_snapshots_book_key
  on public.invest_book_snapshots (user_id, mark_date)
  where account_id is null;

create table if not exists public.invest_cash_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid not null references public.invest_accounts (id) on delete cascade,
  kind text not null check (kind in ('deposit','withdrawal','dividend')),
  amount numeric not null,
  currency text not null,
  balance_after numeric not null,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_recurring_contributions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  account_id uuid not null references public.invest_accounts (id) on delete cascade,
  amount numeric not null,
  cadence text not null check (cadence in ('weekly','monthly')),
  next_run_on date not null,
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.invest_stress_scenarios (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  shocks jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

-- ---------- the suggestion queue -------------------------------------------
create table if not exists public.agent_suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in
    ('strategy','rule_add','scope_add','rule_tune','thesis','goal','scan','swot',
     'profile','memory','recurring','stress_scenario','order_cross','exit_proposal','extraction',
     'watchlist','cash','order')),
  title text not null,
  title_fr text,
  payload jsonb not null default '{}'::jsonb,          -- camelCase payload
  dedupe_key text not null,
  status text not null default 'pending'
    check (status in ('pending','accepted','dismissed','expired')),
  resolved_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists agent_suggestions_dedupe_idx
  on public.agent_suggestions (user_id, dedupe_key) where status = 'pending';
create index if not exists agent_suggestions_user_idx
  on public.agent_suggestions (user_id, created_at desc);

-- ---------- Tally: threads, messages, attachments ---------------------------
create table if not exists public.invest_chat_threads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.invest_chat_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.invest_chat_threads (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('user','assistant','system')),
  content text not null,
  action jsonb,
  action_undone boolean not null default false,
  sources jsonb,
  reasoning text,
  feedback text check (feedback in ('up','down')),
  created_at timestamptz not null default now()
);
create index if not exists invest_chat_messages_thread_idx
  on public.invest_chat_messages (thread_id, created_at);

create table if not exists public.invest_chat_attachments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  message_id uuid references public.invest_chat_messages (id) on delete set null,
  storage_key text not null,
  mime text not null,
  size_bytes bigint not null,
  extraction_status text not null default 'pending'
    check (extraction_status in ('pending','done','failed')),
  created_at timestamptz not null default now()
);

-- ---------- RLS: user-scoped everywhere -------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_goals','invest_scan_items','invest_memories','invest_user_profile',
    'invest_book_snapshots','invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy %I on public.%I for all using (auth.uid() = user_id) with check (auth.uid() = user_id)',
      t || '_self', t);
  end loop;
end $$;

commit;
