-- realized_export_cap_refusal.sql — after the concurrent writer commits,
-- the 100,001st matching fill is refused inside the database. This file also
-- removes the synthetic boundary fixture.

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555554","email":"export-cap@test.dev"}', false);

do $$
declare
  denied boolean := false;
begin
  begin
    perform public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
  exception when others then
    denied := sqlerrm = 'realized_export_too_large';
  end;
  if not denied then
    raise exception '100001-fill export was not refused as realized_export_too_large';
  end if;
end $$;
reset role;

delete from public.invest_order_fills
 where user_id = '55555555-5555-4555-8555-555555555554';

select 'realized_export_cap_refusal passed' as result;
