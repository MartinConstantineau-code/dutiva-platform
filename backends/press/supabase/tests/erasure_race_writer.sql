begin;
insert into public.press_memories (org_id, user_id, text_en)
values ('7e170021-7e17-47e1-87e1-7e1700210002', '7e170021-7e17-47e1-87e1-7e1700210001', 'race memory');
select pg_sleep(1);
commit;
