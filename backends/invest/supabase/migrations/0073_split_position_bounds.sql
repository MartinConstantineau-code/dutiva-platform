-- 0070 — position rows and split execution repeat the fixed-decimal ledger
-- boundary inside PostgreSQL. A split is no longer a read/compute/direct
-- table update outside the database: the RPC locks the account and position,
-- validates the ratio, computes exact scale-28 multiplication/division with
-- integer-scaled arithmetic, writes the operation key, and returns the same
-- receipt to an exact retry. Direct position writes remain service-owned,
-- but they can no longer store negative, NaN, infinite or over-precision
-- quantity/cost numerics that the client fixed-decimal representation cannot
-- carry.

create or replace function public.invest_nonnegative_fixed_decimal_valid(p_amount numeric)
returns boolean
language sql immutable set search_path = public as $$
  select case
    when p_amount is null then false
    when not (p_amount < 'Infinity'::numeric) then false
    when p_amount < 0 then false
    else scale(p_amount) <= 28
  end;
$$;

create or replace function public.invest_member_positive_decimal_valid(p_amount numeric)
returns boolean
language sql immutable set search_path = public as $$
  select case
    when p_amount is null then false
    when not (p_amount < 'Infinity'::numeric) then false
    when p_amount <= 0 or p_amount > 1000000000000 then false
    else scale(p_amount) <= 28
  end;
$$;

create or replace function public.invest_fixed_decimal_text(p_amount numeric)
returns text
language sql immutable set search_path = public as $$
  select case
    when p_amount is null then null
    when position('.' in p_amount::text) = 0 then p_amount::text
    else rtrim(rtrim(p_amount::text, '0'), '.')
  end;
$$;

create or replace function public.invest_apply_split(
  p_user uuid,
  p_account uuid,
  p_asset_class text,
  p_symbol text,
  p_ratio numeric,
  p_op uuid
) returns table (split_quantity text, split_avg_cost text, replayed boolean)
language plpgsql security definer set search_path = public as $$
declare
  v_position public.invest_positions%rowtype;
  v_matches integer;
  v_scale numeric := 10000000000000000000000000000::numeric;
  v_scale_unit numeric := 0.0000000000000000000000000001::numeric;
  v_quantity_scaled numeric;
  v_cost_scaled numeric;
  v_ratio_scaled numeric;
  v_new_quantity numeric;
  v_new_avg_cost numeric;
begin
  if not public.invest_member_positive_decimal_valid(p_ratio) then
    raise exception 'invalid_ratio';
  end if;
  if p_op is null then
    raise exception 'invalid_op_id';
  end if;
  if p_symbol is null or btrim(p_symbol) = '' then
    raise exception 'invalid_symbol';
  end if;

  -- Fill settlement already takes the account lock before moving a position.
  -- Taking the same lock here serializes splits with fills and other splits
  -- for the account, so the single-row decision and the row lock below cannot
  -- race a server-owned insert.
  perform 1 from public.invest_accounts a
   where a.id = p_account and a.user_id = p_user
   for update;
  if not found then
    raise exception 'account_not_found';
  end if;

  select count(*) into v_matches
    from public.invest_positions p
   where p.user_id = p_user
     and p.account_id = p_account
     and p.symbol = p_symbol
     and (p_asset_class is null or p.asset_class = p_asset_class);
  -- The current public core names only account and symbol. If that identity
  -- is ambiguous across asset classes the operation must fail closed rather
  -- than split whichever row the planner happens to read first.
  if v_matches <> 1 then
    raise exception 'position_not_found';
  end if;

  select p.* into v_position
    from public.invest_positions p
   where p.user_id = p_user
     and p.account_id = p_account
     and p.symbol = p_symbol
     and (p_asset_class is null or p.asset_class = p_asset_class)
   for update;

  if v_position.last_split_op_id = p_op then
    return query select
      public.invest_fixed_decimal_text(v_position.quantity),
      public.invest_fixed_decimal_text(v_position.avg_cost),
      true;
    return;
  end if;

  -- PostgreSQL numeric division chooses a display scale rather than the
  -- client contract's exact 28 places. The values are therefore converted
  -- to integer scaled numerics, rounded half away from zero with exact
  -- integer div/mod arithmetic, and converted back through multiplication
  -- by the exact scale unit. This matches fx.ts decMul/decDiv exactly:
  --   quantity' = round28(quantity * ratio)
  --   avg_cost'  = round28(avg_cost / ratio)
  v_quantity_scaled := v_position.quantity * v_scale;
  v_cost_scaled := v_position.avg_cost * v_scale;
  v_ratio_scaled := p_ratio * v_scale;
  v_new_quantity :=
    div(2 * v_quantity_scaled * v_ratio_scaled + v_scale, 2 * v_scale) * v_scale_unit;
  v_new_avg_cost :=
    div(2 * v_cost_scaled * v_scale + v_ratio_scaled, 2 * v_ratio_scaled) * v_scale_unit;

  if not public.invest_nonnegative_fixed_decimal_valid(v_new_quantity)
     or not public.invest_nonnegative_fixed_decimal_valid(v_new_avg_cost) then
    raise exception 'invalid_settlement';
  end if;

  update public.invest_positions p
     set quantity = v_new_quantity,
         avg_cost = v_new_avg_cost,
         last_split_op_id = p_op
   where p.id = v_position.id;

  return query select
    public.invest_fixed_decimal_text(v_new_quantity),
    public.invest_fixed_decimal_text(v_new_avg_cost),
    false;
end;
$$;

-- Trailing zeros past the fixed representation are representation-only in
-- rows that already equal their scale-28 value. Canonicalize only those
-- rows. A negative, NaN, infinite or nonzero-over-precision row is not
-- repaired by invention: validating the constraints below fails the
-- migration closed.
update public.invest_positions
   set quantity = trunc(quantity, 28)
 where quantity >= 0
   and quantity < 'Infinity'::numeric
   and scale(quantity) > 28
   and quantity = trunc(quantity, 28);
update public.invest_positions
   set avg_cost = trunc(avg_cost, 28)
 where avg_cost >= 0
   and avg_cost < 'Infinity'::numeric
   and scale(avg_cost) > 28
   and avg_cost = trunc(avg_cost, 28);

alter table public.invest_positions
  drop constraint if exists invest_positions_quantity_fixed_bounds;
alter table public.invest_positions
  add constraint invest_positions_quantity_fixed_bounds
  check (public.invest_nonnegative_fixed_decimal_valid(quantity));
alter table public.invest_positions
  drop constraint if exists invest_positions_avg_cost_fixed_bounds;
alter table public.invest_positions
  add constraint invest_positions_avg_cost_fixed_bounds
  check (public.invest_nonnegative_fixed_decimal_valid(avg_cost));

-- The helpers remain executable by client roles because PostgreSQL evaluates
-- table constraints as the writing role. They return only boolean/text facts
-- about their inputs and read no tables. The split RPC itself is service-only.
revoke execute on function public.invest_apply_split(uuid, uuid, text, text, numeric, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.invest_apply_split(uuid, uuid, text, text, numeric, uuid)
  to service_role;
