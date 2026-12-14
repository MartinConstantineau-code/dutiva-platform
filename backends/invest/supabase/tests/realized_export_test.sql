-- realized_export_test.sql — the annual export RPC is member-scoped,
-- exact at the client boundary, complete beyond a 500-row page, and not
-- callable with only the anon key. Run after every migration.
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

-- More rows than the former REST page size. The id, order and account are
-- generated UUID/null values exactly as production rows may be after an
-- order is deleted; the export contract does not depend on them.
insert into public.invest_order_fills (
  user_id, side, quantity, price, avg_cost_at_fill, filled_at
)
select
  '55555555-5555-4555-8555-555555555551',
  'sell',
  1.5,
  25.125,
  20.00,
  '2026-01-01T00:00:00Z'::timestamptz + (g || ' minutes')::interval
from generate_series(1, 1201) as g
on conflict do nothing;

insert into public.invest_order_fills (
  user_id, side, quantity, price, avg_cost_at_fill, filled_at
) values
  -- A buy is not a realized sale even when it carries a basis.
  ('55555555-5555-4555-8555-555555555551', 'buy', 2, 30, 20, '2026-02-01T00:00:00Z'),
  -- Outside the requested year.
  ('55555555-5555-4555-8555-555555555551', 'sell', 2, 30, 20, '2025-12-31T23:59:59Z'),
  -- Another member's row must never be returned.
  ('55555555-5555-4555-8555-555555555552', 'sell', 9, 30, 20, '2026-02-01T00:00:00Z')
on conflict do nothing;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"55555555-5555-4555-8555-555555555551","email":"export-member@test.dev"}', false);

do $$
declare
  n integer;
  first_row record;
  ordered boolean;
begin
  select count(*) into n
    from public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
  if n <> 1201 then
    raise exception 'realized export expected 1201 member rows, got %', n;
  end if;

  select * into first_row
    from public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    )
    order by filled_at, id
    limit 1;
  if first_row.quantity <> '1.5'
     or first_row.price <> '25.125'
     or first_row.avg_cost_at_fill <> '20.00' then
    raise exception 'realized export did not preserve exact decimal text: %', first_row;
  end if;
  if first_row.filled_at !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{6}Z$' then
    raise exception 'realized export timestamp is not RFC 3339 UTC text: %', first_row.filled_at;
  end if;

  select count(*) = 0 into ordered
    from (
      select row_number() over () as seen,
             row_number() over (order by filled_at, id) as expected
        from public.invest_realized_fills_export(
          '2026-01-01T00:00:00Z'::timestamptz,
          '2027-01-01T00:00:00Z'::timestamptz
        )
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
  select count(*) into n
    from public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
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
  select count(*) into n
    from public.invest_realized_fills_export(
      '2026-01-01T00:00:00Z'::timestamptz,
      '2027-01-01T00:00:00Z'::timestamptz
    );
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
    perform 1
      from public.invest_realized_fills_export(
        '2026-01-01T00:00:00Z'::timestamptz,
        '2027-01-01T00:00:00Z'::timestamptz
      )
      limit 1;
  exception when insufficient_privilege then
    denied := true;
  end;
  if not denied then
    raise exception 'anon caller was not denied the realized export RPC';
  end if;
end $$;
reset role;

select 'realized_export_test passed' as result;
