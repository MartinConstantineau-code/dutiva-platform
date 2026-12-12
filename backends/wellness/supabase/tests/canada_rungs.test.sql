-- canada_rungs — the DB half of the ADR-0005 staging, run against the
-- local Supabase (supabase db start), never a live project:
--
--   psql $DB_URL -v ON_ERROR_STOP=1 -f supabase/tests/canada_rungs.test.sql
--
-- Assertion style: ok(condition, label) raises on failure so the file
-- exits nonzero at the first break; raises(sql, match) demands an
-- error whose message contains `match`. Everything runs inside one
-- transaction that rolls back — local state is untouched at the end.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, match text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like ('FAIL%') then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;
-- the cloud-route guard triggers are INITIALLY DEFERRED: inside this
-- throwaway transaction make them fire per statement, while the
-- rollback still leaves local state untouched.
set constraints all immediate;

-- ── fixtures ─────────────────────────────────────────────────────────
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000a1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000a2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

select pg_temp.raises(
  $$insert into auth.users (id) values ('00000000-0000-4000-8000-0000000000aa')$$,
  'adult_required', 'signup: a new auth user without the adult declaration is refused');
select pg_temp.raises(
  $$insert into auth.users (id, raw_user_meta_data) values
    ('00000000-0000-4000-8000-0000000000ab', '{"adult_declared":true,"adult_declaration_version":"wrong"}'::jsonb)$$,
  'adult_required', 'signup: a wrong adult-declaration version is refused');
select pg_temp.ok(
  (select raw_user_meta_data ? 'adult_declaration_at'
   from auth.users where id = '00000000-0000-4000-8000-0000000000a1'),
  'signup: the server stamps the adult-declaration time');
select pg_temp.raises(
  $$insert into public.community_handles (user_id, handle, accepted_adult_declaration)
    values ('00000000-0000-4000-8000-0000000000a1', 'undated-adult', true)$$,
  'community_handles_adult_declaration_record', 'community: an accepted adult declaration needs its version and date');
select pg_temp.raises(
  $$insert into public.community_handles
    (user_id, handle, accepted_adult_declaration, adult_declaration_at, adult_declaration_version)
    values ('00000000-0000-4000-8000-0000000000a1', 'wrong-version-adult', true, now(), 'wrong')$$,
  'community_handles_adult_declaration_record', 'community: a wrong adult-declaration version is refused');

select pg_temp.raises(
  $$insert into public.portal_habits (user_id, name) values
    ('00000000-0000-4000-8000-0000000000a2', repeat('x', 201))$$,
  'portal_habits_name_length', 'content contract: a habit name longer than the core allows is refused');
select pg_temp.raises(
  $$insert into public.portal_health_items (user_id, kind, title, detail) values
    ('00000000-0000-4000-8000-0000000000a2', 'condition', 'x', jsonb_build_object('note', repeat('x', 2001)))$$,
  'portal_health_items_note_length', 'content contract: a record note longer than the core allows is refused');
select pg_temp.raises(
  $$insert into public.portal_journal_entries (user_id, body) values
    ('00000000-0000-4000-8000-0000000000a2', repeat('x', 20001))$$,
  'portal_journal_entries_body_length', 'content contract: a journal page longer than the core allows is refused');

insert into public.community_note_requests
  (sender_id, recipient_id, sender_handle, body, content_hash, status) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a2',
   'one', 'hello there', 'hash-one', 'pending');
select pg_temp.raises(
  $$insert into public.community_note_requests
    (sender_id, recipient_id, sender_handle, body, content_hash, status) values
    ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a1',
     'two', 'hello back', 'hash-two', 'held')$$,
  'cnr_open_pair_dedupe', 'notes: a reverse open request for the same pair is refused');

insert into public.portal_members (user_id, is_staff) values
  ('00000000-0000-4000-8000-0000000000a1', true),
  ('00000000-0000-4000-8000-0000000000a2', false)
on conflict (user_id) do update set is_staff = excluded.is_staff;

-- ── C1: the guard ────────────────────────────────────────────────────
-- seeded state: the provider rows stay disabled, and no Canadian bedrock
-- rung may treat residency as consent. The mixed embedding route carries
-- no external provider until public and private retrieval are separated.
select pg_temp.ok(
  (select count(*) = 3 from public.portal_ai_providers where kind = 'bedrock' and enabled = false),
  'seeds: three bedrock providers, all disabled');
select pg_temp.ok(
  (select count(*) = 2 from public.portal_ai_routes r
    join public.portal_ai_providers p on p.id = r.provider_id
   where p.kind = 'bedrock' and r.requires_consent = true),
  'seeds: Canadian bedrock chat rungs are consent-gated');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_ai_routes r
    join public.portal_ai_providers p on p.id = r.provider_id
   where p.kind in ('cloud', 'bedrock') and r.route in ('mira_ambient', 'mira_embed')),
  'seeds: no external provider sits on ambient or mixed embedding routes');

-- A Canadian bedrock row is external inference, not implied consent:
-- unconsented member-facing use is refused; explicit consent-gating may
-- sit there while the provider itself remains disabled.
insert into public.portal_ai_providers (id, kind, endpoint, model, enabled)
values ('test_ca_bedrock', 'bedrock', 'ca-central-1', 'ca.anthropic.claude-haiku-5-5', false);
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_chat', 90, 'test_ca_bedrock', false)$$,
  'consent-gated', 'guard: Canadian bedrock cannot serve unconsented');
insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
values ('mira_chat', 90, 'test_ca_bedrock', true);
select pg_temp.ok(true, 'guard: Canadian bedrock may sit consent-gated on mira_chat');
delete from public.portal_ai_routes where route = 'mira_chat' and rung = 90;

-- Geography and model geography do not alter the consent rule.
insert into public.portal_ai_providers (id, kind, endpoint, model, enabled)
values ('test_us_region', 'bedrock', 'us-east-1', 'anthropic.claude-haiku-5-5', false);
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_chat', 90, 'test_us_region', false)$$,
  'consent-gated', 'guard: a us-east-1 row cannot serve unconsented');
insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
values ('mira_chat', 90, 'test_us_region', true);
select pg_temp.ok(true, 'guard: non-Canadian bedrock may sit consent-gated on mira_chat');
delete from public.portal_ai_routes where route = 'mira_chat' and rung = 90;

-- Member-blind/mixed routes are ineligible even with the consent bit:
-- they cannot prove which member's private text is being embedded or
-- moderated, and public corpus work has no member consent context.
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_ambient', 90, 'test_us_region', true)$$,
  'member-facing', 'guard: bedrock is kept off mira_ambient');
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_embed', 90, 'test_ca_bedrock', true)$$,
  'member-facing', 'guard: bedrock is kept off the mixed mira_embed route');

-- The cloud rule is the same external-inference rule.
insert into public.portal_ai_providers (id, kind, endpoint, model, enabled)
values ('test_cloud', 'cloud', 'https://example.com', 'x', false);
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_chat', 90, 'test_cloud', false)$$,
  'consent-gated', 'guard: kind=cloud needs requires_consent');
insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
values ('mira_chat', 90, 'test_cloud', true);
select pg_temp.ok(true, 'guard: cloud may sit consent-gated on mira_chat');
delete from public.portal_ai_routes where route = 'mira_chat' and rung = 90;
select pg_temp.raises(
  $$insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
    values ('mira_embed', 90, 'test_cloud', true)$$,
  'member-facing', 'guard: cloud is kept off the mixed mira_embed route');

-- First-party self-hosted rungs are the control: they are not external
-- inference and may remain unconsented on the product gateway.
insert into public.portal_ai_providers (id, kind, endpoint, model, enabled)
values ('test_self_hosted_guard', 'self_hosted', 'https://example.com', 'x', false);
insert into public.portal_ai_routes (route, rung, provider_id, requires_consent)
values ('mira_embed', 90, 'test_self_hosted_guard', false);
select pg_temp.ok(true, 'guard: first-party self-hosted embedding remains available without external consent');
delete from public.portal_ai_routes where route = 'mira_embed' and rung = 90;

-- ── C3: a cost for each turn ─────────────────────────────────────────
-- a half-priced provider: input priced, output not. A call that
-- reports output tokens can't be priced — pricing only the input
-- side would understate it.
insert into public.portal_ai_providers (id, kind, endpoint, model, enabled)
values ('test_half_priced', 'self_hosted', 'https://example.com', 'x', false);
insert into public.portal_ai_prices (provider_id, input_per_mtok, output_per_mtok, currency, checked_on, source_url)
values ('test_half_priced', 0.10, null, 'USD', '2026-11-14', 'test-fixture');

insert into public.portal_ai_telemetry
  (user_id, route, provider_id, rung, latency_ms, prompt_tokens, completion_tokens, outcome)
values
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'bedrock_haiku', 1, 900, 1000, 200, 'ok'),
  ('00000000-0000-4000-8000-0000000000a2', 'mira_embed', 'bedrock_embed', 1, 120, 500, null, 'ok'),
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'self_hosted_chat', 2, 60000, 1000, 200, 'ok'),
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'bedrock_haiku', 1, 800, null, null, 'ok'),
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'test_half_priced', 9, 500, 100, 50, 'ok'),
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'test_half_priced', 9, 500, 100, null, 'ok');

select pg_temp.ok(
  (select abs(est_cost - 0.00022) < 1e-8 from public.portal_ai_telemetry
    where provider_id = 'bedrock_haiku' and prompt_tokens = 1000),
  'cost: 1000in+200out on haiku ca. geo ($0.11/$0.55 per 1M) = $0.00022');
select pg_temp.ok(
  (select abs(est_cost - 0.00005) < 1e-8 from public.portal_ai_telemetry
    where provider_id = 'bedrock_embed'),
  'cost: 500 embed tokens on cohere ($0.10/1M, input only) = $0.00005');
select pg_temp.ok(
  (select est_cost is null from public.portal_ai_telemetry
    where provider_id = 'self_hosted_chat'),
  'cost: an unpriced provider logs NULL, never a guess');
select pg_temp.ok(
  (select est_cost is null from public.portal_ai_telemetry
    where provider_id = 'bedrock_haiku' and prompt_tokens is null),
  'cost: no token counts logs NULL, never a guess');
select pg_temp.ok(
  (select est_cost is null from public.portal_ai_telemetry
    where provider_id = 'test_half_priced' and completion_tokens = 50),
  'cost: a side with tokens and no price nulls the estimate — a half-priced call is a guess');
select pg_temp.ok(
  (select abs(est_cost - 0.00001) < 1e-8 from public.portal_ai_telemetry
    where provider_id = 'test_half_priced' and completion_tokens is null),
  'cost: input priced, no output tokens — only the priced side counts = $0.00001');

-- ai_cost_daily: staff only, aggregates, no member ids.
select pg_temp.raises(
  $$select * from public.ai_cost_daily()$$,
  'staff only', 'ai_cost_daily refuses an anonymous caller');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.raises(
  $$select * from public.ai_cost_daily()$$,
  'staff only', 'ai_cost_daily refuses a non-staff member');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a1';
select pg_temp.ok(
  (select calls = 5 and prompt_tokens = 2200 and completion_tokens = 450
     from public.ai_cost_daily() where route = 'mira_chat' limit 1),
  'ai_cost_daily aggregates calls and tokens per day/route');
select pg_temp.ok(
  (select count(*) = 0 from (
      select jsonb_object_keys(row_to_json(v)::jsonb) k
      from public.ai_cost_daily() v) keys
    where k ilike '%user%' or k ilike '%member%' or k ilike '%detail%'),
  'ai_cost_daily output carries no member identifiers or detail');

reset request.jwt.claim.sub;

-- ── C4: the 1024 columns + the setting switch ────────────────────────
insert into public.portal_knowledge (slug, title, body, kind, lang, status, embedding, embedding_1024)
values
  ('test-know-768', 'T', 'old', 'corpus', 'en', 'active',
   (select array_agg(0.9)::vector(768) from generate_series(1,768)),
   null),
  ('test-know-1024', 'T', 'new', 'corpus', 'en', 'active',
   null,
   (select array_agg(0.9)::vector(1024) from generate_series(1,1024)));

-- setting stays 768: the old column serves, the new row is invisible.
select pg_temp.ok(
  (select slug = 'test-know-768' from match_portal_knowledge(
     (select array_agg(0.9)::vector(768) from generate_series(1,768)), 'en', 5) limit 1),
  'knowledge match reads the 768 column while embedding_dims=768');

update public.portal_settings set value = '1024' where key = 'embedding_dims';
select pg_temp.ok(public.embedding_dims() = 1024, 'the setting reader sees 1024');
select pg_temp.ok(
  (select slug = 'test-know-1024' from match_portal_knowledge(
     (select array_agg(0.9)::vector(1024) from generate_series(1,1024)), 'en', 5) limit 1),
  'knowledge match reads the 1024 column after the switch');
select pg_temp.ok(
  (select count(*) = 0 from match_portal_knowledge(
     (select array_agg(0.9)::vector(1024) from generate_series(1,1024)), 'en', 5000)
   where slug = 'test-know-768'),
  'rows never backfilled stay invisible after the switch');

-- member-side match obeys the same switch.
insert into public.portal_embeddings
  (user_id, scope, source_table, source_id, chunk_index, content, embedding, embedding_1024)
values
  ('00000000-0000-4000-8000-0000000000a2', 'mira', 'portal_checkins', '00000000-0000-4000-8000-0000000000e1',
   0, '768 note', (select array_agg(0.9)::vector(768) from generate_series(1,768)), null),
  ('00000000-0000-4000-8000-0000000000a2', 'mira', 'portal_checkins', '00000000-0000-4000-8000-0000000000e2',
   0, '1024 note', null, (select array_agg(0.9)::vector(1024) from generate_series(1,1024)));

select pg_temp.ok(
  (select content = '1024 note' from match_portal_embeddings(
     (select array_agg(0.9)::vector(1024) from generate_series(1,1024)),
     '00000000-0000-4000-8000-0000000000a2', 'mira', 5) limit 1),
  'member match reads the 1024 column after the switch');

update public.portal_settings set value = '768' where key = 'embedding_dims';
select pg_temp.ok(
  (select content = '768 note' from match_portal_embeddings(
     (select array_agg(0.9)::vector(768) from generate_series(1,768)),
     '00000000-0000-4000-8000-0000000000a2', 'mira', 5) limit 1),
  'switching back reads the 768 column — the old column kept working');

-- replace_embeddings writes whichever key the row json carries.
insert into public.portal_checkins (user_id, day, note)
values ('00000000-0000-4000-8000-0000000000a2', '2026-11-14', 'shared note');
do $$
declare
  cid uuid := (select id from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14');
begin
  perform public.replace_embeddings(
    '00000000-0000-4000-8000-0000000000a2', 'portal_checkins', cid,
    jsonb_build_array(jsonb_build_object(
      'chunk_index', 0, 'content', 'shared note',
      'embedding_1024', (select array_agg(0.1) from generate_series(1,1024)),
      'embedding_model', 'cohere.embed-multilingual-v3')));
end $$;
select pg_temp.ok(
  (select embedding_1024 is not null and embedding is null
     and embedding_model = 'cohere.embed-multilingual-v3'
     from public.portal_embeddings
    where source_id = (select id from public.portal_checkins
      where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14')),
  'replace_embeddings banks the 1024 vector when the row carries it');

-- Closing the day to Mira is decisive inside the atomic replacement too:
-- the function deletes the old vectors and writes none for a "Just me" note.
update public.portal_checkins set mira_reads = false
 where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14';
do $$
declare
  cid uuid := (select id from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14');
begin
  perform public.replace_embeddings(
    '00000000-0000-4000-8000-0000000000a2', 'portal_checkins', cid,
    jsonb_build_array(jsonb_build_object(
      'chunk_index', 0, 'content', 'shared note',
      'embedding_1024', (select array_agg(0.1) from generate_series(1,1024)),
      'embedding_model', 'cohere.embed-multilingual-v3')));
end $$;
select pg_temp.ok(
  (select count(*) = 0 from public.portal_embeddings
    where source_id = (select id from public.portal_checkins
      where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14')),
  'replace_embeddings never banks a Just me check-in');

-- The synced journey switch sits above the row's own choice in the same
-- atomic consent check: closed means no vectors even when the check-in
-- itself says Mira may read it; open again restores the member's choice.
update public.portal_checkins set mira_reads = true
 where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14';
insert into public.portal_members (user_id, journey_mood_chart)
values ('00000000-0000-4000-8000-0000000000a2', false)
on conflict (user_id) do update set journey_mood_chart = false;
do $$
declare
  cid uuid := (select id from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14');
begin
  perform public.replace_embeddings(
    '00000000-0000-4000-8000-0000000000a2', 'portal_checkins', cid,
    jsonb_build_array(jsonb_build_object(
      'chunk_index', 0, 'content', 'shared note',
      'embedding_1024', (select array_agg(0.1) from generate_series(1,1024)),
      'embedding_model', 'cohere.embed-multilingual-v3')));
end $$;
select pg_temp.ok(
  (select count(*) = 0 from public.portal_embeddings
    where source_id = (select id from public.portal_checkins
      where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14')),
  'replace_embeddings never banks a check-in whose journey switch is closed');

update public.portal_members set journey_mood_chart = true
 where user_id = '00000000-0000-4000-8000-0000000000a2';
do $$
declare
  cid uuid := (select id from public.portal_checkins
    where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14');
begin
  perform public.replace_embeddings(
    '00000000-0000-4000-8000-0000000000a2', 'portal_checkins', cid,
    jsonb_build_array(jsonb_build_object(
      'chunk_index', 0, 'content', 'shared note',
      'embedding_1024', (select array_agg(0.1) from generate_series(1,1024)),
      'embedding_model', 'cohere.embed-multilingual-v3')));
end $$;
select pg_temp.ok(
  (select count(*) = 1 from public.portal_embeddings
    where source_id = (select id from public.portal_checkins
      where user_id = '00000000-0000-4000-8000-0000000000a2' and day = '2026-11-14')),
  'opening the journey switch lets the row’s own Mira-may-read choice index again');

rollback;
do $$ begin raise notice 'canada_rungs: all assertions passed'; end $$;
