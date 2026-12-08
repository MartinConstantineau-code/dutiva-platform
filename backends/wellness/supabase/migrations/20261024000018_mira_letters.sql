-- Weekly letter — one Mira reflection per member per ISO week, written
-- by the member's own provider on first Sunday open. Owner-RLS like the
-- rest of the record; device-primary members keep theirs in the device
-- store and this table stays empty for them.
create table public.portal_mira_letters (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  week_key text not null,
  lang text not null,
  body text not null,
  created_at timestamptz not null default now(),
  unique (user_id, week_key)
);

alter table public.portal_mira_letters enable row level security;

create policy pml_select on public.portal_mira_letters
  for select using (user_id = auth.uid());
create policy pml_insert on public.portal_mira_letters
  for insert with check (user_id = auth.uid());
create policy pml_update on public.portal_mira_letters
  for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy pml_delete on public.portal_mira_letters
  for delete using (user_id = auth.uid());
