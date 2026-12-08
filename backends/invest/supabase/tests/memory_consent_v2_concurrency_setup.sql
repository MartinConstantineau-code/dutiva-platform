-- Fixture for the two-independent-session consent concurrency check.
insert into auth.users (id, email, email_confirmed_at) values
  ('99999999-9999-4999-8999-999999999999', 'memory-race@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('99999999-9999-4999-8999-999999999999', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_memory_items
  (id, user_id, domain, kind, text, source, confirmed_at, assistant_consent_at)
values
  ('19191919-1919-4919-8919-191919191919', '99999999-9999-4999-8999-999999999999',
   'invest', 'fact', 'concurrency fixture', 'member_entered', now(), null)
on conflict (id) do nothing;
