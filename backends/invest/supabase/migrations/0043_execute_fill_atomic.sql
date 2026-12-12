-- 0043_execute_fill_atomic — a fill's settlement is one database
-- transaction, and a cash idempotency key cannot be reused for a different
-- entry.
--
-- execute-order used to claim the order, post cash, insert the fill and
-- move the position as separate PostgREST writes. A failure after the cash
-- write left money moved with no fill or position. invest_execute_fill
-- locks the account and the order, re-checks the position state the edge
-- computed from, and writes all four rows in one function call: either the
-- whole settlement exists, or none of it does.
--
-- invest_post_cash_once now distinguishes a replay of the same entry from
-- reuse of the key for another entry. A matching op_id is a replay; a
-- different account, kind, amount or note is op_id_conflict instead of a
-- false success.

begin;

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
  v_prior record;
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

  select e.account_id, e.kind, e.amount, e.note, e.balance_after into v_prior
    from invest_cash_events e
    where e.user_id = p_user and e.op_id = p_op;
  if found then
    if v_prior.account_id is distinct from p_account
       or v_prior.kind is distinct from p_kind
       or v_prior.amount is distinct from p_amount
       or v_prior.note is distinct from p_note then
      raise exception 'op_id_conflict';
    end if;
    return query select v_prior.balance_after, true;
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

revoke execute on function public.invest_post_cash_once(uuid, uuid, text, numeric, text, uuid)
  from public, anon, authenticated;

-- The edge computes fill and settlement math in the one TypeScript decimal
-- path, then hands the computed rows here. This function owns ordering,
-- locking and atomicity; it does not reimplement the math. position inputs
-- are re-checked against the locked row before use, so a concurrent fill
-- or split cannot be overwritten.
create or replace function public.invest_execute_fill(
  p_user uuid,
  p_order uuid,
  p_quantity numeric,
  p_price numeric,
  p_filled_at timestamptz,
  p_cash_kind text,
  p_cash_amount numeric,
  p_position_id uuid,
  p_expected_position_quantity numeric,
  p_expected_position_avg_cost numeric,
  p_new_position_quantity numeric,
  p_new_position_avg_cost numeric,
  p_avg_cost_at_fill numeric,
  p_quote_currency text
) returns table (balance_after text)
language plpgsql security definer set search_path = public as $$
declare
  v_order public.invest_orders%rowtype;
  v_position public.invest_positions%rowtype;
  v_balance numeric;
  v_currency text;
begin
  if p_quantity is null or p_quantity <= 0
     or p_price is null or p_price <= 0
     or p_filled_at is null
     or p_cash_amount is null or p_cash_amount <= 0
     or p_avg_cost_at_fill is null
     or p_new_position_quantity is null
     or p_new_position_avg_cost is null then
    raise exception 'invalid_settlement';
  end if;
  if p_cash_kind not in ('deposit', 'withdrawal') then
    raise exception 'invalid_kind';
  end if;

  -- Read the order without a lock only to find its account. The account
  -- lock comes first for every fill on that account; the order is then
  -- locked and its status re-checked. This ordering avoids a deadlock
  -- between two fills on different orders sharing one account.
  select * into v_order
    from public.invest_orders o
   where o.id = p_order and o.user_id = p_user;
  if not found then
    raise exception 'order_not_found';
  end if;

  perform 1 from public.invest_accounts
   where id = v_order.account_id and user_id = p_user
   for update;
  if not found then
    raise exception 'account_not_found';
  end if;

  select * into v_order from public.invest_orders
   where id = p_order and user_id = p_user
   for update;
  if v_order.status not in ('draft', 'queued') then
    raise exception 'order_not_open';
  end if;

  if p_position_id is not null then
    select * into v_position from public.invest_positions
     where id = p_position_id and user_id = p_user
     for update;
    if not found
       or v_position.account_id <> v_order.account_id
       or v_position.asset_class <> v_order.asset_class
       or v_position.symbol <> v_order.symbol
       or v_position.quantity is distinct from p_expected_position_quantity
       or v_position.avg_cost is distinct from p_expected_position_avg_cost then
      raise exception 'concurrent_fill';
    end if;
  else
    select * into v_position from public.invest_positions
     where user_id = p_user
       and account_id = v_order.account_id
       and asset_class = v_order.asset_class
       and symbol = v_order.symbol
     for update;
    if found then
      -- The edge computed a first buy while this row appeared. Rejecting
      -- keeps the retry able to recompute cost from the row that won.
      raise exception 'concurrent_fill';
    end if;
    if v_order.side <> 'buy' or p_quote_currency is null or btrim(p_quote_currency) = '' then
      raise exception 'invalid_settlement';
    end if;
  end if;

  -- Positions are fold-forward state, not a rebuildable series here. A
  -- backdated import may append behind the existing rows for its symbol,
  -- but it may not insert before them: average cost and remaining quantity
  -- would be computed as if the later fills had not happened.
  if exists (
    select 1 from public.invest_order_fills f
     where f.user_id = p_user
       and f.account_id = v_order.account_id
       and f.asset_class = v_order.asset_class
       and f.symbol = v_order.symbol
       and f.filled_at > p_filled_at
  ) then
    raise exception 'backdated_before_ledger';
  end if;

  update public.invest_orders
     set status = 'executed',
         executed_price = p_price,
         executed_at = p_filled_at,
         error = null
   where id = v_order.id;

  update public.invest_accounts
     set cash_balance = cash_balance
       + case when p_cash_kind = 'withdrawal' then -p_cash_amount else p_cash_amount end
   where id = v_order.account_id and user_id = p_user
   returning cash_balance, base_currency into v_balance, v_currency;
  if v_balance < 0 then
    raise exception 'overdraft';
  end if;

  insert into public.invest_cash_events
    (user_id, account_id, kind, amount, currency, note, balance_after)
  values
    (p_user, v_order.account_id, p_cash_kind, p_cash_amount, v_currency,
     'fill:' || v_order.id::text, v_balance);

  insert into public.invest_order_fills
    (order_id, user_id, account_id, asset_class, symbol, side, quantity, price,
     avg_cost_at_fill, filled_at)
  values
    (v_order.id, p_user, v_order.account_id, v_order.asset_class, v_order.symbol,
     v_order.side, p_quantity, p_price, p_avg_cost_at_fill, p_filled_at);

  if p_position_id is not null then
    update public.invest_positions
       set quantity = p_new_position_quantity,
           avg_cost = p_new_position_avg_cost
     where id = v_position.id;
  else
    insert into public.invest_positions
      (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
    values
      (p_user, v_order.account_id, v_order.asset_class, v_order.symbol,
       p_new_position_quantity, p_new_position_avg_cost, p_quote_currency);
  end if;

  return query select v_balance::text;
end;
$$;

revoke execute on function public.invest_execute_fill(
  uuid, uuid, numeric, numeric, timestamptz, text, numeric, uuid, numeric, numeric,
  numeric, numeric, numeric, text
) from public, anon, authenticated;

commit;
