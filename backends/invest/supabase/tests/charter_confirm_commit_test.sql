-- charter_confirm_commit_test.sql — confirming a waiting stress edit is
-- state-checked and atomically commits its lifecycle transition.

delete from auth.users where id = '18181818-0000-4000-8000-000000000001';
insert into auth.users (id, email, email_confirmed_at) values
  ('18181818-0000-4000-8000-000000000001', 'confirmcommit@test.dev', now());
insert into public.invest_access (user_id, role, granted_by)
values ('18181818-0000-4000-8000-000000000001', 'client', 'test')
on conflict (user_id) do nothing;

-- The reproduced race: confirm read the waiting stress edit, withdraw won
-- first, and the late confirm must not confirm the withdrawn row or supersede
-- the version in force.
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('18181818-0000-4000-8000-0000000000a1', '18181818-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now() - interval '30 days', 'Sam');
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
values
  ('18181818-0000-4000-8000-0000000000d2', '18181818-0000-4000-8000-000000000001',
   2, 'signed', '{}'::jsonb, now() - interval '8 days', 'Sam', true, now() - interval '1 day');

update public.invest_charters
   set status = 'superseded'
 where id = '18181818-0000-4000-8000-0000000000d2'
   and user_id = '18181818-0000-4000-8000-000000000001'
   and status = 'signed'
   and stress_edit = true
   and confirmed_at is null;

do $$
declare msg text;
begin
  begin
    perform public.invest_charter_confirm_commit(
      '18181818-0000-4000-8000-000000000001',
      '18181818-0000-4000-8000-0000000000d2',
      '18181818-0000-4000-8000-0000000000a1'
    );
    perform rlstest.expect('withdrawn charter confirm conflicts', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect('withdrawn charter confirm conflicts', msg = 'nothing_waiting', msg);
  end;

  perform rlstest.expect(
    'withdrawn charter was not confirmed',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000d2'
         and status = 'superseded' and confirmed_at is null
    ),
    (select status || ':' || coalesce(confirmed_at::text, 'null') from public.invest_charters
      where id = '18181818-0000-4000-8000-0000000000d2')
  );
  perform rlstest.expect(
    'version in force survives a losing confirm',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000a1' and status = 'signed'
    ),
    (select status from public.invest_charters where id = '18181818-0000-4000-8000-0000000000a1')
  );
end $$;

-- A current waiting stress edit confirms and supersedes atomically.
delete from public.invest_charters where user_id = '18181818-0000-4000-8000-000000000001';
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('18181818-0000-4000-8000-0000000000a1', '18181818-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now() - interval '30 days', 'Sam');
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
values
  ('18181818-0000-4000-8000-0000000000d2', '18181818-0000-4000-8000-000000000001',
   2, 'signed', '{}'::jsonb, now() - interval '8 days', 'Sam', true, now() - interval '1 day');

do $$
declare committed jsonb;
  msg text;
begin
  -- The edge's read is evidence, not authority: omitting the active version
  -- must fail closed rather than leave two signed versions in force.
  begin
    perform public.invest_charter_confirm_commit(
      '18181818-0000-4000-8000-000000000001',
      '18181818-0000-4000-8000-0000000000d2',
      null
    );
    perform rlstest.expect('charter confirm without supersede conflicts', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect(
      'charter confirm without supersede conflicts', msg = 'sync_conflict', msg
    );
  end;
  perform rlstest.expect(
    'conflicted charter confirm changes nothing',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000a1' and status = 'signed'
    ) and exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000d2'
         and status = 'signed' and confirmed_at is null
    ),
    'state changed without the active-version compare'
  );

  select public.invest_charter_confirm_commit(
    '18181818-0000-4000-8000-000000000001',
    '18181818-0000-4000-8000-0000000000d2',
    '18181818-0000-4000-8000-0000000000a1'
  ) into committed;
  perform rlstest.expect('current charter confirm commits', committed->>'result' = 'ok', committed::text);
  perform rlstest.expect(
    'charter confirm stamps the waiting edit',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000d2'
         and status = 'signed' and confirmed_at is not null
    ),
    (select status || ':' || coalesce(confirmed_at::text, 'null') from public.invest_charters
      where id = '18181818-0000-4000-8000-0000000000d2')
  );
  perform rlstest.expect(
    'charter confirm supersedes the prior version atomically',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000a1' and status = 'superseded'
    ),
    (select status from public.invest_charters where id = '18181818-0000-4000-8000-0000000000a1')
  );
end $$;

-- The database is the final clock/state check even when the edge read was stale.
delete from public.invest_charters where user_id = '18181818-0000-4000-8000-000000000001';
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('18181818-0000-4000-8000-0000000000a1', '18181818-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now() - interval '30 days', 'Sam');
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
values
  ('18181818-0000-4000-8000-0000000000d2', '18181818-0000-4000-8000-000000000001',
   2, 'signed', '{}'::jsonb, now(), 'Sam', true, now() + interval '1 day');

do $$
declare msg text;
begin
  begin
    perform public.invest_charter_confirm_commit(
      '18181818-0000-4000-8000-000000000001',
      '18181818-0000-4000-8000-0000000000d2',
      '18181818-0000-4000-8000-0000000000a1'
    );
    perform rlstest.expect('early charter confirm waits', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect('early charter confirm waits', msg = 'still_waiting', msg);
  end;
  perform rlstest.expect(
    'early charter confirm changes nothing',
    exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000a1' and status = 'signed'
    ) and exists (
      select 1 from public.invest_charters
       where id = '18181818-0000-4000-8000-0000000000d2'
         and status = 'signed' and confirmed_at is null
    ),
    'state changed before the wait ended'
  );
end $$;

-- The commit is service-only.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"18181818-0000-4000-8000-000000000001"}', false);
select rlstest.expect_err(
  'member cannot call charter confirm commit',
  $t$select public.invest_charter_confirm_commit(
    '18181818-0000-4000-8000-000000000001',
    '18181818-0000-4000-8000-0000000000d2',
    '18181818-0000-4000-8000-0000000000a1'
  )$t$,
  '42501'
);
reset role;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where not pass and (
      label like '%charter confirm%' or label like 'withdrawn charter%'
      or label like 'version in force survives%' or label like 'early charter%'
   );
  if failed > 0 then
    raise exception 'charter confirm commit tests failed: %', failed;
  end if;
end $$;

do $$ begin raise notice 'charter_confirm_commit: all assertions passed'; end $$;
