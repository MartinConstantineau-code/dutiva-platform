-- Rows present before migration 0069: representation-only trailing zeros
-- beyond cents are canonicalized without changing the amount.
insert into auth.users (id, email, email_confirmed_at) values
  ('11111111-1111-4111-8111-111111111111', 'u1@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-6666-4666-8666-666666666666',
        '11111111-1111-4111-8111-111111111111', 'Cash cutover probe', 'paper', 'CAD', 0)
on conflict (id) do nothing;

insert into public.invest_recurring_contributions
  (id, user_id, account_id, amount, cadence, next_run_on)
values ('12121212-6666-4666-8666-666666666666',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-6666-4666-8666-666666666666', 100.2500, 'monthly', '2026-12-01')
on conflict (id) do nothing;
