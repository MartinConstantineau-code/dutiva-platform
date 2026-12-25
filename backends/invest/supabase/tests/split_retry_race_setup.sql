insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'SPLITRACE.TO', 10, 100, 'CAD');

create or replace function rlstest.split_retry_race_pause()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.symbol = 'SPLITRACE.TO' then
    perform pg_sleep(0.4);
  end if;
  return new;
end;
$$;

drop trigger if exists split_retry_race_pause on public.invest_positions;
create trigger split_retry_race_pause
  before update on public.invest_positions
  for each row execute function rlstest.split_retry_race_pause();
