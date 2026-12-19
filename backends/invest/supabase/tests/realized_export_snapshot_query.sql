-- realized_export_snapshot_query.sql — one long-running boundary export,
-- started by the Node race harness before a concurrent writer commits. Its
-- only stdout row is the exported row count.

set role authenticated;
select json_array_length(public.invest_realized_fills_export(
  '2026-01-01T00:00:00Z'::timestamptz,
  '2027-01-01T00:00:00Z'::timestamptz
))
from (
  select set_config('request.jwt.claims',
    '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555554","email":"export-cap@test.dev"}', false)
) claims;
reset role;
