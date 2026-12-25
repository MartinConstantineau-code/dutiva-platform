set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"68686868-6868-4868-8868-686868686868"}', false);

insert into public.invest_watchlist (id, user_id, asset_class, symbol)
values (
  '79797979-7979-4979-8979-797979797979',
  '68686868-6868-4868-8868-686868686868',
  'etf',
  'XEQT.TO'
);
