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
create schema extensions;
-- Migration 0020 must install or move pgcrypto in this schema; do not mask
-- that prerequisite by installing the extension in the test stand-in.
create table auth.users (id uuid primary key, email text);
create function auth.jwt_claims() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
create function auth.uid() returns uuid language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), nullif(auth.jwt_claims() ->> 'sub', ''))::uuid $$;
create function auth.role() returns text language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(auth.jwt_claims() ->> 'role', ''), 'anon') $$;
create function auth.jwt() returns jsonb language sql stable as $$ select auth.jwt_claims() || jsonb_strip_nulls(jsonb_build_object('sub', current_setting('request.jwt.claim.sub', true), 'role', current_setting('request.jwt.claim.role', true))) $$;
grant usage on schema public, auth, extensions to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated;
grant execute on all functions in schema extensions to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

create schema storage;
create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz not null default now()
);
grant usage on schema storage to anon, authenticated, service_role;
grant select, insert, update, delete on storage.buckets to anon, authenticated, service_role;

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
\ir ../migrations/0011_org_integrity_and_usage_caps.sql
\ir ../migrations/0012_team_directory.sql
\ir ../migrations/0013_org_closing.sql
\ir ../migrations/0014_asset_files.sql
\ir ../migrations/0015_atomic_account_erasure.sql
\ir ../migrations/0016_erasure_operation_receipts.sql
\ir ../migrations/0017_chat_attachment_key_guard.sql
\ir ../migrations/0018_external_processor_routes_off.sql
\ir ../migrations/0019_row_sync_concurrency.sql
\ir ../migrations/0020_pgcrypto_extensions_schema.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
select pg_temp.eq((select n.nspname from pg_extension e
  join pg_namespace n on n.oid=e.extnamespace
  where e.extname='pgcrypto'), 'extensions',
  'pgcrypto is installed in the extensions schema');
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
    if sqlstate = state or sqlerrm = state then return 'refused'; end if;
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
insert into public.press_releases (org_id, created_by, slug, title_en, title_fr, body_en, body_fr) values (:'maple', auth.uid(), 'launch', 'We launch', 'Nous lançons', 'We launched today.', 'Nous avons lancé aujourd’hui.');
insert into public.press_mentions (org_id, created_by, title, url) values (:'maple', auth.uid(), 'A story', 'https://news.example/a');
do $$ begin
  insert into public.press_mentions (org_id, created_by, title, url)
  select id, auth.uid(), 'Again', 'https://news.example/a' from public.press_orgs where slug = 'erable-cie';
  raise exception 'FAIL duplicate mention';
exception when unique_violation then raise notice 'ok mention deduped per org';
end $$;
-- Published without the human act: refused.
reset role;
do $$ begin
  update public.press_releases set newsroom_state = 'published' where slug = 'launch';
  raise exception 'FAIL published without the act';
exception when check_violation then raise notice 'ok published only with the act';
end $$;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');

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
select pg_temp.eq(public.press_create_org('!!!') ->> 'slug', 'desk'::text, 'a symbol-only name still gets a valid public slug');
select pg_temp.eq(public.press_team(:'maple'), '[]'::jsonb, 'the team directory stops at membership');

-- Ada invites Grace as a member; Grace claims it and works the desk.
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select pg_temp.eq(jsonb_array_length(public.press_team(:'maple')), 1, 'the team directory starts with its owner');
select pg_temp.eq((public.press_team(:'maple') -> 0) ->> 'email', 'ada@maple.ca', 'the directory carries the member email');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_invitations (org_id, email, role, invited_by) values (%L, ''ada@maple.ca'', ''member'', %L)',
  :'maple', auth.uid()), '23514'),
  'refused', 'an existing member cannot be invited again');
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
select id as launch_release_id, sync_revision as launch_release_rev from public.press_releases where slug = 'launch' \gset
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c007', 'press_releases', :'launch_release_id', :'maple',
  :'launch_release_rev'::bigint,
  jsonb_build_object('state', 'newsroom', 'published_at', now(), 'newsroom_state', 'published'),
  false) ->> 'result' as publish_result \gset
select pg_temp.eq(:'publish_result', 'ok'::text, 'a member publishes through compare-and-write admission');
insert into public.press_releases (org_id, created_by, slug, title_en) values (:'maple', auth.uid(), 'internal-one', 'Not yet');
insert into public.press_assets (id, org_id, created_by, kind, title, storage_key, newsroom_visible) values
  ('00000000-0000-0000-0000-0000000000a1', :'maple', auth.uid(), 'logo', 'Logo',
   :'maple' || '/00000000-0000-0000-0000-0000000000a1/00000000-0000-0000-0000-0000000000f1', true),
  (gen_random_uuid(), :'maple', auth.uid(), 'photo', 'Private', null, false);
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
insert into public.press_releases (org_id, created_by, slug, title_en, title_fr, body_en, body_fr, state, published_at, newsroom_state)
  values (:'maple', auth.uid(), 'older', 'Older news', 'Anciennes nouvelles', E'Line one\nLine two', E'Ligne un\nLigne deux', 'newsroom', now() - interval '2 days', 'published'),
         (:'maple', auth.uid(), 'tomorrow', 'Not yet public', 'Pas encore public', 'Tomorrow.', 'Demain.', 'newsroom', now() + interval '1 day', 'published');
insert into public.press_releases (org_id, created_by, slug, title_en, state, scheduled_for)
  values (:'maple', auth.uid(), 'scheduled-one', 'Planned', 'scheduled', now() + interval '3 days');
insert into public.press_assets (org_id, created_by, kind, title, body_en, body_fr, newsroom_visible)
  values (:'maple', auth.uid(), 'boilerplate', 'About', 'About us', 'À propos', true);
-- Eve's desk publishes too, and Eve makes a desk with nothing public.
select pg_temp.as_user('00000000-0000-0000-0000-000000000003', 'eve@other.ca');
select pg_temp.eq(public.press_set_newsroom_email(:'maple', 'eve@other.ca') ->> 'error', 'not_allowed', 'a non-member cannot set the email');
insert into public.press_releases (org_id, created_by, slug, title_en, title_fr, body_en, body_fr, state, published_at, newsroom_state)
  values (:'other', auth.uid(), 'eve-news', 'Eve news', 'Nouvelles d’Eve', 'Eve news body.', 'Corps des nouvelles d’Eve.', 'newsroom', now() - interval '1 hour', 'published');
insert into public.press_assets (org_id, created_by, kind, title, body_en, body_fr, newsroom_visible)
  values (:'other', auth.uid(), 'boilerplate', 'Eve about', 'Eve', 'Ève', true);
select public.press_create_org('Quiet Desk') ->> 'slug' as quiet \gset
insert into public.press_releases (org_id, created_by, slug, title_en)
  select id, auth.uid(), 'draft-only', 'Draft' from public.press_orgs where slug = :'quiet';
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

-- 0011: direct table writes meet the same desk boundaries as the core.
insert into public.press_access (org_id, user_id, role, granted_by)
  values (:'other', '00000000-0000-0000-0000-000000000002', 'owner', '00000000-0000-0000-0000-000000000003');
insert into public.press_chat_threads (user_id, org_id)
  values ('00000000-0000-0000-0000-000000000001', :'maple') returning id as ada_thread \gset
insert into public.press_chat_threads (user_id, org_id)
  values ('00000000-0000-0000-0000-000000000002', :'other') returning id as grace_other_thread \gset
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_campaigns set org_id = %L where org_id = %L', :'other', :'maple'), '42501'),
  'refused', 'direct mutation cannot move a row between organizations');
select pg_temp.eq(pg_temp.refused(
  'update public.press_orgs set slug = ''moved'' where id = (select id from public.press_orgs where slug = ''erable-cie'')', '23514'),
  'refused', 'an organization keeps its public address');
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_campaigns set created_by = %L where org_id = %L', auth.uid(), :'maple'), '42501'),
  'refused', 'a row keeps its author');
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_campaigns set created_by = null where org_id = %L', :'maple'), '42501'),
  'refused', 'a member cannot blank a row''s author');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_campaigns (org_id, created_by, name) values (%L, %L, ''Spoofed'')',
  :'maple', '00000000-0000-0000-0000-000000000001'), '23514'),
  'refused', 'a member cannot write in another member''s name');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_campaigns (org_id, name) values (%L, ''Anonymous'')', :'maple'), '23514'),
  'refused', 'a member cannot write a desk row without its author');
select id as collaborative_campaign, sync_revision as collaborative_rev
  from public.press_campaigns where org_id = :'maple' and name = 'Launch' \gset
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c008', 'press_campaigns', :'collaborative_campaign', :'maple',
  :'collaborative_rev'::bigint, '{"name":"Edited collaboratively"}'::jsonb, false) ->> 'result' as collaborative_result \gset
select pg_temp.eq(:'collaborative_result', 'ok'::text, 'another member edits through admission');
select pg_temp.eq((select created_by from public.press_campaigns where org_id = :'maple' and name = 'Edited collaboratively'),
  '00000000-0000-0000-0000-000000000001'::uuid, 'another member''s edit keeps the row''s first author');
insert into public.press_outlets (org_id, created_by, name) values (:'other', auth.uid(), 'Other outlet') returning id as other_outlet \gset
insert into public.press_media_contacts (org_id, created_by, outlet_id, name, email)
  values (:'other', auth.uid(), :'other_outlet', 'Other Jo', 'jo@other.example') returning id as other_contact \gset
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_pitches (org_id, created_by, contact_id, subject_en) values (%L, %L, %L, ''Cross'')',
  :'maple', auth.uid(), :'other_contact'), '23514'),
  'refused', 'a pitch cannot reference another organization''s contact');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_chat_messages (user_id, org_id, thread_id, role, content) values (%L, %L, %L, ''user'', ''Cross'')',
  auth.uid(), :'maple', :'grace_other_thread'), '23514'),
  'refused', 'a chat message cannot reference another organization''s thread');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_chat_messages (user_id, org_id, thread_id, role, content) values (%L, %L, %L, ''user'', ''Cross'')',
  auth.uid(), :'maple', :'ada_thread'), '23514'),
  'refused', 'a chat message cannot reference another member''s thread');
select pg_temp.eq(pg_temp.refused(
  'update public.press_releases set title_en = ''Rewritten'' where slug = ''launch''', '42501'),
  'refused', 'a published release does not rewrite its public text');
select pg_temp.eq(pg_temp.refused(
  'delete from public.press_releases where slug = ''launch''', '42501'),
  'refused', 'a published release is not deleted');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_releases (org_id, created_by, slug, title_en, title_fr, body_en, state, published_at, newsroom_state) values (%L, %L, ''half'', ''Half'', ''Moitié'', ''English only'', ''newsroom'', now(), ''published'')',
  :'maple', auth.uid()), '23514'),
  'refused', 'a published release must carry both languages');
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_assets set title = ''Rewritten'' where org_id = %L and kind = ''logo''', :'maple'), '42501'),
  'refused', 'a visible asset does not rewrite its public text');
select pg_temp.eq(pg_temp.refused(format(
  'delete from public.press_assets where org_id = %L and kind = ''logo''', :'maple'), '42501'),
  'refused', 'a visible asset is not deleted');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_media_contacts (org_id, created_by, name, email) values (%L, %L, ''Bad Jo'', ''jo@maple.example?cc=attacker.example'')',
  :'maple', auth.uid()), '23514'),
  'refused', 'a contact address cannot smuggle a mail header');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_outlets (org_id, created_by, name, website) values (%L, %L, ''Bad outlet'', ''javascript:alert(1)'')',
  :'maple', auth.uid()), '23514'),
  'refused', 'an outlet address is a web address');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_mentions (org_id, created_by, title, url) values (%L, %L, ''Bad mention'', ''javascript:alert(1)'')',
  :'maple', auth.uid()), '23514'),
  'refused', 'a mention address is a web address');
insert into public.press_media_contacts (org_id, created_by, name, email)
  values (:'maple', auth.uid(), 'Jo', ' Jo@Maple.EXAMPLE ') returning id as maple_contact \gset
select pg_temp.eq((select email from public.press_media_contacts where id = :'maple_contact'), 'jo@maple.example'::text, 'a contact address is trimmed and lowered');
insert into public.press_pitches (org_id, created_by, contact_id, subject_en, status, sent_at)
  values (:'maple', auth.uid(), :'maple_contact', 'Sent pitch', 'sent', now()) returning id as sent_pitch \gset
select pg_temp.eq(pg_temp.refused(format(
  'delete from public.press_pitches where id = %L', :'sent_pitch'), '42501'),
  'refused', 'a sent pitch is kept');
-- The admission RPC is now the only member mutation path; the public-record
-- invariants still bind it. Direct writes above fail earlier at privilege,
-- so these cases exercise the triggers themselves.
select id as public_release_id, sync_revision as public_release_rev
  from public.press_releases where slug = 'launch' \gset
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c009'', ''press_releases'', %L, %L, %s, ''{"title_en":"Rewritten"}''::jsonb, false)',
  :'public_release_id', :'maple', :'public_release_rev'), '23514'),
  'refused', 'the admission RPC cannot rewrite a published release');
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c010'', ''press_releases'', %L, %L, %s, ''{}''::jsonb, true)',
  :'public_release_id', :'maple', :'public_release_rev'), '23514'),
  'refused', 'the admission RPC cannot delete a published release');
select id as visible_asset_id, sync_revision as visible_asset_rev
  from public.press_assets where org_id = :'maple' and kind = 'logo' and newsroom_visible limit 1 \gset
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c011'', ''press_assets'', %L, %L, %s, ''{"title":"Rewritten"}''::jsonb, false)',
  :'visible_asset_id', :'maple', :'visible_asset_rev'), '23514'),
  'refused', 'the admission RPC cannot rewrite a visible asset');
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c012'', ''press_assets'', %L, %L, %s, ''{}''::jsonb, true)',
  :'visible_asset_id', :'maple', :'visible_asset_rev'), '23514'),
  'refused', 'the admission RPC cannot delete a visible asset');
select sync_revision as sent_pitch_rev from public.press_pitches where id = :'sent_pitch' \gset
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c013'', ''press_pitches'', %L, %L, %s, ''{}''::jsonb, true)',
  :'sent_pitch', :'maple', :'sent_pitch_rev'), '23514'),
  'refused', 'the admission RPC cannot delete a sent pitch');

select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_campaigns (org_id, created_by, name, objective) values (%L, %L, ''Long'', repeat(''x'', 4001))',
  :'maple', auth.uid()), '23514'),
  'refused', 'a campaign objective cannot bypass the core''s length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_releases (org_id, created_by, slug, title_en) values (%L, %L, repeat(''a'', 81), ''Long'')',
  :'maple', auth.uid()), '23514'),
  'refused', 'a release slug keeps its core length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_chat_messages (user_id, org_id, role, content) values (%L, %L, ''user'', repeat(''x'', 12001))',
  auth.uid(), :'maple'), '23514'),
  'refused', 'a chat turn cannot bypass the core''s length');
select pg_temp.eq(pg_temp.refused(format(
  'insert into public.press_chat_messages (user_id, org_id, role, content, action) values (%L, %L, ''assistant'', ''x'', jsonb_build_object(''x'', repeat(''x'', 100001)))',
  auth.uid(), :'maple'), '23514'),
  'refused', 'a chat action blob cannot be oversized through PostgREST');
select pg_temp.eq(pg_temp.refused(
  'select public.press_delete_account_access(''00000000-0000-0000-0000-000000000002'')', '42501'),
  'refused', 'members cannot delete account access directly');
reset role;

-- Organization closing: the owner types the name; the desk closes to every
-- member at once, the door still lists it for cancellation, and the purge
-- cascades it away after its 30 days.
insert into public.press_orgs (name, slug, created_by) values ('Closing Co', 'closing-co', '00000000-0000-0000-0000-000000000002') returning id as closing_org \gset
insert into public.press_access (org_id, user_id, role) values (:'closing_org', '00000000-0000-0000-0000-000000000002', 'owner');
insert into public.press_campaigns (org_id, created_by, name) values (:'closing_org', '00000000-0000-0000-0000-000000000002', 'Closing campaign');
insert into public.press_assets (org_id, created_by, kind, title, body_en, body_fr, newsroom_visible)
  values (:'closing_org', '00000000-0000-0000-0000-000000000002', 'boilerplate', 'Closing', 'Closing.', 'Fermeture.', true);
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
select pg_temp.eq(public.press_close_org(:'closing_org', 'wrong') ->> 'error', 'wrong_name', 'closing needs the organization name');
select pg_temp.eq((public.press_close_org(:'closing_org', ' Closing Co ') ? 'purge_after')::boolean, true, 'the owner closes with the typed name');
select pg_temp.eq(public.press_newsroom('closing-co'), null::jsonb, 'a closing organization leaves the public newsroom');
select pg_temp.eq((select count(*) from public.press_campaigns where org_id = :'closing_org'), 0::bigint, 'a closing organization opens to no member');
select pg_temp.eq((select count(*) from jsonb_array_elements(public.press_memberships()) x
   where x ->> 'organization_id' = :'closing_org' and (x ->> 'closing')::boolean), 1::bigint,
  'the door still lists a closing organization');
select pg_temp.eq(public.press_cancel_close(:'closing_org'), '{}'::jsonb, 'the owner keeps it in time');
select pg_temp.eq((select count(*) from public.press_campaigns where org_id = :'closing_org'), 1::bigint, 'a kept organization opens again');
select pg_temp.eq((public.press_newsroom('closing-co') -> 'org' ->> 'slug'), 'closing-co', 'a kept organization returns to the public newsroom');
select pg_temp.eq((public.press_close_org(:'closing_org', 'Closing Co') ? 'purge_after')::boolean, true, 'closed again for the purge');
select pg_temp.eq(pg_temp.refused(
  format('update public.press_orgs set closing_requested_at = now(), closing_requested_by = auth.uid(), purge_after = now() where id = %L', :'maple'), '42501'),
  'refused', 'the closing lifecycle is not a direct table write');
reset role;
select set_config('press.org_closing_write', 'on', false);
update public.press_orgs set purge_after = now() - interval '1 minute' where id = :'closing_org';
select set_config('press.org_closing_write', '', false);
select pg_temp.eq((select count(*) from press_private.press_orgs_due_for_purge() where press_orgs_due_for_purge = :'closing_org'), 1::bigint, 'the due closing organization is listed');
select pg_temp.eq(press_private.press_purge_org(:'closing_org'), '{}'::jsonb, 'the purge deletes it');
select pg_temp.eq((select count(*) from public.press_orgs where id = :'closing_org'), 0::bigint, 'the organization is gone');
select pg_temp.eq((select count(*) from public.press_access where org_id = :'closing_org'), 0::bigint, 'its memberships cascade');
select pg_temp.eq((select count(*) from public.press_campaigns where org_id = :'closing_org'), 0::bigint, 'its desk cascades');
select pg_temp.eq((select count(*) from public.press_org_deletions where id = :'closing_org'), 1::bigint, 'only its tombstone stays');
select pg_temp.eq(press_private.press_purge_org(:'closing_org') ->> 'error', 'not_due', 'a purged organization cannot purge twice');

insert into auth.users values ('00000000-0000-0000-0000-000000000009', 'solo@example.ca');
select pg_temp.as_user('', '');
set role service_role;
select pg_temp.eq(public.press_delete_account_access('00000000-0000-0000-0000-000000000002') ->> 'error',
  'last_owner', 'account deletion still keeps the last owner with a team');
select pg_temp.eq((select count(*) from public.press_access where user_id = '00000000-0000-0000-0000-000000000002'), 2::bigint,
  'a refused account deletion removes no membership');
insert into public.press_orgs (name, slug) values ('Solo Desk', 'solo-desk') returning id as solo_org \gset
insert into public.press_access (org_id, user_id, role) values (:'solo_org', '00000000-0000-0000-0000-000000000009', 'owner');
select pg_temp.eq(public.press_delete_account_access('00000000-0000-0000-0000-000000000009') ->> 'ok',
  'true', 'a sole owner of an empty desk can delete their access');
select pg_temp.eq((select count(*) from public.press_access where user_id = '00000000-0000-0000-0000-000000000009'), 0::bigint,
  'the account-access step deletes every membership');
select pg_temp.eq((select closing_requested_at is not null and purge_after is not null from public.press_orgs where id = :'solo_org'), true,
  'an organization left with no member closes for the purge');
reset role;
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000002', 'grace@maple.ca');
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_orgs set ai_daily_token_cap = 999999999 where id = %L', :'maple'), '42501'),
  'refused', 'the organization spend ceiling is not a member write');
reset role;
select pg_temp.as_user('', '');
update public.press_orgs set ai_daily_token_cap = 100000 where id = :'maple';
insert into public.ai_usage_claims (org_id, user_id, operation, route_key, status, reserved_tokens, day)
values (:'maple', '00000000-0000-0000-0000-000000000002', 'chat', 'press_ai', 'claimed', 99950, (timezone('utc', now()))::date);
set role service_role;
select pg_temp.eq((public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'capcheck', 'press_ai', 300, 2, 99, 999999, 9999, 50) ->> 'scope'), 'org_daily_tokens', 'an open claim''s reservation spends the organization cap');
update public.press_orgs set ai_daily_token_cap = 100000000 where id = :'maple';
select public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'reservecheck', 'press_ai', 300, 2, 99, 999999, 9999, 123) ->> 'allowed' as reserve_allowed \gset
select pg_temp.eq(:'reserve_allowed'::text, 'true', 'a reserved claim is allowed under the cap');
reset role;
select pg_temp.eq((select reserved_tokens from public.ai_usage_claims where operation = 'reservecheck'), 123, 'the claim stores its reservation');
set role service_role;
select public.press_claim_ai_usage('00000000-0000-0000-0000-000000000002', :'maple', 'compatop', 'press_ai', 300, 99, 99, 999999, 9999) ->> 'allowed' as compat_allowed \gset
reset role;
select pg_temp.eq(:'compat_allowed'::text, 'true', 'the compatibility claim signature still works');
select pg_temp.eq((select reserved_tokens from public.ai_usage_claims where operation = 'compatop'), 8000, 'the compatibility signature still reserves conservatively');
insert into public.ai_usage_claims (user_id, operation, route_key) values (null, 'erasedperson', 'press_ai');
select pg_temp.eq((select count(*) from public.ai_usage_claims where operation = 'erasedperson' and user_id is null), 1::bigint,
  'an erased person can leave the usage ledger while its organization evidence stays');
delete from public.ai_usage_claims where operation in ('chat', 'reservecheck', 'compatop', 'erasedperson');
insert into public.press_assets (id, org_id, created_by, kind, title, storage_key, newsroom_visible) values
  ('00000000-0000-0000-0000-0000000000a2', :'maple', '00000000-0000-0000-0000-000000000002', 'logo', 'Hidden logo',
   :'maple' || '/00000000-0000-0000-0000-0000000000a2/00000000-0000-0000-0000-0000000000f2', false);
select pg_temp.eq(pg_temp.refused($q$update public.press_assets set storage_key = 'maple/logo.png' where id = '00000000-0000-0000-0000-0000000000a2'$q$, '23514'), 'refused', 'an asset key stays inside its org and asset');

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
select pg_temp.as_user('', '');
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

-- Erasure's foreign-key cleanup survives the identity trigger: membership
-- rows cascade away, while the organization's authored records keep their
-- row identity and lose only the erased person key.
select pg_temp.as_user('', '');
insert into auth.users values ('00000000-0000-0000-0000-000000000099', 'erase@example.ca');
insert into public.press_orgs (id, name, slug, created_by)
  values ('00000000-0000-0000-0000-000000000099', 'Erasure Co', 'erasure-co', '00000000-0000-0000-0000-000000000099');
insert into public.press_access (org_id, user_id, role, granted_by)
  values ('00000000-0000-0000-0000-000000000099', '00000000-0000-0000-0000-000000000099', 'owner', '00000000-0000-0000-0000-000000000099');
insert into public.press_campaigns (org_id, created_by, name)
  values ('00000000-0000-0000-0000-000000000099', '00000000-0000-0000-0000-000000000099', 'Erasure campaign');
delete from auth.users where id = '00000000-0000-0000-0000-000000000099';
select pg_temp.eq((select count(*) from public.press_access where user_id = '00000000-0000-0000-0000-000000000099'), 0::bigint,
  'erasure cascades membership away');
select pg_temp.eq((select created_by is null from public.press_campaigns where org_id = '00000000-0000-0000-0000-000000000099'), true,
  'erasure blanks the person key on the organization record');

-- The member-facing erasure RPC commits the auth identity and personal rows
-- together, captures exact attachment keys for storage cleanup, and verifies
-- every user-keyed row before returning success.
insert into auth.users values ('00000000-0000-0000-0000-000000000100', 'press-erase@example.ca');
insert into public.profiles (id) values ('00000000-0000-0000-0000-000000000100');
insert into public.press_orgs (id, name, slug, created_by)
  values ('00000000-0000-0000-0000-000000000100', 'Erasure Two', 'erasure-two', '00000000-0000-0000-0000-000000000100');
insert into public.press_access (org_id, user_id, role)
  values ('00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', 'owner');
insert into public.press_memories (org_id, user_id, text_en)
  values ('00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', 'private memory');
insert into public.press_chat_threads (id, org_id, user_id)
  values ('00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100');
-- A pre-0017 row may carry a legacy arbitrary key. The migration does not
-- rewrite or drop that evidence; erasure must still take its exact bytes.
alter table public.press_chat_attachments disable trigger press_chat_attachments_key_guard;
insert into public.press_chat_attachments (org_id, user_id, storage_key, mime, size_bytes)
  values ('00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', 'legacy/arbitrary.png', 'image/png', 1);
alter table public.press_chat_attachments enable trigger press_chat_attachments_key_guard;
-- The direct surface that made that arbitrary key possible is closed now:
-- members cannot insert attachment rows at all, and the trigger is defence
-- in depth if a future migration ever restores a server-mediated insert.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000100', 'press-erase@example.ca');
select pg_temp.eq(pg_temp.refused(
  'insert into public.press_chat_attachments (org_id, user_id, storage_key, mime, size_bytes) values (''00000000-0000-0000-0000-000000000100'', ''00000000-0000-0000-0000-000000000100'', ''other-tenant/victim.png'', ''image/png'', 1)',
  '42501'), 'refused'::text, 'a member cannot insert an arbitrary attachment storage key');
set role service_role;
select pg_temp.as_user('', '');
select pg_temp.eq(pg_temp.refused(
  'insert into public.press_chat_attachments (org_id, user_id, storage_key, mime, size_bytes) values (''00000000-0000-0000-0000-000000000100'', ''00000000-0000-0000-0000-000000000100'', ''other-tenant/victim.png'', ''image/png'', 1)',
  'P0001'), 'refused'::text, 'even a server write cannot use an unscoped attachment storage key');
insert into public.press_chat_attachments (id, org_id, user_id, storage_key, mime, size_bytes)
  values ('00000000-0000-0000-0000-000000000102', '00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100/00000000-0000-0000-0000-000000000100/00000000-0000-0000-0000-000000000102', 'image/png', 1);
delete from public.press_chat_attachments where id = '00000000-0000-0000-0000-000000000102';
reset role;
select pg_temp.as_user('', '');
insert into public.press_invitations (org_id, email, role, claimed_by)
  values ('00000000-0000-0000-0000-000000000100', 'press-erase+invite@example.ca', 'member', '00000000-0000-0000-0000-000000000100');
insert into public.ai_usage_claims (org_id, user_id, operation, route_key)
  values ('00000000-0000-0000-0000-000000000100', '00000000-0000-0000-0000-000000000100', 'chat', 'press_ai');
select public.press_erase_account('00000000-0000-0000-0000-000000000100', 'press-erase@example.ca', '00000000-0000-0000-0000-0000000001aa') as erasure_result \gset
select pg_temp.eq(:'erasure_result'::jsonb ->> 'ok', 'true'::text, 'atomic erasure reports success only after verification');
select pg_temp.eq(jsonb_array_length((:'erasure_result'::jsonb -> 'storage_keys')), 1, 'the exact attachment key commits with the receipt');
select pg_temp.eq((:'erasure_result'::jsonb -> 'storage_keys') ->> 0, 'legacy/arbitrary.png'::text, 'the receipt key is the legacy key');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000100'), 0::bigint, 'atomic erasure removes auth');
select pg_temp.eq((select count(*) from public.press_memories where user_id = '00000000-0000-0000-0000-000000000100'), 0::bigint, 'atomic erasure removes memories');
select pg_temp.eq((select count(*) from public.press_chat_attachments where user_id = '00000000-0000-0000-0000-000000000100'), 0::bigint, 'atomic erasure removes attachment rows');
select pg_temp.eq((select count(*) from public.press_invitations where lower(email) = 'press-erase+invite@example.ca'), 0::bigint, 'atomic erasure removes invitation email');
select pg_temp.eq((select user_id is null from public.ai_usage_claims where org_id = '00000000-0000-0000-0000-000000000100'), true, 'organization usage evidence loses the person key');
select pg_temp.eq((select jsonb_array_length(storage_keys) from public.press_erasure_cleanups where erased_user_id = '00000000-0000-0000-0000-000000000100'), 1, 'the storage cleanup receipt survives the account commit');
select pg_temp.eq((select count(*) from public.press_erasure_operations where operation_id = '00000000-0000-0000-0000-0000000001aa' and status = 'account_deleted'), 1::bigint, 'the operation receipt commits with auth erasure');

-- A future user_id-keyed table is never silently forgotten: erasure refuses
-- before touching the account until the migration names its erasure rule.
insert into auth.users values ('00000000-0000-0000-0000-000000000101', 'schema-gap@example.ca');
create table public.erasure_gap_probe (user_id uuid);
insert into public.erasure_gap_probe values ('00000000-0000-0000-0000-000000000101');
select pg_temp.eq(pg_temp.refused(
  'select public.press_erase_account(''00000000-0000-0000-0000-000000000101'', ''schema-gap@example.ca'')',
  'P0001'), 'refused'::text, 'unknown user_id schema gap refuses erasure');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000101'), 1::bigint, 'schema-gap refusal preserves the account');
drop table public.erasure_gap_probe;
select public.press_erase_account('00000000-0000-0000-0000-000000000101', 'schema-gap@example.ca') ->> 'ok' as second_erasure \gset
select pg_temp.eq(:'second_erasure', 'true'::text, 'erasure proceeds after the schema gap is removed');
select pg_temp.eq((select count(*) from auth.users where id = '00000000-0000-0000-0000-000000000101'), 0::bigint, 'second erasure removes auth');



-- Mutable desk rows are server-authoritative compare-and-writes. A stale
-- whole-row base conflicts, while an exact operation retry replays its receipt.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c001', 'press_campaigns',
  '00000000-0000-0000-0000-00000000c101', :'maple', null,
  '{"name":"Concurrent campaign","channel":"press"}'::jsonb, false) as sync_admitted \gset
select pg_temp.eq((:'sync_admitted'::jsonb ->> 'result'), 'ok'::text, 'Press: RPC admits a new mutable row');
select (:'sync_admitted'::jsonb ->> 'revision')::bigint as sync_rev_one \gset
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c001', 'press_campaigns',
  '00000000-0000-0000-0000-00000000c101', :'maple', null,
  '{"name":"Concurrent campaign","channel":"press"}'::jsonb, false) as sync_replayed \gset
select pg_temp.eq((:'sync_replayed'::jsonb ->> 'revision'), :'sync_rev_one'::text, 'Press: exact retry replays the same revision');
select pg_temp.eq((select count(*) from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 1::bigint, 'Press: retry writes the row once');
select pg_temp.eq(pg_temp.refused(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c001'', ''press_campaigns'', ''00000000-0000-0000-0000-00000000c101'', ' || quote_literal(:'maple') || ', null, ''{"name":"Different facts"}''::jsonb, false)',
  'key_conflict'), 'refused'::text, 'Press: reusing an operation id with different facts conflicts');
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c002', 'press_campaigns',
  '00000000-0000-0000-0000-00000000c101', :'maple', :'sync_rev_one'::bigint,
  '{"name":"Accepted update","channel":"press"}'::jsonb, false) as sync_updated \gset
select (:'sync_updated'::jsonb ->> 'revision')::bigint as sync_rev_two \gset
select pg_temp.eq((:'sync_rev_two'::bigint > :'sync_rev_one'::bigint), true, 'Press: accepted update advances the server revision');
select pg_temp.eq((select name from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 'Accepted update'::text, 'Press: accepted update is stored');
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c003'', ''press_campaigns'', ''00000000-0000-0000-0000-00000000c101'', %L, %s, ''{"name":"Stale update"}''::jsonb, false)',
  :'maple', :'sync_rev_one'), 'P0001'), 'refused'::text, 'Press: stale RPC base conflicts');
select pg_temp.eq((select name from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 'Accepted update'::text, 'Press: stale RPC writes nothing');
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c004'', ''press_campaigns'', ''00000000-0000-0000-0000-00000000c102'', %L, null, ''{"name":"Bad","not_a_column":1}''::jsonb, false)',
  :'maple'), '22023'), 'refused'::text, 'Press: unknown row fields are refused');

-- A legacy whole-row upsert carries the base it read. After another write
-- advances the server revision, replaying that old full row cannot overwrite it.
select sync_revision as legacy_base from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101' \gset
select pg_temp.eq(pg_temp.refused(
  'update public.press_campaigns set objective = ''direct patch'' where id = ''00000000-0000-0000-0000-00000000c101''',
  '42501'), 'refused'::text, 'Press: direct member mutation is closed');
set role service_role;
update public.press_campaigns
   set name = 'Newer whole row', sync_revision = :'legacy_base'::bigint
 where id = '00000000-0000-0000-0000-00000000c101';
select pg_temp.eq(pg_temp.refused(format(
  'update public.press_campaigns set name = ''Stale whole row'', sync_revision = %s where id = ''00000000-0000-0000-0000-00000000c101''',
  :'legacy_base'), 'P0001'), 'refused'::text, 'Press: stale whole-row upsert conflicts');
select pg_temp.eq((select name from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 'Newer whole row'::text, 'Press: stale whole-row upsert writes nothing');
update public.press_campaigns set objective = 'narrow server patch' where id = '00000000-0000-0000-0000-00000000c101';
select pg_temp.eq((select objective from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 'narrow server patch'::text, 'Press: a narrow server patch still advances the row');
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-000000000001', 'ada@maple.ca');

select sync_revision as sync_delete_base from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101' \gset
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c005', 'press_campaigns',
  '00000000-0000-0000-0000-00000000c101', :'maple', :'sync_delete_base'::bigint,
  '{}'::jsonb, true) as sync_deleted \gset
select public.press_row_sync_write(
  '00000000-0000-0000-0000-00000000c005', 'press_campaigns',
  '00000000-0000-0000-0000-00000000c101', :'maple', :'sync_delete_base'::bigint,
  '{}'::jsonb, true) as sync_delete_replayed \gset
select pg_temp.eq((:'sync_deleted'::jsonb), (:'sync_delete_replayed'::jsonb), 'Press: delete retry replays its receipt');
select pg_temp.eq((select count(*) from public.press_campaigns where id = '00000000-0000-0000-0000-00000000c101'), 0::bigint, 'Press: delete is stored once');

select pg_temp.as_user('00000000-0000-0000-0000-000000000003', 'eve@other.ca');
select pg_temp.eq(pg_temp.refused(format(
  'select public.press_row_sync_write(''00000000-0000-0000-0000-00000000c006'', ''press_campaigns'', ''00000000-0000-0000-0000-00000000c103'', %L, null, ''{"name":"Cross tenant"}''::jsonb, false)',
  :'maple'), '42501'), 'refused'::text, 'Press: another organization cannot use the admission RPC');
reset role;
select pg_temp.as_user('', '');

-- External hosted/custom model processors stay impossible while consent is
-- undefined; first-party local/self-hosted rows remain available.
begin;
set constraints all immediate;
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e101', 'press-guard-openai', 'guard openai', 'openai', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('press_ai', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Press: an active hosted model route is refused');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('press_ai', 'chat', '00000000-0000-0000-0000-00000000e101', 'guard-model', 'inactive');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_routes set status = 'active'
     where provider_id = '00000000-0000-0000-0000-00000000e101'$$,
  'P0001'), 'refused'::text, 'Press: enabling a hosted model route is refused');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e102', 'press-guard-custom', 'guard custom', 'custom', 'active', 'https://example.invalid');
select pg_temp.eq(pg_temp.refused(
  $$insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
    values ('press_ai', 'chat', '00000000-0000-0000-0000-00000000e102', 'guard-model', 'active')$$,
  'P0001'), 'refused'::text, 'Press: custom is not a first-party classification');
insert into public.ai_model_providers (id, provider_key, display_name, provider_type, status, base_url)
values ('00000000-0000-0000-0000-00000000e103', 'press-guard-selfhost', 'guard selfhost', 'self_hosted', 'active', 'https://example.invalid');
insert into public.ai_model_routes (route_key, operation, provider_id, model_name, status)
values ('press_ai', 'chat', '00000000-0000-0000-0000-00000000e103', 'guard-model', 'active');
select pg_temp.eq(1, 1, 'Press: a first-party self-hosted route may be active');
select pg_temp.eq(pg_temp.refused(
  $$update public.ai_model_providers set provider_type = 'huggingface'
     where id = '00000000-0000-0000-0000-00000000e103'$$,
  'P0001'), 'refused'::text, 'Press: reclassifying an active first-party route as hosted is refused');
select pg_temp.eq((select count(*) from public.ai_model_routes r join public.ai_model_providers p on p.id = r.provider_id where r.status = 'active' and p.status = 'active' and p.provider_type not in ('local','self_hosted')), 0::bigint, 'Press: no active external-processor route exists');
rollback;

\echo PRESS PASSED
