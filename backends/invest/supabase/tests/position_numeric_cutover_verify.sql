do $$
declare
  q numeric;
  c numeric;
  qvalidated boolean;
  cvalidated boolean;
begin
  select quantity, avg_cost into q, c
    from public.invest_positions
   where user_id = '18181818-1818-4818-8818-181818181818'
     and symbol = 'POSCUT.TO';
  if q <> 1 or scale(q) > 28 or c <> 25.5 or scale(c) > 28 then
    raise exception 'position cutover canonicalization failed: quantity=% scale=% avg_cost=% scale=%',
      q, scale(q), c, scale(c);
  end if;
  select convalidated into qvalidated from pg_constraint
   where conrelid = 'public.invest_positions'::regclass
     and conname = 'invest_positions_quantity_fixed_bounds';
  select convalidated into cvalidated from pg_constraint
   where conrelid = 'public.invest_positions'::regclass
     and conname = 'invest_positions_avg_cost_fixed_bounds';
  if qvalidated is not true or cvalidated is not true then
    raise exception 'position fixed-decimal constraints are not validated';
  end if;
end $$;
