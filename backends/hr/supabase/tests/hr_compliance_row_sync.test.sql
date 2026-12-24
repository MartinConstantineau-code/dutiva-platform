-- Synthetic fixtures only. Apply all migrations to a disposable local DB,
-- then psql -v ON_ERROR_STOP=1 -f this file. Never run on production.
begin;
create function pg_temp.eq(got text, want text, label text) returns void language plpgsql as $$
begin if got is distinct from want then raise exception 'FAIL %: got % want %', label, got, want; end if; end $$;
create function pg_temp.refused(q text, want text) returns void language plpgsql as $$
begin
  begin execute q;
  exception when others then
    if sqlerrm = want or sqlstate = want then return; end if;
    raise exception 'FAIL refusal: got % % want %', sqlstate, sqlerrm, want;
  end;
  raise exception 'FAIL refusal ran';
end $$;

insert into auth.users(id) values
  ('00000000-0000-4000-8000-00000000b001'),
  ('00000000-0000-4000-8000-00000000b002');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000b010','Maple','pro','active'),
  ('00000000-0000-4000-8000-00000000b011','Other','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000b010','00000000-0000-4000-8000-00000000b001','member','active'),
  ('00000000-0000-4000-8000-00000000b010','00000000-0000-4000-8000-00000000b002','viewer','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000b001';

-- A new task inserts once, replays exactly, rejects reused ids with other facts,
-- and cannot be inserted directly.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b101','compliance_tasks','00000000-0000-4000-8000-00000000b111',
 '00000000-0000-4000-8000-00000000b010',null,
 '{"title":"Review policy","status":"open","priority":"high","category":"policy","metadata":{"kind":"policy_review"}}'::jsonb) as task_first \gset
select (:'task_first'::jsonb ->> 'revision')::bigint as task_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b101','compliance_tasks','00000000-0000-4000-8000-00000000b111',
 '00000000-0000-4000-8000-00000000b010',null,
 '{"title":"Review policy","status":"open","priority":"high","category":"policy","metadata":{"kind":"policy_review"}}'::jsonb) as task_retry \gset
select pg_temp.eq(:'task_retry'::jsonb ->> 'revision', :'task_rev1'::text, 'task exact retry replays revision');
select pg_temp.eq((select count(*)::text from public.compliance_tasks where id='00000000-0000-4000-8000-00000000b111'), '1', 'task retry writes once');
select pg_temp.eq((select (created_by is null)::text from public.compliance_tasks where id='00000000-0000-4000-8000-00000000b111'), 'true', 'server attribution stays absent');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b101'', ''compliance_tasks'', ''00000000-0000-4000-8000-00000000b111'', ''00000000-0000-4000-8000-00000000b010'', null, ''{"title":"Different"}''::jsonb)', 'key_conflict');
select pg_temp.refused('insert into public.compliance_tasks(organization_id,title) values (''00000000-0000-4000-8000-00000000b010'',''direct'')', '42501');

-- Updating compares the base; stale evidence cannot overwrite the newer row.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b102','compliance_tasks','00000000-0000-4000-8000-00000000b111',
 '00000000-0000-4000-8000-00000000b010',:'task_rev1'::bigint,
 '{"title":"Review policy","status":"in_progress","priority":"high","category":"policy","metadata":{"kind":"policy_review"}}'::jsonb) as task_update \gset
select (:'task_update'::jsonb ->> 'revision')::bigint as task_rev2 \gset
select pg_temp.eq((:'task_rev2' > :'task_rev1')::text, 'true', 'task revision advances');
select pg_temp.eq((select status from public.compliance_tasks where id='00000000-0000-4000-8000-00000000b111'), 'in_progress', 'task update stored');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b103'', ''compliance_tasks'', ''00000000-0000-4000-8000-00000000b111'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"status":"blocked"}''::jsonb)', :'task_rev1'), 'sync_conflict');
select pg_temp.eq((select status from public.compliance_tasks where id='00000000-0000-4000-8000-00000000b111'), 'in_progress', 'stale task write does not overwrite');
select pg_temp.refused('update public.compliance_tasks set status=''blocked'' where id=''00000000-0000-4000-8000-00000000b111''', '42501');
select pg_temp.refused('delete from public.compliance_tasks where id=''00000000-0000-4000-8000-00000000b111''', '42501');

-- Assistant attribution requires the service-only execution proof for the
-- exact claimed proposal; a member cannot type the proposal id alone.
set local role service_role;
insert into public.advisor_agent_proposals(
  id,organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision,
  status,consumed_at,consumed_by_user_id,execution_started_at,execution_lease_at
) values (
  '00000000-0000-4000-8000-00000000b201','00000000-0000-4000-8000-00000000b010',
  '00000000-0000-4000-8000-00000000b001','tasks.create','record','{"title":"Assistant task"}',
  repeat('a',64),repeat('b',64),'executing',now(),
  '00000000-0000-4000-8000-00000000b001',now(),now()
);
insert into public.advisor_agent_execution_tokens(
  proposal_id,organization_id,user_id,token
) values (
  '00000000-0000-4000-8000-00000000b201','00000000-0000-4000-8000-00000000b010',
  '00000000-0000-4000-8000-00000000b001','00000000-0000-4000-8000-00000000b202'
);
set local role authenticated;
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b203'', ''compliance_tasks'', ''00000000-0000-4000-8000-00000000b204'', ''00000000-0000-4000-8000-00000000b010'', null, ''{"title":"Forged","agent_proposal_id":"00000000-0000-4000-8000-00000000b201"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b205'', ''compliance_tasks'', ''00000000-0000-4000-8000-00000000b206'', ''00000000-0000-4000-8000-00000000b010'', null, ''{"title":"Forged","agent_proposal_id":"00000000-0000-4000-8000-00000000b201","_execution_token":"00000000-0000-4000-8000-00000000b299"}''::jsonb)', 'bad_sync_write');
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b207','compliance_tasks','00000000-0000-4000-8000-00000000b201',
 '00000000-0000-4000-8000-00000000b010',null,
 '{"title":"Assistant task","status":"open","agent_proposal_id":"00000000-0000-4000-8000-00000000b201","_execution_token":"00000000-0000-4000-8000-00000000b202"}'::jsonb) as assistant_task \gset
select pg_temp.eq((select agent_proposal_id::text from public.compliance_tasks where id='00000000-0000-4000-8000-00000000b201'), '00000000-0000-4000-8000-00000000b201', 'assistant execution proof writes exact attribution');

-- A finding uses the same admission boundary and rejects cross-organization replay.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b104','compliance_findings','00000000-0000-4000-8000-00000000b112',
 '00000000-0000-4000-8000-00000000b010',null,
 '{"title":"Missing training","severity":"medium","category":"training","status":"open"}'::jsonb) as finding_first \gset
select (:'finding_first'::jsonb ->> 'revision')::bigint as finding_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000b105','compliance_findings','00000000-0000-4000-8000-00000000b112',
 '00000000-0000-4000-8000-00000000b010',:'finding_rev1'::bigint,
 '{"title":"Missing training","severity":"medium","category":"training","status":"resolved","resolved_at":"2026-12-14T12:00:00Z"}'::jsonb) as finding_update \gset
select pg_temp.eq((select status from public.compliance_findings where id='00000000-0000-4000-8000-00000000b112'), 'resolved', 'finding update stored');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b106'', ''compliance_findings'', ''00000000-0000-4000-8000-00000000b112'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"status":"open"}''::jsonb)', :'finding_rev1'), 'sync_conflict');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b107'', ''compliance_findings'', ''00000000-0000-4000-8000-00000000b112'', ''00000000-0000-4000-8000-00000000b011'', %s, ''{"status":"open"}''::jsonb)', :'finding_rev1'), 'access_denied');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b108'', ''compliance_findings'', ''00000000-0000-4000-8000-00000000b113'', ''00000000-0000-4000-8000-00000000b010'', null, ''{"title":"Bad","assessment_id":"00000000-0000-4000-8000-00000000b114"}''::jsonb)', 'bad_sync_write');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000b002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b109'', ''compliance_tasks'', ''00000000-0000-4000-8000-00000000b111'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"status":"completed"}''::jsonb)', :'task_rev2'), 'access_denied');
rollback;

select 'hr compliance row sync passed' as result;
