-- 0052_expectation_snapshots — versioned, append-only expectation research
-- snapshots and their research-only outcome measurements. The rows contain
-- shared market data only: no holder thesis, position, note, or account fact.
-- Internal holders read; the service role writes.

begin;

create table if not exists public.invest_expectation_snapshots (
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  as_of date not null,
  model_version text not null,
  inputs jsonb not null,
  implied jsonb not null,
  evidence jsonb not null,
  assessment jsonb not null,
  created_at timestamptz not null default now(),
  primary key (asset_class, symbol, as_of, model_version)
);

create index if not exists invest_expectation_snapshots_symbol_date_idx
  on public.invest_expectation_snapshots (symbol, as_of desc);

alter table public.invest_expectation_snapshots enable row level security;

create policy invest_expectation_snapshots_internal_read
  on public.invest_expectation_snapshots
  for select to authenticated
  using (
    (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

revoke all on public.invest_expectation_snapshots from anon;
revoke insert, update, delete on public.invest_expectation_snapshots from authenticated;

create table if not exists public.invest_expectation_outcomes (
  asset_class text not null check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  as_of date not null,
  model_version text not null,
  horizon_months integer not null check (horizon_months in (1, 3, 6, 12)),
  expectation_gap text not null check (expectation_gap in ('favorable','balanced','fragile','unknown')),
  implied_status text not null check (implied_status in ('cash_generative','unsupported','unknown')),
  confidence text not null check (confidence in ('low','medium','high')),
  benchmark_symbol text not null,
  issued_mark numeric not null check (issued_mark > 0),
  closing_mark numeric not null check (closing_mark > 0),
  benchmark_issued_mark numeric check (benchmark_issued_mark is null or benchmark_issued_mark > 0),
  benchmark_closing_mark numeric check (benchmark_closing_mark is null or benchmark_closing_mark > 0),
  symbol_currency text check (symbol_currency is null or symbol_currency ~ '^[A-Z]{3}$'),
  benchmark_currency text check (benchmark_currency is null or benchmark_currency ~ '^[A-Z]{3}$'),
  fx_issued_rate numeric check (fx_issued_rate is null or fx_issued_rate > 0),
  fx_closing_rate numeric check (fx_closing_rate is null or fx_closing_rate > 0),
  symbol_return_pct numeric,
  benchmark_return_pct numeric,
  excess_vs_benchmark_pct numeric,
  fx_adjusted_symbol_return_pct numeric,
  fx_adjusted_excess_vs_benchmark_pct numeric,
  measured_at timestamptz not null default now(),
  primary key (asset_class, symbol, as_of, model_version, horizon_months),
  foreign key (asset_class, symbol, as_of, model_version)
    references public.invest_expectation_snapshots (asset_class, symbol, as_of, model_version)
    on delete cascade
);

create index if not exists invest_expectation_outcomes_gap_idx
  on public.invest_expectation_outcomes (expectation_gap, horizon_months, measured_at desc);

alter table public.invest_expectation_outcomes enable row level security;

create policy invest_expectation_outcomes_internal_read
  on public.invest_expectation_outcomes
  for select to authenticated
  using (
    (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

revoke all on public.invest_expectation_outcomes from anon;
revoke insert, update, delete on public.invest_expectation_outcomes from authenticated;

commit;
