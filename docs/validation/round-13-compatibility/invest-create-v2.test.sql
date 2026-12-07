-- Disposable DB only: round 12 candidate then round 13 create candidate.
begin;
insert into auth.users(id) values
 ('00000000-0000-4000-8000-000000001301'),
 ('00000000-0000-4000-8000-000000001302');
insert into public.invest_access(user_id) values ('00000000-0000-4000-8000-000000001301'),('00000000-0000-4000-8000-000000001302');
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000001301';
set local request.jwt.claim.role = 'authenticated';
do $$
declare
 m uuid := '00000000-0000-4000-8000-000000001311';
 other_m uuid := '00000000-0000-4000-8000-000000001312';
 op uuid := '00000000-0000-4000-8000-000000001321';
 fields jsonb := '{"kind":"fact","text":"Synthetic content","source":"member_entered"}';
 r jsonb;
begin
 if has_function_privilege('authenticated','public.invest_memory_v2_create(uuid,uuid,bigint,boolean,jsonb)','execute')
    or has_function_privilege('anon','public.invest_memory_v2_create(uuid,uuid,bigint,boolean,jsonb)','execute')
 then raise exception 'candidate exposed'; end if;
 r := public.invest_memory_v2_create(op,m,0,true,fields);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'true'
 then raise exception 'fresh create failed'; end if;
 perform public.invest_memory_v2_apply('00000000-0000-4000-8000-000000001322','revoke_all',null,null,null,null);
 r := public.invest_memory_v2_create(op,m,0,true,fields);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'false'
 then raise exception 'old create replay restored consent'; end if;
 r := public.invest_memory_v2_create(op,m,0,true,fields || '{"text":"Changed"}');
 if r->>'result' is distinct from 'key_conflict' then raise exception 'altered retry accepted'; end if;
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001323',other_m,0,true,fields);
 if r->>'result' is distinct from 'stale' or r->'state' is distinct from 'null'::jsonb
 then raise exception 'stale new create allowed'; end if;
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001324',other_m,1,false,fields);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'false'
 then raise exception 'fresh no-consent create failed'; end if;
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001325',m,1,true,fields);
 if r->>'result' is distinct from 'denied' then raise exception 'existing id overwritten'; end if;
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001326',
 '00000000-0000-4000-8000-000000001313',1,true,fields || '{"source":"imported"}');
 if r->>'result' is distinct from 'denied' then raise exception 'imported grant allowed'; end if;
 begin
  perform public.invest_memory_v2_create('00000000-0000-4000-8000-000000001327',
  '00000000-0000-4000-8000-000000001314',1,true,fields || '{"user_id":"wrong"}');
  raise exception 'owner injection allowed';
 exception when invalid_parameter_value then null;
 end;
 update public.invest_memory_items set deleted_at=now() where id=m;
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001328',m,1,true,fields);
 if r->>'result' is distinct from 'denied' or r#>>'{state,deleted}' is distinct from 'true'
 then raise exception 'tombstone overwritten'; end if;
 if exists (select 1 from public.invest_memory_consent_receipts where request::text like '%Synthetic content%')
 then raise exception 'raw text retained'; end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000001302',true);
 r := public.invest_memory_v2_create('00000000-0000-4000-8000-000000001329',other_m,0,true,fields);
 if r->>'result' is distinct from 'denied' or r->'state' is distinct from 'null'::jsonb
 then raise exception 'other owner row exposed'; end if;
end $$;
rollback;
