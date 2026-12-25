-- Synthetic fixtures only. Apply all migrations to a disposable local DB,
-- then psql -v ON_ERROR_STOP=1 -f this file. Never run on production.
begin;
insert into auth.users(id) values ('00000000-0000-4000-8000-00000000f501'), ('00000000-0000-4000-8000-00000000f502');
insert into public.candidate_profiles(id,user_id) values
 ('00000000-0000-4000-8000-00000000f511','00000000-0000-4000-8000-00000000f501'),
 ('00000000-0000-4000-8000-00000000f512','00000000-0000-4000-8000-00000000f502');
insert into public.candidate_agent_settings(user_id,enabled,autonomy,daily_apply_cap,boards,
 auto_submit_consented_at,auto_submit_consent_version,auto_submit_consented_cap)
values ('00000000-0000-4000-8000-00000000f501',true,'auto_submit',1,
 '[{"ats":"greenhouse","slug":"fixture"}]', '2026-12-07T00:00:00Z','fixture-v1',1);
insert into public.candidate_discovered_jobs(id,candidate_id,source,external_id,board_slug)
select ('00000000-0000-4000-8000-00000000f52'||n)::uuid,
 '00000000-0000-4000-8000-00000000f511','greenhouse',n::text,'fixture' from generate_series(1,3) n;
insert into public.candidate_external_applications(id,candidate_id,discovered_job_id)
select ('00000000-0000-4000-8000-00000000f53'||n)::uuid,
 '00000000-0000-4000-8000-00000000f511',('00000000-0000-4000-8000-00000000f52'||n)::uuid
 from generate_series(1,3) n;
do $$
begin
  if has_function_privilege('authenticated',
   'public.reserve_candidate_submission(uuid,uuid,uuid,boolean,timestamptz,text,text,text,text)','execute')
   or has_function_privilege('anon',
   'public.reserve_candidate_submission(uuid,uuid,uuid,boolean,timestamptz,text,text,text,text)','execute')
   then raise exception 'non-service role can reserve'; end if;
  if has_table_privilege('authenticated','public.candidate_submission_reservations','insert')
   then raise exception 'client can fabricate reservation'; end if;
end $$;
-- Test direct client writes, not only the RPC's privilege boundary.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000f501';
set local request.jwt.claim.role = 'authenticated';
do $$
begin
  begin
    update public.candidate_discovered_jobs set board_slug='other'
      where id='00000000-0000-4000-8000-00000000f521';
    if found then raise exception 'client was allowed to change board'; end if;
  exception when insufficient_privilege then null; end;
  begin
    update public.candidate_external_applications set status='submitted'
      where id='00000000-0000-4000-8000-00000000f531';
    if found then raise exception 'client was allowed to forge submission'; end if;
  exception when insufficient_privilege then null; end;
  if (select board_slug from public.candidate_discovered_jobs
      where id='00000000-0000-4000-8000-00000000f521') <> 'fixture'
    then raise exception 'client changed board'; end if;
  if (select status from public.candidate_external_applications
      where id='00000000-0000-4000-8000-00000000f531') <> 'needs_review'
    then raise exception 'client forged submission'; end if;
end $$;
reset role;
reset request.jwt.claim.sub;
reset request.jwt.claim.role;

create function pg_temp.claim(n int, automatic boolean default true,
  consent_version text default 'fixture-v1', candidate uuid default '00000000-0000-4000-8000-00000000f511',
  board text default 'fixture') returns text language sql as $$
  select public.reserve_candidate_submission(
    '00000000-0000-4000-8000-00000000f501',candidate,
    ('00000000-0000-4000-8000-00000000f53'||n)::uuid,
    automatic,'2026-12-07T00:00:00Z',consent_version,'greenhouse',board,n::text)
$$;
do $$
begin
  if pg_temp.claim(1,true,'stale') <> 'consent_required' then raise exception 'stale consent'; end if;
  if pg_temp.claim(1,true,'fixture-v1','00000000-0000-4000-8000-00000000f512') <> 'not_found' then raise exception 'foreign candidate'; end if;
  if pg_temp.claim(1,true,'fixture-v1','00000000-0000-4000-8000-00000000f511','removed') <> 'board_unverified' then raise exception 'wrong board'; end if;
  update public.candidate_agent_settings set boards='[{"ats":"greenhouse","slug":"other"}]'
   where user_id='00000000-0000-4000-8000-00000000f501';
  if pg_temp.claim(1) <> 'board_changed' then raise exception 'removed board'; end if;
  update public.candidate_agent_settings set boards='[{"ats":"greenhouse","slug":"fixture"}]'
   where user_id='00000000-0000-4000-8000-00000000f501';
  if pg_temp.claim(1) <> 'reserved' then raise exception 'valid claim refused'; end if;
  if pg_temp.claim(1,false) <> 'already_claimed' then raise exception 'duplicate manual send'; end if;
  if pg_temp.claim(2) <> 'cap_reached' then raise exception 'cap exceeded'; end if;
  update public.candidate_agent_settings set autonomy='review',auto_submit_consented_at=null
   where user_id='00000000-0000-4000-8000-00000000f501';
  if pg_temp.claim(2) <> 'consent_required' then raise exception 'withdrawal ignored'; end if;
  if pg_temp.claim(2,false) <> 'reserved' then raise exception 'manual approval refused'; end if;
  if pg_temp.claim(2,false) <> 'already_claimed' then raise exception 'manual duplicate'; end if;
  if has_function_privilege('authenticated',
    'public.settle_candidate_submission(uuid,uuid,text,text,text,text)','execute')
    then raise exception 'client can settle'; end if;
  if public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f533','00000000-0000-4000-8000-00000000f523',
    'submitted','greenhouse_api',null,null) then raise exception 'unreserved settlement'; end if;
  if public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f531','00000000-0000-4000-8000-00000000f522',
    'submitted','greenhouse_api',null,null) then raise exception 'wrong job settlement'; end if;
end $$;
-- Inject a failure on the second write: the app must still be queued.
create function pg_temp.fail_job_settlement() returns trigger language plpgsql as $$
begin raise exception 'injected'; end $$;
create trigger injected_job_settlement before update on public.candidate_discovered_jobs
  for each row execute function pg_temp.fail_job_settlement();
do $$
begin
  begin
    perform public.settle_candidate_submission(
      '00000000-0000-4000-8000-00000000f531','00000000-0000-4000-8000-00000000f521',
      'submitted','greenhouse_api',null,null);
    raise exception 'expected injected failure';
  exception when others then
    if sqlerrm <> 'injected' then raise; end if;
  end;
  if (select status from public.candidate_external_applications
      where id='00000000-0000-4000-8000-00000000f531') <> 'queued'
    then raise exception 'partial settlement'; end if;
end $$;
drop trigger injected_job_settlement on public.candidate_discovered_jobs;
do $$
begin
  if not public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f531','00000000-0000-4000-8000-00000000f521',
    'submitted','greenhouse_api',null,null) then raise exception 'valid settlement denied'; end if;
  if (select status from public.candidate_discovered_jobs
     where id='00000000-0000-4000-8000-00000000f521') <> 'submitted'
    then raise exception 'job not settled'; end if;
  if public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f531','00000000-0000-4000-8000-00000000f521',
    'failed','greenhouse_api',null,null) then raise exception 'settled application overwritten'; end if;

  -- An ambiguous external answer is itself a durable terminal outcome. The
  -- reservation remains, so the package can never be sent a second time, but
  -- the candidate is not left with an untouched `queued` row forever.
  if not public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f532','00000000-0000-4000-8000-00000000f522',
    'unconfirmed','greenhouse_api',null,'submission_outcome_unconfirmed')
    then raise exception 'unconfirmed outcome not durable'; end if;
  if (select status from public.candidate_external_applications
     where id='00000000-0000-4000-8000-00000000f532') <> 'unconfirmed'
    then raise exception 'unconfirmed application not stored'; end if;
  if (select status from public.candidate_discovered_jobs
     where id='00000000-0000-4000-8000-00000000f522') <> 'unconfirmed'
    then raise exception 'unconfirmed job not stored'; end if;
  if (select count(*) from public.candidate_submission_reservations
     where application_id='00000000-0000-4000-8000-00000000f532') <> 1
    then raise exception 'unconfirmed reservation lost'; end if;
  if pg_temp.claim(2,false) <> 'already_claimed' then raise exception 'unconfirmed package could be sent again'; end if;
  if public.settle_candidate_submission(
    '00000000-0000-4000-8000-00000000f532','00000000-0000-4000-8000-00000000f522',
    'submitted','greenhouse_api',null,null) then raise exception 'unconfirmed package overwritten as sent'; end if;
end $$;
rollback;
