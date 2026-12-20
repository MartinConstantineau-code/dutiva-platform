-- row_sync_server_order_test.sql — server-ordered row replication: caller
-- stamps are never authority, upsert/delete/tombstone admission is atomic,
-- replayed operation ids return the same receipt, legacy direct writes are
-- server-stamped, and cross-tenant ids are refused.

insert into auth.users (id, email, email_confirmed_at) values
  ('66666666-6666-4666-8666-666666666661', 'rowsync1@test.dev', now()),
  ('66666666-6666-4666-8666-666666666662', 'rowsync2@test.dev', now()),
  ('66666666-6666-4666-8666-666666666663', 'rowsyncstranger@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('66666666-6666-4666-8666-666666666661', 'client', 'test'),
       ('66666666-6666-4666-8666-666666666662', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('66666666-aaaa-4666-8666-666666666661',
        '66666666-6666-4666-8666-666666666661', 'TFSA', 'paper', 'CAD', 0)
on conflict (id) do nothing;

insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
values ('66666666-6666-4666-8666-666666666661', 'invest_watchlist',
        '77777777-7777-4777-8777-777777777710', now())
on conflict (user_id, coll, row_id) do nothing;

-- A cross-tenant collision target, owned by the second member.
insert into public.invest_watchlist (id, user_id, asset_class, symbol)
values ('77777777-7777-4777-8777-777777777799',
        '66666666-6666-4666-8666-666666666662', 'etf', 'VFV.TO')
on conflict (id) do nothing;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"66666666-6666-4666-8666-666666666661"}', false);

-- Upsert admission ignores a malicious client clock and exact replay returns
-- the committed receipt without applying the row a second time.
do $$
declare
  r1 jsonb;
  r2 jsonb;
  rev bigint;
  stamp timestamptz;
  n int;
begin
  select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000001',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777701',
    'upsert',
    jsonb_build_object(
      'asset_class', 'etf',
      'symbol', 'XEQT.TO',
      'updated_at', '1999-01-01T00:00:00Z'
    )
  ) into r1;
  select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000001',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777701',
    'upsert',
    jsonb_build_object(
      'asset_class', 'etf',
      'symbol', 'XEQT.TO',
      'updated_at', '1999-01-01T00:00:00Z'
    )
  ) into r2;

  perform rlstest.expect('row sync replay returns the durable receipt', r1 = r2, r1::text);
  select sync_revision, updated_at into rev, stamp
    from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777701';
  perform rlstest.expect('row sync assigns a server revision', rev is not null, rev::text);
  perform rlstest.expect(
    'row sync ignores the caller clock',
    stamp > now() - interval '1 minute',
    stamp::text
  );
  select count(*) into n from public.invest_sync_operations
   where user_id = '66666666-6666-4666-8666-666666666661';
  perform rlstest.expect('row sync records one receipt for a replay', n = 1, n::text);
end $$;

-- The same operation id is the identity of one exact mutation, not a blank
-- receipt for different facts.
select rlstest.expect_err(
  'row sync reused operation id with different facts conflicts',
  $t$select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000001',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777701',
    'upsert',
    jsonb_build_object('asset_class', 'etf', 'symbol', 'VFV.TO')
  )$t$,
  'key_conflict'
);

-- Delete and tombstone are one admitted operation; a later admitted upsert
-- supersedes that tombstone in one operation as well.
do $$
declare
  n int;
begin
  perform public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000002',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777701',
    'delete',
    '{}'::jsonb
  );
  select count(*) into n from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777701';
  perform rlstest.expect('row sync delete removes the row', n = 0, n::text);
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777701';
  perform rlstest.expect('row sync delete writes its tombstone atomically', n = 1, n::text);

  perform public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000003',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777701',
    'upsert',
    jsonb_build_object('asset_class', 'etf', 'symbol', 'XEQT.TO')
  );
  select count(*) into n from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777701';
  perform rlstest.expect('row sync later upsert restores the row', n = 1, n::text);
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777701';
  perform rlstest.expect('row sync later upsert clears its tombstone', n = 0, n::text);
end $$;

-- Legacy direct PostgREST writes remain possible during cutover, but their
-- supplied timestamps/revisions are never authority.
do $$
declare
  stamp timestamptz;
  before_rev bigint;
  after_rev bigint;
begin
  insert into public.invest_watchlist (id, user_id, asset_class, symbol, updated_at)
  values ('77777777-7777-4777-8777-777777777702',
          '66666666-6666-4666-8666-666666666661',
          'etf', 'VFV.TO', '1999-01-01T00:00:00Z'::timestamptz);
  select updated_at, sync_revision into stamp, before_rev
    from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777702';
  perform rlstest.expect(
    'legacy direct insert is server stamped',
    stamp > now() - interval '1 minute' and before_rev is not null,
    format('%s rev %s', stamp, before_rev)
  );

  update public.invest_watchlist
     set symbol = 'ZEB.TO', updated_at = '2999-01-01T00:00:00Z'::timestamptz
   where id = '77777777-7777-4777-8777-777777777702';
  select updated_at, sync_revision into stamp, after_rev
    from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777702';
  perform rlstest.expect(
    'legacy direct update is server stamped and ordered',
    stamp < now() + interval '1 minute' and after_rev > before_rev,
    format('%s rev %s -> %s', stamp, before_rev, after_rev)
  );
end $$;

-- Legacy direct writes still meet the same tombstone boundary. A direct
-- insert admitted after an RPC delete retires that tombstone, and a direct
-- delete of an existing row writes its tombstone rather than disappearing
-- without deletion evidence.
do $$
declare n int;
begin
  perform public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000010',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777702',
    'delete',
    '{}'::jsonb
  );

  insert into public.invest_watchlist (id, user_id, asset_class, symbol)
  values ('77777777-7777-4777-8777-777777777702',
          '66666666-6666-4666-8666-666666666661',
          'etf', 'VFV.TO');
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777702';
  perform rlstest.expect('legacy direct insert retires its tombstone', n = 0, n::text);

  insert into public.invest_watchlist (id, user_id, asset_class, symbol)
  values ('77777777-7777-4777-8777-777777777707',
          '66666666-6666-4666-8666-666666666661',
          'etf', 'ZEB.TO');
  delete from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777707'
     and user_id = '66666666-6666-4666-8666-666666666661';
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777707';
  perform rlstest.expect('legacy direct delete writes its tombstone', n = 1, n::text);

  insert into public.invest_recurring_contributions (
    id, user_id, account_id, amount, cadence, next_run_on, enabled, anchor_day
  ) values (
    '77777777-7777-4777-8777-777777777708',
    '66666666-6666-4666-8666-666666666661',
    '66666666-aaaa-4666-8666-666666666661',
    25.50, 'monthly', '2026-12-15', true, 15
  );
  delete from public.invest_recurring_contributions
   where id = '77777777-7777-4777-8777-777777777708'
     and user_id = '66666666-6666-4666-8666-666666666661';
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_recurring_contributions'
     and row_id = '77777777-7777-4777-8777-777777777708';
  perform rlstest.expect('legacy direct recurring delete writes its tombstone', n = 1, n::text);

  insert into public.invest_recurring_contributions (
    id, user_id, account_id, amount, cadence, next_run_on, enabled, anchor_day
  ) values (
    '77777777-7777-4777-8777-777777777708',
    '66666666-6666-4666-8666-666666666661',
    '66666666-aaaa-4666-8666-666666666661',
    25.50, 'monthly', '2026-12-15', true, 15
  );
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_recurring_contributions'
     and row_id = '77777777-7777-4777-8777-777777777708';
  perform rlstest.expect('legacy direct recurring insert retires its tombstone', n = 0, n::text);

  insert into public.invest_stress_scenarios (id, user_id, name, shocks)
  values ('77777777-7777-4777-8777-777777777709',
          '66666666-6666-4666-8666-666666666661',
          'Direct scenario', '[]'::jsonb);
  delete from public.invest_stress_scenarios
   where id = '77777777-7777-4777-8777-777777777709'
     and user_id = '66666666-6666-4666-8666-666666666661';
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_stress_scenarios'
     and row_id = '77777777-7777-4777-8777-777777777709';
  perform rlstest.expect('legacy direct scenario delete writes its tombstone', n = 1, n::text);

  insert into public.invest_stress_scenarios (id, user_id, name, shocks)
  values ('77777777-7777-4777-8777-777777777709',
          '66666666-6666-4666-8666-666666666661',
          'Direct scenario', '[]'::jsonb);
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_stress_scenarios'
     and row_id = '77777777-7777-4777-8777-777777777709';
  perform rlstest.expect('legacy direct scenario insert retires its tombstone', n = 0, n::text);
end $$;

-- The recurring-contribution and scenario branches preserve their exact
-- member data through the RPC casts.
do $$
declare
  amount_text text;
  enabled_flag boolean;
  shock_count int;
begin
  perform public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000007',
    'invest_recurring_contributions',
    '77777777-7777-4777-8777-777777777705',
    'upsert',
    jsonb_build_object(
      'account_id', '66666666-aaaa-4666-8666-666666666661',
      'amount', '100.2500',
      'cadence', 'monthly',
      'next_run_on', '2026-12-15',
      'enabled', false,
      'anchor_day', 15
    )
  );
  select amount::text, enabled into amount_text, enabled_flag
    from public.invest_recurring_contributions
   where id = '77777777-7777-4777-8777-777777777705';
  perform rlstest.expect(
    'row sync recurring preserves its exact member data',
    amount_text = '100.2500' and enabled_flag = false,
    format('%s enabled %s', amount_text, enabled_flag)
  );

  perform public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000008',
    'invest_stress_scenarios',
    '77777777-7777-4777-8777-777777777706',
    'upsert',
    jsonb_build_object(
      'name', 'Oil up',
      'shocks', jsonb_build_array(jsonb_build_object('match', 'XEG.TO', 'pct', 10, 'kind', 'price'))
    )
  );
  select jsonb_array_length(shocks) into shock_count
    from public.invest_stress_scenarios
   where id = '77777777-7777-4777-8777-777777777706';
  perform rlstest.expect('row sync scenario preserves its shocks', shock_count = 1, shock_count::text);
end $$;

-- A malformed write fails whole: no row, tombstone or durable receipt.
select rlstest.expect_err(
  'row sync malformed payload is refused',
  $t$select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000004',
    'invest_recurring_contributions',
    '77777777-7777-4777-8777-777777777703',
    'upsert',
    jsonb_build_object(
      'account_id', '66666666-aaaa-4666-8666-666666666661',
      'amount', 'not-money',
      'cadence', 'monthly',
      'next_run_on', '2026-12-15',
      'enabled', true,
      'anchor_day', 15
    )
  )$t$
);
do $$
declare n int;
begin
  select count(*) into n from public.invest_recurring_contributions
   where id = '77777777-7777-4777-8777-777777777703';
  perform rlstest.expect('row sync malformed payload writes no row', n = 0, n::text);
  select count(*) into n from public.invest_sync_operations
   where operation_id = '77777777-0000-4000-8000-000000000004';
  perform rlstest.expect('row sync malformed payload writes no receipt', n = 0, n::text);
end $$;

-- Legacy cutover clients upsert tombstone evidence after a direct row delete.
-- That compatibility path still succeeds, but caller stamps and identity fields
-- are never authority.
do $$
declare
  stamp timestamptz;
  before_rev bigint;
  after_rev bigint;
  n int;
begin
  insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
  values (
    '66666666-6666-4666-8666-666666666661',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777711',
    '1999-01-01T00:00:00Z'::timestamptz
  )
  on conflict (user_id, coll, row_id) do update
    set deleted_at = excluded.deleted_at;
  select deleted_at, sync_revision into stamp, before_rev
    from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777711';
  perform rlstest.expect(
    'legacy direct tombstone upsert is server stamped',
    stamp > now() - interval '1 minute' and before_rev is not null,
    format('%s rev %s', stamp, before_rev)
  );

  -- This is the exact legacy delete sequence: the row delete trigger has
  -- already written the tombstone, and the client's follow-up upsert is a
  -- compatible server-stamped refresh rather than a failure.
  insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
  values (
    '66666666-6666-4666-8666-666666666661',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777707',
    '1999-01-01T00:00:00Z'::timestamptz
  )
  on conflict (user_id, coll, row_id) do update
    set deleted_at = excluded.deleted_at;
  select deleted_at into stamp
    from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777707';
  perform rlstest.expect(
    'legacy direct delete tombstone follow-up remains compatible',
    stamp > now() - interval '1 minute',
    stamp::text
  );

  select sync_revision into before_rev
    from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  update public.invest_sync_tombstones
     set row_id = '77777777-7777-4777-8777-777777777712',
         deleted_at = '2000-01-01T00:00:00Z'::timestamptz
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  perform rlstest.expect('row sync tombstone identity cannot be rewritten', n = 1, n::text);
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777712';
  perform rlstest.expect('row sync tombstone cannot move to another row', n = 0, n::text);
  select deleted_at, sync_revision into stamp, after_rev
    from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  perform rlstest.expect(
    'row sync tombstone rewrite stays server stamped',
    stamp > now() - interval '1 minute' and after_rev > before_rev,
    format('%s rev %s -> %s', stamp, before_rev, after_rev)
  );

  delete from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777710';
  perform rlstest.expect('row sync tombstone cannot be erased directly', n = 1, n::text);

  -- A text ledger key can carry a valid UUID in non-canonical case. Admission
  -- treats it as the same row, so the stored evidence must also be retired
  -- when that row is restored.
  insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
  values (
    '66666666-6666-4666-8666-666666666661',
    'invest_watchlist',
    '77777777-7777-4777-8777-77777777771A',
    '1999-01-01T00:00:00Z'::timestamptz
  );
  insert into public.invest_watchlist (id, user_id, asset_class, symbol)
  values ('77777777-7777-4777-8777-77777777771a',
          '66666666-6666-4666-8666-666666666661',
          'etf', 'VCN.TO');
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id in (
       '77777777-7777-4777-8777-77777777771a',
       upper('77777777-7777-4777-8777-77777777771a')
     );
  perform rlstest.expect('legacy direct uppercase tombstone row id is retired by row restore', n = 0, n::text);

  -- A legacy tombstone upsert can arrive after another device already
  -- restored the row. It remains a successful compatibility no-op instead of
  -- recreating deletion evidence beside the live row.
  insert into public.invest_watchlist (id, user_id, asset_class, symbol)
  values ('77777777-7777-4777-8777-777777777713',
          '66666666-6666-4666-8666-666666666661',
          'etf', 'VXC.TO');
  insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
  values (
    '66666666-6666-4666-8666-666666666661',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777713',
    '1999-01-01T00:00:00Z'::timestamptz
  )
  on conflict (user_id, coll, row_id) do update
    set deleted_at = excluded.deleted_at;
  select count(*) into n from public.invest_sync_tombstones
   where user_id = '66666666-6666-4666-8666-666666666661'
     and coll = 'invest_watchlist'
     and row_id = '77777777-7777-4777-8777-777777777713';
  perform rlstest.expect('legacy direct late tombstone upsert cannot resurrect deletion evidence', n = 0, n::text);
end $$;

-- Receipts are readable but not directly forgeable or mutable by a member.
select rlstest.expect_err(
  'row sync receipt cannot be forged directly',
  $t$insert into public.invest_sync_operations
    (user_id, operation_id, coll, row_id, result)
    values (
      '66666666-6666-4666-8666-666666666661',
      '77777777-0000-4000-8000-000000000009',
      'invest_watchlist',
      '77777777-7777-4777-8777-777777777701',
      '{"result":"ok"}'::jsonb
    )$t$,
  '42501'
);

-- A row id already owned by another member cannot be captured through the
-- security-definer admission path.
select rlstest.expect_err(
  'row sync refuses a cross-tenant row id',
  $t$select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000005',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777799',
    'upsert',
    jsonb_build_object('asset_class', 'etf', 'symbol', 'XEQT.TO')
  )$t$,
  '42501'
);
-- A signed-in stranger without an Invest grant cannot admit writes.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"66666666-6666-4666-8666-666666666663"}', false);
select rlstest.expect_err(
  'row sync refuses a stranger',
  $t$select public.invest_row_sync_write(
    '77777777-0000-4000-8000-000000000006',
    'invest_watchlist',
    '77777777-7777-4777-8777-777777777704',
    'upsert',
    jsonb_build_object('asset_class', 'etf', 'symbol', 'XEQT.TO')
  )$t$,
  '42501'
);

reset role;

-- Read the victim as the database owner after resetting the member role;
-- authenticated RLS correctly hides it while the claim is active.
do $$
declare owner uuid;
begin
  select user_id into owner from public.invest_watchlist
   where id = '77777777-7777-4777-8777-777777777799';
  perform rlstest.expect(
    'row sync cross-tenant refusal leaves the owner intact',
    owner = '66666666-6666-4666-8666-666666666662',
    owner::text
  );
end $$;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where (label like 'row sync%' or label like 'legacy direct%') and not pass;
  if failed > 0 then
    raise exception 'row sync server-order tests failed: %', failed;
  end if;
end $$;
