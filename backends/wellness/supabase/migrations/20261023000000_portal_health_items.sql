-- Comprehensive record (post-v1): member-entered health items — the
-- member-owned longitudinal record. She asserts nothing; these are facts
-- the member chose to keep on file. Mira reads only rows the member
-- explicitly flags mira_shared — same consent grammar as journal sharing,
-- but inline in context (short structured rows, no embedding needed).

create table if not exists public.portal_health_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('condition', 'medication', 'provider', 'treatment', 'event')),
  title text not null check (btrim(title) <> ''),
  detail jsonb,
  occurred_on date,
  mira_shared boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists portal_health_items_user_idx
  on public.portal_health_items (user_id, kind, created_at);

alter table public.portal_health_items enable row level security;

create policy portal_health_items_select_own
  on public.portal_health_items for select to authenticated
  using (user_id = auth.uid());
create policy portal_health_items_insert_own
  on public.portal_health_items for insert to authenticated
  with check (user_id = auth.uid());
create policy portal_health_items_update_own
  on public.portal_health_items for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_health_items_delete_own
  on public.portal_health_items for delete to authenticated
  using (user_id = auth.uid());

comment on table public.portal_health_items is
  'Member-owned health record items (condition/medication/provider/treatment/event). Member-entered facts, not clinical reads; mira_shared gates Mira''s context.';
