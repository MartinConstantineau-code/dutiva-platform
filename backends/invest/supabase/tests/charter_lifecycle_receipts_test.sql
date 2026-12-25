-- charter_lifecycle_receipts_test.sql — lifecycle mutations and exact retry
-- receipts commit atomically; replay survives first-time preconditions.

delete from auth.users where id = '21212121-0000-4000-8000-000000000001';
insert into auth.users (id, email, email_confirmed_at) values
  ('21212121-0000-4000-8000-000000000001', 'lifereceipt@test.dev', now());
insert into public.invest_access (user_id, role, granted_by)
values ('21212121-0000-4000-8000-000000000001', 'client', 'test')
on conflict (user_id) do nothing;

-- Signing: the exact replay succeeds even though the draft is now signed.
insert into public.invest_charters
  (id, user_id, version, status, body)
values
  ('21212121-0000-4000-8000-0000000000d1', '21212121-0000-4000-8000-000000000001',
   0, 'draft', '{}'::jsonb);

do $$
declare
  v_user constant uuid := '21212121-0000-4000-8000-000000000001';
  v_draft constant uuid := '21212121-0000-4000-8000-0000000000d1';
  v_op constant uuid := '21212121-0000-4000-8000-0000000000e1';
  v_base bigint;
  v_request jsonb;
  v_committed jsonb;
  v_replayed jsonb;
  msg text;
begin
  select sync_revision into v_base from public.invest_charters where id = v_draft;
  v_request := jsonb_build_object(
    'client', jsonb_build_object(
      'draftId', v_draft,
      'baseRevision', v_base,
      'body', '{}'::jsonb,
      'name', 'Sam',
      'reason', '',
      'review', null
    ),
    'commit', jsonb_build_object(
      'finalBody', '{}'::jsonb,
      'version', 1,
      'rulesPack', '2026.1',
      'changeReason', null,
      'signedAt', '2026-12-13T12:00:00Z',
      'signedName', 'Sam',
      'stressEdit', false,
      'effectiveAt', null,
      'evalState', 'in_policy',
      'evalDetail', '{}'::jsonb,
      'lastEvaluatedAt', '2026-12-13T12:00:00Z',
      'supersedes', null,
      'reviewWhat', null,
      'reviewWhy', null,
      'reviewPayload', null
    )
  );

  v_committed := public.invest_charter_lifecycle_commit(v_user, v_op, 'sign', v_request);
  v_replayed := public.invest_charter_lifecycle_commit(v_user, v_op, 'sign', v_request);
  perform rlstest.expect(
    'sign lifecycle retry exactly replays',
    v_committed = v_replayed and v_replayed ->> 'ok' = 'true' and (v_replayed ->> 'version')::int = 1,
    (v_committed #>> '{}') || '|' || (v_replayed #>> '{}')
  );
  perform rlstest.expect(
    'sign lifecycle wrote one receipt',
    (select count(*) from public.invest_charter_lifecycle_operations
      where user_id = v_user and operation_id = v_op and action = 'sign') = 1,
    (select count(*)::text from public.invest_charter_lifecycle_operations
      where user_id = v_user and operation_id = v_op)
  );
  perform rlstest.expect(
    'sign lifecycle replay did not mutate twice',
    exists (
      select 1 from public.invest_charters
       where id = v_draft and status = 'signed' and version = 1
    ),
    (select status || ':' || version from public.invest_charters where id = v_draft)
  );

  begin
    perform public.invest_charter_lifecycle_commit(
      v_user,
      v_op,
      'sign',
      jsonb_set(v_request, '{client,reason}', '"changed"'::jsonb)
    );
    perform rlstest.expect('sign lifecycle altered retry conflicts', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect('sign lifecycle altered retry conflicts', msg = 'key_conflict', msg);
  end;
end $$;

-- Confirmation and withdraw: replay survives the waiting precondition.
delete from public.invest_charters where user_id = '21212121-0000-4000-8000-000000000001';
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('21212121-0000-4000-8000-0000000000a1', '21212121-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now() - interval '30 days', 'Sam');
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
values
  ('21212121-0000-4000-8000-0000000000d2', '21212121-0000-4000-8000-000000000001',
   2, 'signed', '{}'::jsonb, now() - interval '8 days', 'Sam', true, now() - interval '1 day');

do $$
declare
  v_user constant uuid := '21212121-0000-4000-8000-000000000001';
  v_op constant uuid := '21212121-0000-4000-8000-0000000000e2';
  v_request jsonb := jsonb_build_object(
    'client', jsonb_build_object('id', '21212121-0000-4000-8000-0000000000d2'),
    'commit', jsonb_build_object('supersedes', '21212121-0000-4000-8000-0000000000a1')
  );
  v_committed jsonb;
  v_replayed jsonb;
begin
  v_committed := public.invest_charter_lifecycle_commit(v_user, v_op, 'confirm', v_request);
  v_replayed := public.invest_charter_lifecycle_commit(v_user, v_op, 'confirm', v_request);
  perform rlstest.expect(
    'confirm lifecycle retry exactly replays',
    v_committed = v_replayed and v_replayed ->> 'ok' = 'true',
    (v_committed #>> '{}') || '|' || (v_replayed #>> '{}')
  );
  perform rlstest.expect(
    'confirm lifecycle transition survived replay',
    exists (
      select 1 from public.invest_charters
       where id = '21212121-0000-4000-8000-0000000000d2'
         and status = 'signed' and confirmed_at is not null
    ) and exists (
      select 1 from public.invest_charters
       where id = '21212121-0000-4000-8000-0000000000a1' and status = 'superseded'
    ),
    (select string_agg(id::text || '=' || status || ':' || coalesce(confirmed_at::text, 'null'), ',')
       from public.invest_charters where user_id = v_user)
  );
end $$;

do $$
declare
  v_user constant uuid := '21212121-0000-4000-8000-000000000001';
  v_op constant uuid := '21212121-0000-4000-8000-0000000000e3';
  v_request jsonb := jsonb_build_object(
    'client', jsonb_build_object('id', '21212121-0000-4000-8000-0000000000d2'),
    'commit', '{}'::jsonb
  );
  v_committed jsonb;
  v_replayed jsonb;
begin
  -- The row is no longer waiting after confirmation. A withdraw first-time
  -- precondition fails, but this is a different operation and must not replay
  -- confirm's receipt.
  declare msg text;
  begin
    begin
      perform public.invest_charter_lifecycle_commit(v_user, v_op, 'withdraw', v_request);
      perform rlstest.expect('withdraw lifecycle after confirm refuses', false, 'no error raised');
    exception when others then
      get stacked diagnostics msg = message_text;
      perform rlstest.expect('withdraw lifecycle after confirm refuses', msg = 'nothing_waiting', msg);
    end;
  end;

  insert into public.invest_charters
    (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
  values
    ('21212121-0000-4000-8000-0000000000d3', v_user,
     3, 'signed', '{}'::jsonb, now(), 'Sam', true, now() - interval '1 day');
  v_request := jsonb_set(v_request, '{client,id}', '"21212121-0000-4000-8000-0000000000d3"'::jsonb);
  v_committed := public.invest_charter_lifecycle_commit(v_user, v_op, 'withdraw', v_request);
  v_replayed := public.invest_charter_lifecycle_commit(v_user, v_op, 'withdraw', v_request);
  perform rlstest.expect(
    'withdraw lifecycle retry exactly replays',
    v_committed = v_replayed and v_replayed ->> 'ok' = 'true',
    (v_committed #>> '{}') || '|' || (v_replayed #>> '{}')
  );
end $$;

-- Answering a decision exactly replays after `outcome` is no longer null.
insert into public.invest_decisions
  (id, user_id, kind, what, why, expected, check_at)
values
  ('21212121-0000-4000-8000-0000000000c1', '21212121-0000-4000-8000-000000000001',
   'override', 'Bought outside the plan', 'test', 'It stays small', current_date - 1);

do $$
declare
  v_user constant uuid := '21212121-0000-4000-8000-000000000001';
  v_op constant uuid := '21212121-0000-4000-8000-0000000000e4';
  v_request jsonb := jsonb_build_object(
    'client', jsonb_build_object(
      'id', '21212121-0000-4000-8000-0000000000c1',
      'outcome', 'as_expected',
      'note', null
    ),
    'commit', jsonb_build_object('checkedAt', '2026-12-13T12:00:00Z')
  );
  v_committed jsonb;
  v_replayed jsonb;
begin
  v_committed := public.invest_charter_lifecycle_commit(v_user, v_op, 'answer', v_request);
  v_replayed := public.invest_charter_lifecycle_commit(v_user, v_op, 'answer', v_request);
  perform rlstest.expect(
    'answer lifecycle retry exactly replays',
    v_committed = v_replayed and v_replayed ->> 'ok' = 'true',
    (v_committed #>> '{}') || '|' || (v_replayed #>> '{}')
  );
  perform rlstest.expect(
    'answer lifecycle wrote the outcome once',
    exists (
      select 1 from public.invest_decisions
       where id = '21212121-0000-4000-8000-0000000000c1'
         and outcome = 'as_expected' and checked_at = '2026-12-13T12:00:00Z'::timestamptz
    ) and (select count(*) from public.invest_decisions
       where id = '21212121-0000-4000-8000-0000000000c1') = 1,
    (select outcome || ':' || checked_at::text from public.invest_decisions
      where id = '21212121-0000-4000-8000-0000000000c1')
  );
end $$;

-- Both receipt lookup and commit remain service-only.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"21212121-0000-4000-8000-000000000001"}', false);
select rlstest.expect_err(
  'member cannot call charter lifecycle commit',
  $t$select public.invest_charter_lifecycle_commit(
    '21212121-0000-4000-8000-000000000001',
    '21212121-0000-4000-8000-0000000000e4',
    'answer',
    '{}'::jsonb
  )$t$,
  '42501'
);
select rlstest.expect_err(
  'member cannot read charter lifecycle replay',
  $t$select public.invest_charter_lifecycle_replay(
    '21212121-0000-4000-8000-000000000001',
    '21212121-0000-4000-8000-0000000000e4',
    'answer',
    '{}'::jsonb
  )$t$,
  '42501'
);
reset role;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where not pass and label like '%lifecycle%';
  if failed > 0 then
    raise exception 'charter lifecycle receipt tests failed: %', failed;
  end if;
end $$;

do $$ begin raise notice 'charter_lifecycle_receipts: all assertions passed'; end $$;
