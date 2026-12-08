-- sendFeedback was a delete+insert pair because the table had no key
-- to upsert against — non-atomic, and a crash between the two left the
-- message vote-less. Dedupe existing rows (newest wins), then add the
-- unique key + the update policy ON CONFLICT DO UPDATE requires.

delete from public.portal_mira_feedback a
using public.portal_mira_feedback b
where a.message_id = b.message_id
  and a.user_id = b.user_id
  and a.created_at < b.created_at;

alter table public.portal_mira_feedback
  add constraint portal_mira_feedback_message_user unique (message_id, user_id);

create policy portal_mira_feedback_update_own on public.portal_mira_feedback
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
