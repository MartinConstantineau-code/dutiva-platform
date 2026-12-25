begin;
insert into public.portal_journal_entries (user_id, body, local_day)
values ('00000000-0000-4000-8000-00000000e711', 'concurrent write', '2026-12-13');
select pg_sleep(1);
commit;
