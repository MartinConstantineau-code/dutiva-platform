-- Pre-v2 memory rows, inserted after the original vault migration and before
-- the consent-v2 migration. The legacy mirror gives them the positive consent
-- state production rows were designed to keep at cutover.
begin;

insert into auth.users (id, email) values
  ('55555555-5554-4555-8555-555555555554', 'memory-cutover@example.invalid')
on conflict (id) do nothing;
insert into public.invest_access (user_id, role, granted_by, note) values
  ('55555555-5554-4555-8555-555555555554', 'client', 'test', 'memory cutover fixture')
on conflict (user_id) do nothing;

insert into public.invest_memories (id, user_id, kind, symbol, source, text, created_at) values
  ('33333333-0000-4000-8000-000000000001', '55555555-5554-4555-8555-555555555554',
   'fact', null, 'manual', 'Legacy memory one', '2026-01-01T00:00:00Z'),
  ('33333333-0000-4000-8000-000000000002', '55555555-5554-4555-8555-555555555554',
   'plan', 'XEQT.TO', 'manual', 'Legacy memory two', '2026-01-02T00:00:00Z')
on conflict (id) do nothing;

commit;
