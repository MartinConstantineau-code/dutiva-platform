-- 0024_charter_behaviour — out-of-plan trades and the decision log
-- (docs/CHARTER.md A8.2, A10.2, A10.5; D34, D35).
--
-- An order the Charter flags carries the holder's reason and the date its
-- cooling-off ends; only invest-bot execute-order writes them. When the
-- holder goes ahead after that date, the override is logged to
-- invest_decisions (it counts toward CH18) with a date to check back.
-- Annual reviews are logged there too, with their falsification results.
-- Every row is server-written; the holder reads their own.
begin;

alter table public.invest_orders
  add column if not exists out_of_plan jsonb,
  add column if not exists override_reason text,
  add column if not exists override_expected text,
  add column if not exists cooling_until timestamptz;

-- Clients still file drafts and queue or cancel open ones — never the
-- override columns (an update already keeps only status).
create or replace function public.invest_guard_order() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.status := 'draft';
    new.executed_price := null;
    new.executed_at := null;
    new.error := null;
    new.out_of_plan := null;
    new.override_reason := null;
    new.override_expected := null;
    new.cooling_until := null;
    return new;
  end if;
  if old.status not in ('draft', 'queued') or new.status not in ('queued', 'cancelled') then
    raise exception 'order_not_open' using errcode = 'check_violation';
  end if;
  return jsonb_populate_record(old, jsonb_build_object('status', new.status));
end;
$$;

create table if not exists public.invest_decisions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('override', 'review')),
  charter_id uuid references public.invest_charters (id) on delete set null,
  order_id uuid references public.invest_orders (id) on delete set null,
  what text not null check (length(what) <= 500),
  why text not null default '' check (length(why) <= 4000),
  expected text check (length(expected) <= 2000),
  check_at date,
  outcome text check (outcome in ('as_expected', 'partly', 'not_as_expected')),
  outcome_note text check (length(outcome_note) <= 2000),
  checked_at timestamptz,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.invest_decisions enable row level security;
drop policy if exists invest_decisions_self on public.invest_decisions;
create policy invest_decisions_self on public.invest_decisions
  for select using ((select auth.uid()) = user_id and (select public.invest_has_access()));

create index if not exists invest_decisions_user
  on public.invest_decisions (user_id, created_at desc);
create index if not exists invest_decisions_charter on public.invest_decisions (charter_id);
create index if not exists invest_decisions_order on public.invest_decisions (order_id);

commit;
