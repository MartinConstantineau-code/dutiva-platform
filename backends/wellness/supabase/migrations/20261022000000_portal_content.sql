-- Portal P1: content tables — checkins ("today's entry"), habits + logs,
-- journal entries. Design notes:
-- * Every table is owner-only via user_id = auth.uid(). No org columns,
--   no shared read paths — "employers never see entries" is structural.
-- * portal_checkins.note is "today's entry" and is disclosed as
--   Mira-readable (P3 reads these server-side). Journal entries are
--   private unless shared_with_mira_at is set — consent is the column,
--   and clearing it revokes.
-- * habit_logs RLS additionally requires the habit to belong to the
--   caller, so a member can't attach a log to someone else's habit row.

create table if not exists public.portal_checkins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  mood smallint check (mood between 1 and 5),
  energy smallint check (energy between 1 and 5),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, day),
  check (
    mood is not null
    or energy is not null
    or nullif(btrim(note), '') is not null
  )
);
alter table public.portal_checkins enable row level security;

create policy portal_checkins_select_own
  on public.portal_checkins for select to authenticated
  using (user_id = auth.uid());
create policy portal_checkins_insert_own
  on public.portal_checkins for insert to authenticated
  with check (user_id = auth.uid());
create policy portal_checkins_update_own
  on public.portal_checkins for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_checkins_delete_own
  on public.portal_checkins for delete to authenticated
  using (user_id = auth.uid());

create table if not exists public.portal_habits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (btrim(name) <> ''),
  sort_order int not null default 0,
  archived_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.portal_habits enable row level security;

create policy portal_habits_select_own
  on public.portal_habits for select to authenticated
  using (user_id = auth.uid());
create policy portal_habits_insert_own
  on public.portal_habits for insert to authenticated
  with check (user_id = auth.uid());
create policy portal_habits_update_own
  on public.portal_habits for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_habits_delete_own
  on public.portal_habits for delete to authenticated
  using (user_id = auth.uid());

create table if not exists public.portal_habit_logs (
  habit_id uuid not null references public.portal_habits (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  created_at timestamptz not null default now(),
  primary key (habit_id, day)
);
alter table public.portal_habit_logs enable row level security;

create policy portal_habit_logs_select_own
  on public.portal_habit_logs for select to authenticated
  using (user_id = auth.uid());
create policy portal_habit_logs_insert_own
  on public.portal_habit_logs for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.portal_habits h
      where h.id = habit_id and h.user_id = auth.uid()
    )
  );
create policy portal_habit_logs_delete_own
  on public.portal_habit_logs for delete to authenticated
  using (user_id = auth.uid());

create table if not exists public.portal_journal_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  body text not null check (btrim(body) <> ''),
  shared_with_mira_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.portal_journal_entries enable row level security;

create policy portal_journal_entries_select_own
  on public.portal_journal_entries for select to authenticated
  using (user_id = auth.uid());
create policy portal_journal_entries_insert_own
  on public.portal_journal_entries for insert to authenticated
  with check (user_id = auth.uid());
create policy portal_journal_entries_update_own
  on public.portal_journal_entries for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy portal_journal_entries_delete_own
  on public.portal_journal_entries for delete to authenticated
  using (user_id = auth.uid());

comment on table public.portal_checkins is
  'One row per member per day — the merged check-in/journal "today''s entry". Scales + note; the note is disclosed as Mira-readable.';
comment on table public.portal_habits is
  'Member-defined habits. archived_at soft-delete keeps logs intact.';
comment on table public.portal_habit_logs is
  'A kept habit for a day — accumulation only, no streaks.';
comment on table public.portal_journal_entries is
  'Standalone private entries. shared_with_mira_at is the explicit, revocable consent record for Mira context (P3).';
