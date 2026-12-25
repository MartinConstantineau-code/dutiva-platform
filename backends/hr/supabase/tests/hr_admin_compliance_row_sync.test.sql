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
  ('00000000-0000-4000-8000-00000000c001'),
  ('00000000-0000-4000-8000-00000000c002');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000c010','Admin Compliance','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000c010','00000000-0000-4000-8000-00000000c001','admin','active'),
  ('00000000-0000-4000-8000-00000000c010','00000000-0000-4000-8000-00000000c002','member','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000c001';

-- A policy inserts once, exact-retries once, updates by base revision, and
-- refuses a stale overwrite or direct write bypass.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000c101','hr_policies','00000000-0000-4000-8000-00000000c111',
 '00000000-0000-4000-8000-00000000c010',null,
 '{"name":"Leave policy","status":"up_to_date","last_reviewed":"2026-12-01"}'::jsonb) as policy_first \gset
select (:'policy_first'::jsonb ->> 'revision')::bigint as policy_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000c101','hr_policies','00000000-0000-4000-8000-00000000c111',
 '00000000-0000-4000-8000-00000000c010',null,
 '{"name":"Leave policy","status":"up_to_date","last_reviewed":"2026-12-01"}'::jsonb) as policy_retry \gset
select pg_temp.eq(:'policy_retry'::jsonb ->> 'revision', :'policy_rev1'::text, 'policy exact retry replays revision');
select pg_temp.eq((select count(*)::text from public.hr_policies where id='00000000-0000-4000-8000-00000000c111'), '1', 'policy retry writes once');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c101'', ''hr_policies'', ''00000000-0000-4000-8000-00000000c111'', ''00000000-0000-4000-8000-00000000c010'', null, ''{"name":"Different"}''::jsonb)', 'key_conflict');
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000c102','hr_policies','00000000-0000-4000-8000-00000000c111',
 '00000000-0000-4000-8000-00000000c010',:'policy_rev1'::bigint,
 '{"name":"Leave policy","status":"needs_review","last_reviewed":"2026-12-01"}'::jsonb) as policy_update \gset
select (:'policy_update'::jsonb ->> 'revision')::bigint as policy_rev2 \gset
select pg_temp.eq((:'policy_rev2' > :'policy_rev1')::text, 'true', 'policy revision advances');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c103'', ''hr_policies'', ''00000000-0000-4000-8000-00000000c111'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"status":"missing"}''::jsonb)', :'policy_rev1'), 'sync_conflict');
select pg_temp.eq((select status from public.hr_policies where id='00000000-0000-4000-8000-00000000c111'), 'needs_review', 'stale policy write does not overwrite');
select pg_temp.refused('insert into public.hr_policies(organization_id,name) values (''00000000-0000-4000-8000-00000000c010'',''direct'')', '42501');
select pg_temp.refused('update public.hr_policies set status=''missing'' where id=''00000000-0000-4000-8000-00000000c111''', '42501');
select pg_temp.refused('delete from public.hr_policies where id=''00000000-0000-4000-8000-00000000c111''', '42501');

-- Obligations use the same admission boundary.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000c104','hr_obligations','00000000-0000-4000-8000-00000000c112',
 '00000000-0000-4000-8000-00000000c010',null,
 '{"title":"File WSIB report","area":"safety","jurisdiction":"Ontario","status":"in_progress"}'::jsonb) as obligation_first \gset
select (:'obligation_first'::jsonb ->> 'revision')::bigint as obligation_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000c105','hr_obligations','00000000-0000-4000-8000-00000000c112',
 '00000000-0000-4000-8000-00000000c010',:'obligation_rev1'::bigint,
 '{"title":"File WSIB report","area":"safety","jurisdiction":"Ontario","status":"ok","evidence":"Filed 2026-12-14"}'::jsonb) as obligation_update \gset
select pg_temp.eq((select status from public.hr_obligations where id='00000000-0000-4000-8000-00000000c112'), 'ok', 'obligation update stored');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c106'', ''hr_obligations'', ''00000000-0000-4000-8000-00000000c112'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"status":"in_progress"}''::jsonb)', :'obligation_rev1'), 'sync_conflict');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c107'', ''hr_policies'', ''00000000-0000-4000-8000-00000000c113'', ''00000000-0000-4000-8000-00000000c010'', null, ''{"name":"Bad","last_reminder_sent_at":"2026-12-14T00:00:00Z"}''::jsonb)', 'bad_sync_write');

-- Members may write collaborative tasks, but not admin-owned policies.
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000c002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000c108'', ''hr_policies'', ''00000000-0000-4000-8000-00000000c111'', ''00000000-0000-4000-8000-00000000c010'', %s, ''{"status":"missing"}''::jsonb)', :'policy_rev2'), 'access_denied');
rollback;

select 'hr admin compliance row sync passed' as result;
