-- Internal-tier confirmation regression: an internal-domain address is not
-- enough until the current auth identity has confirmed that address, and a
-- stale JWT email cannot preserve internal access after the server identity
-- changes. Administrator grants remain the deliberate exception.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like 'FAIL%' then raise; end if;
  raise notice 'ok: %', label;
end $$;

delete from auth.users where id in (
  '36363636-0000-4000-8000-000000000001',
  '36363636-0000-4000-8000-000000000002',
  '36363636-0000-4000-8000-000000000003',
  '36363636-0000-4000-8000-000000000004'
);

insert into auth.users (id, email, email_confirmed_at) values
  ('36363636-0000-4000-8000-000000000001', 'unconfirmed@dutiva.ca', null),
  ('36363636-0000-4000-8000-000000000002', 'confirmed@dutiva.ca', now()),
  ('36363636-0000-4000-8000-000000000003', 'changed@dutiva.ca', now()),
  ('36363636-0000-4000-8000-000000000004', 'admin@example.ca', now());

-- The unconfirmed account still has an ordinary client grant, as an invited
-- external holder would. Confirmation, not the grant alone, is the boundary
-- being tested.
insert into public.invest_access (user_id, role, granted_by) values
  ('36363636-0000-4000-8000-000000000001', 'client', 'test'),
  ('36363636-0000-4000-8000-000000000002', 'client', 'test'),
  ('36363636-0000-4000-8000-000000000003', 'client', 'test'),
  ('36363636-0000-4000-8000-000000000004', 'admin', 'test')
on conflict (user_id) do update set role = excluded.role;

insert into public.invest_calls (id, user_id, symbol, asset_class, stance, size, placement, defaults_used, fingerprint)
values
  ('36363636-1000-4000-8000-000000000001', '36363636-0000-4000-8000-000000000001',
   'UNC', 'equity', 'hold', '{}', '{}', true, 'unconfirmed-call'),
  ('36363636-1000-4000-8000-000000000002', '36363636-0000-4000-8000-000000000002',
   'CFM', 'equity', 'hold', '{}', '{}', true, 'confirmed-call'),
  ('36363636-1000-4000-8000-000000000003', '36363636-0000-4000-8000-000000000003',
   'CHG', 'equity', 'hold', '{}', '{}', true, 'changed-call'),
  ('36363636-1000-4000-8000-000000000004', '36363636-0000-4000-8000-000000000004',
   'ADM', 'equity', 'hold', '{}', '{}', true, 'admin-call')
on conflict (id) do nothing;

insert into public.invest_call_scores (call_id, user_id, horizon_months, symbol, asset_class, stance)
values
  ('36363636-1000-4000-8000-000000000001', '36363636-0000-4000-8000-000000000001', 1, 'UNC', 'equity', 'hold'),
  ('36363636-1000-4000-8000-000000000002', '36363636-0000-4000-8000-000000000002', 1, 'CFM', 'equity', 'hold'),
  ('36363636-1000-4000-8000-000000000003', '36363636-0000-4000-8000-000000000003', 1, 'CHG', 'equity', 'hold'),
  ('36363636-1000-4000-8000-000000000004', '36363636-0000-4000-8000-000000000004', 1, 'ADM', 'equity', 'hold')
on conflict (call_id, horizon_months) do nothing;

insert into public.invest_idea_themes (user_id, theme) values
  ('36363636-0000-4000-8000-000000000001', 'unconfirmed theme'),
  ('36363636-0000-4000-8000-000000000002', 'confirmed theme'),
  ('36363636-0000-4000-8000-000000000003', 'changed theme'),
  ('36363636-0000-4000-8000-000000000004', 'admin theme')
on conflict (user_id, theme) do nothing;

insert into public.agent_suggestions (id, user_id, kind, title, payload, dedupe_key, status)
values
  ('36363636-2000-4000-8000-000000000001', '36363636-0000-4000-8000-000000000001',
   'idea', 'unconfirmed idea', '{}', 'internal-tier-unconfirmed-idea', 'pending'),
  ('36363636-2000-4000-8000-000000000002', '36363636-0000-4000-8000-000000000002',
   'idea', 'confirmed idea', '{}', 'internal-tier-confirmed-idea', 'pending'),
  ('36363636-2000-4000-8000-000000000003', '36363636-0000-4000-8000-000000000003',
   'idea', 'changed idea', '{}', 'internal-tier-changed-idea', 'pending'),
  ('36363636-2000-4000-8000-000000000004', '36363636-0000-4000-8000-000000000004',
   'idea', 'admin idea', '{}', 'internal-tier-admin-idea', 'pending')
on conflict (id) do nothing;

-- A caller whose bearer still names an internal-domain address, but whose
-- auth identity never confirmed that address, reaches none of the internal
-- call or idea surfaces even when manually granted ordinary product access.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"36363636-0000-4000-8000-000000000001","email":"unconfirmed@dutiva.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform pg_temp.ok(n = 0, 'unconfirmed internal-domain holder reads no calls');
  select count(*) into n from public.invest_call_scores;
  perform pg_temp.ok(n = 0, 'unconfirmed internal-domain holder reads no call scores');
  select count(*) into n from public.invest_idea_themes;
  perform pg_temp.ok(n = 0, 'unconfirmed internal-domain holder reads no idea themes');
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform pg_temp.ok(n = 0, 'unconfirmed internal-domain holder reads no idea cards');
end $$;
select pg_temp.raises(
  $$insert into public.invest_idea_themes (user_id, theme)
    values ('36363636-0000-4000-8000-000000000001', 'unconfirmed write')$$,
  'unconfirmed internal-domain holder cannot write idea themes');
reset role;

-- The positive boundary remains: a confirmed internal-domain identity reads
-- only its own rows.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"36363636-0000-4000-8000-000000000002","email":"confirmed@dutiva.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform pg_temp.ok(n = 1, 'confirmed internal-domain holder reads only their own call');
  select count(*) into n from public.invest_call_scores;
  perform pg_temp.ok(n = 1, 'confirmed internal-domain holder reads only their own score');
  select count(*) into n from public.invest_idea_themes;
  perform pg_temp.ok(n = 1, 'confirmed internal-domain holder reads only their own theme');
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform pg_temp.ok(n = 1, 'confirmed internal-domain holder reads only their own idea card');
end $$;
reset role;

-- JWT freshness is not authority: once the server identity no longer has the
-- internal-domain address, the same bearer email cannot keep the tier.
update auth.users
   set email = 'changed@example.ca'
 where id = '36363636-0000-4000-8000-000000000003';
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"36363636-0000-4000-8000-000000000003","email":"changed@dutiva.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform pg_temp.ok(n = 0, 'a stale internal JWT email does not survive server email change');
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform pg_temp.ok(n = 0, 'a stale internal JWT email does not keep idea cards');
end $$;
reset role;

-- An administrator remains internal even without an internal-domain email:
-- that is the deliberate operator exception, never an email-claim shortcut.
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"36363636-0000-4000-8000-000000000004","email":"admin@example.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform pg_temp.ok(n = 1, 'an admin keeps the internal operator exception');
end $$;
reset role;

-- Operator access is evaluated from the live grant on each request. Once the
-- grant is reduced to client, the same bearer cannot keep internal rows.
update public.invest_access
   set role = 'client'
 where user_id = '36363636-0000-4000-8000-000000000004';
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"36363636-0000-4000-8000-000000000004","email":"admin@example.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform pg_temp.ok(n = 0, 'admin demotion to client revokes internal calls at once');
  select count(*) into n from public.invest_call_scores;
  perform pg_temp.ok(n = 0, 'admin demotion to client revokes internal scores at once');
  select count(*) into n from public.invest_idea_themes;
  perform pg_temp.ok(n = 0, 'admin demotion to client revokes internal idea themes at once');
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform pg_temp.ok(n = 0, 'admin demotion to client revokes internal idea cards at once');
end $$;
reset role;

select pg_temp.ok(true, 'internal-tier confirmation boundary passed');
