begin;
insert into public.helm_memories (organization_id, member_id, kind, key, value, source)
values ('7e170021-7e17-47e1-87e1-7e1700210002', '7e170021-7e17-47e1-87e1-7e1700210003', 'fact', 'race', 'race memory', 'helm');
select pg_sleep(1);
commit;
