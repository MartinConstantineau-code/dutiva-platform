-- realized_export_cap_test.sql — the annual export RPC enforces its 100,000
-- fill ceiling inside the database, exactly at the boundary, before building
-- an unbounded JSON answer. Synthetic rows only.

insert into auth.users (id, email, email_confirmed_at) values
  ('55555555-5555-4555-8555-555555555554', 'export-cap@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('55555555-5555-4555-8555-555555555554', 'client', 'test')
on conflict (user_id) do nothing;

delete from public.invest_order_fills
 where user_id = '55555555-5555-4555-8555-555555555554';

insert into public.invest_order_fills (
  user_id, side, quantity, price, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555554',
  'sell',
  1,
  25,
  20,
  '2026-01-01T00:00:00Z'::timestamptz + g * interval '1 microsecond'
from generate_series(1, 100000) as g;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555554","email":"export-cap@test.dev"}', false);

do $$
declare
  export json;
begin
  export := public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  );
  if json_array_length(export) <> 100000 then
    raise exception '100000-fill boundary exported % rows', json_array_length(export);
  end if;
end $$;
reset role;

insert into public.invest_order_fills (
  user_id, side, quantity, price, avg_cost_at_fill, filled_at
) values (
  '55555555-5555-4555-8555-555555555554',
  'sell',
  1,
  25,
  20,
  '2026-12-31T23:59:59Z'
);

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555554","email":"export-cap@test.dev"}', false);

do $$
declare
  denied boolean := false;
begin
  begin
    perform public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
  exception when others then
    denied := sqlerrm = 'realized_export_too_large';
  end;
  if not denied then
    raise exception '100001-fill export was not refused as realized_export_too_large';
  end if;
end $$;
reset role;

delete from public.invest_order_fills
 where user_id = '55555555-5555-4555-8555-555555555554';

select 'realized_export_cap_test passed' as result;
