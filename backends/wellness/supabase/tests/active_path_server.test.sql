-- active_path_server — the server, not only a fresh client read, enforces
-- Wellness's one-active-path rule while finished and dropped paths remain
-- reusable member history.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-000000000251', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-000000000252', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000251';

do $$
declare
  path_a uuid;
  path_b uuid;
begin
  select id into path_a from public.portal_paths where slug = 'gentle-evenings';
  select id into path_b from public.portal_paths where slug = 'working-with-worry';

  insert into public.portal_path_enrollments (user_id, path_id) values
    ('00000000-0000-4000-8000-000000000251', path_a);

  begin
    insert into public.portal_path_enrollments (user_id, path_id) values
      ('00000000-0000-4000-8000-000000000251', path_b);
    raise exception 'FAIL: a second active path was admitted';
  exception when unique_violation then
    raise notice 'ok: a second active path is refused by the server';
  end;

  perform pg_temp.ok(
    (select count(*) = 1 from public.portal_path_enrollments
      where user_id = '00000000-0000-4000-8000-000000000251' and status = 'active'),
    'exactly one active path remains after the refusal');

  update public.portal_path_enrollments
     set status = 'dropped'
   where user_id = '00000000-0000-4000-8000-000000000251'
     and path_id = path_a;

  insert into public.portal_path_enrollments (user_id, path_id) values
    ('00000000-0000-4000-8000-000000000251', path_b);

  perform pg_temp.ok(
    (select count(*) = 1 from public.portal_path_enrollments
      where user_id = '00000000-0000-4000-8000-000000000251' and status = 'dropped')
    and
    (select count(*) = 1 from public.portal_path_enrollments
      where user_id = '00000000-0000-4000-8000-000000000251' and status = 'active'),
    'a dropped path stays in history and does not block a new active path');

end $$;

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000252';
insert into public.portal_path_enrollments (user_id, path_id)
select '00000000-0000-4000-8000-000000000252', id
from public.portal_paths where slug = 'gentle-evenings';

select pg_temp.ok(
  (select count(*) = 1 from public.portal_path_enrollments
    where user_id = '00000000-0000-4000-8000-000000000252' and status = 'active'),
  'the one-active boundary is per member, not global across members');

rollback;
