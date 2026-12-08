-- 0010_access_gate — invite-only is enforced in the database, not only in
-- the UI and edge layers. Before this, any OTP signup got an auth user and
-- every personal policy checked only `auth.uid() = user_id`, so an
-- ungranted account could write rows and upload files straight through
-- PostgREST with the public client key — and those rows fed the shared sweep.
--
-- 1. Every personal-table policy also requires a grant row.
-- 2. Manual snapshots, the thesis log, and chat storage get the same gate.
-- 3. The @dutiva.ca self-grant waits for a confirmed email (it fired on
--    auth.users insert, i.e. on a mere code request); unconfirmed system
--    grants are withdrawn.
-- 4. The security-definer usage RPCs take any user id, so they are no
--    longer callable by clients — edge functions call them server-side.

begin;

-- 1. personal tables ---------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_goals','invest_scan_items','invest_memories','invest_user_profile',
    'invest_book_snapshots','invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments'
  ] loop
    execute format('drop policy if exists %I on public.%I', t || '_self', t);
    execute format(
      'create policy %I on public.%I for all '
      'using (auth.uid() = user_id and public.invest_has_access()) '
      'with check (auth.uid() = user_id and public.invest_has_access())',
      t || '_self', t);
  end loop;
end $$;

-- 2. snapshots, thesis log, chat storage ------------------------------------
drop policy if exists snapshots_read on public.invest_market_snapshots;
create policy snapshots_read on public.invest_market_snapshots
  for select using (
    public.invest_has_access()
    and (source <> 'manual' or auth.uid() = user_id)
  );

drop policy if exists snapshots_manual_insert on public.invest_market_snapshots;
create policy snapshots_manual_insert on public.invest_market_snapshots
  for insert with check (
    source = 'manual' and auth.uid() = user_id and public.invest_has_access()
  );

drop policy if exists snapshots_manual_update on public.invest_market_snapshots;
create policy snapshots_manual_update on public.invest_market_snapshots
  for update using (
    source = 'manual' and auth.uid() = user_id and public.invest_has_access()
  )
  with check (
    source = 'manual' and auth.uid() = user_id and public.invest_has_access()
  );

drop policy if exists snapshots_manual_delete on public.invest_market_snapshots;
create policy snapshots_manual_delete on public.invest_market_snapshots
  for delete using (
    source = 'manual' and auth.uid() = user_id and public.invest_has_access()
  );

drop policy if exists invest_thesis_events_self on public.invest_thesis_events;
create policy invest_thesis_events_self on public.invest_thesis_events
  for select using (auth.uid() = user_id and public.invest_has_access());

drop policy if exists invest_chat_attach_read on storage.objects;
create policy invest_chat_attach_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.invest_has_access()
  );

drop policy if exists invest_chat_attach_write on storage.objects;
create policy invest_chat_attach_write on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.invest_has_access()
  );

drop policy if exists invest_chat_attach_update on storage.objects;
create policy invest_chat_attach_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.invest_has_access()
  );

drop policy if exists invest_chat_attach_delete on storage.objects;
create policy invest_chat_attach_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'invest-chat'
    and (storage.foldername(name))[1] = 'chat'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.invest_has_access()
  );

-- 3. internal self-grant on confirmed email only -----------------------------
create or replace function public.invest_grant_internal_access()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is not null and lower(new.email) like '%@dutiva.ca' then
    insert into public.invest_access (user_id, role, granted_by, note)
    values (
      new.id,
      case when lower(new.email) = 'martin.constantineau@dutiva.ca'
        then 'admin' else 'client' end,
      'system',
      case when lower(new.email) = 'martin.constantineau@dutiva.ca'
        then 'owner' else 'internal @dutiva.ca' end
    )
    on conflict (user_id) do update
      set role = excluded.role, note = excluded.note;
  end if;
  return new;
end;
$$;

drop trigger if exists invest_grant_internal_access on auth.users;
create trigger invest_grant_internal_access
  after insert or update of email_confirmed_at on auth.users
  for each row execute function public.invest_grant_internal_access();

delete from public.invest_access a
  using auth.users u
  where u.id = a.user_id
    and a.granted_by = 'system'
    and u.email_confirmed_at is null;

-- 4. usage RPCs are server-only ----------------------------------------------
revoke execute on function public.ai_claim_usage(uuid, text, int, int, int)
  from public, anon, authenticated;
revoke execute on function public.ai_finalize_usage(uuid)
  from public, anon, authenticated;

commit;
