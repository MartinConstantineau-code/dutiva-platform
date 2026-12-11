-- Hold the same advisory lock long enough for both racers to queue behind it.
-- The lock is session-level, so the autocommitted marker row is visible while
-- the lock remains held.
select pg_advisory_lock(hashtext('invest_claim_invite'));
insert into public.invite_claim_race_sync(id, ready) values (1, true);
select pg_sleep(0.5);
select pg_advisory_unlock(hashtext('invest_claim_invite'));
