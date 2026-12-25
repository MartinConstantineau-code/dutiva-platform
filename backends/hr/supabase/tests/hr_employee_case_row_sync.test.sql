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
  ('00000000-0000-4000-8000-00000000d001'),
  ('00000000-0000-4000-8000-00000000d002');
insert into public.organizations(id,name,plan,subscription_status) values
  ('00000000-0000-4000-8000-00000000d010','People Cases','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000d010','00000000-0000-4000-8000-00000000d001','admin','active'),
  ('00000000-0000-4000-8000-00000000d010','00000000-0000-4000-8000-00000000d002','member','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000d001';

-- Employee insert exact retry, base-compared update, stale conflict and direct closure.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000d101','employees','00000000-0000-4000-8000-00000000d111',
 '00000000-0000-4000-8000-00000000d010',null,
 '{"name":"Ada Lovelace","title":"Engineer","email":"ada@example.test","jurisdiction":"Ontario","status":"active","employment_type":"full_time"}'::jsonb) as employee_first \gset
select (:'employee_first'::jsonb ->> 'revision')::bigint as employee_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000d101','employees','00000000-0000-4000-8000-00000000d111',
 '00000000-0000-4000-8000-00000000d010',null,
 '{"name":"Ada Lovelace","title":"Engineer","email":"ada@example.test","jurisdiction":"Ontario","status":"active","employment_type":"full_time"}'::jsonb) as employee_retry \gset
select pg_temp.eq(:'employee_retry'::jsonb ->> 'revision', :'employee_rev1'::text, 'employee exact retry replays revision');
select pg_temp.eq((select count(*)::text from public.employees where id='00000000-0000-4000-8000-00000000d111'), '1', 'employee retry writes once');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d101'', ''employees'', ''00000000-0000-4000-8000-00000000d111'', ''00000000-0000-4000-8000-00000000d010'', null, ''{"name":"Different"}''::jsonb)', 'key_conflict');
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000d102','employees','00000000-0000-4000-8000-00000000d111',
 '00000000-0000-4000-8000-00000000d010',:'employee_rev1'::bigint,
 '{"name":"Ada Lovelace","title":"Engineer","email":"ada@example.test","jurisdiction":"Ontario","status":"on_leave","employment_type":"full_time"}'::jsonb) as employee_update \gset
select (:'employee_update'::jsonb ->> 'revision')::bigint as employee_rev2 \gset
select pg_temp.eq((:'employee_rev2' > :'employee_rev1')::text, 'true', 'employee revision advances');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d103'', ''employees'', ''00000000-0000-4000-8000-00000000d111'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"status":"terminated"}''::jsonb)', :'employee_rev1'), 'sync_conflict');
select pg_temp.eq((select status from public.employees where id='00000000-0000-4000-8000-00000000d111'), 'on_leave', 'stale employee write does not overwrite');
select pg_temp.refused('insert into public.employees(organization_id,name,jurisdiction) values (''00000000-0000-4000-8000-00000000d010'',''direct'',''Ontario'')', '42501');
select pg_temp.refused('update public.employees set status=''terminated'' where id=''00000000-0000-4000-8000-00000000d111''', '42501');
select pg_temp.refused('delete from public.employees where id=''00000000-0000-4000-8000-00000000d111''', '42501');

-- Cases use the same admission boundary and may reference the employee.
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000d104','hr_cases','00000000-0000-4000-8000-00000000d112',
 '00000000-0000-4000-8000-00000000d010',null,
 '{"title":"Accommodation plan","case_type":"Accommodation","employee_id":"00000000-0000-4000-8000-00000000d111","jurisdiction":"Ontario","status":"open"}'::jsonb) as case_first \gset
select (:'case_first'::jsonb ->> 'revision')::bigint as case_rev1 \gset
select public.hr_row_sync_write(
 '00000000-0000-4000-8000-00000000d105','hr_cases','00000000-0000-4000-8000-00000000d112',
 '00000000-0000-4000-8000-00000000d010',:'case_rev1'::bigint,
 '{"title":"Accommodation plan","case_type":"Accommodation","employee_id":"00000000-0000-4000-8000-00000000d111","jurisdiction":"Ontario","status":"in_review"}'::jsonb) as case_update \gset
select pg_temp.eq((select status from public.hr_cases where id='00000000-0000-4000-8000-00000000d112'), 'in_review', 'case update stored');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d106'', ''hr_cases'', ''00000000-0000-4000-8000-00000000d112'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"status":"resolved"}''::jsonb)', :'case_rev1'), 'sync_conflict');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d107'', ''employees'', ''00000000-0000-4000-8000-00000000d113'', ''00000000-0000-4000-8000-00000000d010'', null, ''{"name":"Bad","created_by":"00000000-0000-4000-8000-00000000d001"}''::jsonb)', 'bad_sync_write');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000d002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d108'', ''employees'', ''00000000-0000-4000-8000-00000000d111'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"status":"terminated"}''::jsonb)', :'employee_rev2'), 'access_denied');
rollback;

select 'hr employee case row sync passed' as result;
