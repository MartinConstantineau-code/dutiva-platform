-- 0006_hardening.sql
--
-- 1. invest_market_snapshots: the blanket `for all` policy let any grant
--    holder DELETE shared feed rows — one client could wipe the marks every
--    other holder's book reads. Split by verb: feed rows stay readable by
--    holders and are writable only via the service role (which bypasses
--    RLS); manual rows stay owner-scoped end to end.
-- 2. invest_chat_threads.updated_at: ordering, unseen markers, and voice
--    routing all read it. Edge writers bump it explicitly; this trigger
--    covers every writer uniformly — a message insert always moves its
--    thread.

begin;

drop policy if exists snapshots_manual_self on public.invest_market_snapshots;

create policy snapshots_read on public.invest_market_snapshots
  for select using (
    source <> 'manual' and public.invest_has_access()
    or source = 'manual' and auth.uid() = user_id
  );

create policy snapshots_manual_insert on public.invest_market_snapshots
  for insert with check (source = 'manual' and auth.uid() = user_id);

create policy snapshots_manual_update on public.invest_market_snapshots
  for update using (source = 'manual' and auth.uid() = user_id)
  with check (source = 'manual' and auth.uid() = user_id);

create policy snapshots_manual_delete on public.invest_market_snapshots
  for delete using (source = 'manual' and auth.uid() = user_id);

-- Feed rows flow through the service role, which bypasses RLS — no
-- authenticated write policy exists for them by design.

create or replace function public.invest_thread_touch()
returns trigger language plpgsql as $$
begin
  update public.invest_chat_threads
    set updated_at = now()
    where id = new.thread_id;
  return new;
end;
$$;

drop trigger if exists invest_chat_messages_touch on public.invest_chat_messages;
create trigger invest_chat_messages_touch
  after insert on public.invest_chat_messages
  for each row execute function public.invest_thread_touch();

commit;
