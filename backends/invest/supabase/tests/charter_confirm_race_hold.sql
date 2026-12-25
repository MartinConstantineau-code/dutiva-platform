-- Hold the withdraw row lock in an open transaction. The runner waits for the
-- relation lock belonging to this backend before starting confirm.
insert into public.charter_confirm_race_sync select pg_backend_pid();
begin;
update public.invest_charters
   set status = 'superseded'
 where id = '20202020-0000-4000-8000-0000000000d2'
   and user_id = '20202020-0000-4000-8000-000000000001'
   and status = 'signed'
   and stress_edit = true
   and confirmed_at is null;
select pg_sleep(0.8);
commit;
