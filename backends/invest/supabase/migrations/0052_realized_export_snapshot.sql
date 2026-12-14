-- Annual realized-gain exports are one database statement. Keyset paging
-- through independent PostgREST reads can skip or duplicate rows when fills
-- are written concurrently; this security-invoker RPC keeps RLS in force
-- while giving the export one consistent query snapshot. Numerics and the
-- timestamp cross the client boundary as text.
begin;

create or replace function public.invest_realized_fills_export(
  p_start timestamptz,
  p_end timestamptz
) returns table (
  id uuid,
  order_id uuid,
  account_id uuid,
  asset_class text,
  symbol text,
  side text,
  quantity text,
  price text,
  avg_cost_at_fill text,
  filled_at text
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    f.id,
    f.order_id,
    f.account_id,
    f.asset_class,
    f.symbol,
    f.side,
    f.quantity::text,
    f.price::text,
    f.avg_cost_at_fill::text,
    to_char(f.filled_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
  from public.invest_order_fills f
  where f.side = 'sell'
    and f.avg_cost_at_fill is not null
    and f.filled_at >= p_start
    and f.filled_at < p_end
  order by f.filled_at, f.id
$$;

revoke execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  to authenticated;

comment on function public.invest_realized_fills_export(timestamptz, timestamptz) is
  'Member-scoped snapshot-consistent annual realized-fill export; numerics and timestamp as text.';

commit;
