-- Disposable database ONLY, after loading the candidate SQL as owner.
-- This tests v2 existing-row transactions, not the old-client cutover.
begin;
insert into auth.users(id) values
 ('00000000-0000-4000-8000-000000001201'),('00000000-0000-4000-8000-000000001202');
insert into public.invest_access(user_id) values ('00000000-0000-4000-8000-000000001201');
insert into public.invest_memory_items(id,user_id,kind,text,source,confirmed_at)
values ('00000000-0000-4000-8000-000000001211','00000000-0000-4000-8000-000000001201','fact','Synthetic','member_entered',now()),
 ('00000000-0000-4000-8000-000000001212','00000000-0000-4000-8000-000000001201','fact','Synthetic draft','model_proposed',null),
 ('00000000-0000-4000-8000-000000001213','00000000-0000-4000-8000-000000001202','fact','Other owner','member_entered',now());
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000001201';
set local request.jwt.claim.role = 'authenticated';
create function pg_temp.claim(n int, action text, memory uuid,
 epoch bigint default null, revision bigint default null, allow boolean default null)
 returns jsonb language sql as $$
 select public.invest_memory_v2_apply(
  ('00000000-0000-4000-8000-0000000013'||lpad(n::text,2,'0'))::uuid,
  action,memory,epoch,revision,allow)
$$;
do $$
declare
 m uuid := '00000000-0000-4000-8000-000000001211';
 d uuid := '00000000-0000-4000-8000-000000001212';
 foreign_m uuid := '00000000-0000-4000-8000-000000001213';
 r jsonb;
begin
 if has_function_privilege('authenticated','public.invest_memory_v2_apply(uuid,text,uuid,bigint,bigint,boolean)','execute')
  or has_function_privilege('anon','public.invest_memory_v2_state(uuid)','execute')
  or has_function_privilege('service_role','public.invest_memory_v2_apply(uuid,text,uuid,bigint,bigint,boolean)','execute')
 then raise exception 'candidate exposed'; end if;
 r := pg_temp.claim(1,'grant',m,0,0);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'true'
 then raise exception 'fresh grant failed'; end if;
 r := pg_temp.claim(2,'withdraw',m);
 if r#>>'{state,consent}' is distinct from 'false' then raise exception 'withdraw failed'; end if;
 r := pg_temp.claim(1,'grant',m,0,0);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'false'
 then raise exception 'replay restored consent'; end if;
 if pg_temp.claim(3,'grant',m,0,0)->>'result' is distinct from 'stale'
 then raise exception 'stale grant allowed'; end if;
 if pg_temp.claim(1,'withdraw',m)->>'result' is distinct from 'key_conflict'
 then raise exception 'altered replay accepted'; end if;
 if pg_temp.claim(4,'grant',foreign_m,0,0)->>'result' is distinct from 'not_found'
 then raise exception 'foreign row exposed'; end if;
 r := pg_temp.claim(5,'confirm',d,0,0,false);
 if r->>'result' is distinct from 'ok' or r#>>'{state,confirmed}' is distinct from 'true'
  or r#>>'{state,consent}' is distinct from 'false'
 then raise exception 'explicit no-consent confirmation failed'; end if;
 if pg_temp.claim(6,'confirm',d,0,1,true)->>'result' is distinct from 'already_confirmed'
 then raise exception 'second confirmation accepted'; end if;
 r := pg_temp.claim(7,'revoke_all',null);
 if r->>'epoch' is distinct from '1' then raise exception 'epoch did not advance'; end if;
 if pg_temp.claim(8,'grant',m,0,2)->>'result' is distinct from 'stale'
 then raise exception 'stale account version allowed'; end if;
 r := pg_temp.claim(9,'grant',m,1,3);
 if r->>'result' is distinct from 'ok' or r#>>'{state,consent}' is distinct from 'true'
 then raise exception 'fresh post-withdrawal grant failed'; end if;
 if pg_temp.claim(7,'revoke_all',null)->>'epoch' is distinct from '1'
 then raise exception 'replayed global withdrawal advanced epoch'; end if;
 if public.invest_memory_v2_state(m)#>>'{state,consent}' is distinct from 'true'
 then raise exception 'replayed global withdrawal mutated fresh grant'; end if;
end $$;
rollback;
