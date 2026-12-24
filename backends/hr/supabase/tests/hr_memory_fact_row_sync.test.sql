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
  ('00000000-0000-4000-8000-00000000b010','Memory Facts','pro','active');
insert into public.organization_members(organization_id,user_id,role,status) values
  ('00000000-0000-4000-8000-00000000b010','00000000-0000-4000-8000-00000000b001','admin','active'),
  ('00000000-0000-4000-8000-00000000b010','00000000-0000-4000-8000-00000000b002','member','active');
insert into public.hr_advisor_memory_facts(
  id,organization_id,scope,entity_id,category,statement_en,statement_fr,confidence,source_type,status,advisor_usable
) values (
  '00000000-0000-4000-8000-00000000b020','00000000-0000-4000-8000-00000000b010',
  'person','person-1','employment','original','original','inferred','inference','proposed',true
);
update public.hr_advisor_memory_facts
  set legal_hold_placed_at = timezone('utc', now())
 where id = '00000000-0000-4000-8000-00000000b020';
set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-00000000b001';

select sync_revision as base_revision from public.hr_advisor_memory_facts where id='00000000-0000-4000-8000-00000000b020' \gset
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000b101','hr_advisor_memory_facts','00000000-0000-4000-8000-00000000b020',
  '00000000-0000-4000-8000-00000000b010',:'base_revision'::bigint,
  '{"statement_en":"confirmed correction","statement_fr":"confirmed correction","confidence":"confirmed","confirmed_at":"2026-12-13T20:00:00+00:00","status":"confirmed"}'::jsonb
) as first \gset
select (:'first'::jsonb ->> 'revision')::bigint as rev1 \gset
select public.hr_row_sync_write(
  '00000000-0000-4000-8000-00000000b101','hr_advisor_memory_facts','00000000-0000-4000-8000-00000000b020',
  '00000000-0000-4000-8000-00000000b010',:'base_revision'::bigint,
  '{"statement_en":"confirmed correction","statement_fr":"confirmed correction","confidence":"confirmed","confirmed_at":"2026-12-13T20:00:00+00:00","status":"confirmed"}'::jsonb
) as retry \gset
select pg_temp.eq(:'retry'::jsonb ->> 'revision', :'rev1'::text, 'memory exact retry replays revision');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b101'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b020'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"statement_en":"different facts"}''::jsonb)', :'base_revision'), 'key_conflict');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b102'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b020'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"statement_en":"stale correction"}''::jsonb)', :'base_revision'), 'sync_conflict');
select pg_temp.eq((select statement_en from public.hr_advisor_memory_facts where id='00000000-0000-4000-8000-00000000b020'),'confirmed correction','stale memory write does not overwrite');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b106'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b020'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"forgotten_at":"2026-12-13T20:05:00+00:00","status":"removed","advisor_usable":false}''::jsonb)', :'rev1'), 'legal_hold');
select pg_temp.refused('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b103'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b021'', ''00000000-0000-4000-8000-00000000b010'', null, ''{"scope":"person","entity_id":"x","category":"employment","statement_en":"client-authored","statement_fr":"client-authored","confidence":"inferred","source_type":"manual"}''::jsonb)', 'bad_sync_write');
select pg_temp.refused('insert into public.hr_advisor_memory_facts(organization_id,scope,entity_id,category,statement_en,statement_fr,source_type) values (''00000000-0000-4000-8000-00000000b010'',''person'',''x'',''employment'',''x'',''x'',''manual'')', '42501');
select pg_temp.refused('update public.hr_advisor_memory_facts set statement_en=''direct'' where id=''00000000-0000-4000-8000-00000000b020''', '42501');
select pg_temp.refused('delete from public.hr_advisor_memory_facts where id=''00000000-0000-4000-8000-00000000b020''', '42501');
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b104'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b020'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"statement_en":"x","source_type":"manual"}''::jsonb)', :'rev1'), 'bad_sync_write');

select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000b002', true);
select pg_temp.refused(format('select public.hr_row_sync_write(''00000000-0000-4000-8000-00000000b105'', ''hr_advisor_memory_facts'', ''00000000-0000-4000-8000-00000000b020'', ''00000000-0000-4000-8000-00000000b010'', %s, ''{"statement_en":"member"}''::jsonb)', :'rev1'), 'access_denied');
rollback;

select 'hr memory fact row sync passed' as result;
