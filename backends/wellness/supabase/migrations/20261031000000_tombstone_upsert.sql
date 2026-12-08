-- portal_sync_tombstones lacked an UPDATE policy. PostgREST upserts run
-- INSERT ... ON CONFLICT DO UPDATE, so every conflicting tombstone push
-- failed RLS with 403 — the local 'deletes' queue could never drain and
-- each syncNow retried the whole backlog (the 403 storm in the console).

create policy portal_sync_tombstones_update on public.portal_sync_tombstones
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
