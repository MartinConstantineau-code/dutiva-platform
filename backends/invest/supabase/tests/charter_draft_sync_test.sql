-- charter_draft_sync_test.sql — the one Charter draft is compare-written,
-- exactly replayed and closed to direct member mutation.

delete from auth.users where id in
  ('12121212-0000-4000-8000-000000000001', '12121212-0000-4000-8000-000000000002');

insert into auth.users (id, email, email_confirmed_at) values
  ('12121212-0000-4000-8000-000000000001', 'chartersync@test.dev', now()),
  ('12121212-0000-4000-8000-000000000002', 'charterstranger@test.dev', now())
on conflict (id) do nothing;
insert into public.invest_access (user_id, role, granted_by)
values ('12121212-0000-4000-8000-000000000001', 'client', 'test')
on conflict (user_id) do nothing;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"12121212-0000-4000-8000-000000000001"}', false);

select rlstest.expect_err(
  'direct charter draft insert is closed',
  $t$insert into public.invest_charters (user_id, status, body)
   values ('12121212-0000-4000-8000-000000000001', 'draft', '{}'::jsonb)$t$
);

do $$
declare
  created jsonb;
  replay jsonb;
  draft uuid;
  rev bigint;
  revised jsonb;
begin
  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000101', null, null,
    '{"position":{"takeHomeMonthly":1000}}'::jsonb, 'upsert'
  ) into created;
  draft := (created->>'id')::uuid;
  rev := (created->>'revision')::bigint;
  perform rlstest.expect('charter draft creation is admitted', created->>'result' = 'ok', created::text);

  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000101', null, null,
    '{"position":{"takeHomeMonthly":1000}}'::jsonb, 'upsert'
  ) into replay;
  perform rlstest.expect('charter draft creation replays exactly', replay = created, replay::text);

  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000102', draft, rev,
    '{"position":{"takeHomeMonthly":2000}}'::jsonb, 'upsert'
  ) into revised;
  perform rlstest.expect(
    'charter draft compare-write advances the server revision',
    (revised->>'revision')::bigint > rev,
    revised::text
  );
end $$;

-- A write based on the pre-update revision is refused and does not replace
-- the newer server facts: the reproduced whole-row overwrite is now closed.
select rlstest.expect_err(
  'stale charter draft write conflicts',
  format(
    $t$select public.invest_charter_draft_sync_write(
      '12121212-0000-4000-8000-000000000103',
      (select id from public.invest_charters where user_id = '12121212-0000-4000-8000-000000000001' and status='draft'),
      %s,
      '{"position":{"takeHomeMonthly":1000},"goals":[{"text":"stale"}]}'::jsonb,
      'upsert'
    )$t$,
    (select (sync_revision - 1)::text from public.invest_charters
      where user_id = '12121212-0000-4000-8000-000000000001' and status='draft')
  ),
  'sync_conflict'
);

do $$
declare n int;
begin
  select count(*) into n
    from public.invest_charters
   where user_id = '12121212-0000-4000-8000-000000000001'
     and status = 'draft'
     and body->'position'->>'takeHomeMonthly' = '2000'
     and not (body ? 'goals');
  perform rlstest.expect('stale charter facts did not overwrite the server', n = 1, n::text);
end $$;

-- Exact replay of an update returns its durable receipt; reusing the id for
-- different facts is a key conflict, never a second mutation.
do $$
declare
  draft uuid;
  rev bigint;
  first jsonb;
  replay jsonb;
begin
  select id, sync_revision into draft, rev
    from public.invest_charters
   where user_id = '12121212-0000-4000-8000-000000000001' and status = 'draft';
  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000104', draft, rev,
    '{"position":{"takeHomeMonthly":2100}}'::jsonb, 'upsert'
  ) into first;
  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000104', draft, rev,
    '{"position":{"takeHomeMonthly":2100}}'::jsonb, 'upsert'
  ) into replay;
  perform rlstest.expect('charter update replay returns the committed receipt', first = replay, replay::text);
end $$;

select rlstest.expect_err(
  'a reused charter operation id with different facts conflicts',
  format(
    $t$select public.invest_charter_draft_sync_write(
      '12121212-0000-4000-8000-000000000104',
      (select id from public.invest_charters where user_id = '12121212-0000-4000-8000-000000000001' and status='draft'),
      (select sync_revision from public.invest_charters where user_id = '12121212-0000-4000-8000-000000000001' and status='draft'),
      '{"position":{"takeHomeMonthly":2200}}'::jsonb,
      'upsert'
    )$t$
  ),
  'key_conflict'
);

-- Delete is compare-written too: a stale discard cannot erase a newer draft.
do $$
declare
  draft uuid;
  rev bigint;
  gone jsonb;
begin
  select id, sync_revision into draft, rev
    from public.invest_charters
   where user_id = '12121212-0000-4000-8000-000000000001' and status = 'draft';
  perform rlstest.expect_err(
    'stale charter discard conflicts',
    format(
      $t$select public.invest_charter_draft_sync_write(
        '12121212-0000-4000-8000-000000000105', %L::uuid, %s, '{}'::jsonb, 'delete'
      )$t$, draft, rev - 1
    ),
    'sync_conflict'
  );
  select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000106', draft, rev, '{}'::jsonb, 'delete'
  ) into gone;
  perform rlstest.expect('current charter discard is admitted', gone->>'result' = 'ok', gone::text);
end $$;

do $$
declare n int;
begin
  select count(*) into n from public.invest_charters
   where user_id = '12121212-0000-4000-8000-000000000001' and status = 'draft';
  perform rlstest.expect('charter discard removed the draft', n = 0, n::text);
end $$;

reset role;

-- A stranger cannot call the member's write path as their own without access;
-- the access gate itself remains fail-closed.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"12121212-0000-4000-8000-000000000002"}', false);
select rlstest.expect_err(
  'charter sync requires Invest access',
  $t$select public.invest_charter_draft_sync_write(
    '12121212-0000-4000-8000-000000000107', null, null, '{}'::jsonb, 'upsert'
  )$t$,
  'access_denied'
);
reset role;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where not pass and (
      label like 'direct charter%' or label like 'charter draft%'
      or label like 'stale charter%' or label like 'a reused charter%'
      or label like 'charter update%' or label like 'current charter%'
      or label like 'charter discard%' or label like 'charter sync%'
      or label like 'client charter%'
   );
  if failed > 0 then
    raise exception 'charter draft sync tests failed: %', failed;
  end if;
end $$;

do $$ begin raise notice 'charter_draft_sync: all assertions passed'; end $$;
