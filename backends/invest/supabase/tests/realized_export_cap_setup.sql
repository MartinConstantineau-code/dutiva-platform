-- realized_export_cap_setup.sql — synthetic 100,000-fill boundary fixture
-- for the annual export cap and concurrent-snapshot regression. Rows are
-- cleaned by realized_export_cap_refusal.sql.

insert into auth.users (id, email, email_confirmed_at) values
  ('55555555-5555-4555-8555-555555555554', 'export-cap@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('55555555-5555-4555-8555-555555555554', 'client', 'test')
on conflict (user_id) do nothing;

delete from public.invest_order_fills
 where user_id = '55555555-5555-4555-8555-555555555554';

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555554',
  'sell',
  1,
  25,
  'USD',
  20,
  '2026-01-01T00:00:00Z'::timestamptz + g * interval '1 microsecond'
from generate_series(1, 100000) as g;
