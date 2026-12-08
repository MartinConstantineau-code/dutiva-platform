-- client-side blockUser() inserts only {blocked_id} — the blocker
-- comes from the session, same convention as member_id/reporter_id.
alter table public.community_note_blocks
  alter column blocker_id set default auth.uid();
