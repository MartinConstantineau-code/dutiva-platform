set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"68686868-6868-4868-8868-686868686868"}', false);

select public.invest_row_sync_write(
  '88888888-0000-4000-8000-0000000000d2',
  'invest_watchlist',
  '79797979-7979-4979-8979-797979797979',
  'delete',
  '{}'::jsonb
);
