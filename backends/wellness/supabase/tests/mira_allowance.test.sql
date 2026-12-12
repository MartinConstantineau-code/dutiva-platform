-- mira_allowance — the DB half of ADR-0006, run against the local
-- Supabase (supabase db start / podman), never a live project:
--
--   psql $DB_URL -v ON_ERROR_STOP=1 -f supabase/tests/mira_allowance.test.sql
--
-- Same assertion style as canada_rungs.test.sql: ok() raises on
-- failure, raises() demands a matching error; everything inside one
-- transaction that rolls back — local state untouched at the end.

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

-- ── fixtures ─────────────────────────────────────────────────────────
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000a1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),  -- staff
  ('00000000-0000-4000-8000-0000000000a2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),  -- member
  ('00000000-0000-4000-8000-0000000000a3', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);  -- member

insert into public.portal_members (user_id, is_staff) values
  ('00000000-0000-4000-8000-0000000000a1', true),
  ('00000000-0000-4000-8000-0000000000a2', false),
  ('00000000-0000-4000-8000-0000000000a3', false)
on conflict (user_id) do update set is_staff = excluded.is_staff;

-- ── A1: entitlements — the server decides the plan ──────────────────
select pg_temp.ok(
  public.mira_plan('00000000-0000-4000-8000-0000000000a2') = 'free',
  'a missing row means free');

insert into public.portal_entitlements (user_id, plan, source)
values ('00000000-0000-4000-8000-0000000000a2', 'plus', 'staff');
select pg_temp.ok(
  public.mira_plan('00000000-0000-4000-8000-0000000000a2') = 'plus',
  'a plus row serves plus');

update public.portal_entitlements
   set expires_at = now() - interval '1 hour'
 where user_id = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  public.mira_plan('00000000-0000-4000-8000-0000000000a2') = 'free',
  'an expired plan reads as free');

update public.portal_entitlements set expires_at = null
 where user_id = '00000000-0000-4000-8000-0000000000a2';

-- the member's own row is readable; writes are impossible (RLS).
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  (select count(*) = 1 from public.portal_entitlements
    where user_id = '00000000-0000-4000-8000-0000000000a2'),
  'a member selects their own entitlement row');
select pg_temp.raises(
  $$insert into public.portal_entitlements (user_id, plan, source)
    values ('00000000-0000-4000-8000-0000000000a2', 'plus', 'stripe')$$,
  'row-level security',
  'a client can never grant itself a plan (insert denied)');
update public.portal_entitlements set plan = 'free'
 where user_id = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  (select plan = 'plus' from public.portal_entitlements
    where user_id = '00000000-0000-4000-8000-0000000000a2'),
  'a client can never change its own plan (update denied)');
delete from public.portal_entitlements
 where user_id = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  (select count(*) = 1 from public.portal_entitlements
    where user_id = '00000000-0000-4000-8000-0000000000a2'),
  'a client can never delete its own plan (delete denied)');
-- another member's row is invisible too.
select pg_temp.ok(
  (select count(*) = 0 from public.portal_entitlements
    where user_id <> '00000000-0000-4000-8000-0000000000a2'),
  'a member never sees another member’s entitlement');
-- the staff path refuses a non-staff caller.
select pg_temp.raises(
  $$select public.entitlement_grant('00000000-0000-4000-8000-0000000000a2', 'free')$$,
  'staff only',
  'entitlement_grant refuses a non-staff member');
select pg_temp.raises(
  $$select public.entitlement_revoke('00000000-0000-4000-8000-0000000000a2')$$,
  'staff only',
  'entitlement_revoke refuses a non-staff member');
reset role;
reset request.jwt.claim.sub;

-- staff grant/revoke work as the member.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a1';
select public.entitlement_grant('00000000-0000-4000-8000-0000000000a3', 'plus', 'code', now() + interval '30 days');
select public.entitlement_grant('00000000-0000-4000-8000-0000000000a3', 'free', 'staff');
select public.entitlement_revoke('00000000-0000-4000-8000-0000000000a3');
reset role;
reset request.jwt.claim.sub;

select pg_temp.ok(
  public.mira_plan('00000000-0000-4000-8000-0000000000a3') = 'free',
  'grant → downgrade → revoke leaves no row (missing means free)');

-- ── A2: the claim ledger — atomic, member-day, settle ────────────────
do $$
declare
  c1 record;
  c2 record;
  c3 record;
begin
  -- two claims take two slots; the count rides each claim.
  select * into c1 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-15', 2);
  perform pg_temp.ok(c1.claim is not null and c1.used = 1, 'first claim holds slot 1 of 2');
  select * into c2 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-15', 2);
  perform pg_temp.ok(c2.claim is not null and c2.used = 2, 'second claim holds slot 2 of 2');
  -- the day is full: a third claim returns empty — two tabs can't
  -- both take the last turn.
  select * into c3 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-15', 2);
  perform pg_temp.ok(c3.claim is null, 'a full day grants no third claim');
  perform pg_temp.ok(
    public.mira_turns_today('00000000-0000-4000-8000-0000000000a2', '2026-11-15') = 2,
    'two open claims count');
  -- settle the second void — the slot frees (a failed turn never counts).
  perform public.mira_turn_settle(c2.claim, false);
  perform pg_temp.ok(
    public.mira_turns_today('00000000-0000-4000-8000-0000000000a2', '2026-11-15') = 1,
    'a voided claim frees the slot');
  -- settle the first served — it still counts.
  perform public.mira_turn_settle(c1.claim, true);
  perform pg_temp.ok(
    public.mira_turns_today('00000000-0000-4000-8000-0000000000a2', '2026-11-15') = 1,
    'a served claim counts once');
  -- another day, another member — independent ledgers.
  select * into c3 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-16', 2);
  perform pg_temp.ok(c3.claim is not null and c3.used = 1, 'a new day starts fresh');
  select * into c3 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a3', '2026-11-15', 2);
  perform pg_temp.ok(c3.claim is not null and c3.used = 1, 'another member, another ledger');
  -- a stale UNSETTLED claim (older than 15 minutes) stops holding its
  -- slot — the count drops and a fresh claim can take the freed one.
  select * into c3 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-15', 2);
  perform pg_temp.ok(c3.claim is not null and c3.used = 2,
    'a fresh unsettled claim holds a slot');
  update public.portal_mira_turns
     set created_at = now() - interval '20 minutes'
   where id = c3.claim;
  perform pg_temp.ok(
    public.mira_turns_today('00000000-0000-4000-8000-0000000000a2', '2026-11-15') = 1,
    'an unsettled claim older than 15 minutes stops counting');
  select * into c3 from public.mira_turn_claim(
    '00000000-0000-4000-8000-0000000000a2', '2026-11-15', 2);
  perform pg_temp.ok(c3.claim is not null,
    'the stale slot frees — a new claim takes it');
end $$;

-- members read only their own ledger rows — the export carries them;
-- writes are still impossible.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  (select count(*) = 5 and bool_and(user_id = '00000000-0000-4000-8000-0000000000a2')
    from public.portal_mira_turns),
  'a member reads their own ledger rows, never another member’s');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_mira_turns
    where user_id = '00000000-0000-4000-8000-0000000000a3'),
  'another member’s claims stay invisible');
select pg_temp.raises(
  $$insert into public.portal_mira_turns (user_id, day)
    values ('00000000-0000-4000-8000-0000000000a2', '2026-11-15')$$,
  'row-level security',
  'the client can never write its own count');
-- the spend read is service-role only too.
select pg_temp.raises(
  $$select * from public.mira_ceiling()$$,
  'permission denied',
  'mira_ceiling is not for the client');
reset role;
reset request.jwt.claim.sub;

-- ── A3: the monthly ceiling — summed in SQL, Toronto month ───────────
delete from public.portal_settings where key in ('mira_monthly_ceiling', 'mira_ceiling_near');

-- >1,000 telemetry rows must sum correctly — the API's 1,000-row cap is
-- exactly why this happens in SQL, not TypeScript.
insert into public.portal_ai_telemetry
  (user_id, route, provider_id, rung, latency_ms, prompt_tokens, completion_tokens, outcome, created_at)
select
  '00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'bedrock_haiku', 1,
  900, 1000, 100, 'ok',
  (date_trunc('month', (now() at time zone 'America/Toronto')::date)::timestamp at time zone 'America/Toronto')
    + (g || ' minutes')::interval
from generate_series(1, 1200) g;

-- M1: unset means no ceiling — answered before the sum is even read,
-- so 'none' returns with the spend unknown (null), rows present or
-- not. A sum failure can only exist when a ceiling is configured.
select pg_temp.ok(
  (select verdict = 'none' and spent is null from public.mira_ceiling()),
  'unset ceiling means no ceiling — the spend is never even read');

-- haiku ca. geo: $0.11 in / $0.55 out per Mtok → $0.000165 per row →
-- 1200 rows = $0.198 this month, summed once a ceiling exists.
insert into public.portal_settings (key, value) values
  ('mira_monthly_ceiling', '{"amount": 0.23, "currency": "USD"}'),
  ('mira_ceiling_near', '0.9');
select pg_temp.ok(
  (select verdict = 'under' and abs(spent - 0.198) < 0.0001 from public.mira_ceiling()),
  '1,200 telemetry rows sum to $0.198 — row reads never needed');

-- rows outside the Toronto month are excluded.
insert into public.portal_ai_telemetry
  (user_id, route, provider_id, rung, latency_ms, prompt_tokens, completion_tokens, outcome, created_at)
values
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'bedrock_haiku', 1,
   900, 1000000, 0, 'ok',  -- $0.11
   ((date_trunc('month', (now() at time zone 'America/Toronto')::date)::timestamp
      at time zone 'America/Toronto') - interval '1 minute'));
select pg_temp.ok(
  (select abs(spent - 0.198) < 0.0001 from public.mira_ceiling()),
  'a row one minute before the Toronto month never counts');

-- S4: only the documented {"amount", "currency"} shape is honoured —
-- anything else set is unreadable, never silently "no ceiling".
update public.portal_settings set value = '50' where key = 'mira_monthly_ceiling';
select pg_temp.ok(
  (select verdict = 'unreadable' from public.mira_ceiling()),
  'a bare-number ceiling is unreadable — never read as "no ceiling"');
update public.portal_settings set value = '{"amount": 0.25}' where key = 'mira_monthly_ceiling';
select pg_temp.ok(
  (select verdict = 'unreadable' from public.mira_ceiling()),
  'a ceiling without its currency is unreadable');
update public.portal_settings set value = '{"amount": "abc", "currency": "USD"}' where key = 'mira_monthly_ceiling';
select pg_temp.ok(
  (select verdict = 'unreadable' from public.mira_ceiling()),
  'a non-numeric amount is unreadable');
-- a numeric string is accepted, the way the other settings are.
update public.portal_settings set value = '{"amount": "0.21", "currency": "USD"}' where key = 'mira_monthly_ceiling';
select pg_temp.ok(
  (select verdict = 'near' from public.mira_ceiling()),
  'a numeric-string amount parses — near fires at $0.198 ≥ $0.189');

update public.portal_settings set value = '{"amount": 0.21, "currency": "USD"}'
 where key = 'mira_monthly_ceiling';
select pg_temp.ok(
  (select verdict = 'near' from public.mira_ceiling()),
  'near fires between 0.9× and the amount ($0.189 ≤ $0.198 < $0.21)');

insert into public.portal_ai_telemetry
  (user_id, route, provider_id, rung, latency_ms, prompt_tokens, completion_tokens, outcome, created_at)
values
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'bedrock_haiku', 1,
   900, 1000000, 0, 'ok', now());  -- +$0.11 → $0.308 ≥ $0.21
select pg_temp.ok(
  (select verdict = 'reached' from public.mira_ceiling()),
  'reached fires at the amount');

-- S5: the sum reads only the ceiling's currency — the trigger stamps
-- cost_currency at insert, and spend in another currency can't be
-- honestly added, so it reads as unreadable, never a guessed sum.
insert into public.portal_ai_providers (id, kind, endpoint, model)
values ('test_cad_provider', 'cloud', 'https://example.test', 'test-model');
insert into public.portal_ai_prices (provider_id, input_per_mtok, output_per_mtok, currency, checked_on, source_url)
values ('test_cad_provider', 1.0, 1.0, 'CAD', '2026-11-14', 'https://example.test');
insert into public.portal_ai_telemetry
  (user_id, route, provider_id, rung, latency_ms, prompt_tokens, completion_tokens, outcome, created_at)
values
  ('00000000-0000-4000-8000-0000000000a2', 'mira_chat', 'test_cad_provider', 1,
   900, 1000, 1000, 'ok', now());
select pg_temp.ok(
  (select cost_currency = 'CAD' from public.portal_ai_telemetry
    where provider_id = 'test_cad_provider'),
  'the trigger stamps the price row''s currency at insert');
select pg_temp.ok(
  (select verdict = 'unreadable' from public.mira_ceiling()),
  'spend in another currency reads as unreadable — never a guessed sum');
delete from public.portal_ai_telemetry where provider_id = 'test_cad_provider';
select pg_temp.ok(
  (select verdict = 'reached' from public.mira_ceiling()),
  'back to reached once the foreign spend is gone');

-- ── the founder's notices — one per kind per Toronto month ───────────
select public.mira_spend_notice('near', '{"spent": 0.198, "amount": 0.21, "currency": "USD"}');
select public.mira_spend_notice('near', '{"spent": 0.2, "amount": 0.21, "currency": "USD"}');
select public.mira_spend_notice('reached', '{"spent": 0.308, "amount": 0.21, "currency": "USD"}');
select public.mira_spend_notice('unreadable', '{}');
select public.mira_spend_notice('unreadable', '{}');
-- a defaulted settings value alerts too — one 'config' notice a month.
select public.mira_spend_notice('config', '{"setting": "mira_ceiling_shrink", "value": -1}');
select public.mira_spend_notice('config', '{"setting": "mira_ceiling_shrink", "value": -1}');
select pg_temp.raises(
  $$select public.mira_spend_notice('bogus', '{}')$$,
  'unknown notice kind',
  'an unknown notice kind refuses');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_staff_notices where kind = 'near')
   and (select count(*) = 1 from public.portal_staff_notices where kind = 'reached')
   and (select count(*) = 1 from public.portal_staff_notices where kind = 'unreadable')
   and (select count(*) = 1 from public.portal_staff_notices where kind = 'config'),
  'one notice per kind per Toronto month — duplicates fold away');
select pg_temp.ok(
  (select count(*) = 0 from (
      select jsonb_object_keys(detail) k from public.portal_staff_notices) keys
    where k ilike '%user%' or k ilike '%member%' or k ilike '%body%' or k ilike '%message%'),
  'notice detail carries amounts only — never a member id or a body');

-- staff read them; members don't.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a2';
select pg_temp.ok(
  (select count(*) = 0 from public.portal_staff_notices),
  'a member never reads staff notices');
reset role;
reset request.jwt.claim.sub;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a1';
select pg_temp.ok(
  (select count(*) = 4 from public.portal_staff_notices),
  'staff read the notices');
reset role;
reset request.jwt.claim.sub;

-- ── mira_allowance_config: unset means unlimited ─────────────────────
delete from public.portal_settings
 where key in ('mira_free_daily_turns', 'mira_plus_fair_use_daily_turns', 'mira_ceiling_shrink', 'mira_monthly_ceiling');
select pg_temp.ok(
  (select (public.mira_allowance_config()->>'free_daily') is null
     and (public.mira_allowance_config()->>'plus_daily') is null
     and (public.mira_allowance_config()->>'shrink')::numeric = 0.5
     and (public.mira_allowance_config()->>'ceiling') is null),
  'unset settings: null limits (unlimited), default shrink 0.5, no ceiling');
insert into public.portal_settings (key, value) values
  ('mira_free_daily_turns', '10'), ('mira_plus_fair_use_daily_turns', '80'),
  ('mira_ceiling_shrink', '0.5'), ('mira_monthly_ceiling', '{"amount": 5, "currency": "USD"}');
select pg_temp.ok(
  (select (public.mira_allowance_config()->>'free_daily')::int = 10
     and (public.mira_allowance_config()->>'plus_daily')::int = 80
     and (public.mira_allowance_config()->'ceiling'->>'amount')::numeric = 5),
  'set values come through — the ceiling rides raw for the edge to check');

-- ── erasure: every member-keyed row goes with the member ─────────────
insert into public.portal_entitlements (user_id, plan, source)
values ('00000000-0000-4000-8000-0000000000a3', 'plus', 'staff')
on conflict (user_id) do update set plan = 'plus';
select public.erase_member('00000000-0000-4000-8000-0000000000a3');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_entitlements
    where user_id = '00000000-0000-4000-8000-0000000000a3')
   and (select count(*) = 0 from public.portal_mira_turns
    where user_id = '00000000-0000-4000-8000-0000000000a3'),
  'erase_member takes the entitlement and the ledger with the member');

rollback;
do $$ begin raise notice 'mira_allowance: all assertions passed'; end $$;
