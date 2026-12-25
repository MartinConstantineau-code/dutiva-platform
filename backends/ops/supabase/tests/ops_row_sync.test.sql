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
  ('00000000-0000-4000-8000-000000000d01'),
  ('00000000-0000-4000-8000-000000000d02');
insert into public.organizations(id,name) values
  ('00000000-0000-4000-8000-000000000d10','Ops Row Sync Org');
insert into public.organization_members(id,organization_id,user_id,role) values
  ('00000000-0000-4000-8000-000000000d20','00000000-0000-4000-8000-000000000d10','00000000-0000-4000-8000-000000000d01','owner'),
  ('00000000-0000-4000-8000-000000000d21','00000000-0000-4000-8000-000000000d10','00000000-0000-4000-8000-000000000d02','member');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000d01';

-- A first write is server-numbered; the same operation with the same facts is
-- an exact retry, while a changed operation body is a key conflict.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e01','tasks','00000000-0000-4000-8000-000000000d30',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"title":"Race task","status":"open","priority":"normal"}'::jsonb
) as first \gset
select (:'first'::jsonb ->> 'revision')::bigint as rev1 \gset
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e01','tasks','00000000-0000-4000-8000-000000000d30',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"title":"Race task","status":"open","priority":"normal"}'::jsonb
) as retry \gset
select pg_temp.eq(:'retry'::jsonb ->> 'revision', :'rev1'::text, 'task exact retry replays revision');
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e01'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"Changed facts","status":"open","priority":"normal"}''::jsonb)', 'key_conflict');
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e02'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"Duplicate row"}''::jsonb)', 'key_conflict');

-- Compare-and-write accepts only the observed base revision and a stale write
-- cannot overwrite the newer row.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e03','tasks','00000000-0000-4000-8000-000000000d30',
  '00000000-0000-4000-8000-000000000d10',:'rev1'::bigint,'update',
  '{"status":"in_progress","priority":"high"}'::jsonb
) as update_result \gset
select (:'update_result'::jsonb ->> 'revision')::bigint as rev2 \gset
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e04'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"status":"blocked","priority":"low"}''::jsonb)', :'rev1'), 'sync_conflict');
select pg_temp.eq((select status || '|' || priority from public.tasks where id='00000000-0000-4000-8000-000000000d30'),'in_progress|high','stale task write does not overwrite');
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e05'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"sync_revision":44}''::jsonb)', :'rev2'), 'bad_sync_write');
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e06'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"source_type":"plan_step","source_id":"00000000-0000-4000-8000-000000000d99"}''::jsonb)', :'rev2'), 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''tasks'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"x","recurrence_of":"00000000-0000-4000-8000-000000000d99"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''crm_activities'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"kind":"note","author_member_id":"00000000-0000-4000-8000-000000000d20"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''comms_log'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"channel":"email","logged_by_member_id":"00000000-0000-4000-8000-000000000d20"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''finance_decisions'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"x","author_member_id":"00000000-0000-4000-8000-000000000d20"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''plans'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"x","activated_at":"2026-12-01T00:00:00Z"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''finance_commitments'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"committed":"1","called":"1"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''approvals'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"subject_type":"tasks","subject_id":"00000000-0000-4000-8000-000000000d30","requested_by_member_id":"00000000-0000-4000-8000-000000000d20"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(gen_random_uuid(),''documents'',gen_random_uuid(),''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"x","current_version_id":"00000000-0000-4000-8000-000000000d99"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e07'',''not_a_table'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{}''::jsonb)', 'bad_sync_write');

-- The old direct write path is closed to members.
select pg_temp.refused('insert into public.tasks(organization_id,title) values (''00000000-0000-4000-8000-000000000d10'',''direct'')', '42501');
select pg_temp.refused('update public.tasks set status=''blocked'' where id=''00000000-0000-4000-8000-000000000d30''', '42501');
select pg_temp.refused('delete from public.tasks where id=''00000000-0000-4000-8000-000000000d30''', '42501');

-- A member role cannot delete work rows even through the server admission RPC.
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d02', true);
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e08'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',%s,''delete'',''{}''::jsonb)', :'rev2'), 'access_denied');

-- The owner can delete exactly once; retrying that delete replays it, while a
-- new insert under the tombstoned row key remains a key conflict.
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d01', true);
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e09','tasks','00000000-0000-4000-8000-000000000d30',
  '00000000-0000-4000-8000-000000000d10',:'rev2'::bigint,'delete','{}'::jsonb
) as deleted \gset
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e09','tasks','00000000-0000-4000-8000-000000000d30',
  '00000000-0000-4000-8000-000000000d10',:'rev2'::bigint,'delete','{}'::jsonb
) as delete_retry \gset
select pg_temp.eq(:'delete_retry'::jsonb ->> 'revision', :'deleted'::jsonb ->> 'revision', 'delete exact retry replays');
select pg_temp.eq((select count(*)::text from public.tasks where id='00000000-0000-4000-8000-000000000d30'),'0','delete removes row');
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e10'',''tasks'',''00000000-0000-4000-8000-000000000d30'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"title":"Resurrected"}''::jsonb)', 'key_conflict');
reset role;
select pg_temp.eq((select count(*)::text from ops_private.ops_row_sync_tombstones where table_name='tasks' and row_id='00000000-0000-4000-8000-000000000d30'),'1','delete writes tombstone');

-- Notifications are not insertable through the shared path; the owning member
-- may only compare-write read_at, never another member's row or other fields.
insert into public.notifications(id,organization_id,member_id,kind,title_en,title_fr) values
  ('00000000-0000-4000-8000-000000000d40','00000000-0000-4000-8000-000000000d10','00000000-0000-4000-8000-000000000d20','test','Task ready','Tâche prête');
select sync_revision as note_rev from public.notifications where id='00000000-0000-4000-8000-000000000d40' \gset
set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000d01';
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e11'',''notifications'',''00000000-0000-4000-8000-000000000d41'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"kind":"x","title_en":"x","title_fr":"x"}''::jsonb)', 'bad_sync_write');
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e12','notifications','00000000-0000-4000-8000-000000000d40',
  '00000000-0000-4000-8000-000000000d10',:'note_rev'::bigint,'update',
  '{"read_at":"2026-12-14T12:00:00Z"}'::jsonb
) as note_result \gset
select pg_temp.eq((select (read_at is not null)::text from public.notifications where id='00000000-0000-4000-8000-000000000d40'),'true','own notification read_at writes');
select pg_temp.refused('update public.notifications set read_at=null where id=''00000000-0000-4000-8000-000000000d40''', '42501');
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e13'',''notifications'',''00000000-0000-4000-8000-000000000d40'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"title_en":"Forged"}''::jsonb)', (:'note_result'::jsonb ->> 'revision')), 'bad_sync_write');
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d02', true);
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e14'',''notifications'',''00000000-0000-4000-8000-000000000d40'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"read_at":null}''::jsonb)', (:'note_result'::jsonb ->> 'revision')), 'access_denied');
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d01', true);

-- Plan activation remains one server transaction through compare-and-write:
-- the activation update derives every missing step task and stamps its time.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e17','plans','00000000-0000-4000-8000-000000000d51',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"title":"Activation plan","status":"draft","origin":"manual"}'::jsonb
) as activation_plan \gset
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e18','plan_steps','00000000-0000-4000-8000-000000000d52',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"plan_id":"00000000-0000-4000-8000-000000000d51","position":1,"title":"First step","offset_days":2}'::jsonb
) as activation_step \gset
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e19','plans','00000000-0000-4000-8000-000000000d51',
  '00000000-0000-4000-8000-000000000d10',(:'activation_plan'::jsonb ->> 'revision')::bigint,'update',
  '{"status":"active","activation_start":"2026-12-01"}'::jsonb
) as activation_update \gset
select pg_temp.eq((select status || '|' || activation_start::text || '|' || (activated_at is not null)::text from public.plans where id='00000000-0000-4000-8000-000000000d51'),
  'active|2026-12-01|true','plan activation writes server facts');
select pg_temp.eq((select count(*)::text from public.tasks where organization_id='00000000-0000-4000-8000-000000000d10' and source_type='plan_step' and source_id='00000000-0000-4000-8000-000000000d52'),
  '1','plan activation derives the step task');
select pg_temp.eq((select (sync_revision is not null)::text from public.tasks where source_type='plan_step' and source_id='00000000-0000-4000-8000-000000000d52'),
  'true','server-derived tasks carry sync revisions');

-- The server ordering RPC changes only server-owned positions, so it does not
-- consume the client-mutation revision those steps' rows carry.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e26','plan_steps','00000000-0000-4000-8000-000000000d53',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"plan_id":"00000000-0000-4000-8000-000000000d51","position":2,"title":"Second step","offset_days":3}'::jsonb
) as second_step \gset
select sync_revision as first_step_rev from public.plan_steps where id='00000000-0000-4000-8000-000000000d52' \gset
select sync_revision as second_step_rev from public.plan_steps where id='00000000-0000-4000-8000-000000000d53' \gset
select public.ops_move_plan_step('00000000-0000-4000-8000-000000000d52',2) as moved \gset
select pg_temp.eq((select position::text from public.plan_steps where id='00000000-0000-4000-8000-000000000d52'),'2','plan step ordering RPC moves the step');
select pg_temp.eq((select sync_revision::text from public.plan_steps where id='00000000-0000-4000-8000-000000000d52'),:'first_step_rev','ordering does not consume first step revision');
select pg_temp.eq((select sync_revision::text from public.plan_steps where id='00000000-0000-4000-8000-000000000d53'),:'second_step_rev','ordering does not consume second step revision');

-- A document version's server-owned pointer update does not consume the
-- document's client-mutation revision, so the deferred activation/status write
-- can compare against the revision returned by the document insert.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e20','documents','00000000-0000-4000-8000-000000000d60',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"title":"Governance note","status":"draft","tags":["governance","urgent"]}'::jsonb
) as document_insert \gset
insert into public.document_versions(id,organization_id,document_id,version_no,storage_path,content,content_hash)
values ('00000000-0000-4000-8000-000000000d61','00000000-0000-4000-8000-000000000d10','00000000-0000-4000-8000-000000000d60',1,
        '00000000-0000-4000-8000-000000000d10/00000000-0000-4000-8000-000000000d60/v1','words',
        encode(sha256(convert_to('words','UTF8')),'hex'));
select pg_temp.eq((select sync_revision::text from public.documents where id='00000000-0000-4000-8000-000000000d60'),
  :'document_insert'::jsonb ->> 'revision','version pointer keeps document revision');
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e21','documents','00000000-0000-4000-8000-000000000d60',
  '00000000-0000-4000-8000-000000000d10',(:'document_insert'::jsonb ->> 'revision')::bigint,'update',
  '{"status":"active"}'::jsonb
) as document_activate \gset
select pg_temp.eq((select status from public.documents where id='00000000-0000-4000-8000-000000000d60'),'active','document activates after server version pointer');
select pg_temp.eq((select tags::text from public.documents where id='00000000-0000-4000-8000-000000000d60'),'{governance,urgent}','json arrays populate text arrays');

-- Numeric text keeps its exact scale through jsonb_populate_record.
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e25','finance_entities','00000000-0000-4000-8000-000000000d90',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"legal_name":"Exact Holdings","ownership_pct":"12.34"}'::jsonb
) as finance_insert \gset
select pg_temp.eq((select ownership_pct::text from public.finance_entities where id='00000000-0000-4000-8000-000000000d90'),'12.34','numeric text populates exactly');

-- Approval requests keep their requester/decision stamps server-owned while a
-- manager can decide through the narrow compare-write update shape.
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d02', true);
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e22','approvals','00000000-0000-4000-8000-000000000d70',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"subject_type":"plans","subject_id":"00000000-0000-4000-8000-000000000d51","note":"Please review"}'::jsonb
) as approval_insert \gset
select pg_temp.eq((select (requested_by_member_id = '00000000-0000-4000-8000-000000000d21')::text from public.approvals where id='00000000-0000-4000-8000-000000000d70'),
  'true','approval requester is server stamped');
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d01', true);
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e23','approvals','00000000-0000-4000-8000-000000000d70',
  '00000000-0000-4000-8000-000000000d10',(:'approval_insert'::jsonb ->> 'revision')::bigint,'update',
  '{"status":"approved","note":"Fine"}'::jsonb
) as approval_decision \gset
select pg_temp.eq((select status || '|' || (decided_by_member_id = '00000000-0000-4000-8000-000000000d20')::text || '|' || (decided_at is not null)::text from public.approvals where id='00000000-0000-4000-8000-000000000d70'),
  'approved|true|true','approval decision is server stamped');

-- Assistant origin is immutable after admission.
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000d01', true);
select public.ops_row_sync_write(
  '00000000-0000-4000-8000-000000000e15','plans','00000000-0000-4000-8000-000000000d50',
  '00000000-0000-4000-8000-000000000d10',null,'insert',
  '{"title":"Plan","status":"draft","origin":"manual"}'::jsonb
) as plan_result \gset
select pg_temp.refused(format('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e16'',''plans'',''00000000-0000-4000-8000-000000000d50'',''00000000-0000-4000-8000-000000000d10'',%s,''update'',''{"origin":"helm"}''::jsonb)', (:'plan_result'::jsonb ->> 'revision')), 'origin_by_server');
select pg_temp.refused('select public.ops_row_sync_write(''00000000-0000-4000-8000-000000000e24'',''comms_drafts'',''00000000-0000-4000-8000-000000000d80'',''00000000-0000-4000-8000-000000000d10'',null,''insert'',''{"subject":"Forged","origin":"helm"}''::jsonb)', 'origin_by_server');

rollback;

select 'ops row sync passed' as result;
