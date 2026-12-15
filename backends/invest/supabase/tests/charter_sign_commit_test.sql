-- charter_sign_commit_test.sql — signing a Charter draft is compare-written,
-- serialized with draft saves, and committed atomically.

delete from auth.users where id = '14141414-0000-4000-8000-000000000001';
insert into auth.users (id, email, email_confirmed_at) values
  ('14141414-0000-4000-8000-000000000001', 'signcommit@test.dev', now());
insert into public.invest_access (user_id, role, granted_by)
values ('14141414-0000-4000-8000-000000000001', 'client', 'test')
on conflict (user_id) do nothing;

-- A signed version in force, and a prior version whose number makes the
-- atomicity probe fail only after the supersede write has already run.
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('14141414-0000-4000-8000-0000000000a1', '14141414-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now(), 'Sam'),
  ('14141414-0000-4000-8000-0000000000a2', '14141414-0000-4000-8000-000000000001',
   2, 'superseded', '{}'::jsonb, now(), 'Sam');

insert into public.invest_charters
  (id, user_id, version, status, body)
values
  ('14141414-0000-4000-8000-0000000000d1', '14141414-0000-4000-8000-000000000001',
   0, 'draft', '{"position":{"takeHomeMonthly":1000}}'::jsonb);

-- The reproduced race: the sign calculation read revision N, another write
-- advanced the draft to N+1, and the old sign commit must not overwrite it.
do $$
declare
  base bigint;
  msg text;
begin
  select sync_revision into base
    from public.invest_charters
   where id = '14141414-0000-4000-8000-0000000000d1';

  update public.invest_charters
     set body = '{"position":{"takeHomeMonthly":2000}}'::jsonb
   where id = '14141414-0000-4000-8000-0000000000d1';

  begin
    perform public.invest_charter_sign_commit(
      p_user_id := '14141414-0000-4000-8000-000000000001',
      p_draft_id := '14141414-0000-4000-8000-0000000000d1',
      p_base_revision := base,
      p_body := '{"position":{"takeHomeMonthly":1000}}'::jsonb,
      p_version := 3,
      p_rules_pack := 'test',
      p_change_reason := null,
      p_signed_at := now(),
      p_signed_name := 'Sam',
      p_stress_edit := false,
      p_effective_at := null,
      p_eval_state := 'in_policy',
      p_eval_detail := '{}'::jsonb,
      p_last_evaluated_at := now(),
      p_supersedes := null,
      p_review_what := null,
      p_review_why := null,
      p_review_payload := null
    );
    perform rlstest.expect('stale charter sign conflicts', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect('stale charter sign conflicts', msg = 'sync_conflict', msg);
  end;

  perform rlstest.expect(
    'stale charter sign did not overwrite the newer draft',
    exists (
      select 1 from public.invest_charters
       where id = '14141414-0000-4000-8000-0000000000d1'
         and status = 'draft'
         and body->'position'->>'takeHomeMonthly' = '2000'
    ),
    (select status || ':' || body::text from public.invest_charters
      where id = '14141414-0000-4000-8000-0000000000d1')
  );
end $$;

-- A failure while signing rolls the supersede back with it: no half-signed
-- lifecycle is committed.
do $$
declare
  base bigint;
  msg text;
begin
  select sync_revision into base
    from public.invest_charters
   where id = '14141414-0000-4000-8000-0000000000d1';

  begin
    perform public.invest_charter_sign_commit(
      p_user_id := '14141414-0000-4000-8000-000000000001',
      p_draft_id := '14141414-0000-4000-8000-0000000000d1',
      p_base_revision := base,
      p_body := '{"position":{"takeHomeMonthly":2000}}'::jsonb,
      -- Version 2 already exists, so the draft update fails after the
      -- supersede statement has run inside the same function.
      p_version := 2,
      p_rules_pack := 'test',
      p_change_reason := null,
      p_signed_at := now(),
      p_signed_name := 'Sam',
      p_stress_edit := false,
      p_effective_at := null,
      p_eval_state := 'in_policy',
      p_eval_detail := '{}'::jsonb,
      p_last_evaluated_at := now(),
      p_supersedes := '14141414-0000-4000-8000-0000000000a1',
      p_review_what := null,
      p_review_why := null,
      p_review_payload := null
    );
    perform rlstest.expect('failed charter sign has no partial commit', false, 'no error raised');
  exception when others then
    get stacked diagnostics msg = message_text;
    perform rlstest.expect(
      'failed charter sign has no partial commit',
      msg like 'duplicate key value violates unique constraint "invest_charters_version"%',
      msg
    );
  end;

  perform rlstest.expect(
    'failed charter sign rolls the supersede back',
    exists (
      select 1 from public.invest_charters
       where id = '14141414-0000-4000-8000-0000000000a1' and status = 'signed'
    ),
    (select status from public.invest_charters where id = '14141414-0000-4000-8000-0000000000a1')
  );
  perform rlstest.expect(
    'failed charter sign leaves the draft a draft',
    exists (
      select 1 from public.invest_charters
       where id = '14141414-0000-4000-8000-0000000000d1' and status = 'draft'
    ),
    (select status from public.invest_charters where id = '14141414-0000-4000-8000-0000000000d1')
  );
end $$;

-- A current base signs atomically: the prior version supersedes, the draft
-- becomes the signed version, and the review decision is written with it.
do $$
declare
  base bigint;
  before_revision bigint;
  committed jsonb;
begin
  select sync_revision into base
    from public.invest_charters
   where id = '14141414-0000-4000-8000-0000000000d1';
  before_revision := base;

  select public.invest_charter_sign_commit(
    p_user_id := '14141414-0000-4000-8000-000000000001',
    p_draft_id := '14141414-0000-4000-8000-0000000000d1',
    p_base_revision := base,
    p_body := '{"position":{"takeHomeMonthly":2000},"governance":{"annualReview":"2027-12-15"}}'::jsonb,
    p_version := 3,
    p_rules_pack := 'test',
    p_change_reason := 'A review with enough words for the test fixture.',
    p_signed_at := now(),
    p_signed_name := 'Sam',
    p_stress_edit := false,
    p_effective_at := null,
    p_eval_state := 'in_policy',
    p_eval_detail := '{"state":"in_policy"}'::jsonb,
    p_last_evaluated_at := now(),
    p_supersedes := '14141414-0000-4000-8000-0000000000a1',
    p_review_what := 'Annual review — version 3',
    p_review_why := 'A review with enough words for the test fixture.',
    p_review_payload := '{"results":[]}'::jsonb
  ) into committed;

  perform rlstest.expect('current charter sign commits', committed->>'result' = 'ok', committed::text);
  perform rlstest.expect(
    'charter sign advances the server revision',
    (committed->>'revision')::bigint > before_revision,
    committed::text
  );
  perform rlstest.expect(
    'charter sign supersedes the version in force',
    exists (
      select 1 from public.invest_charters
       where id = '14141414-0000-4000-8000-0000000000a1' and status = 'superseded'
    ),
    (select status from public.invest_charters where id = '14141414-0000-4000-8000-0000000000a1')
  );
  perform rlstest.expect(
    'charter sign writes the signed draft atomically',
    exists (
      select 1 from public.invest_charters
       where id = '14141414-0000-4000-8000-0000000000d1'
         and status = 'signed' and version = 3
         and body->'position'->>'takeHomeMonthly' = '2000'
    ),
    (select status || ':' || version || ':' || body::text from public.invest_charters
      where id = '14141414-0000-4000-8000-0000000000d1')
  );
  perform rlstest.expect(
    'charter review is logged with the sign',
    exists (
      select 1 from public.invest_decisions
       where user_id = '14141414-0000-4000-8000-000000000001'
         and charter_id = '14141414-0000-4000-8000-0000000000d1'
         and kind = 'review' and what = 'Annual review — version 3'
    ),
    'review decision missing'
  );
end $$;

-- The commit is service-only. A member cannot use it as a direct write path.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"14141414-0000-4000-8000-000000000001"}', false);
select rlstest.expect_err(
  'member cannot call charter sign commit',
  $t$select public.invest_charter_sign_commit(
    p_user_id := '14141414-0000-4000-8000-000000000001',
    p_draft_id := '14141414-0000-4000-8000-0000000000d1',
    p_base_revision := 1,
    p_body := '{}'::jsonb,
    p_version := 4,
    p_rules_pack := 'test',
    p_change_reason := null,
    p_signed_at := now(),
    p_signed_name := 'Sam',
    p_stress_edit := false,
    p_effective_at := null,
    p_eval_state := null,
    p_eval_detail := null,
    p_last_evaluated_at := null,
    p_supersedes := null,
    p_review_what := null,
    p_review_why := null,
    p_review_payload := null
  )$t$,
  '42501'
);
reset role;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where not pass and (
      label like 'charter sign%' or label like 'stale charter sign%'
      or label like 'failed charter sign%' or label like 'current charter sign%'
      or label like 'charter review is logged%'
      or label like 'member cannot call charter sign%'
   );
  if failed > 0 then
    raise exception 'charter sign commit tests failed: %', failed;
  end if;
end $$;

do $$ begin raise notice 'charter_sign_commit: all assertions passed'; end $$;
