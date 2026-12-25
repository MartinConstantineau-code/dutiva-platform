-- Setup for the concurrent exact-retry test: two sessions race the same
-- answer for the same question behind a held advisory lock.

insert into auth.users (id, email, email_confirmed_at) values
  ('62626262-6262-4626-8626-626262626262', 'answer-race@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('62626262-6262-4626-8626-626262626262', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_theses (id, user_id, asset_class, symbol, thesis, checks)
values (
  '62626262-0000-4000-8000-000000000062',
  '62626262-6262-4626-8626-626262626262',
  'equity',
  'RACE',
  'answer race probe',
  '[{"id":"c3","bucket":"break","question":"Is demand holding?","addedAt":"2026-01-01T00:00:00.000Z"}]'::jsonb
)
on conflict (id) do nothing;

create table if not exists public.check_answer_race_sync (id integer primary key);
delete from public.check_answer_race_sync;
