-- user_id defaults: every member-owned table gets auth.uid() as the
-- column default. Client writes intentionally omit user_id (the RLS
-- with-check still rejects anything mismatched); without the default
-- every member-side insert violated NOT NULL — saves were broken.
-- portal_members was unaffected (provisioning sets it explicitly) but
-- gets the default too for uniformity.

alter table public.portal_checkins alter column user_id set default auth.uid();
alter table public.portal_habits alter column user_id set default auth.uid();
alter table public.portal_habit_logs alter column user_id set default auth.uid();
alter table public.portal_journal_entries alter column user_id set default auth.uid();
alter table public.portal_chat_threads alter column user_id set default auth.uid();
alter table public.portal_chat_messages alter column user_id set default auth.uid();
alter table public.portal_mira_memories alter column user_id set default auth.uid();
alter table public.portal_mira_feedback alter column user_id set default auth.uid();
alter table public.portal_embeddings alter column user_id set default auth.uid();
alter table public.portal_screenings alter column user_id set default auth.uid();
alter table public.portal_exercise_runs alter column user_id set default auth.uid();
alter table public.portal_health_items alter column user_id set default auth.uid();
alter table public.portal_path_enrollments alter column user_id set default auth.uid();
alter table public.portal_members alter column user_id set default auth.uid();
