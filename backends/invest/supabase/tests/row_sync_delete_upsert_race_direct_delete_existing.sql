set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"68686868-6868-4868-8868-686868686868"}', false);

delete from public.invest_watchlist
where id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a'
  and user_id = '68686868-6868-4868-8868-686868686868';
