-- 0005_chat_surface.sql — chat surface depth: thread close, reply-route
-- meta, and persisted attachment bytes.
--
-- 1. invest_chat_threads.closed_at — a thread the holder is done with
--    leaves the tab row but stays recoverable in the manager. Soft
--    state, no data movement.
-- 2. invest_chat_messages.meta — the serving route's identity
--    ({ provider, model }) stamped on assistant replies at write time.
--    The transcript shows which provider answered; telemetry stays
--    aggregate and PII-free.
-- 3. storage bucket `invest-chat` — private; bytes live at
--    chat/<user_id>/<uuid> and RLS on storage.objects scopes every
--    verb to the holder's own prefix. No cross-user read exists.

alter table public.invest_chat_threads
  add column if not exists closed_at timestamptz;

alter table public.invest_chat_messages
  add column if not exists meta jsonb;

-- ---------- attachment bytes: private bucket -------------------------------
insert into storage.buckets (id, name, public)
values ('invest-chat', 'invest-chat', false)
on conflict (id) do nothing;

-- foldername(name)[1] = 'chat', [2] = owner user id — every verb checks both.
-- drop-first keeps this idempotent: identical policies may already exist
-- on projects where they were applied ahead of this migration.
drop policy if exists invest_chat_attach_read on storage.objects;
create policy invest_chat_attach_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists invest_chat_attach_write on storage.objects;
create policy invest_chat_attach_write on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists invest_chat_attach_update on storage.objects;
create policy invest_chat_attach_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

drop policy if exists invest_chat_attach_delete on storage.objects;
create policy invest_chat_attach_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
  );
