-- 0067 — every new order fill preserves the quote currency it was executed
-- in, and the realized export carries that fact. The execution RPC already
-- received p_quote_currency but discarded it, leaving price and cost-basis
-- numerics unlabeled. Existing rows stay null: their execution-time currency
-- was never stored, and no trustworthy automatic backfill is invented here.

alter table public.invest_order_fills
  add column currency text;

alter table public.invest_order_fills
  add constraint invest_order_fills_currency_nonempty
  check (currency is null or btrim(currency) <> '');

comment on column public.invest_order_fills.currency is
  'Execution-time quote currency for price and avg_cost_at_fill. Null only for rows written before migration 0067; never infer it silently.';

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

create or replace function public.invest_realized_fills_export(
  p_start timestamptz,
  p_end timestamptz
) returns json
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_too_large boolean;
  v_export json;
begin
  select count(*) > 100000
    into v_too_large
    from (
      select 1
        from public.invest_order_fills f
       where f.side = 'sell'
         and f.avg_cost_at_fill is not null
         and f.filled_at >= p_start
         and f.filled_at < p_end
       limit 100001
    ) bounded;

  if v_too_large then
    raise exception 'realized_export_too_large' using errcode = 'P0001';
  end if;

  select coalesce(json_agg(json_build_object(
    'id', f.id,
    'order_id', f.order_id,
    'account_id', f.account_id,
    'asset_class', f.asset_class,
    'symbol', f.symbol,
    'side', f.side,
    'quantity', f.quantity::text,
    'price', f.price::text,
    'currency', f.currency,
    'avg_cost_at_fill', f.avg_cost_at_fill::text,
    'filled_at', to_char(f.filled_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
  ) order by f.filled_at, f.id), '[]'::json)
    into v_export
    from public.invest_order_fills f
   where f.side = 'sell'
     and f.avg_cost_at_fill is not null
     and f.filled_at >= p_start
     and f.filled_at < p_end;

  return v_export;
end $$;

revoke execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  to authenticated;

comment on function public.invest_realized_fills_export(timestamptz, timestamptz) is
  'Member-scoped snapshot-consistent annual realized-fill export as one JSON array, capped at 100000 fills; numerics and timestamp as text, with the fill currency key present even when a pre-0067 row has null.';
