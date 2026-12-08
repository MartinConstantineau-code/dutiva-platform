-- Member erasure, complete and atomic.
--
-- Before: portal-account deleted portal_* tables one call at a time,
-- then deleted the auth user. Three gaps:
--   1. moderation_events / moderation_queue rows about the member's own
--      posts, handle and notes survived (subject_id + model rationale);
--   2. moderation_queue.resolved_by had no ON DELETE rule, so erasing a
--      staff member who ever resolved an item failed AFTER their portal
--      rows were already gone — half-erased, no transaction;
--   3. media objects were never removed (handled in the function via the
--      Storage API — storage files can't be deleted from SQL).
--
-- erase_member() does (1) and every owned row in one transaction; the
-- edge function removes media first and the auth user last. Re-running
-- it is safe: every statement is a scoped delete/update.

alter table public.moderation_queue
  drop constraint if exists moderation_queue_resolved_by_fkey,
  add constraint moderation_queue_resolved_by_fkey
    foreign key (resolved_by) references auth.users (id) on delete set null;

create or replace function public.erase_member(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
begin
  -- Everything moderation may have written about this member's content.
  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
  ) s;

  delete from public.moderation_events where subject_id = any (subjects);
  delete from public.moderation_queue where subject_id = any (subjects);
  update public.moderation_queue set resolved_by = null where resolved_by = uid;

  -- Owned rows, children before parents. Most also cascade from
  -- auth.users, but erasure must not depend on the last step succeeding.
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
