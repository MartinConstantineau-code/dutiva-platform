-- The client already refuses an unbounded annual export after 100,000 fills,
-- but enforcement only after the server had built and sent the whole JSON
-- answer did not bound database or PostgREST memory. Enforce the same ceiling
-- in the member-scoped RPC before materializing the export. The counting pass
-- stops at 100,001 rows; the stable function's calling-query snapshot keeps it
-- consistent with the export pass.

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
  'Member-scoped snapshot-consistent annual realized-fill export as one JSON array, capped at 100000 fills; numerics and timestamp as text.';
