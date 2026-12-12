-- 0048_order_dedupe — one open draft per server dedupe key. Sweeps already
-- carry stable keys; accepting an order suggestion now carries one too, so a
-- retry or double tap cannot file the same trade twice and leave both drafts
-- available for execution.
begin;

create unique index if not exists invest_orders_user_dedupe_idx
  on public.invest_orders (user_id, dedupe_key)
  where dedupe_key is not null and status in ('draft', 'queued');

commit;
