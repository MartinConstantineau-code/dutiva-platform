-- One existing row for the source; with a cap of two, only one of the two
-- racing claims can be admitted. The sync table lets the driver wait until
-- the holder really owns the advisory lock before starting the racers.
create table if not exists public.invite_claim_race_sync(id integer primary key, ready boolean not null);
delete from public.invite_claim_race_sync;
delete from public.invest_invite_requests;
insert into public.invest_invite_requests(email, lang, ip_hash)
values ('invite-race-seed@test.dev', 'en', 'race-source');
