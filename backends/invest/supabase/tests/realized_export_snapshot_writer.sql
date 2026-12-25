-- realized_export_snapshot_writer.sql — the concurrent write committed only
-- after the snapshot export is active in another database session.

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
) values (
  '55555555-5555-4555-8555-555555555554',
  'sell',
  1,
  25,
  'USD',
  20,
  '2026-12-31T23:59:59Z'
);
