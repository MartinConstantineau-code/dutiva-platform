-- 0012_write_guards — "the server writes verdicts" and "the ledger is the
-- audit trail" become database facts instead of conventions. Before this,
-- every personal table was `for all` to its owner, so a client could write
-- its own thesis/goal verdicts (logged by the 0009 trigger as genuine
-- sweep events), fills, cash events, balances, executed orders and run
-- rows, and could point a row at another holder's thread, message or
-- account by id.
--
-- Client callers are the PostgREST roles `authenticated` and `anon`; the
-- edge functions run as the service key's role and pass every guard.
--
-- 1. Ledger tables are read-only to clients.
-- 2. Verdict columns (status, eval_detail, last_evaluated_at) keep their
--    server-written values on client writes; a client may only reset a
--    verdict to 'unscanned' (what changed criteria do).
-- 3. Signals, orders and suggestions accept only the transitions the UI
--    performs; every other column keeps its stored value.
-- 4. Account cash moves only through invest_post_cash (0011).
-- 5. A row's parent (thread, message, account) must belong to the same
--    user — for every caller, server included.

begin;

create or replace function public.invest_is_client() returns boolean
language sql stable as $$
  select current_user in ('authenticated', 'anon');
$$;

-- 1. ledger tables -----------------------------------------------------------
revoke insert, update, delete on public.invest_order_fills from authenticated, anon;
revoke insert, update, delete on public.invest_cash_events from authenticated, anon;
revoke insert, update, delete on public.invest_bot_runs from authenticated, anon;
revoke insert on public.invest_signals from authenticated, anon;
revoke insert on public.agent_suggestions from authenticated, anon;

-- 2. verdicts ----------------------------------------------------------------
create or replace function public.invest_guard_verdict() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.status := 'unscanned';
    new.eval_detail := null;
    new.last_evaluated_at := null;
    return new;
  end if;
  new.eval_detail := old.eval_detail;
  if new.status is distinct from old.status and new.status <> 'unscanned' then
    new.status := old.status;
  end if;
  if new.status = 'unscanned' and old.status <> 'unscanned' then
    new.last_evaluated_at := null;
  else
    new.last_evaluated_at := old.last_evaluated_at;
  end if;
  return new;
end;
$$;

drop trigger if exists invest_theses_guard on public.invest_theses;
create trigger invest_theses_guard
  before insert or update on public.invest_theses
  for each row execute function public.invest_guard_verdict();

drop trigger if exists invest_goals_guard on public.invest_goals;
create trigger invest_goals_guard
  before insert or update on public.invest_goals
  for each row execute function public.invest_guard_verdict();

-- 3a. signals: triage only ---------------------------------------------------
create or replace function public.invest_guard_signal() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  return jsonb_populate_record(
    old,
    jsonb_build_object('status', new.status, 'dismissed_at', new.dismissed_at)
  );
end;
$$;

drop trigger if exists invest_signals_guard on public.invest_signals;
create trigger invest_signals_guard
  before update on public.invest_signals
  for each row execute function public.invest_guard_signal();

-- 3b. orders: clients file drafts and queue or cancel open ones ---------------
create or replace function public.invest_guard_order() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.status := 'draft';
    new.executed_price := null;
    new.executed_at := null;
    new.error := null;
    return new;
  end if;
  if old.status not in ('draft', 'queued') or new.status not in ('queued', 'cancelled') then
    raise exception 'order_not_open' using errcode = 'check_violation';
  end if;
  return jsonb_populate_record(old, jsonb_build_object('status', new.status));
end;
$$;

drop trigger if exists invest_orders_guard on public.invest_orders;
create trigger invest_orders_guard
  before insert or update on public.invest_orders
  for each row execute function public.invest_guard_order();

-- 3c. suggestions: dismiss and restore only -----------------------------------
create or replace function public.invest_guard_suggestion() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  if not (
    (old.status = 'pending' and new.status = 'dismissed')
    or (old.status = 'dismissed' and new.status = 'pending')
  ) then
    raise exception 'suggestion_transition' using errcode = 'check_violation';
  end if;
  return jsonb_populate_record(
    old,
    jsonb_build_object('status', new.status, 'resolved_at', new.resolved_at)
  );
end;
$$;

drop trigger if exists agent_suggestions_guard on public.agent_suggestions;
create trigger agent_suggestions_guard
  before update on public.agent_suggestions
  for each row execute function public.invest_guard_suggestion();

-- 4. account cash ------------------------------------------------------------
create or replace function public.invest_guard_account() returns trigger
language plpgsql as $$
begin
  if not public.invest_is_client() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.cash_balance := 0;
  else
    new.cash_balance := old.cash_balance;
  end if;
  return new;
end;
$$;

drop trigger if exists invest_accounts_guard on public.invest_accounts;
create trigger invest_accounts_guard
  before insert or update on public.invest_accounts
  for each row execute function public.invest_guard_account();

-- 5. parent ownership ----------------------------------------------------------
create or replace function public.invest_guard_parent() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  ok boolean := true;
begin
  if tg_table_name = 'invest_chat_messages' then
    ok := exists (select 1 from invest_chat_threads
                  where id = new.thread_id and user_id = new.user_id);
  elsif tg_table_name = 'invest_chat_attachments' then
    ok := new.message_id is null or exists (
      select 1 from invest_chat_messages
      where id = new.message_id and user_id = new.user_id);
  else
    ok := exists (select 1 from invest_accounts
                  where id = new.account_id and user_id = new.user_id);
  end if;
  if not ok then
    raise exception 'parent_not_owned' using errcode = 'foreign_key_violation';
  end if;
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'invest_chat_messages', 'invest_chat_attachments', 'invest_positions',
    'invest_orders', 'invest_cash_events', 'invest_recurring_contributions'
  ] loop
    execute format('drop trigger if exists %I on public.%I', t || '_parent', t);
    execute format(
      'create trigger %I before insert or update on public.%I '
      'for each row execute function public.invest_guard_parent()',
      t || '_parent', t);
  end loop;
end $$;

commit;
