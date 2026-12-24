set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"68686868-6868-4868-8868-686868686868"}', false);

select public.invest_row_sync_write(
  '88888888-0000-4000-8000-0000000000a1',
  'invest_watchlist',
  '78787878-7878-4878-8878-787878787878',
  'upsert',
  jsonb_build_object('asset_class', 'etf', 'symbol', 'XEQT.TO')
);
