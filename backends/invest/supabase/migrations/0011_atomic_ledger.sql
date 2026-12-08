-- 0011_atomic_ledger — cash moves in one statement. The edge functions read
-- cash_balance, computed the new balance in TypeScript, then wrote the event
-- and the balance as two unchecked writes: two recurring contributions on
-- one account in the same sweep lost a deposit (both started from the same
-- stale balance), a failed next_run_on update re-posted the deposit next
-- sweep, and a concurrent manual entry could clobber either.
--
-- invest_post_cash    — balance delta + ledger row, atomic; overdraft and
--                       ownership checked under the row lock.
-- invest_post_recurring — posts a due contribution and advances it, once:
--                       the caller passes the next_run_on it saw, and a
--                       concurrent or repeated run finds it already moved.
--
-- Both take the user id as a parameter, so neither is callable by clients.

begin;

create or replace function public.invest_post_cash(
  p_user uuid,
  p_account uuid,
  p_kind text,
  p_amount numeric,
  p_note text
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_balance numeric;
  v_currency text;
begin
  if p_kind not in ('deposit', 'withdrawal', 'dividend') then
    raise exception 'invalid_kind';
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount_nonpositive';
  end if;
  update invest_accounts
    set cash_balance = cash_balance
      + case when p_kind = 'withdrawal' then -p_amount else p_amount end
    where id = p_account and user_id = p_user
    returning cash_balance, base_currency into v_balance, v_currency;
  if not found then
    raise exception 'account_not_found';
  end if;
  if v_balance < 0 then
    raise exception 'overdraft'; -- rolls the balance change back
  end if;
  insert into invest_cash_events
    (user_id, account_id, kind, amount, currency, note, balance_after)
    values (p_user, p_account, p_kind, p_amount, v_currency, p_note, v_balance);
  return v_balance;
end;
$$;

create or replace function public.invest_post_recurring(
  p_id uuid,
  p_seen_run_on date,
  p_next_run_on date
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  r invest_recurring_contributions%rowtype;
  v_balance numeric;
begin
  select * into r from invest_recurring_contributions
    where id = p_id and enabled
    for update;
  if not found or r.next_run_on <> p_seen_run_on then
    return null; -- disabled, deleted, or already posted by another run
  end if;
  v_balance := invest_post_cash(
    r.user_id, r.account_id, 'deposit', r.amount, 'recurring:' || r.id
  );
  update invest_recurring_contributions
    set next_run_on = p_next_run_on
    where id = p_id;
  return v_balance;
end;
$$;

revoke execute on function public.invest_post_cash(uuid, uuid, text, numeric, text)
  from public, anon, authenticated;
revoke execute on function public.invest_post_recurring(uuid, date, date)
  from public, anon, authenticated;

commit;
