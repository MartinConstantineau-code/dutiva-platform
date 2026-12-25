-- This call queues behind the uncommitted withdraw, then must observe that
-- there is no longer a waiting stress edit instead of confirming it.
do $$
declare msg text;
begin
  begin
    perform public.invest_charter_confirm_commit(
      '20202020-0000-4000-8000-000000000001',
      '20202020-0000-4000-8000-0000000000d2',
      '20202020-0000-4000-8000-0000000000a1'
    );
    raise notice 'ok';
  exception when others then
    get stacked diagnostics msg = message_text;
    raise notice '%', msg;
  end;
end $$;
