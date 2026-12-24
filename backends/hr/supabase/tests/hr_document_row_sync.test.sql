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
  ('00000000-0000-4000-8000-00000000d010','Documents Org','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000d010','00000000-0000-4000-8000-00000000d001','admin','active'),
  ('00000000-0000-4000-8000-00000000d010','00000000-0000-4000-8000-00000000d002','member','active');

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000d001';

select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000d101','hr_generated_documents','00000000-0000-4000-8000-00000000d020',
  '00000000-0000-4000-8000-00000000d010',null,
  '{"ref":"DOC-1","title_en":"Termination letter","title_fr":"Lettre de congédiement","template_tid":"termination","template_key":"termination","template_version":"1","jurisdiction":"ON","language":"en","status":"draft","review_status":"not_reviewed","risk":"high","answers_json":{"employee":"Ada"},"current_version":1}'::jsonb
) as first \gset
select (:'first'::jsonb ->> 'revision')::bigint as rev1 \gset
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000d101','hr_generated_documents','00000000-0000-4000-8000-00000000d020',
  '00000000-0000-4000-8000-00000000d010',null,
  '{"ref":"DOC-1","title_en":"Termination letter","title_fr":"Lettre de congédiement","template_tid":"termination","template_key":"termination","template_version":"1","jurisdiction":"ON","language":"en","status":"draft","review_status":"not_reviewed","risk":"high","answers_json":{"employee":"Ada"},"current_version":1}'::jsonb
) as retry \gset
select pg_temp.eq(:'retry'::jsonb ->> 'revision', :'rev1'::text, 'document exact retry replays revision');
select pg_temp.eq((select signature_status from public.hr_generated_documents where id='00000000-0000-4000-8000-00000000d020'),'not_sent','document signature default server controlled');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d101'', ''hr_generated_documents'', ''00000000-0000-4000-8000-00000000d020'', ''00000000-0000-4000-8000-00000000d010'', null, ''{"ref":"DOC-1","title_en":"Different","title_fr":"Different","template_tid":"termination","template_key":"termination","template_version":"1","jurisdiction":"ON"}''::jsonb)', 'key_conflict');
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000d102','hr_generated_documents','00000000-0000-4000-8000-00000000d020',
  '00000000-0000-4000-8000-00000000d010',:'rev1'::bigint,
  '{"status":"approved","review_status":"approved_for_use"}'::jsonb
) as update_result \gset
select (:'update_result'::jsonb ->> 'revision')::bigint as rev2 \gset
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d103'', ''hr_generated_documents'', ''00000000-0000-4000-8000-00000000d020'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"status":"archived"}''::jsonb)', :'rev1'), 'sync_conflict');
select pg_temp.eq((select status from public.hr_generated_documents where id='00000000-0000-4000-8000-00000000d020'),'approved','stale document write does not overwrite');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d104'', ''hr_generated_documents'', ''00000000-0000-4000-8000-00000000d020'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"signature_status":"signed"}''::jsonb)', :'rev2'), 'bad_sync_write');
select pg_temp.refused('insert into public.hr_generated_documents(organization_id,ref,title_en,title_fr,template_tid,template_key,template_version,jurisdiction) values (''00000000-0000-4000-8000-00000000d010'',''DOC-DIRECT'',''x'',''x'',''x'',''x'',''1'',''ON'')', '42501');
select pg_temp.refused('update public.hr_generated_documents set status=''archived'' where id=''00000000-0000-4000-8000-00000000d020''', '42501');
select pg_temp.refused('delete from public.hr_generated_documents where id=''00000000-0000-4000-8000-00000000d020''', '42501');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000d002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000d105'', ''hr_generated_documents'', ''00000000-0000-4000-8000-00000000d020'', ''00000000-0000-4000-8000-00000000d010'', %s, ''{"status":"archived"}''::jsonb)', :'rev2'), 'access_denied');
rollback;

select 'hr document row sync passed' as result;
