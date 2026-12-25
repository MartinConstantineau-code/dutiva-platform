-- realized_export_cap_boundary.sql — exactly 100,000 matching fills remain
-- exportable at the established ceiling.

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555554","email":"export-cap@test.dev"}', false);

do $$
declare
  export json;
begin
  export := public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  );
  if json_array_length(export) <> 100000 then
    raise exception '100000-fill boundary exported % rows', json_array_length(export);
  end if;
end $$;
reset role;

select 'realized_export_cap_boundary passed' as result;
