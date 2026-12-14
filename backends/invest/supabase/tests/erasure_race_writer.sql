begin;
insert into public.invest_watchlist (user_id, asset_class, symbol)
values ('7e170021-7e17-47e1-87e1-7e1700210001', 'equity', 'RACE');
select pg_sleep(1);
commit;
