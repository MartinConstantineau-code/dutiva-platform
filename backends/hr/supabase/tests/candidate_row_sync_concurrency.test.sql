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

insert into auth.users(id) values ('00000000-0000-4000-8000-00000000e001');
insert into public.organizations(id,name) values ('00000000-0000-4000-8000-00000000e0f0','Maple');
insert into public.hr_job_postings(id,organization_id,title,department,location,type,description,work_sample_scenario)
 values ('00000000-0000-4000-8000-00000000e0f1','00000000-0000-4000-8000-00000000e0f0','Baker','Kitchen','Ottawa','Full-time','Bake','');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000e001';
set local request.jwt.claim.role = 'authenticated';

-- Profile insert, exact retry, key conflict, compare-and-write, and direct closure.
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e101','candidate_profiles','00000000-0000-4000-8000-00000000e111',null,
 '{"name":"Ada","email":"ada@example.ca","headline":"First"}'::jsonb,false) as profile_first \gset
select (:'profile_first'::jsonb ->> 'revision')::bigint as profile_rev1 \gset
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e101','candidate_profiles','00000000-0000-4000-8000-00000000e111',null,
 '{"name":"Ada","email":"ada@example.ca","headline":"First"}'::jsonb,false) as profile_retry \gset
select pg_temp.eq(:'profile_retry'::jsonb ->> 'revision', :'profile_rev1'::text, 'profile exact retry replays its revision');
select pg_temp.eq((select count(*)::text from public.candidate_profiles where id='00000000-0000-4000-8000-00000000e111'), '1', 'profile retry writes once');
select pg_temp.refused('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e101'', ''candidate_profiles'', ''00000000-0000-4000-8000-00000000e111'', null, ''{"name":"Ada","email":"ada@example.ca","headline":"Different"}''::jsonb, false)', 'key_conflict');
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e102','candidate_profiles','00000000-0000-4000-8000-00000000e111',:'profile_rev1'::bigint,
 '{"name":"Ada","email":"ada@example.ca","headline":"Second"}'::jsonb,false) as profile_update \gset
select (:'profile_update'::jsonb ->> 'revision')::bigint as profile_rev2 \gset
select pg_temp.eq((:'profile_rev2' > :'profile_rev1')::text, 'true', 'profile revision advances');
select pg_temp.eq((select headline from public.candidate_profiles where id='00000000-0000-4000-8000-00000000e111'), 'Second', 'profile update stored');
select pg_temp.refused(format('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e103'', ''candidate_profiles'', ''00000000-0000-4000-8000-00000000e111'', %s, ''{"name":"Ada","email":"ada@example.ca","headline":"Stale"}''::jsonb, false)', :'profile_rev1'), 'sync_conflict');
select pg_temp.refused('update public.candidate_profiles set headline=''direct'' where id=''00000000-0000-4000-8000-00000000e111''', '42501');

-- Application insert, exact retry, withdrawal, and stale-base conflict.
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e104','candidate_applications','00000000-0000-4000-8000-00000000e112',null,
 jsonb_build_object('candidate_id','00000000-0000-4000-8000-00000000e111','job_posting_id','00000000-0000-4000-8000-00000000e0f1','submitted_resume','Resume','status','submitted'),false) as app_first \gset
select (:'app_first'::jsonb ->> 'revision')::bigint as app_rev1 \gset
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e104','candidate_applications','00000000-0000-4000-8000-00000000e112',null,
 jsonb_build_object('candidate_id','00000000-0000-4000-8000-00000000e111','job_posting_id','00000000-0000-4000-8000-00000000e0f1','submitted_resume','Resume','status','submitted'),false) as app_retry \gset
select pg_temp.eq(:'app_retry'::jsonb ->> 'revision', :'app_rev1'::text, 'application exact retry replays its revision');
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e105','candidate_applications','00000000-0000-4000-8000-00000000e112',:'app_rev1'::bigint,
 jsonb_build_object('candidate_id','00000000-0000-4000-8000-00000000e111','job_posting_id','00000000-0000-4000-8000-00000000e0f1','submitted_resume','Resume','status','withdrawn'),false) as app_withdraw \gset
select pg_temp.eq((select status from public.candidate_applications where id='00000000-0000-4000-8000-00000000e112'), 'withdrawn', 'withdrawal stored');
select pg_temp.refused(format('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e106'', ''candidate_applications'', ''00000000-0000-4000-8000-00000000e112'', %s, ''{"status":"withdrawn"}''::jsonb, false)', :'app_rev1'), 'sync_conflict');
select pg_temp.refused('insert into public.candidate_applications(candidate_id,job_posting_id,submitted_resume) values (''00000000-0000-4000-8000-00000000e111'',''00000000-0000-4000-8000-00000000e0f1'',''direct'')', '42501');

-- Agent settings use the user id as the row id and preserve compare-and-write.
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e107','candidate_agent_settings','00000000-0000-4000-8000-00000000e001',null,
 '{"enabled":true,"autonomy":"review","keywords":["baker"],"locations":["Ottawa"],"remote_ok":true,"min_match_score":70,"boards":[],"daily_apply_cap":5}'::jsonb,false) as settings_first \gset
select (:'settings_first'::jsonb ->> 'revision')::bigint as settings_rev1 \gset
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e108','candidate_agent_settings','00000000-0000-4000-8000-00000000e001',:'settings_rev1'::bigint,
 '{"enabled":true,"autonomy":"review","keywords":["baker","pastry"],"locations":["Ottawa"],"remote_ok":true,"min_match_score":70,"boards":[],"daily_apply_cap":5}'::jsonb,false) as settings_update \gset
select pg_temp.eq((select keywords::text from public.candidate_agent_settings where user_id='00000000-0000-4000-8000-00000000e001'), '{baker,pastry}', 'settings update stored');
select pg_temp.refused(format('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e109'', ''candidate_agent_settings'', ''00000000-0000-4000-8000-00000000e001'', %s, ''{"enabled":false}''::jsonb, false)', :'settings_rev1'), 'sync_conflict');
select pg_temp.refused('update public.candidate_agent_settings set enabled=false where user_id=''00000000-0000-4000-8000-00000000e001''', '42501');

reset role;
insert into public.candidate_discovered_jobs(id,candidate_id,source,external_id,board_slug)
 values ('00000000-0000-4000-8000-00000000e121','00000000-0000-4000-8000-00000000e111','greenhouse','job-1','maple');
insert into public.candidate_external_applications(id,candidate_id,discovered_job_id)
 values ('00000000-0000-4000-8000-00000000e122','00000000-0000-4000-8000-00000000e111','00000000-0000-4000-8000-00000000e121');
select sync_revision as package_rev1 from public.candidate_external_applications where id='00000000-0000-4000-8000-00000000e122' \gset
set role authenticated;
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e10a','candidate_external_applications','00000000-0000-4000-8000-00000000e122',:'package_rev1'::bigint,
 '{"status":"skipped"}'::jsonb,false) as package_skip \gset
select pg_temp.eq((select status from public.candidate_external_applications where id='00000000-0000-4000-8000-00000000e122'), 'skipped', 'package skip stored');
select pg_temp.refused(format('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e10b'', ''candidate_external_applications'', ''00000000-0000-4000-8000-00000000e122'', %s, ''{"status":"skipped"}''::jsonb, false)', :'package_rev1'), 'sync_conflict');
select pg_temp.refused('update public.candidate_external_applications set status=''skipped'' where id=''00000000-0000-4000-8000-00000000e122''', '42501');

reset role;
-- A package whose external outcome is uncertain may still be closed by the
-- candidate, but may not be sent again by the product.
insert into public.candidate_discovered_jobs(id,candidate_id,source,external_id,board_slug)
 values ('00000000-0000-4000-8000-00000000e123','00000000-0000-4000-8000-00000000e111','greenhouse','job-2','maple');
insert into public.candidate_external_applications(id,candidate_id,discovered_job_id)
 values ('00000000-0000-4000-8000-00000000e124','00000000-0000-4000-8000-00000000e111','00000000-0000-4000-8000-00000000e123');
update public.candidate_external_applications
   set status='unconfirmed', channel='greenhouse_api', error='submission_outcome_unconfirmed'
 where id='00000000-0000-4000-8000-00000000e124';
update public.candidate_discovered_jobs set status='unconfirmed'
 where id='00000000-0000-4000-8000-00000000e123';
select sync_revision as unconfirmed_rev from public.candidate_external_applications where id='00000000-0000-4000-8000-00000000e124' \gset
set role authenticated;
select pg_temp.refused(format('select public.candidate_row_sync_write(''00000000-0000-4000-8000-00000000e10e'', ''candidate_external_applications'', ''00000000-0000-4000-8000-00000000e124'', %s, ''{"status":"skipped"}''::jsonb, false)', :'unconfirmed_rev'), 'application_closed');
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e10d','candidate_external_applications','00000000-0000-4000-8000-00000000e124',:'unconfirmed_rev'::bigint,
 '{"status":"closed"}'::jsonb,false) as unconfirmed_close \gset
select pg_temp.eq((select status from public.candidate_external_applications where id='00000000-0000-4000-8000-00000000e124'), 'closed', 'unconfirmed package close stored');

-- Profile deletion is compare-and-write too; its exact retry is safe after the row is gone.
select sync_revision as delete_base from public.candidate_profiles where id='00000000-0000-4000-8000-00000000e111' \gset
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e10c','candidate_profiles','00000000-0000-4000-8000-00000000e111',:'delete_base'::bigint,
 '{}'::jsonb,true) as profile_delete \gset
select pg_temp.eq((select count(*)::text from public.candidate_profiles where id='00000000-0000-4000-8000-00000000e111'), '0', 'profile delete stored');
select public.candidate_row_sync_write(
 '00000000-0000-4000-8000-00000000e10c','candidate_profiles','00000000-0000-4000-8000-00000000e111',:'delete_base'::bigint,
 '{}'::jsonb,true) as profile_delete_retry \gset
select pg_temp.eq(:'profile_delete_retry'::jsonb ->> 'revision', :'profile_delete'::jsonb ->> 'revision', 'delete exact retry replays');
rollback;
