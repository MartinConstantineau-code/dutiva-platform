-- Hold the same advisory lock long enough for both racers to queue behind it.
select pg_advisory_lock(hashtext('invest_claim_invite'));
select pg_sleep(0.5);
select pg_advisory_unlock(hashtext('invest_claim_invite'));
