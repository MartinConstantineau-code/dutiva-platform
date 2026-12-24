insert into auth.users (id, email, email_confirmed_at) values
  ('18181818-1818-4818-8818-181818181818', 'position-cutover@test.dev', now())
on conflict (id) do nothing;
insert into public.invest_access (user_id, role, granted_by) values
  ('18181818-1818-4818-8818-181818181818', 'client', 'test')
on conflict (user_id) do nothing;
insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance) values
  ('acacacac-1818-4818-8818-181818181818', '18181818-1818-4818-8818-181818181818',
   'Position cutover probe', 'paper', 'CAD', 0)
on conflict (id) do nothing;
insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency) values
  ('18181818-1818-4818-8818-181818181818', 'acacacac-1818-4818-8818-181818181818',
   'etf', 'POSCUT.TO', 1.00000000000000000000000000000, 25.5000000000000000000000000000000, 'CAD');
