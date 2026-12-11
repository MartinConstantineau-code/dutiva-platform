-- One existing row for the source; with a cap of two, only one of the two
-- racing claims can be admitted.
delete from public.invest_invite_requests;
insert into public.invest_invite_requests(email, lang, ip_hash)
values ('invite-race-seed@test.dev', 'en', 'race-source');
