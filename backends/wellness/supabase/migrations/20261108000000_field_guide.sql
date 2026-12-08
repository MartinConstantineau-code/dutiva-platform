-- Field guide — the member's own notes on how they work (spec:
-- FIELD_GUIDE.md v0.1). Four member-owned tables plus two columns on
-- existing ones. Every row is owner-RLS for every verb; no org column,
-- no staff read path (FI1). Erasure and export cover all four (FI9).
--
-- Mira reads a section only when the member shares it
-- (mira_shared_at). Shared lines enter her context inline, like shared
-- record items — short rows, never embedded, so revoking leaves nothing
-- behind to delete (FI5 holds by construction).

-- ── sections: per-section consent ────────────────────────────────────
create table if not exists public.portal_guide_sections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  section text not null check (section in ('s1','s2','s3','s4','s5','s6','s7','s8','s9')),
  mira_shared_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, section),
  -- F2 (founder, v1): the hard-day card stays entirely the member's.
  check (section <> 's6' or mira_shared_at is null)
);

-- ── lines ────────────────────────────────────────────────────────────
create table if not exists public.portal_guide_lines (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  section text not null check (section in ('s1','s2','s3','s4','s5','s6','s7','s8','s9')),
  kind text not null check (kind in ('sign','move','reason','note','letter')),
  body text not null check (btrim(body) <> '' and char_length(body) <= 4000),
  -- S4 day modes: which mode a line describes.
  mode text check (mode in ('full','steady','low')),
  sort_order int not null default 0,
  -- S5: a move points at the sign it answers.
  pair_id uuid references public.portal_guide_lines (id) on delete set null,
  link_type text check (link_type in ('habit','practice','exercise','path','read','record')),
  link_ref text,
  provider_include boolean not null default false,
  source text not null default 'member' check (source in ('member','mira_proposed')),
  affirmed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  archived_at timestamptz,
  -- FI3: Mira never proposes a hard-day line.
  check (not (section = 's6' and source = 'mira_proposed')),
  check ((link_type is null) = (link_ref is null))
);
create index if not exists portal_guide_lines_user_idx
  on public.portal_guide_lines (user_id, section, sort_order);

-- ── markers: the member's own "point this out" rules ─────────────────
create table if not exists public.portal_guide_markers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  line_id uuid not null references public.portal_guide_lines (id) on delete cascade,
  measure text not null check (measure in ('mood','energy','habit','day_mode')),
  habit_id uuid references public.portal_habits (id) on delete cascade,
  threshold smallint check (threshold between 1 and 5),
  hits smallint not null check (hits between 1 and 14),
  window_days smallint not null check (window_days between 1 and 14),
  snoozed_until date,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (hits <= window_days),
  check ((measure = 'habit') = (habit_id is not null)),
  check (measure not in ('mood','energy') or threshold is not null)
);

-- ── versions: one per save session, restorable ───────────────────────
create table if not exists public.portal_guide_versions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  snapshot jsonb not null,
  reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists portal_guide_versions_user_idx
  on public.portal_guide_versions (user_id, created_at desc);

-- ── owner RLS, every verb, every table (FI1) ─────────────────────────
do $$
declare t text;
begin
  foreach t in array array['portal_guide_sections','portal_guide_lines','portal_guide_markers','portal_guide_versions']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_select_own', t);
    execute format('create policy %I on public.%I for select to authenticated using (user_id = auth.uid())', t || '_select_own', t);
    execute format('drop policy if exists %I on public.%I', t || '_insert_own', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (user_id = auth.uid())', t || '_insert_own', t);
    execute format('drop policy if exists %I on public.%I', t || '_update_own', t);
    execute format('create policy %I on public.%I for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid())', t || '_update_own', t);
    execute format('drop policy if exists %I on public.%I', t || '_delete_own', t);
    execute format('create policy %I on public.%I for delete to authenticated using (user_id = auth.uid())', t || '_delete_own', t);
  end loop;
end $$;

-- A marker's line and habit must be the member's own.
drop policy if exists portal_guide_markers_insert_own on public.portal_guide_markers;
create policy portal_guide_markers_insert_own
  on public.portal_guide_markers for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.portal_guide_lines l where l.id = line_id and l.user_id = auth.uid())
    and (habit_id is null or exists (select 1 from public.portal_habits h where h.id = habit_id and h.user_id = auth.uid()))
  );

-- ── existing tables (S4 day modes) ───────────────────────────────────
alter table public.portal_habits add column if not exists small_version text
  check (small_version is null or char_length(small_version) <= 200);
alter table public.portal_checkins add column if not exists day_mode text
  check (day_mode in ('full','steady','low'));
-- A day may hold only a chosen mode — widen the "something was logged" check.
alter table public.portal_checkins drop constraint if exists portal_checkins_check;
alter table public.portal_checkins drop constraint if exists portal_checkins_something_logged;
alter table public.portal_checkins add constraint portal_checkins_something_logged check (
  mood is not null or energy is not null or nullif(btrim(note), '') is not null or day_mode is not null
);

-- ── markers met (FI6) ────────────────────────────────────────────────
-- Fixed query over the caller's own scales, day modes and habit logs —
-- nothing from chat, journal, screeners or the record. Invoker rights:
-- RLS scopes every read to auth.uid(). Mirrors markersMet() in
-- supabase/functions/_shared/guide.ts (device-primary members).
create or replace function public.guide_markers_met(p_day date)
returns table (marker_id uuid, line_id uuid, measure text, hits_found int)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with m as (
    select k.* from public.portal_guide_markers k
    join public.portal_guide_lines l on l.id = k.line_id and l.archived_at is null
    where k.user_id = auth.uid() and k.active
      and (k.snoozed_until is null or k.snoozed_until < p_day)
  ),
  counted as (
    select m.id, m.line_id, m.measure, m.hits,
      case m.measure
        when 'mood' then (select count(*) from public.portal_checkins c
          where c.user_id = auth.uid() and c.day > p_day - m.window_days and c.day <= p_day
            and c.mood is not null and c.mood <= m.threshold)
        when 'energy' then (select count(*) from public.portal_checkins c
          where c.user_id = auth.uid() and c.day > p_day - m.window_days and c.day <= p_day
            and c.energy is not null and c.energy <= m.threshold)
        when 'day_mode' then (select count(*) from public.portal_checkins c
          where c.user_id = auth.uid() and c.day > p_day - m.window_days and c.day <= p_day
            and c.day_mode = 'low')
        when 'habit' then (select count(*) from public.portal_habit_logs g
          where g.user_id = auth.uid() and g.habit_id = m.habit_id
            and g.day > p_day - 7 and g.day <= p_day)
      end::int as found
    from m
  )
  select id, line_id, measure, found from counted
  where case when measure = 'habit' then found < hits else found >= hits end;
$$;
revoke all on function public.guide_markers_met(date) from public, anon;
grant execute on function public.guide_markers_met(date) to authenticated;

-- ── erasure (FI9): erase_member, plus the four guide tables ──────────
create or replace function public.erase_member(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
begin
  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
  ) s;

  delete from public.moderation_events where subject_id = any (subjects);
  delete from public.moderation_queue where subject_id = any (subjects);
  update public.moderation_queue set resolved_by = null where resolved_by = uid;

  delete from public.portal_guide_markers where user_id = uid;
  delete from public.portal_guide_versions where user_id = uid;
  delete from public.portal_guide_lines where user_id = uid;
  delete from public.portal_guide_sections where user_id = uid;

  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_mira_feedback where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  delete from public.portal_mira_letters where user_id = uid;
  delete from public.portal_embeddings where user_id = uid;
  delete from public.portal_screenings where user_id = uid;
  delete from public.portal_exercise_runs where user_id = uid;
  delete from public.portal_path_enrollments where user_id = uid;
  delete from public.portal_journal_entries where user_id = uid;
  delete from public.portal_health_items where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkins where user_id = uid;
  delete from public.portal_notification_prefs where user_id = uid;
  delete from public.portal_push_subscriptions where user_id = uid;
  delete from public.portal_rate_events where user_id = uid;

  delete from public.community_note_reports where reporter_id = uid;
  delete from public.community_note_blocks where blocker_id = uid or blocked_id = uid;
  delete from public.community_note_messages where author_id = uid;
  delete from public.community_note_requests where sender_id = uid or recipient_id = uid;
  delete from public.community_note_threads where member_a = uid or member_b = uid;
  delete from public.community_reports where reporter_id = uid;
  delete from public.community_posts where author_id = uid;
  delete from public.community_space_members where member_id = uid;
  delete from public.community_handles where user_id = uid;
  delete from public.member_standing where user_id = uid;

  delete from public.portal_members where user_id = uid;
end;
$$;

revoke all on function public.erase_member(uuid) from public, anon, authenticated;
grant execute on function public.erase_member(uuid) to service_role;

comment on table public.portal_guide_lines is
  'Field guide lines — member-authored or member-accepted notes on how they work. Never assigned, due or missed.';
comment on table public.portal_guide_markers is
  'Member-set "point this out" rules over their own scales, day modes and habit logs. Arithmetic only; points, never detects.';
