-- Hold the question's advisory key with a session-level lock. The marker is
-- autocommitted and visible while both retry transactions queue behind it.
select pg_advisory_lock(
  hashtext('62626262-6262-4626-8626-626262626262'),
  hashtext('62626262-0000-4000-8000-000000000062:c3')
);
insert into public.check_answer_race_sync(id) values (1);
select pg_sleep(0.5);
select pg_advisory_unlock(
  hashtext('62626262-6262-4626-8626-626262626262'),
  hashtext('62626262-0000-4000-8000-000000000062:c3')
);
