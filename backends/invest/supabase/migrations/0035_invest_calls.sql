-- 0035 — calls (dutiva-platform docs/adr/0036-invest-calls.md): for the
-- holder's own book at the internal tier, each symbol's next move — buy,
-- add, hold, wait, trim or exit — with its levels, size, account and
-- reasons. The invest-bot sweep computes them (src/data/calls.ts) and
-- writes them with the service role; the holder only reads.
--
-- One live row per symbol (superseded_at is null). A changed call
-- supersedes the old row instead of overwriting it, so the record of
-- what was called, on which close, stays for the track record (phase 2).

begin;

create table if not exists public.invest_calls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  symbol text not null check (char_length(symbol) between 1 and 32),
  asset_class text not null check (asset_class in ('equity', 'etf', 'crypto', 'bond', 'other')),
  stance text not null check (stance in ('buy', 'add', 'hold', 'wait', 'trim', 'exit')),
  reasons jsonb not null default '[]'::jsonb check (jsonb_typeof(reasons) = 'array'),
  entry jsonb not null default '[]'::jsonb check (jsonb_typeof(entry) = 'array'),
  exit jsonb,
  size jsonb not null,
  placement jsonb not null,
  defaults_used boolean not null,
  missing text[] not null default '{}',
  -- The close the call was made on (listing currency) and its date.
  mark numeric,
  mark_as_of date,
  fingerprint text not null,
  issued_at timestamptz not null default now(),
  superseded_at timestamptz
);

comment on table public.invest_calls is
  'Calls on the holder''s own book (internal tier only; dutiva-platform ADR-0036). Written by the invest-bot sweep; superseded rows are the history.';

create unique index if not exists invest_calls_live_idx
  on public.invest_calls (user_id, asset_class, symbol)
  where superseded_at is null;
create index if not exists invest_calls_history_idx
  on public.invest_calls (user_id, symbol, issued_at desc);

alter table public.invest_calls enable row level security;

create policy invest_calls_self on public.invest_calls
  for select to authenticated
  using (user_id = (select auth.uid()) and (select public.invest_has_access()));

-- The sweep writes with the service role; nobody else writes or reads.
revoke all on public.invest_calls from anon;
revoke insert, update, delete on public.invest_calls from authenticated;

commit;
