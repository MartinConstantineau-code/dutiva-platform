-- Generic row sync for the holder's own small tables (dutiva-platform's
-- docs/specs/generic-replication.md): a tombstone ledger, and one merge
-- stamp on rows that can change. Native writes carry the writing device's
-- updated_at; web writes that do not touch it are stamped here.

begin;

create table if not exists public.invest_sync_tombstones (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  coll text not null check (coll in (
    'invest_watchlist',
    'invest_recurring_contributions',
    'invest_stress_scenarios'
  )),
  row_id text not null,
  deleted_at timestamptz not null,
  primary key (user_id, coll, row_id)
);

alter table public.invest_sync_tombstones enable row level security;

create policy invest_sync_tombstones_select on public.invest_sync_tombstones
  for select using ((select auth.uid()) = user_id and (select invest_has_access()));
create policy invest_sync_tombstones_insert on public.invest_sync_tombstones
  for insert with check ((select auth.uid()) = user_id and (select invest_has_access()));
create policy invest_sync_tombstones_update on public.invest_sync_tombstones
  for update using ((select auth.uid()) = user_id and (select invest_has_access())) with check ((select auth.uid()) = user_id and (select invest_has_access()));
create policy invest_sync_tombstones_delete on public.invest_sync_tombstones
  for delete using ((select auth.uid()) = user_id and (select invest_has_access()));

alter table public.invest_watchlist
  add column if not exists updated_at timestamptz not null default now();
alter table public.invest_recurring_contributions
  add column if not exists updated_at timestamptz not null default now();
alter table public.invest_stress_scenarios
  add column if not exists updated_at timestamptz not null default now();

create or replace function public.invest_row_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' and new.updated_at is not distinct from old.updated_at then
    new.updated_at := now();
  elsif new.updated_at is null then
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists invest_watchlist_sync_stamp on public.invest_watchlist;
create trigger invest_watchlist_sync_stamp
  before insert or update on public.invest_watchlist
  for each row execute function public.invest_row_sync_stamp();

drop trigger if exists invest_recurring_sync_stamp on public.invest_recurring_contributions;
create trigger invest_recurring_sync_stamp
  before insert or update on public.invest_recurring_contributions
  for each row execute function public.invest_row_sync_stamp();

drop trigger if exists invest_scenarios_sync_stamp on public.invest_stress_scenarios;
create trigger invest_scenarios_sync_stamp
  before insert or update on public.invest_stress_scenarios
  for each row execute function public.invest_row_sync_stamp();

commit;
