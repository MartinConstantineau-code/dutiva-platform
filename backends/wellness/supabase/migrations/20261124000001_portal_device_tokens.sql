-- Native-app push: APNs and FCM device tokens, beside the web-push
-- endpoints in portal_push_subscriptions (20261023000005). portal-notify
-- fans the same fixed-text wake out to all three — nothing about the
-- member's record rides any wire.
--
-- The table mirrors the subscriptions shape on purpose: a member owns
-- their rows, there is no read for anyone else, and erasure goes
-- through erase_member (or the auth.users cascade).

create table if not exists public.portal_device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- 'apns' for iOS, 'fcm' for Android (and FCM-on-web, should it ever come).
  platform text not null check (platform in ('apns', 'fcm')),
  token text not null check (char_length(btrim(token)) between 8 and 4096),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  unique (user_id, token)
);

comment on table public.portal_device_tokens is
  'APNs/FCM device tokens for native-app reminders (portal-notify). Web push stays in portal_push_subscriptions; both get the same payload-free wake.';

alter table public.portal_device_tokens enable row level security;

create policy portal_device_tokens_select on public.portal_device_tokens
  for select to authenticated using (auth.uid() = user_id);
create policy portal_device_tokens_insert on public.portal_device_tokens
  for insert to authenticated with check (auth.uid() = user_id);
create policy portal_device_tokens_update on public.portal_device_tokens
  for update to authenticated
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy portal_device_tokens_delete on public.portal_device_tokens
  for delete to authenticated using (auth.uid() = user_id);

revoke all on public.portal_device_tokens from anon;

-- ── Erasure ------------------------------------------------------------------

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

  delete from public.portal_entitlements where user_id = uid;
  delete from public.portal_mira_turns where user_id = uid;
  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_mira_feedback where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  -- After the old table: its mirror trigger leaves tombstones here, and
  -- they go too.
  delete from public.portal_memory_items where user_id = uid;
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
  delete from public.portal_device_tokens where user_id = uid;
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
