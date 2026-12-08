-- Press's migrations against a plain Postgres with Supabase stand-ins:
-- the desk stays its organization's, the team and ownership rules, and the
-- newsroom's anon reads (each organization's own, through 0005's functions),
-- and the sweep's schedule (0006, over stand-ins for pg_cron, pg_net and
-- Vault). Run: createdb press_test && psql -d press_test -f supabase/tests/press_test.sql
\set ON_ERROR_STOP on
-- Supabase stand-ins, with its default grants to the API roles.
do $$ begin create role anon nologin; exception when others then null; end $$;
do $$ begin create role authenticated nologin; exception when others then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when others then null; end $$;
alter role service_role bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.role() returns text language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon') $$;
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
grant usage on schema public, auth to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

\ir ../migrations/0001_shared.sql
\ir ../migrations/0002_press.sql
\ir ../migrations/0003_press_self_serve.sql
\ir ../migrations/0004_press_functions.sql
\ir ../migrations/0005_press_newsroom.sql
\ir ../migrations/0006_press_sweep_schedule.sql
\ir ../migrations/0007_organization_agent_ceiling.sql
\ir ../migrations/0008_advisor_function_boundary.sql
\ir ../migrations/0009_ai_spend_caps.sql
\ir ../migrations/0010_agent_suggestion_authorization.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.as_user(u text, email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', u, false);
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'email', email)::text, false);
end $$;
-- Expects a statement to fail with an SQLSTATE class: 'refused' or what happened.
create function pg_temp.refused(q text, state text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlstate = state then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'ada@maple.ca'),
  ('00000000-0000-0000-0000-000000000002', 'grace@maple.ca'),
  ('00000000-0000-0000-0000-000000000003', 'eve@other.ca');

-- Ada creates a desk; Eve creates another.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select public.press_create_org('  Érable & Cie  ') ->> 'slug' as slug \gset
select pg_temp.eq(:'slug'::text, 'erable-cie'::text, 'slug folded');
select pg_temp.eq(public.press_create_org('') ->> 'error', 'blank_name', 'blank name');
select id as maple from public.press_orgs where slug = 'erable-cie' \gset
select pg_temp.eq((select role from public.press_access where org_id = :'maple'), 'owner', 'creator is owner');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"off","organize":"suggest"}'::jsonb), true, 'a ceiling names real kinds and levels');
select pg_temp.eq(public.agent_ceiling_valid('{"record":"always"}'::jsonb), false, 'not an unknown level');
select pg_temp.eq(public.agent_ceiling_valid('{"other":"off"}'::jsonb), false, 'nor an unknown kind');
update public.press_orgs set agent_ceiling = '{"record":"off"}'::jsonb where id = :'maple';
select pg_temp.eq((select agent_ceiling ->> 'record' from public.press_orgs where id = :'maple'), 'off'::text, 'an owner sets the organization ceiling');
create function pg_temp.ceiling_refused(o uuid) returns text language plpgsql as $$
begin
  update public.press_orgs set agent_ceiling = '{"record":"always"}'::jsonb where id = o;
  return 'FAIL accepted';
exception when check_violation then return 'refused';
end $$;
select pg_temp.eq(pg_temp.ceiling_refused(:'maple'), 'refused'::text, 'the row checks the ceiling');

select pg_temp.as_user('00000000-0000-0000-0000-000000000003', 'eve@other.ca');
select (public.press_create_org('Érable & Cie') ->> 'slug') as slug2 \gset
select pg_temp.eq(:'slug2'::text, 'erable-cie-2'::text, 'second slug distinct');
select id as other from public.press_orgs where slug = 'erable-cie-2' \gset

-- Ada's desk: a campaign, a release, a mention.
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
insert into public.press_campaigns (org_id, created_by, name, budget_cad) values (:'maple', auth.uid(), 'Launch', 1500.50);
insert into public.press_releases (org_id, created_by, slug, title_en, title_fr) values (:'maple', auth.uid(), 'launch', 'We launch', 'Nous lançons');
insert into public.press_mentions (org_id, created_by, title, url) values (:'maple', auth.uid(), 'A story', 'https://news.example/a');
do $$ begin
  insert into public.press_mentions (org_id, created_by, title, url)
  select id, auth.uid(), 'Again', 'https://news.example/a' from public.press_orgs where slug = 'erable-cie';
  raise exception 'FAIL duplicate mention';
exception when unique_violation then raise notice 'ok mention deduped per org';
end $$;
-- Published without the human act: refused.
do $$ begin
  update public.press_releases set newsroom_state = 'published' where slug = 'launch';
  raise exception 'FAIL published without the act';
exception when check_violation then raise notice 'ok published only with the act';
end $$;

-- Eve sees nothing of Ada's desk, and can't write into it.
select pg_temp.as_user('00000000-0000-0000-0000-000000000003', 'eve@other.ca');
select pg_temp.eq((select count(*) from public.press_campaigns), 0::bigint, 'other org reads nothing');
select pg_temp.eq((select count(*) from public.press_orgs), 1::bigint, 'other org sees only its own');
create function pg_temp.sneak(o uuid) returns text language plpgsql as $$
begin
  insert into public.press_campaigns (org_id, name) values (o, 'Sneak');
  return 'FAIL wrote into another desk';
exception when others then return 'refused ' || sqlstate;
end $$;
select pg_temp.eq(left(pg_temp.sneak(:'maple'), 7), 'refused'::text, 'cannot write into another desk');

-- Ada invites Grace as a member; Grace claims it and works the desk.
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
insert into public.press_invitations (org_id, email, role, invited_by) values (:'maple', 'grace@maple.ca', 'member', auth.uid());
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
select pg_temp.eq((select count(*) from public.press_campaigns), 0::bigint, 'not a member before claiming');
select pg_temp.eq(public.claim_press_invitations(), 1, 'claimed');
select pg_temp.eq(public.claim_press_invitations(), 0, 'claimed once');
select pg_temp.eq((select count(*) from public.press_campaigns), 1::bigint, 'member reads the desk');
select pg_temp.eq((select budget_cad from public.press_campaigns), 1500.50::numeric, 'budget exact');
-- The member's own memory: she can delete hers, never another member's.
insert into public.press_memories (id, org_id, user_id, text_en)
  values ('00000000-0000-0000-0000-000000000101', :'maple', auth.uid(), 'Grace memory');
delete from public.press_memories where id = '00000000-0000-0000-0000-000000000101';
select pg_temp.eq((select count(*) from public.press_memories), 0::bigint, 'member deletes her own memory');
insert into public.press_memories (id, org_id, user_id, text_en)
  values ('00000000-0000-0000-0000-000000000102', :'maple', auth.uid(), 'Grace memory');
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
insert into public.press_memories (id, org_id, user_id, text_en)
  values ('00000000-0000-0000-0000-000000000103', :'maple', auth.uid(), 'Ada memory');
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
delete from public.press_memories where id = '00000000-0000-0000-0000-000000000103';
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq((select count(*) from public.press_memories where id = '00000000-0000-0000-0000-000000000103'), 1::bigint, 'member cannot delete another memory');
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
-- A member can't invite, change roles or read invitations.
select pg_temp.eq(public.press_set_role(:'maple', '00000000-0000-0000-0000-000000000002', 'admin') ->> 'error', 'not_allowed', 'member cannot promote');
select pg_temp.eq((select count(*) from public.press_invitations), 0::bigint, 'member sees no invitations');
-- Review queue: members can't file, can resolve.
do $$ begin
  insert into public.press_suggestions (org_id, kind) select id, 'x' from public.press_orgs limit 1;
  raise exception 'FAIL member filed a suggestion';
exception when insufficient_privilege then raise notice 'ok only the server files suggestions';
end $$;

-- Server-filed proposals carry authority metadata; members cannot rewrite
-- it, exact pending identities dedupe, and off withdraws the kind.
reset role;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
update public.press_orgs set agent_ceiling = '{}'::jsonb where id = :'maple';
reset role;
set role service_role;
insert into public.press_suggestions (org_id, kind, payload, requested_by_user_id, action_kind, payload_digest)
  values (:'maple', 'geo_prompt', '{"prompt":"Race?"}', '00000000-0000-0000-0000-000000000001', 'record', repeat('a', 64));
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_suggestions (org_id, kind, payload, requested_by_user_id, action_kind, payload_digest) values (%L, ''geo_prompt'', ''{"prompt":"Race?"}'', ''00000000-0000-0000-0000-000000000001'', ''record'', repeat(''a'', 64))', :'maple'), '23505'),
  'refused', 'one pending suggestion per exact payload identity');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_suggestions (org_id, kind, payload_digest) values (%L, ''geo_prompt'', ''not-a-digest'')', :'maple'), '23514'),
  'refused', 'a malformed payload identity is refused');
reset role;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq(pg_temp.refused('update public.press_suggestions set payload_digest = repeat(''0'', 64)', '42501'),
  'refused', 'a proposal''s payload identity is the server''s');
select pg_temp.eq(pg_temp.refused('update public.press_suggestions set expires_at = now() + interval ''1 year''', '42501'),
  'refused', 'a proposal''s expiry is the server''s');
select pg_temp.eq(pg_temp.refused('update public.press_suggestions set requested_by_user_id = null', '42501'),
  'refused', 'a proposal''s actor is the server''s');
update public.press_orgs set agent_ceiling = '{"record":"off"}'::jsonb where id = :'maple';
select pg_temp.eq((select count(*) from public.press_suggestions
   where org_id = :'maple' and action_kind = 'record' and status = 'dismissed'
     and resolved_action = 'org_ceiling_off'), 1::bigint,
  'a ceiling reaching off withdraws pending proposals of that kind');
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');

-- Ownership: Ada can't leave as the last owner; after naming Grace owner, she can.
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq(public.press_leave_org(:'maple') ->> 'error', 'last_owner', 'last owner stays');
select pg_temp.eq(public.press_set_role(:'maple', '00000000-0000-0000-0000-000000000001', 'member') ->> 'error', 'last_owner', 'last owner cannot step down');
select pg_temp.eq(public.press_set_role(:'maple', '00000000-0000-0000-0000-000000000002', 'owner'), '{}'::jsonb, 'owner names another');
select pg_temp.eq(public.press_leave_org(:'maple'), '{}'::jsonb, 'first owner leaves');
select pg_temp.eq((select count(*) from public.press_campaigns), 0::bigint, 'gone from the desk');

-- The newsroom: anon reads no table directly (0005's functions only, below).
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
update public.press_releases set state = 'newsroom', published_at = now(), newsroom_state = 'published' where slug = 'launch';
insert into public.press_releases (org_id, slug, title_en) values (:'maple', 'internal-one', 'Not yet');
insert into public.press_assets (org_id, kind, title, newsroom_visible) values (:'maple', 'logo', 'Logo', true), (:'maple', 'photo', 'Private', false);
select pg_temp.as_user('', '');
set role anon;
create function pg_temp.anon_reads(t text) returns text language plpgsql as $$
begin
  execute format('select count(*) from public.%I', t);
  return 'FAIL anon read ' || t;
exception when insufficient_privilege then return 'denied';
end $$;
select pg_temp.eq(pg_temp.anon_reads('press_releases'), 'denied'::text, 'anon cannot select releases directly');
select pg_temp.eq(pg_temp.anon_reads('press_assets'), 'denied'::text, 'anon cannot select assets directly');
select pg_temp.eq((select count(*) from public.press_campaigns), 0::bigint, 'anon sees no campaign');
select pg_temp.eq((select count(*) from public.press_mentions), 0::bigint, 'anon sees no mention');
reset role;

-- 0005: each organization's newsroom, through its two functions.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
-- The contact line: owners and admins only, a sane address or nothing.
select pg_temp.eq(public.press_set_newsroom_email(:'maple', '  Press@Erable.EXAMPLE ') ->> 'ok', 'true', 'owner sets the newsroom email');
select pg_temp.eq((select newsroom_email from public.press_orgs where id = :'maple'), 'Press@erable.example'::text, 'email trimmed, domain lower-cased');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'not-an-email') ->> 'error', 'bad_email', 'no @ refused');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'a@b') ->> 'error', 'bad_email', 'dotless domain refused');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'a b@c.ca') ->> 'error', 'bad_email', 'space refused');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'a@c.ca?subject=x') ->> 'error', 'bad_email', 'mailto header refused');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', '') ->> 'ok', 'true', 'empty clears it');
select pg_temp.eq((select newsroom_email from public.press_orgs where id = :'maple'), ''::text, 'cleared');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'press@erable.example') ->> 'ok', 'true', 'set again');
do $$ begin
  update public.press_orgs set newsroom_email = 'javascript:alert(1)' where slug = 'erable-cie';
  raise exception 'FAIL non-email newsroom_email';
exception when check_violation then raise notice 'ok newsroom_email is an email';
end $$;
-- Maple's newsroom: published, older and English-only, scheduled, future-dated, a kit.
insert into public.press_releases (org_id, slug, title_en, body_en, state, published_at, newsroom_state)
  values (:'maple', 'older', 'Older news', E'Line one\nLine two', 'newsroom', now() - interval '2 days', 'published'),
         (:'maple', 'tomorrow', 'Not yet public', '', 'newsroom', now() + interval '1 day', 'published');
insert into public.press_releases (org_id, slug, title_en, state, scheduled_for)
  values (:'maple', 'scheduled-one', 'Planned', 'scheduled', now() + interval '3 days');
insert into public.press_assets (org_id, kind, title, body_en, body_fr, newsroom_visible)
  values (:'maple', 'boilerplate', 'About', 'About us', 'À propos', true);
-- Eve's desk publishes too, and Eve makes a desk with nothing public.
select pg_temp.as_user('00000000-0000-0000-0000-000000000003', 'eve@other.ca');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'eve@other.ca') ->> 'error', 'not_allowed', 'a non-member cannot set the email');
insert into public.press_releases (org_id, slug, title_en, state, published_at, newsroom_state)
  values (:'other', 'eve-news', 'Eve news', 'newsroom', now() - interval '1 hour', 'published');
insert into public.press_assets (org_id, kind, title, body_en, newsroom_visible)
  values (:'other', 'boilerplate', 'Eve about', 'Eve', true);
select public.press_create_org('Quiet Desk') ->> 'slug' as quiet \gset
insert into public.press_releases (org_id, slug, title_en)
  select id, 'draft-only', 'Draft' from public.press_orgs where slug = :'quiet';
-- Ada left Maple: not an admin there any more.
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'ada@maple.ca') ->> 'error', 'not_allowed', 'a former member cannot set the email');
-- A plain member cannot either: Grace invites Ada back as a member.
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
insert into public.press_invitations (org_id, email, role, invited_by) values (:'maple', 'ada@maple.ca', 'member', auth.uid());
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq(public.claim_press_invitations(), 1, 'ada rejoins as a member');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'ada@maple.ca') ->> 'error', 'not_allowed', 'a member cannot set the email');
select pg_temp.eq((select newsroom_email from public.press_orgs where id = :'maple'), 'press@erable.example'::text, 'email unchanged');
reset role;

select pg_temp.as_user('', '');
set role anon;
select public.press_newsroom('erable-cie') as nr \gset
select pg_temp.eq((:'nr'::jsonb -> 'org'), '{"name": "Érable & Cie", "slug": "erable-cie", "newsroom_email": "press@erable.example"}'::jsonb, 'newsroom names its org and contact');
select pg_temp.eq((select string_agg(e ->> 'slug', ',' order by o) from jsonb_array_elements(:'nr'::jsonb -> 'releases') with ordinality as t(e, o)),
  'launch,older'::text, 'published releases newest first; nothing future, scheduled, internal or another org''s');
select pg_temp.eq((select string_agg(e ->> 'kind', ',' order by o) from jsonb_array_elements(:'nr'::jsonb -> 'assets') with ordinality as t(e, o)),
  'boilerplate,logo'::text, 'visible assets only, boilerplate first');
select pg_temp.eq((select string_agg(k, ',' order by k) from jsonb_object_keys(:'nr'::jsonb -> 'releases' -> 0) k),
  'body_en,body_fr,published_at,slug,title_en,title_fr'::text, 'a release carries no id, org or author');
select pg_temp.eq((select string_agg(k, ',' order by k) from jsonb_object_keys(:'nr'::jsonb -> 'assets' -> 0) k),
  'body_en,body_fr,kind,storage_key,title'::text, 'an asset carries no id, org or author');
select pg_temp.eq((:'nr'::jsonb -> 'releases' -> 1 ->> 'body_en'), E'Line one\nLine two', 'body kept as written');
select pg_temp.eq((:'nr'::jsonb -> 'releases' -> 0 ->> 'published_at') ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$', true, 'published_at is UTC ISO');
select pg_temp.eq((select count(*) from jsonb_array_elements(public.press_newsroom('erable-cie-2') -> 'releases')), 1::bigint, 'the other newsroom has its own release');
select pg_temp.eq((public.press_newsroom('erable-cie-2') -> 'releases' -> 0 ->> 'slug'), 'eve-news', 'and only its own');
select pg_temp.eq(public.press_newsroom('no-such-org'), null::jsonb, 'unknown org is null');
select pg_temp.eq(public.press_newsroom(:'quiet'), null::jsonb, 'org with nothing public is null');
select pg_temp.eq(public.press_newsroom(null), null::jsonb, 'null org is null');
select pg_temp.eq((public.press_newsroom_release('erable-cie', 'launch') -> 'release' ->> 'title_fr'), 'Nous lançons', 'one release, with its French');
select pg_temp.eq((public.press_newsroom_release('erable-cie', 'launch') -> 'org' ->> 'name'), 'Érable & Cie', 'one release names its org');
select pg_temp.eq((select string_agg(k, ',' order by k) from jsonb_object_keys(public.press_newsroom_release('erable-cie', 'launch')) k),
  'org,release'::text, 'release answer shape');
select pg_temp.eq(public.press_newsroom_release('erable-cie', 'internal-one'), null::jsonb, 'internal release is null');
select pg_temp.eq(public.press_newsroom_release('erable-cie', 'scheduled-one'), null::jsonb, 'scheduled release is null');
select pg_temp.eq(public.press_newsroom_release('erable-cie', 'tomorrow'), null::jsonb, 'future-dated release is null');
select pg_temp.eq(public.press_newsroom_release('erable-cie', 'never-existed'), null::jsonb, 'unknown release is null');
select pg_temp.eq(public.press_newsroom_release('erable-cie', 'eve-news'), null::jsonb, 'another org''s release is null');
select pg_temp.eq(public.press_newsroom_release('no-such-org', 'launch'), null::jsonb, 'unknown org release is null');
create function pg_temp.anon_sets_email(o uuid) returns text language plpgsql as $$
begin
  perform public.press_set_newsroom_email(o, 'x@y.ca');
  return 'FAIL anon set the email';
exception when insufficient_privilege then return 'refused';
end $$;
select pg_temp.eq(pg_temp.anon_sets_email(:'maple'), 'refused'::text, 'anon cannot set the email');
reset role;

-- The anon key's total reach, enumerated: the two newsroom functions, no
-- policy, no privilege on the newsroom's tables, no table without row security.
select pg_temp.eq((select count(*) = 2
     and bool_and(p.oid::regprocedure::text in ('press_newsroom(text)', 'press_newsroom_release(text,text)'))
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
     -- pgcrypto's own (Supabase keeps it in `extensions`; this stand-in, in public)
     and not exists (select 1 from pg_depend d where d.classid = 'pg_proc'::regclass
                      and d.objid = p.oid and d.deptype = 'e')),
  true, 'anon executes exactly the two newsroom functions');
select pg_temp.eq((select string_agg(tablename || ': ' || policyname, ', ' order by tablename)
    from pg_policies
   where schemaname = 'public' and (roles && array['anon','public']::name[])),
  null::text, 'no policy applies to anon');
select pg_temp.eq((select string_agg(c.relname || ':' || priv, ', ' order by c.relname, priv)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace,
         unnest(array['select','insert','update','delete','truncate','references','trigger']) priv
   where n.nspname = 'public' and c.relname in ('press_releases','press_assets')
     and has_table_privilege('anon', c.oid, priv)),
  null::text, 'anon holds no privilege on releases or assets');
select pg_temp.eq((select string_agg(c.relname, ', ' order by c.relname)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r','v','m','p','f')
     and not c.relrowsecurity
     and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('anon', c.oid, 'insert')
          or has_table_privilege('anon', c.oid, 'update') or has_table_privilege('anon', c.oid, 'delete'))),
  null::text, 'no table anon can touch without row security');

-- 0004: the server's helpers are the server's alone.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
create function pg_temp.try_lock() returns text language plpgsql as $$
begin
  perform public.press_acquire_lock('x', gen_random_uuid(), 60);
  return 'FAIL member took the sweep lock';
exception when insufficient_privilege then return 'refused';
end $$;
select pg_temp.eq(pg_temp.try_lock(), 'refused'::text, 'members cannot take the sweep lock');
create function pg_temp.try_claim() returns text language plpgsql as $$
begin
  perform public.press_claim_ai_usage(auth.uid(), null, 'chat', 'press_ai', 300, 99, 99, 999999, 9999);
  return 'FAIL member claimed usage';
exception when insufficient_privilege then return 'refused';
end $$;
select pg_temp.eq(pg_temp.try_claim(), 'refused'::text, 'members cannot claim usage directly');
-- A website is a URL or nothing; admins (Grace is now owner) may set it.
update public.press_orgs set website = 'https://erable.example' where id = :'maple';
select pg_temp.eq((select website from public.press_orgs where id = :'maple'), 'https://erable.example'::text, 'owner sets the website');
do $$ begin
  update public.press_orgs set website = 'javascript:alert(1)' where slug = 'erable-cie';
  raise exception 'FAIL non-url website';
exception when check_violation then raise notice 'ok website is a url';
end $$;
reset role;

set role service_role;
-- The lease: one holder until it expires or is released.
select pg_temp.eq(public.press_acquire_lock('press-desk', '00000000-0000-0000-0000-0000000000a1', 300), true, 'lock taken');
select pg_temp.eq(public.press_acquire_lock('press-desk', '00000000-0000-0000-0000-0000000000a2', 300), false, 'lock held');
select public.press_release_lock('press-desk', '00000000-0000-0000-0000-0000000000a1');
select pg_temp.eq(public.press_acquire_lock('press-desk', '00000000-0000-0000-0000-0000000000a2', 300), true, 'lock free after release');
update public.press_job_locks set expires_at = now() - interval '1 second';
select pg_temp.eq(public.press_acquire_lock('press-desk', '00000000-0000-0000-0000-0000000000a3', 300), true, 'expired lock is taken over');
-- The claim: burst, then daily, each refused with its scope.
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'chat', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'first claim');
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'chat', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'second claim');
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'chat', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'scope'), 'burst', 'burst refused');
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'tone', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'another operation has its own burst');
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'draft', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'scope'), 'daily', 'daily refused');
update public.ai_usage_claims set status = 'released' where operation = 'tone';
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'draft', 'press_ai', 300, 2, 3, 999999, 9999) ->> 'allowed'), 'true', 'a released claim does not count');
select pg_temp.eq((select count(*) from public.ai_usage_claims where status = 'claimed'), 3::bigint, 'one row per allowed claim');
update public.press_orgs set ai_daily_token_cap = 50 where id = :'maple';
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, total_tokens, day)
values (:'maple', '00000000-0000-0000-0000-000000000002', 'chat', 'press_ai', 'finalized', 50, (timezone('utc', now()))::date);
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'capcheck', 'press_ai', 300, 2, 99, 999999, 9999) ->> 'scope'), 'org_daily_tokens', 'an organization at its daily token cap is refused');
update public.press_orgs set ai_daily_token_cap = 100000 where id = :'maple';
reset role;
-- 0006: the sweep's schedule. Without pg_cron and pg_net it applied and
-- scheduled nothing; the API roles reach none of it.
select pg_temp.eq((select count(*) from pg_extension where extname in ('pg_cron', 'pg_net')), 0::bigint, 'no pg_cron or pg_net here');
select pg_temp.eq(to_regnamespace('cron'), null::regnamespace, 'nothing scheduled without pg_cron');
select pg_temp.eq(has_function_privilege('authenticated', 'press_private.press_sweep(text)', 'execute')
                  or has_function_privilege('service_role', 'press_private.press_schedule_sweep()', 'execute'),
  false, 'the API roles cannot reach the sweep''s schedule');
-- No vault at all: a no-op, not an error.
select pg_temp.eq(press_private.press_sweep('feeds'), null::bigint, 'no vault, nothing sent');
-- Stand-ins: pg_cron (a duplicate job name is refused, so scheduling twice
-- proves the unschedule), pg_net (records each call), Vault.
create schema cron;
create table cron.job (jobid bigserial primary key, jobname text not null unique, schedule text not null, command text not null);
create function cron.schedule(job_name text, schedule text, command text) returns bigint language sql
  as $$ insert into cron.job (jobname, schedule, command) values (job_name, schedule, command) returning jobid $$;
create function cron.unschedule(job_name text) returns boolean language sql
  as $$ with d as (delete from cron.job where jobname = job_name returning 1) select exists (select 1 from d) $$;
create schema net;
create table net.calls (id bigserial primary key, url text, body jsonb, headers jsonb, timeout_ms int);
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}',
    headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint language sql
  as $$ insert into net.calls (url, body, headers, timeout_ms) values (url, body, headers, timeout_milliseconds) returning id $$;
create schema vault;
create table vault.decrypted_secrets (name text primary key, decrypted_secret text);

select pg_temp.eq(press_private.press_sweep('feeds'), null::bigint, 'empty vault, nothing sent');
insert into vault.decrypted_secrets values ('press_desk_url', ' https://ref.supabase.co/functions/v1/press-desk ');
select pg_temp.eq(press_private.press_sweep('feeds'), null::bigint, 'no sweep secret, nothing sent');
insert into vault.decrypted_secrets values ('press_sweep_secret', '');
select pg_temp.eq(press_private.press_sweep('daily'), null::bigint, 'empty sweep secret, nothing sent');
update vault.decrypted_secrets set decrypted_secret = 's3cret' where name = 'press_sweep_secret';
update vault.decrypted_secrets set decrypted_secret = '' where name = 'press_desk_url';
select pg_temp.eq(press_private.press_sweep('daily'), null::bigint, 'empty url, nothing sent');
update vault.decrypted_secrets set decrypted_secret = 'file:///etc/passwd' where name = 'press_desk_url';
select pg_temp.eq(press_private.press_sweep('daily'), null::bigint, 'non-http url, nothing sent');
select pg_temp.eq((select count(*) from net.calls), 0::bigint, 'no call made without both secrets');
update vault.decrypted_secrets set decrypted_secret = ' https://ref.supabase.co/functions/v1/press-desk ' where name = 'press_desk_url';
select pg_temp.eq(press_private.press_sweep('feeds') is not null, true, 'both secrets, one call');
select pg_temp.eq((select url from net.calls), 'https://ref.supabase.co/functions/v1/press-desk'::text, 'posts to the vault''s url, trimmed');
select pg_temp.eq((select body from net.calls), '{"action": "run-all", "kind": "feeds"}'::jsonb, 'run-all, kind feeds');
select pg_temp.eq((select headers from net.calls), '{"Content-Type": "application/json", "x-press-sweep-secret": "s3cret"}'::jsonb, 'the secret in its header, no bearer without the anon key');
select pg_temp.eq((select timeout_ms from net.calls), 300000, 'waits as long as the lease');
do $$ begin
  perform press_private.press_sweep('everything');
  raise exception 'FAIL unknown sweep kind';
exception when raise_exception then
  if sqlerrm like 'FAIL%' then raise; end if;
  raise notice 'ok only feeds or daily';
end $$;
-- Scheduled twice: still exactly the two jobs.
select press_private.press_schedule_sweep();
select press_private.press_schedule_sweep();
select pg_temp.eq((select string_agg(jobname || ' ' || schedule, ', ' order by jobname) from cron.job),
  'press-desk-daily 12 10 * * *, press-desk-feeds 7 * * * *'::text, 'the two jobs, hourly and daily, idempotent');
-- Running the jobs' own commands: hourly feeds, daily both, with the bearer once the anon key is set.
insert into vault.decrypted_secrets values ('press_desk_anon_key', 'anon.jwt');
truncate net.calls;
do $$ declare c text; begin
  for c in select command from cron.job order by jobname loop execute c; end loop;
end $$;
select pg_temp.eq((select string_agg(body ->> 'kind', ',' order by id) from net.calls), 'daily,feeds'::text, 'each job calls with its kind');
select pg_temp.eq((select count(*) from net.calls where headers ->> 'Authorization' = 'Bearer anon.jwt'
                     and headers ->> 'x-press-sweep-secret' = 's3cret'), 2::bigint, 'the bearer and the secret on each call');
-- A secret removed later: the jobs stay and do nothing.
delete from vault.decrypted_secrets where name = 'press_sweep_secret';
truncate net.calls;
do $$ declare c text; begin
  for c in select command from cron.job loop execute c; end loop;
end $$;
select pg_temp.eq((select count(*) from net.calls), 0::bigint, 'a removed secret makes the jobs no-ops');
\echo PRESS PASSED
