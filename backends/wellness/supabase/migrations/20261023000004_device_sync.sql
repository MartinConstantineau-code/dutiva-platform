-- Device sync: a tombstone ledger so device-primary deletes propagate
-- across devices, plus updated_at where member tables lacked it — the
-- uniform merge clock the client-side LWW reconcile runs on.

create table if not exists public.portal_sync_tombstones (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  coll text not null,
  row_id text not null,
  deleted_at timestamptz not null default now(),
  primary key (user_id, coll, row_id)
);

alter table public.portal_sync_tombstones enable row level security;

create policy portal_sync_tombstones_select on public.portal_sync_tombstones
  for select using (auth.uid() = user_id);
create policy portal_sync_tombstones_insert on public.portal_sync_tombstones
  for insert with check (auth.uid() = user_id);
create policy portal_sync_tombstones_delete on public.portal_sync_tombstones
  for delete using (auth.uid() = user_id);

-- Uniform merge clock on the synced member tables that lacked one.
alter table public.portal_habits add column if not exists updated_at timestamptz not null default now();
alter table public.portal_habit_logs add column if not exists updated_at timestamptz not null default now();
alter table public.portal_health_items add column if not exists updated_at timestamptz not null default now();
alter table public.portal_screenings add column if not exists updated_at timestamptz not null default now();
alter table public.portal_path_enrollments add column if not exists updated_at timestamptz not null default now();
alter table public.portal_chat_threads add column if not exists updated_at timestamptz not null default now();
alter table public.portal_chat_messages add column if not exists updated_at timestamptz not null default now();
alter table public.portal_mira_feedback add column if not exists updated_at timestamptz not null default now();
alter table public.portal_mira_memories add column if not exists updated_at timestamptz not null default now();

-- Sync deletes need member-visible delete paths.
drop policy if exists portal_screenings_delete_own on public.portal_screenings;
create policy portal_screenings_delete_own on public.portal_screenings
  for delete using (auth.uid() = user_id);
