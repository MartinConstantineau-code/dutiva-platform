-- PostgREST's max-rows cap applies to a set-returning RPC even when the
-- caller does not ask for paging. That made the annual export silently stop
-- at the server page size. Return one JSON scalar instead: all rows still
-- come from one consistent SQL statement, while the HTTP response is one
-- JSON array with no row cap. Numerics and timestamps remain exact text.
begin;

drop function if exists public.invest_realized_fills_export(timestamptz, timestamptz);

create function public.invest_realized_fills_export(
  p_start timestamptz,
  p_end timestamptz
) returns json
language sql
stable
security invoker
set search_path = public
as $$
  select coalesce(json_agg(json_build_object(
    'id', f.id,
    'order_id', f.order_id,
    'account_id', f.account_id,
    'asset_class', f.asset_class,
    'symbol', f.symbol,
    'side', f.side,
    'quantity', f.quantity::text,
    'price', f.price::text,
    'avg_cost_at_fill', f.avg_cost_at_fill::text,
    'filled_at', to_char(f.filled_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
  ) order by f.filled_at, f.id), '[]'::json)
  from public.invest_order_fills f
  where f.side = 'sell'
    and f.avg_cost_at_fill is not null
    and f.filled_at >= p_start
    and f.filled_at < p_end
$$;

revoke execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  from public, anon, authenticated;
grant execute on function public.invest_realized_fills_export(timestamptz, timestamptz)
  to authenticated;

comment on function public.invest_realized_fills_export(timestamptz, timestamptz) is
  'Member-scoped snapshot-consistent annual realized-fill export as one JSON array; numerics and timestamp as text.';

commit;
