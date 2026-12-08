-- 0026_cash_idempotency — a cash entry is applied once, however many times
-- it is sent.
--
-- The native apps record deposits and withdrawals offline and send them on
-- the next sync. A request can reach the server and post while its response
-- is lost (a dropped connection, a killed app); the device then retries.
-- Without a key, that retry posts the money twice — the same class of
-- defect 0011 fixed for recurring contributions.
--
-- The client generates a UUID per entry (op_id) and sends it with every
-- attempt. invest_post_cash_once posts under the account row lock, and a
-- second call with the same op_id returns the first call's balance_after
-- without moving money. The web app keeps calling record-cash without an
-- op_id and is unaffected.

begin;

alter table public.invest_cash_events
  add column if not exists op_id uuid;

-- One row per (holder, op): a key is scoped to its owner, so one holder's
-- key can never collide with, or reveal, another's.
create unique index if not exists invest_cash_events_op_id_key
  on public.invest_cash_events (user_id, op_id)
  where op_id is not null;

create or replace function public.invest_post_cash_once(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text,
  p_op uuid
) returns table (balance_after numeric, replayed boolean)
language plpgsql security definer set search_path = public as $$
declare
  v_balance numeric;
  v_currency text;
  v_prior numeric;
begin
  if p_op is null then
    raise exception 'invalid_op_id';
  end if;
  if p_kind not in ('deposit', 'withdrawal', 'dividend') then
    raise exception 'invalid_kind';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount_nonpositive';
  end if;

  -- Lock the account first: concurrent retries of one op serialize here,
  -- so the replay check below sees the first attempt's row.
  perform 1 from invest_accounts
    where id = p_account and user_id = p_user
    for update;
  if not found then
    raise exception 'account_not_found';
  end if;

  select e.balance_after into v_prior
    from invest_cash_events e
    where e.user_id = p_user and e.op_id = p_op;
  if found then
    return query select v_prior, true;
    return;
  end if;

  update invest_accounts
    set cash_balance = cash_balance
      + case when p_kind = 'withdrawal' then -p_amount else p_amount end
    where id = p_account and user_id = p_user
    returning cash_balance, base_currency into v_balance, v_currency;
  if v_balance < 0 then
    raise exception 'overdraft'; -- rolls the balance change back
  end if;
  insert into invest_cash_events
    (user_id, account_id, kind, amount, currency, note, balance_after, op_id)
    values (p_user, p_account, p_kind, p_amount, v_currency, p_note, v_balance, p_op);
  return query select v_balance, false;
end;
$$;

-- Like invest_post_cash: takes the user id as a parameter, so it is
-- callable only by the edge function's service role, never by clients.
revoke execute on function public.invest_post_cash_once(uuid, uuid, text, numeric, text, uuid)
  from public, anon, authenticated;

commit;
