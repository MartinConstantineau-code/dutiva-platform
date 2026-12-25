begin;
insert into public.sentinel_memories (organization_id, user_id, kind, text, source)
values ('7e170021-7e17-47e1-87e1-7e1700210002', '7e170021-7e17-47e1-87e1-7e1700210001', 'context', 'race memory', 'vigil');
select pg_sleep(1);
commit;
