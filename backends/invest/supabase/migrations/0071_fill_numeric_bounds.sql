-- 0068 — settlement repeats the member numeric boundary inside the atomic
-- database transaction. The core accepts quantities, prices and ratios only
-- through 1e12 and the shared fixed representation carries at most 28
-- fractional digits. Before this migration the edge could turn an
-- over-precision input into a 500, while both edge and PostgreSQL accepted
-- over-boundary values that no client core may send and the encrypted local
-- cache cannot necessarily represent. Edge validation is user experience;
-- this is the ledger boundary.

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
  -- The device/core accepts fill quantities and prices at most 1e12, and
  -- fixed decimal text carries at most 28 fractional digits even when the
  -- excess fractional text ends in zeros. Repeat the input magnitude and
  -- precision rules here; derived settlement totals may be larger than one
  -- input but must still be nonnegative finite exact fixed-precision
  -- numerics. The edge is not the trust boundary, and PostgreSQL numeric
  -- would otherwise accept values the encrypted client cache cannot
  -- represent.
  if p_quantity is null or p_quantity <= 0 or p_quantity > 1000000000000
     or scale(p_quantity) > 28
     or not (p_quantity < 'Infinity'::numeric) then
    raise exception 'invalid_quantity';
  end if;
  if p_price is null or p_price <= 0 or p_price > 1000000000000
     or scale(p_price) > 28
     or not (p_price < 'Infinity'::numeric) then
    raise exception 'invalid_price';
  end if;
  if p_filled_at is null
     or p_cash_amount is null or p_cash_amount <= 0
     or scale(p_cash_amount) > 28
     or not (p_cash_amount < 'Infinity'::numeric)
     or p_avg_cost_at_fill is null or p_avg_cost_at_fill < 0
     or scale(p_avg_cost_at_fill) > 28
     or not (p_avg_cost_at_fill < 'Infinity'::numeric)
     or p_new_position_quantity is null or p_new_position_quantity < 0
     or scale(p_new_position_quantity) > 28
     or not (p_new_position_quantity < 'Infinity'::numeric)
     or p_new_position_avg_cost is null or p_new_position_avg_cost < 0
     or scale(p_new_position_avg_cost) > 28
     or not (p_new_position_avg_cost < 'Infinity'::numeric)
     or (p_expected_position_quantity is not null and
       (p_expected_position_quantity < 0 or
        scale(p_expected_position_quantity) > 28 or
        not (p_expected_position_quantity < 'Infinity'::numeric)))
     or (p_expected_position_avg_cost is not null and
       (p_expected_position_avg_cost < 0 or
        scale(p_expected_position_avg_cost) > 28 or
        not (p_expected_position_avg_cost < 'Infinity'::numeric))) then
    raise exception 'invalid_settlement';
  end if;
  if p_cash_kind not in ('deposit', 'withdrawal') then
    raise exception 'invalid_kind';
  end if;
  if p_quote_currency is null or btrim(p_quote_currency) = '' then
    raise exception 'invalid_settlement';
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
    if v_position.currency <> p_quote_currency then
      raise exception 'fill_currency_mismatch';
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
    if v_order.side <> 'buy' then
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
     currency, avg_cost_at_fill, filled_at)
  values
    (v_order.id, p_user, v_order.account_id, v_order.asset_class, v_order.symbol,
     v_order.side, p_quantity, p_price, p_quote_currency, p_avg_cost_at_fill,
     p_filled_at);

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
