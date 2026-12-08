-- 0037 — call scorekeeping (dutiva-platform ADR-0036): each call carries
-- its sleeve benchmark's mark at issue, and the sweep measures the call at
-- 1, 3, 6 and 12 months. Owner reads only; the sweep writes.

begin;

-- The row's owner check is not enough: calls are internal-tier only. The
-- same server-side tier the sweep uses is admin access or a confirmed
-- @dutiva.ca account; external holders never read this surface.
create or replace function public.invest_is_internal()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.invest_access
    where user_id = (select auth.uid()) and role = 'admin'
  ) or lower(coalesce((select auth.jwt()) ->> 'email', '')) like '%@dutiva.ca'
$$;

drop policy if exists invest_calls_self on public.invest_calls;
create policy invest_calls_self on public.invest_calls
  for select to authenticated
  using (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

alter table public.invest_calls
  add column if not exists sleeve text check (sleeve in ('core', 'conviction', 'speculation')),
  add column if not exists benchmark_symbol text,
  add column if not exists benchmark_mark numeric;

create table if not exists public.invest_call_scores (
  id uuid primary key default gen_random_uuid(),
  call_id uuid not null references public.invest_calls (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  horizon_months integer not null check (horizon_months in (1, 3, 6, 12)),
  symbol text not null,
  asset_class text not null,
  stance text not null,
  reasons jsonb not null default '[]'::jsonb,
  sleeve text,
  benchmark_symbol text,
  issued_mark numeric,
  closing_mark numeric,
  benchmark_issued_mark numeric,
  benchmark_closing_mark numeric,
  symbol_return_pct numeric,
  benchmark_return_pct numeric,
  excess_vs_benchmark_pct numeric,
  excess_vs_doing_nothing_pct numeric,
  measured_at timestamptz not null default now(),
  unique (call_id, horizon_months)
);

create index if not exists invest_call_scores_user_idx
  on public.invest_call_scores (user_id, measured_at desc);

alter table public.invest_call_scores enable row level security;

create policy invest_call_scores_self on public.invest_call_scores
  for select to authenticated
  using (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

revoke all on public.invest_call_scores from anon;
revoke insert, update, delete on public.invest_call_scores from authenticated;

commit;
