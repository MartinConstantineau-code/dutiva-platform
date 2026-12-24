set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"68686868-6868-4868-8868-686868686868"}', false);

insert into public.invest_watchlist (id, user_id, asset_class, symbol)
values (
  '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a',
  '68686868-6868-4868-8868-686868686868',
  'etf',
  'VFV.TO'
)
on conflict (id) do update set
  asset_class = excluded.asset_class,
  symbol = excluded.symbol;
