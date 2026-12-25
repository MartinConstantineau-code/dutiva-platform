-- realized_export_test.sql — the annual export RPC is member-scoped,
-- exact at the client boundary, complete beyond a server page as one JSON
-- array, and not callable with only the anon key. Run after every migration.
--
-- Fixtures are synthetic and use fixed UUIDs.

insert into auth.users (id, email, email_confirmed_at) values
  ('55555555-5555-4555-8555-555555555551', 'export-member@test.dev', now()),
  ('55555555-5555-4555-8555-555555555552', 'export-other@test.dev', now()),
  ('55555555-5555-4555-8555-555555555553', 'export-stranger@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('55555555-5555-4555-8555-555555555551', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555552', 'client', 'test')
on conflict (user_id) do nothing;

-- More rows than a configured PostgREST max-rows page. The id, order and
-- account are generated UUID/null values exactly as production rows may be
-- after an order is deleted; the export contract does not depend on them.
insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555551',
  'sell',
  1.5,
  25.125,
  'USD',
  20.00,
  '2026-01-01T00:00:00Z'::timestamptz + (g || ' minutes')::interval
from generate_series(1, 2001) as g
on conflict do nothing;

insert into auth.users (id, email, email_confirmed_at) values
  ('55555555-5555-4555-8555-555555555561', 'export-matrix-zero@test.dev', now()),
  ('55555555-5555-4555-8555-555555555562', 'export-matrix-one@test.dev', now()),
  ('55555555-5555-4555-8555-555555555563', 'export-matrix-five-hundred@test.dev', now()),
  ('55555555-5555-4555-8555-555555555564', 'export-matrix-thousand@test.dev', now()),
  ('55555555-5555-4555-8555-555555555565', 'export-legacy-null-currency@test.dev', now()),
  ('55555555-5555-4555-8555-555555555566', 'export-rpc-currency@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('55555555-5555-4555-8555-555555555561', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555562', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555563', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555564', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555565', 'client', 'test'),
       ('55555555-5555-4555-8555-555555555566', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
) values
  ('55555555-5555-4555-8555-555555555562', 'sell', 1, 25, 'CAD', 20, '2026-03-01T00:00:00Z');

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555563',
  'sell',
  1,
  25,
  'CAD',
  20,
  '2026-01-01T00:00:00Z'::timestamptz + g * interval '1 microsecond'
from generate_series(1, 500) as g;

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555564',
  'sell',
  1,
  25,
  'CAD',
  20,
  '2026-01-01T00:00:00Z'::timestamptz + g * interval '1 microsecond'
from generate_series(1, 1000) as g;

-- A pre-0067-shaped row keeps unknown currency unknown. The export must
-- carry the key explicitly as null rather than inventing a label or omitting
-- the fact.
insert into public.invest_order_fills (
  user_id, side, quantity, price, avg_cost_at_fill, filled_at
) values
  ('55555555-5555-4555-8555-555555555565', 'sell', 1, 25, 20, '2026-03-01T00:00:00Z');

-- A fill written by the atomic settlement RPC must be the same currency fact
-- the member export returns. This joins the write and read contracts rather
-- than proving them only against separate direct-insert fixtures.
insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-5555-4555-8555-555555555566',
        '55555555-5555-4555-8555-555555555566', 'RPC export', 'paper', 'CAD', 0);

insert into public.invest_positions (id, user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
values ('dddddddd-5555-4555-8555-555555555566',
        '55555555-5555-4555-8555-555555555566',
        'aaaaaaaa-5555-4555-8555-555555555566', 'etf', 'RPCX.TO', 2, 20, 'USD');

insert into public.invest_orders (id, user_id, account_id, asset_class, symbol, side, quantity, mode, status)
values ('cccccccc-5555-4555-8555-555555555566',
        '55555555-5555-4555-8555-555555555566',
        'aaaaaaaa-5555-4555-8555-555555555566', 'etf', 'RPCX.TO', 'sell', 1, 'paper', 'draft');

set role service_role;
do $$
begin
  perform * from public.invest_execute_fill(
    '55555555-5555-4555-8555-555555555566',
    'cccccccc-5555-4555-8555-555555555566',
    1, 25, '2026-04-01T00:00:00Z',
    'deposit', 25,
    'dddddddd-5555-4555-8555-555555555566', 2, 20,
    1, 20, 20, 'USD');
end $$;
reset role;

insert into public.invest_order_fills (
  user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at
) values
  -- A buy is not a realized sale even when it carries a basis.
  ('55555555-5555-4555-8555-555555555551', 'buy', 2, 30, 'USD', 20, '2026-02-01T00:00:00Z'),
  -- Outside the requested year.
  ('55555555-5555-4555-8555-555555555551', 'sell', 2, 30, 'USD', 20, '2025-12-31T23:59:59Z'),
  -- Included exactly at the inclusive lower bound.
  ('55555555-5555-4555-8555-555555555551', 'sell', 1.5, 25.125, 'USD', 20.00, '2026-01-01T00:00:00Z'),
  -- Excluded exactly at the exclusive upper bound.
  ('55555555-5555-4555-8555-555555555551', 'sell', 2, 30, 'USD', 20, '2027-01-01T00:00:00Z'),
  -- Another member's row must never be returned.
  ('55555555-5555-4555-8555-555555555552', 'sell', 9, 30, 'USD', 20, '2026-02-01T00:00:00Z')
on conflict do nothing;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555551","email":"export-member@test.dev"}', false);

do $$
declare
  export json;
  n integer;
  first_row json;
  ordered boolean;
begin
  export := public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  );
  if json_typeof(export) <> 'array' then
    raise exception 'realized export is not one JSON array: %', json_typeof(export);
  end if;

  n := json_array_length(export);
  if n <> 2002 then
    raise exception 'realized export expected 2002 member rows, got %', n;
  end if;

  select value into first_row
    from json_array_elements(export)
    order by value->>'filled_at', value->>'id'
    limit 1;
  if first_row->>'quantity' is distinct from '1.5'
     or first_row->>'price' is distinct from '25.125'
     or first_row->>'currency' is distinct from 'USD'
     or first_row->>'avg_cost_at_fill' is distinct from '20.00' then
    raise exception 'realized export did not preserve exact decimal text and currency: %', first_row;
  end if;
  if first_row->>'filled_at' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6}Z$' then
    raise exception 'realized export timestamp is not RFC 3339 UTC text: %', first_row->>'filled_at';
  end if;

  if (select count(*) from json_array_elements(export)
      where value->>'filled_at' = '2026-01-01T00:00:00.000000Z') <> 1 then
    raise exception 'inclusive lower year boundary was not exported exactly once';
  end if;
  if (select count(*) from json_array_elements(export)
      where value->>'filled_at' = '2027-01-01T00:00:00.000000Z') <> 0 then
    raise exception 'exclusive upper year boundary leaked into the export';
  end if;

  select count(*) = 0 into ordered
    from (
      select row_number() over () as seen,
             row_number() over (order by value->>'filled_at', value->>'id') as expected
        from json_array_elements(export)
    ) x
    where seen <> expected;
  if not ordered then
    raise exception 'realized export rows are not ordered by filled_at,id';
  end if;
end $$;

-- A signed-in account without access can execute the function shape but
-- RLS returns no rows.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555553","email":"export-stranger@test.dev"}', false);
do $$
declare n integer;
begin
  n := json_array_length(public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  ));
  if n <> 0 then
    raise exception 'ungranted account received % export rows', n;
  end if;
end $$;

-- A granted account whose access is withdrawn reaches no rows on the very
-- next call.
reset role;
delete from public.invest_access
 where user_id = '55555555-5555-4555-8555-555555555551';
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555551","email":"export-member@test.dev"}', false);
do $$
declare n integer;
begin
  n := json_array_length(public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  ));
  if n <> 0 then
    raise exception 'withdrawn access received % export rows', n;
  end if;
end $$;
reset role;

-- The public key alone cannot execute the RPC at all.
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare denied boolean := false;
begin
  begin
    perform public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'anon caller was not denied the realized export RPC';
  end if;
end $$;
reset role;

-- The acceptance boundary is exact at empty, one and the historical page-size
-- neighbourhoods, not merely beyond 2,001 rows. Zero fills is still one valid
-- empty JSON array, not null or an error.
set role authenticated;
do $$
declare
  member uuid;
  expected integer;
  actual integer;
begin
  for member, expected in
    select * from (values
      ('55555555-5555-4555-8555-555555555561'::uuid, 0),
      ('55555555-5555-4555-8555-555555555562'::uuid, 1),
      ('55555555-5555-4555-8555-555555555563'::uuid, 500),
      ('55555555-5555-4555-8555-555555555564'::uuid, 1000)
    ) cases(member, expected)
  loop
    perform set_config('request.jwt.claims',
      format('{"role":"authenticated","sub":"%s","email":"export-matrix@test.dev"}', member), false);
    actual := json_array_length(public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    ));
    if actual is distinct from expected then
      raise exception 'realized export count for % expected %, got %', member, expected, actual;
    end if;
  end loop;
end $$;

-- Unknown pre-migration currency is explicit null, never omitted or guessed.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555565","email":"export-legacy-null-currency@test.dev"}', false);
do $$
declare
  export json;
begin
  export := public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  );
  if json_array_length(export) <> 1 then
    raise exception 'legacy-null currency export expected one row, got %', json_array_length(export);
  end if;
  if not (((export -> 0)::jsonb) ? 'currency') then
    raise exception 'legacy-null currency export omitted the currency key: %', export -> 0;
  end if;
  if export -> 0 ->> 'currency' is not null then
    raise exception 'legacy-null currency was invented as %', export -> 0 ->> 'currency';
  end if;
end $$;

-- The RPC-written row reaches the member export with the execution currency
-- the settlement received, proving the write/read integration end to end in
-- this disposable database.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555566","email":"export-rpc-currency@test.dev"}', false);
do $$
declare
  export json;
  row0 json;
begin
  export := public.invest_realized_fills_export(
    '2026-01-01T00:00:00Z'::timestamptz,
    '2027-01-01T00:00:00Z'::timestamptz
  );
  if json_array_length(export) <> 1 then
    raise exception 'RPC currency export expected one row, got %', json_array_length(export);
  end if;
  row0 := export -> 0;
  if row0 ->> 'order_id' is distinct from 'cccccccc-5555-4555-8555-555555555566'
     or row0 ->> 'currency' is distinct from 'USD' then
    raise exception 'RPC-written fill currency was not exported exactly: %', row0;
  end if;
end $$;
reset role;

select 'realized_export_test passed' as result;
