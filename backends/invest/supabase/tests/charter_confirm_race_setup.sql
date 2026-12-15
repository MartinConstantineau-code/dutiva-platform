-- Fixture for a real two-session confirm/withdraw race.
delete from auth.users where id = '20202020-0000-4000-8000-000000000001';
insert into auth.users (id, email, email_confirmed_at) values
  ('20202020-0000-4000-8000-000000000001', 'confirmrace@test.dev', now());
insert into public.invest_access (user_id, role, granted_by)
values ('20202020-0000-4000-8000-000000000001', 'client', 'test');

insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name)
values
  ('20202020-0000-4000-8000-0000000000a1', '20202020-0000-4000-8000-000000000001',
   1, 'signed', '{}'::jsonb, now() - interval '30 days', 'Sam');
insert into public.invest_charters
  (id, user_id, version, status, body, signed_at, signed_name, stress_edit, effective_at)
values
  ('20202020-0000-4000-8000-0000000000d2', '20202020-0000-4000-8000-000000000001',
   2, 'signed', '{}'::jsonb, now() - interval '8 days', 'Sam', true, now() - interval '1 day');

create table if not exists public.charter_confirm_race_sync(pid integer);
delete from public.charter_confirm_race_sync;
