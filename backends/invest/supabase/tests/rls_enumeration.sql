-- rls_enumeration.sql — what each caller can and cannot reach, asserted
-- against the real policies (A4). Run after local_shims.sql (local) or on
-- supabase/postgres (CI): the claims GoTrue puts in request.jwt.claims
-- are set directly, and the PostgREST roles are taken with `set role`.
--
-- Personas:
--   anon      — the public key alone (no sub claim)
--   stranger  — signed in, no invest_access grant
--   member    — signed in with a grant, reaching only their own rows
--   lapsed    — a grant deleted: the same claims stop reaching at once
--
-- psql -v ON_ERROR_STOP=1 -f supabase/tests/rls_enumeration.sql

create schema if not exists rlstest;

create table if not exists rlstest.results (
  label text primary key,
  pass boolean not null,
  detail text
);

-- Recording is definer-owned so any caller may report a result.
create or replace function rlstest.expect(p_label text, p_cond boolean, p_detail text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into rlstest.results values (p_label, coalesce(p_cond, false), p_detail)
  on conflict (label) do update set pass = excluded.pass, detail = excluded.detail;
end $$;

-- Runs `sql` as the CALLER (invoker — the point of the test). Passes when
-- it raises and `errcode` is null, matches the SQLSTATE, or matches the
-- message of a domain error raised with `raise exception` (those use P0001).
grant usage on schema rlstest to public;
grant execute on all functions in schema rlstest to public;

create or replace function rlstest.expect_err(p_label text, p_sql text, p_errcode text default null)
returns void language plpgsql security invoker set search_path = public as $$
declare
  state text; msg text;
begin
  begin
    execute p_sql;
    perform rlstest.expect(p_label, p_errcode is null, 'no error raised');
  exception when others then
    get stacked diagnostics state = returned_sqlstate, msg = message_text;
    perform rlstest.expect(p_label, p_errcode is null or state = p_errcode or msg = p_errcode,
      format('%s: %s', state, msg));
  end;
end $$;

-- ---------- fixtures ---------------------------------------------------------
-- u1 and u2 hold grants; u3 is a signed-in stranger.
insert into auth.users (id, email, email_confirmed_at) values
  ('11111111-1111-4111-8111-111111111111', 'u1@test.dev', now()),
  ('22222222-2222-4222-8222-222222222222', 'u2@test.dev', now()),
  ('33333333-3333-4333-8333-333333333333', 'u3@test.dev', now()),
  ('44444444-4444-4444-8444-444444444444', 'staff@dutiva.ca', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('11111111-1111-4111-8111-111111111111', 'client', 'test'),
       ('22222222-2222-4222-8222-222222222222', 'client', 'test'),
       ('44444444-4444-4444-8444-444444444444', 'client', 'test')
on conflict (user_id) do nothing;


insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
values ('11111111-1111-4111-8111-111111111111', 'invest_watchlist', 'dead-row', now())
on conflict do nothing;

-- u1's rows, one in every member table, as the owner (RLS does not apply
-- to the owner; the guards read current_user, so they pass too).
insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'TFSA', 'paper', 'CAD', 1000)
on conflict (id) do nothing;

insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 10, 25.5, 'CAD')
on conflict do nothing;

insert into public.invest_watchlist (user_id, asset_class, symbol)
values ('11111111-1111-4111-8111-111111111111', 'etf', 'VFV.TO')
on conflict do nothing;

insert into public.invest_news_source_mutes (user_id, source)
values ('11111111-1111-4111-8111-111111111111', 'example.com')
on conflict do nothing;

insert into public.invest_strategies (id, user_id, name, enabled, cadence)
values ('bbbbbbbb-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'rule', true, 'daily')
on conflict (id) do nothing;

insert into public.invest_signals (user_id, kind, symbol, title, body, status, dedupe_key)
values ('11111111-1111-4111-8111-111111111111', 'alert', 'XEQT.TO', 't', 'b', 'new', 'seed-signal-1')
on conflict do nothing;

insert into public.invest_orders (id, user_id, account_id, asset_class, symbol, side, quantity, mode, status)
values ('cccccccc-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'buy', 5, 'paper', 'draft'),
       ('cccccccc-2222-4222-8222-222222222222',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'buy', 5, 'paper', 'executed')
on conflict (id) do nothing;

insert into public.invest_order_fills (user_id, order_id, account_id, asset_class, symbol, side, quantity, price)
values ('11111111-1111-4111-8111-111111111111',
        'cccccccc-2222-4222-8222-222222222222',
        'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'buy', 5, 26.0)
on conflict do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-5555-4555-8555-555555555555',
        '11111111-1111-4111-8111-111111111111', 'Atomic probe', 'paper', 'CAD', 1000)
on conflict (id) do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-8888-4888-8888-888888888888',
        '11111111-1111-4111-8111-111111111111', 'Boundary probe', 'paper', 'CAD', 1000000000002)
on conflict (id) do nothing;

insert into public.invest_orders (id, user_id, account_id, asset_class, symbol, side, quantity, mode, status)
values ('cccccccc-8888-4888-8888-888888888888',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-8888-4888-8888-888888888888', 'etf', 'BOUND.TO', 'buy', 1000000000000, 'paper', 'draft'),
       ('cccccccc-9999-4999-8999-999999999999',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-8888-4888-8888-888888888888', 'etf', 'SCALE.TO', 'buy', 1.0000000000000000000000000001, 'paper', 'draft')
on conflict (id) do nothing;

insert into public.invest_orders (id, user_id, account_id, asset_class, symbol, side, quantity, mode, status)
values ('cccccccc-5555-4555-8555-555555555555',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-5555-4555-8555-555555555555', 'etf', 'ATOM.TO', 'buy', 2, 'paper', 'draft'),
       ('cccccccc-6666-4666-8666-666666666666',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-5555-4555-8555-555555555555', 'etf', 'ROLLBACK.TO', 'buy', 2, 'paper', 'draft'),
       ('cccccccc-7777-4777-8777-777777777777',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-5555-4555-8555-555555555555', 'etf', 'ATOM.TO', 'buy', 1, 'paper', 'draft')
on conflict (id) do nothing;

insert into public.invest_bot_runs (user_id, strategy_id, status)
values ('11111111-1111-4111-8111-111111111111',
        'bbbbbbbb-1111-4111-8111-111111111111', 'ok')
on conflict do nothing;

insert into public.invest_theses (id, user_id, asset_class, symbol, thesis, intent, checks, status)
values ('dddddddd-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'thesis', 'core', '[]', 'healthy')
on conflict (id) do nothing;

insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('11111111-1111-4111-8111-111111111111',
        'dddddddd-1111-4111-8111-111111111111', 'c1', 'yes')
on conflict do nothing;

insert into public.invest_thesis_events (user_id, thesis_id, asset_class, symbol, kind, detail)
values ('11111111-1111-4111-8111-111111111111',
        'dddddddd-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'evaluated', '{}')
on conflict do nothing;

insert into public.invest_goals (id, user_id, title, metric, op, target, status)
values ('eeeeeeee-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'goal', 'book_value', 'gte', 1000, 'on_track')
on conflict (id) do nothing;

insert into public.invest_decisions (user_id, kind, what, why)
values ('11111111-1111-4111-8111-111111111111', 'review', 'what', 'why')
on conflict do nothing;

insert into public.invest_charters (id, user_id, version, status, body)
values ('ffffffff-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 1, 'signed', '{"a":1}'::jsonb)
on conflict (id) do nothing;

insert into public.invest_scan_items (user_id, theme, direction, symbols)
values ('11111111-1111-4111-8111-111111111111', 'economy', 'monitor', '[]')
on conflict do nothing;

insert into public.invest_memories (id, user_id, kind, source, text)
values ('99999999-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'fact', 'manual', 'risk averse')
on conflict (id) do nothing;

insert into public.invest_user_profile (user_id, risk)
values ('11111111-1111-4111-8111-111111111111', 'low')
on conflict (user_id) do nothing;

insert into public.invest_book_snapshots (user_id, mark_date, value, currency)
values ('11111111-1111-4111-8111-111111111111', '2026-11-01', 1000, 'CAD')
on conflict do nothing;

insert into public.invest_cash_events (user_id, account_id, kind, amount, currency, balance_after)
values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-1111-4111-8111-111111111111', 'deposit', 1000, 'CAD', 1000)
on conflict do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-9999-4999-8999-999999999999',
        '11111111-1111-4111-8111-111111111111', 'Delete probe', 'paper', 'CAD', 0)
on conflict (id) do nothing;

insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance)
values ('aaaaaaaa-7777-4777-8777-777777777777',
        '11111111-1111-4111-8111-111111111111', 'Cash boundary probe', 'paper', 'CAD', 0)
on conflict (id) do nothing;

insert into public.invest_recurring_contributions (id, user_id, account_id, amount, cadence, next_run_on)
values ('12121212-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-1111-4111-8111-111111111111', 100, 'monthly', '2026-12-01')
on conflict (id) do nothing;

insert into public.invest_stress_scenarios (user_id, name, shocks)
values ('11111111-1111-4111-8111-111111111111', 'crash', '{}')
on conflict do nothing;

insert into public.agent_suggestions (id, user_id, kind, title, payload, dedupe_key, status)
values ('13131313-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'thesis', 's', '{}', 'seed-sugg-1', 'pending')
on conflict (id) do nothing;


-- ADR-0036 rows: one owned by an external holder and one by internal staff.
insert into public.invest_calls (id, user_id, symbol, asset_class, stance, size, placement, defaults_used, fingerprint)
values
  ('21212121-1111-4111-8111-111111111111', '11111111-1111-4111-8111-111111111111',
   'XEQT.TO', 'etf', 'hold', '{}', '{}', true, 'external-call'),
  ('21212121-4444-4444-8444-444444444444', '44444444-4444-4444-8444-444444444444',
   'VRT', 'equity', 'buy', '{}', '{}', true, 'internal-call')
on conflict (id) do nothing;

insert into public.invest_call_scores (call_id, user_id, horizon_months, symbol, asset_class, stance)
values
  ('21212121-1111-4111-8111-111111111111', '11111111-1111-4111-8111-111111111111', 1, 'XEQT.TO', 'etf', 'hold'),
  ('21212121-4444-4444-8444-444444444444', '44444444-4444-4444-8444-444444444444', 1, 'VRT', 'equity', 'buy')
on conflict (call_id, horizon_months) do nothing;

insert into public.invest_idea_themes (user_id, theme)
values
  ('11111111-1111-4111-8111-111111111111', 'external theme'),
  ('44444444-4444-4444-8444-444444444444', 'AI compute')
on conflict (user_id, theme) do nothing;

insert into public.agent_suggestions (id, user_id, kind, title, payload, dedupe_key, status)
values
  ('23232323-1111-4111-8111-111111111111', '11111111-1111-4111-8111-111111111111',
   'idea', 'external idea', '{}', 'seed-idea-external', 'pending'),
  ('23232323-4444-4444-8444-444444444444', '44444444-4444-4444-8444-444444444444',
   'idea', 'internal idea', '{}', 'seed-idea-internal', 'pending')
on conflict (id) do nothing;

insert into public.invest_chat_threads (id, user_id, title)
values ('14141414-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111', 'thread')
on conflict (id) do nothing;

insert into public.invest_chat_messages (id, user_id, thread_id, role, content)
values ('15151515-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111',
        '14141414-1111-4111-8111-111111111111', 'user', 'hi')
on conflict (id) do nothing;

insert into public.invest_chat_attachments (id, user_id, message_id, storage_key, mime, size_bytes)
values ('16161616-1111-4111-8111-111111111111',
        '11111111-1111-4111-8111-111111111111',
        '15151515-1111-4111-8111-111111111111', 'chat/11111111-1111-4111-8111-111111111111/f.png',
        'image/png', 10)
on conflict (id) do nothing;

insert into public.invest_market_snapshots (user_id, asset_class, symbol, source, price, as_of)
values ('11111111-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'manual', 26.0, now()),
       (null, 'etf', 'XEQT.TO', 'feed', 26.1, now())
on conflict do nothing;

insert into public.invest_market_news (symbol, title, url, source, published_at, kind)
values ('XEQT.TO', 'news', 'https://example.com/n1', 'example.com', now(), 'news')
on conflict do nothing;

insert into public.fx_rates (from_ccy, to_ccy, rate, as_of)
values ('USD', 'CAD', 1.4, now())
on conflict do nothing;

insert into public.invest_benchmark_marks (symbol, mark_date, close)
values ('XEQT.TO', '2026-11-01', 26.0)
on conflict do nothing;

insert into public.invest_expectation_snapshots (
  asset_class, symbol, as_of, model_version, inputs, implied, evidence, assessment
) values (
  'equity', 'VRT', '2026-11-01', 'expectation_research_v1',
  '{"quotePrice":100}'::jsonb, '{"status":"cash_generative","confidence":"low"}'::jsonb,
  '{"atoms":[]}'::jsonb, '{"shallow":{"expectationGap":"balanced"}}'::jsonb
) on conflict do nothing;

insert into public.invest_expectation_outcomes (
  asset_class, symbol, as_of, model_version, horizon_months, expectation_gap,
  implied_status, confidence, benchmark_symbol, issued_mark, closing_mark
) values (
  'equity', 'VRT', '2026-11-01', 'expectation_research_v1', 1, 'balanced',
  'cash_generative', 'low', 'XEQT.TO', 100, 101
) on conflict do nothing;

insert into public.invest_guidance_documents (
  id, extractor_version, asset_class, symbol, source, title, url, published_at, excerpt
) values (
  'guidance:VRT:test-document', 'guidance_excerpt_v1', 'equity', 'VRT', 'sec_edgar',
  'SEC 8-K guidance exhibit, 2026-11-01', 'https://www.sec.gov/example.htm', '2026-11-01T00:00:00Z',
  'We expect fiscal 2027 revenue growth of 12% to 14%.'
) on conflict do nothing;

insert into public.invest_expectation_calibration_reports (
  as_of, report_version, report
) values (
  '2026-12-16', 'expectation_calibration_report_v1',
  '{"activation":"research_only","snapshotCount":1,"outcomeCount":1,"coverage":[],"buckets":[]}'::jsonb
) on conflict do nothing;

insert into public.profiles (user_id)
values ('11111111-1111-4111-8111-111111111111')
on conflict (user_id) do nothing;

insert into public.invest_memory_items (id, user_id, domain, kind, text, source, confirmed_at, assistant_consent_at)
values
  ('17171717-1111-4111-8111-111111111111', '11111111-1111-4111-8111-111111111111',
   'invest', 'fact', 'prefers ETFs', 'member_entered', now(), now()),
  ('17171717-2222-4222-8222-222222222222', '11111111-1111-4111-8111-111111111111',
   'invest', 'fact', 'model draft', 'model_proposed', null, null),
  ('17171717-3333-4333-8333-333333333333', '22222222-2222-4222-8222-222222222222',
   'invest', 'fact', 'u2 memory', 'member_entered', now(), now())
on conflict (id) do nothing;

insert into public.ai_usage_claims (user_id, route)
values ('11111111-1111-4111-8111-111111111111', 'chat')
on conflict do nothing;

insert into public.ai_telemetry_events (user_id, route)
values ('11111111-1111-4111-8111-111111111111', 'chat')
on conflict do nothing;

insert into public.invest_invite_requests (email, lang, status)
values ('someone@example.com', 'en', 'new')
on conflict do nothing;

insert into storage.buckets (id, name, public) values ('invest-chat', 'invest-chat', false)
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name, owner)
values ('invest-chat', 'chat/11111111-1111-4111-8111-111111111111/f.png',
        '11111111-1111-4111-8111-111111111111')
on conflict do nothing;

-- ---------- 0. atomic settlement and cash idempotency --------------------------
-- These are service-role-only functions. They run here as the migration
-- owner so their transaction semantics are tested directly; the client
-- privilege assertions below still run as PostgREST roles.
do $$
declare
  bal text;
  st text;
  q numeric;
  n int;
  replay boolean;
  cash numeric;
  cash_text text;
  cash_type text;
  fill_currency text;
  patch_result text;
  split_q text;
  split_c text;
begin
  select f.balance_after into bal
    from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-5555-4555-8555-555555555555',
      2, 10.123456789012345678, '2026-12-01T12:00:00Z',
      'withdrawal', 20.246913578024691356,
      null, null, null,
      2, 10.123456789012345678, 0, 'CAD') f;
  perform rlstest.expect('atomic fill returns exact balance text',
    bal = '979.753086421975308644', bal);

  select status into st from public.invest_orders
    where id = 'cccccccc-5555-4555-8555-555555555555';
  select quantity into q from public.invest_positions
    where account_id = 'aaaaaaaa-5555-4555-8555-555555555555' and symbol = 'ATOM.TO';
  perform rlstest.expect('atomic fill writes order and position together',
    st = 'executed' and q = 2, format('status=%s quantity=%s', st, q));

  select count(*) into n from public.invest_order_fills
    where order_id = 'cccccccc-5555-4555-8555-555555555555';
  perform rlstest.expect('atomic fill writes one fill row', n = 1, n::text);
  select currency into fill_currency from public.invest_order_fills
    where order_id = 'cccccccc-5555-4555-8555-555555555555';
  perform rlstest.expect('atomic fill preserves its execution currency',
    fill_currency = 'CAD', coalesce(fill_currency, '<null>'));
  select count(*) into n from public.invest_cash_events
    where account_id = 'aaaaaaaa-5555-4555-8555-555555555555'
      and note = 'fill:cccccccc-5555-4555-8555-555555555555';
  perform rlstest.expect('atomic fill writes one cash row', n = 1, n::text);

  select f.balance_after into bal
    from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-8888-4888-8888-888888888888',
      1000000000000, 1, '2026-12-01T12:00:00Z',
      'withdrawal', 1000000000000,
      null, null, null,
      1000000000000, 1, 1, 'CAD') f;
  perform rlstest.expect('settlement accepts the exact member magnitude boundary',
    bal = '2', bal);

  select f.balance_after into bal
    from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-9999-4999-8999-999999999999',
      1.0000000000000000000000000001, 1, '2026-12-01T12:00:01Z',
      'withdrawal', 1.0000000000000000000000000001,
      null, null, null,
      1.0000000000000000000000000001, 1, 1, 'CAD') f;
  perform rlstest.expect('settlement accepts exactly 28 fractional digits',
    bal = '0.9999999999999999999999999999', bal);

  perform rlstest.expect_err('settlement requires the execution currency',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, null)$t$,
    'invalid_settlement');

  perform rlstest.expect_err('settlement refuses a nonfinite cash amount',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 'Infinity',
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_settlement');

  perform rlstest.expect_err('settlement refuses a not-a-number position quantity',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      'NaN', 1000, 0, 'CAD')$t$,
    'invalid_settlement');

  perform rlstest.expect_err('settlement refuses quantity above the member boundary',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      1000000000000.01, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_quantity');

  perform rlstest.expect_err('settlement refuses fractional text past 28 digits even with trailing zeros',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      1.00000000000000000000000000000, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_quantity');

  perform rlstest.expect_err('settlement refuses quantity outside fixed precision',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      1.00000000000000000000000000001, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_quantity');

  perform rlstest.expect_err('settlement refuses price above the member boundary',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1000000000000.01, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_price');

  perform rlstest.expect_err('settlement refuses price outside fixed precision',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1.00000000000000000000000000001, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$,
    'invalid_price');

  perform rlstest.expect_err('settlement failure rolls the whole fill back',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-6666-4666-8666-666666666666',
      2, 1000, '2026-12-01T12:00:00Z',
      'withdrawal', 2000,
      null, null, null,
      2, 1000, 0, 'CAD')$t$);
  select status into st from public.invest_orders
    where id = 'cccccccc-6666-4666-8666-666666666666';
  perform rlstest.expect('failed settlement leaves the order open', st = 'draft', st);
  select count(*) into n from public.invest_order_fills
    where order_id = 'cccccccc-6666-4666-8666-666666666666';
  perform rlstest.expect('failed settlement writes no fill', n = 0, n::text);
  select count(*) into n from public.invest_positions
    where account_id = 'aaaaaaaa-5555-4555-8555-555555555555' and symbol = 'ROLLBACK.TO';
  perform rlstest.expect('failed settlement writes no position', n = 0, n::text);
  select cash_balance into cash from public.invest_accounts
    where id = 'aaaaaaaa-5555-4555-8555-555555555555';
  perform rlstest.expect('failed settlement writes no cash movement',
    cash = 979.753086421975308644, cash::text);

  perform rlstest.expect_err('mixed position cost currency refuses the fill',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-7777-4777-8777-777777777777',
      1, 9, '2026-12-02T12:00:00Z',
      'withdrawal', 9,
      (select id from public.invest_positions
        where account_id = 'aaaaaaaa-5555-4555-8555-555555555555' and symbol = 'ATOM.TO'),
      2, 10.123456789012345678,
      3, 10.123456789012345678, 9, 'USD')$t$,
    'fill_currency_mismatch');

  perform rlstest.expect_err('backdated import cannot precede the position ledger',
    $t$select * from public.invest_execute_fill(
      '11111111-1111-4111-8111-111111111111',
      'cccccccc-7777-4777-8777-777777777777',
      1, 9, '2026-11-30T12:00:00Z',
      'withdrawal', 9,
      (select id from public.invest_positions
        where account_id = 'aaaaaaaa-5555-4555-8555-555555555555' and symbol = 'ATOM.TO'),
      2, 10.123456789012345678,
      3, 10.123456789012345678, 9, 'CAD')$t$);
  select status into st from public.invest_orders
    where id = 'cccccccc-7777-4777-8777-777777777777';
  perform rlstest.expect('refused backdated import leaves the order open', st = 'draft', st);

  select f.balance_after, pg_typeof(f.balance_after)::text, f.replayed
    into cash_text, cash_type, replay
    from public.invest_post_cash_once_exact(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-9999-4999-8999-999999999999',
      'deposit', 10, 'idempotent', 'abababab-1111-4111-8111-111111111111') f;
  perform rlstest.expect('first cash operation posts once', cash_text::numeric = 10 and not replay,
    format('cash=%s replay=%s', cash_text, replay));
  perform rlstest.expect('cash operation balance is decimal text',
    cash_type = 'text', cash_type);
  select f.balance_after, f.replayed into cash_text, replay
    from public.invest_post_cash_once_exact(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-9999-4999-8999-999999999999',
      'deposit', 10, 'idempotent', 'abababab-1111-4111-8111-111111111111') f;
  perform rlstest.expect('exact cash operation replay is a receipt', cash_text::numeric = 10 and replay,
    format('cash=%s replay=%s', cash_text, replay));
  perform rlstest.expect_err('cash operation key reuse conflicts',
    $t$select * from public.invest_post_cash_once_exact(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-9999-4999-8999-999999999999',
      'deposit', 11, 'idempotent', 'abababab-1111-4111-8111-111111111111')$t$);

  select public.invest_post_cash(
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777',
    'deposit', 1000000000, 'cash-boundary') into cash;
  perform rlstest.expect('cash rpc accepts the exact member cash ceiling',
    cash = 1000000000, cash::text);
  select public.invest_post_cash(
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777',
    'deposit', 0.01, 'cash-precision-boundary') into cash;
  perform rlstest.expect('cash rpc accepts the exact cent precision boundary',
    cash = 1000000000.01, cash::text);

  perform rlstest.expect_err('cash rpc refuses amount above the member boundary',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 1000000000.01, 'cash-over-max')$t$,
    'invalid_amount');
  perform rlstest.expect_err('cash rpc refuses fractional cash past cents',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 1.001, 'cash-over-precision')$t$,
    'invalid_amount');
  perform rlstest.expect_err('cash rpc refuses excess fractional text even when zero',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 1.230, 'cash-trailing-precision')$t$,
    'invalid_amount');
  perform rlstest.expect_err('cash rpc refuses infinite cash',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 'Infinity', 'cash-infinite')$t$,
    'invalid_amount');
  perform rlstest.expect_err('cash rpc refuses not-a-number cash',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 'NaN', 'cash-nan')$t$,
    'invalid_amount');
  perform rlstest.expect_err('cash rpc keeps zero cash on its stable refusal',
    $t$select public.invest_post_cash(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 0, 'cash-zero')$t$,
    'amount_nonpositive');
  perform rlstest.expect_err('cash exact retry repeats the member boundary',
    $t$select * from public.invest_post_cash_once_exact(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777',
      'deposit', 1000000000.01, 'cash-once-over-max',
      'abababab-7777-4777-8777-777777777777')$t$,
    'invalid_amount');
  select cash_balance into cash from public.invest_accounts
    where id = 'aaaaaaaa-7777-4777-8777-777777777777';
  perform rlstest.expect('refused cash probes write no balance movement',
    cash = 1000000000.01, cash::text);

  insert into public.invest_recurring_contributions
    (id, user_id, account_id, amount, cadence, next_run_on)
  values
    ('12121212-7777-4777-8777-777777777777',
     '11111111-1111-4111-8111-111111111111',
     'aaaaaaaa-7777-4777-8777-777777777777', 1000000000, 'monthly', '2026-12-01'),
    ('12121212-7778-4778-8778-777777777778',
     '11111111-1111-4111-8111-111111111111',
     'aaaaaaaa-7777-4777-8777-777777777777', 0.01, 'weekly', '2026-12-01');
  select count(*) into n from public.invest_recurring_contributions
    where id in ('12121212-7777-4777-8777-777777777777',
                 '12121212-7778-4778-8778-777777777778');
  perform rlstest.expect('recurring accepts exact magnitude and cent boundaries', n = 2, n::text);
  perform rlstest.expect_err('recurring refuses amount above the member boundary',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 1000000000.01, 'monthly', '2026-12-01')$t$,
    '23514');
  perform rlstest.expect_err('recurring refuses fractional cash past cents',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 1.001, 'monthly', '2026-12-01')$t$,
    '23514');
  perform rlstest.expect_err('recurring refuses excess fractional text even when zero',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 1.230, 'monthly', '2026-12-01')$t$,
    '23514');
  perform rlstest.expect_err('recurring refuses zero cash',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 0, 'monthly', '2026-12-01')$t$,
    '23514');
  perform rlstest.expect_err('recurring refuses infinite cash',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 'Infinity', 'monthly', '2026-12-01')$t$,
    '23514');
  perform rlstest.expect_err('recurring refuses not-a-number cash',
    $t$insert into public.invest_recurring_contributions
      (user_id, account_id, amount, cadence, next_run_on)
    values ('11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', 'NaN', 'monthly', '2026-12-01')$t$,
    '23514');

  perform rlstest.expect_err('position rejects negative quantity',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'NEGQ.TO', -1, 1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects quantity outside fixed precision',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'Q29.TO', 1.00000000000000000000000000001, 1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects excess fractional zeros in quantity text',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'QZ29.TO', 1.00000000000000000000000000000, 1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects not-a-number quantity',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'QNAN.TO', 'NaN', 1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects infinite quantity',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'QINF.TO', 'Infinity', 1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects negative average cost',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'NEGCOST.TO', 1, -1, 'CAD')$t$,
    '23514');
  perform rlstest.expect_err('position rejects average cost outside fixed precision',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
        'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'C29.TO', 1, 1.00000000000000000000000000001, 'CAD')$t$,
    '23514');

  insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
  values ('11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'SPLIT3.TO', 10, 100, 'CAD'),
         ('11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'TINYHALF.TO',
    0.0000000000000000000000000001, 0.01, 'CAD');
  select f.split_quantity, f.split_avg_cost, f.replayed into split_q, split_c, replay
    from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 3,
      'abababab-0000-4000-8000-000000000051') f;
  perform rlstest.expect('atomic split applies exact scale28 arithmetic',
    split_q = '30' and split_c = '33.3333333333333333333333333333' and not replay,
    format('quantity=%s cost=%s replay=%s', split_q, split_c, replay));
  select f.split_quantity, f.split_avg_cost, f.replayed into split_q, split_c, replay
    from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 3,
      'abababab-0000-4000-8000-000000000051') f;
  perform rlstest.expect('exact split retry is a receipt not a second split',
    split_q = '30' and split_c = '33.3333333333333333333333333333' and replay,
    format('quantity=%s cost=%s replay=%s', split_q, split_c, replay));
  select quantity into q from public.invest_positions
   where account_id = 'aaaaaaaa-7777-4777-8777-777777777777' and symbol = 'SPLIT3.TO';
  perform rlstest.expect('split retry leaves quantity unchanged', q = 30, q::text);

  select f.split_quantity, f.split_avg_cost, f.replayed into split_q, split_c, replay
    from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'TINYHALF.TO', 0.5,
      'abababab-0000-4000-8000-000000000052') f;
  perform rlstest.expect('atomic split rounds exact half away from zero at scale28',
    split_q = '0.0000000000000000000000000001' and split_c = '0.02' and not replay,
    format('quantity=%s cost=%s replay=%s', split_q, split_c, replay));

  perform rlstest.expect_err('split rpc refuses zero ratio',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 0,
      'abababab-0000-4000-8000-000000000053')$t$,
    'invalid_ratio');
  perform rlstest.expect_err('split rpc refuses ratio above member boundary',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 1000000000000.01,
      'abababab-0000-4000-8000-000000000053')$t$,
    'invalid_ratio');
  perform rlstest.expect_err('split rpc refuses ratio outside fixed precision',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 1.00000000000000000000000000001,
      'abababab-0000-4000-8000-000000000053')$t$,
    'invalid_ratio');
  perform rlstest.expect_err('split rpc refuses not-a-number ratio',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 'NaN',
      'abababab-0000-4000-8000-000000000053')$t$,
    'invalid_ratio');
  perform rlstest.expect_err('split rpc refuses a missing operation key',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 2,
      null)$t$,
    'invalid_op_id');
  perform rlstest.expect_err('split rpc fails closed for a missing position',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'ABSENT.TO', 2,
      'abababab-0000-4000-8000-000000000054')$t$,
    'position_not_found');

  insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
  values ('11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', 'etf', 'AMBIG.TO', 1, 1, 'CAD'),
         ('11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', 'crypto', 'AMBIG.TO', 1, 1, 'CAD');
  perform rlstest.expect_err('split rpc fails closed when account and symbol are ambiguous',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'AMBIG.TO', 2,
      'abababab-0000-4000-8000-000000000055')$t$,
    'position_not_found');

  perform public.invest_mark_book(
    '11111111-1111-4111-8111-111111111111', 12.34, 'CAD', '2026-12-02');
  perform public.invest_mark_book(
    '11111111-1111-4111-8111-111111111111', 56.78, 'CAD', '2026-12-02');
  select count(*) into n from public.invest_book_snapshots
    where user_id = '11111111-1111-4111-8111-111111111111'
      and account_id is null and mark_date = '2026-12-02';
  select value into cash from public.invest_book_snapshots
    where user_id = '11111111-1111-4111-8111-111111111111'
      and account_id is null and mark_date = '2026-12-02';
  perform rlstest.expect('book mark rewrite stays one atomic row',
    n = 1 and cash = 56.78, format('rows=%s value=%s', n, cash));

  patch_result := public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'rule_add', '{"id":"rule-one","metric":"weight_pct","op":"gt","value":10}'::jsonb,
    null, null);
  perform rlstest.expect('first strategy rule patch applies', patch_result = 'ok', patch_result);
  patch_result := public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'rule_add', '{"id":"rule-one","metric":"weight_pct","op":"gt","value":10}'::jsonb,
    null, null);
  perform rlstest.expect('replayed strategy rule patch does not duplicate', patch_result = 'replayed', patch_result);
  select count(*) into n from jsonb_array_elements(
    (select rules from public.invest_strategies where id = 'bbbbbbbb-1111-4111-8111-111111111111')
  ) elem where elem->>'id' = 'rule-one';
  perform rlstest.expect('replayed strategy rule stays one row', n = 1, n::text);

  perform public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'rule_add', '{"id":"rule-two","metric":"weight_pct","op":"lt","value":20}'::jsonb,
    null, null);
  patch_result := public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'rule_tune', '{"metric":"weight_pct","op":"gt","value":8}'::jsonb,
    'rule-one', null);
  perform rlstest.expect('strategy rule tune applies in place', patch_result = 'ok', patch_result);
  select count(*) into n from jsonb_array_elements(
    (select rules from public.invest_strategies where id = 'bbbbbbbb-1111-4111-8111-111111111111')
  ) elem where elem->>'id' = 'rule-one' and elem->>'value' = '8';
  perform rlstest.expect('tuned strategy rule keeps its identity', n = 1, n::text);
  select string_agg(elems.elem->>'id', ',' order by elems.ord) into patch_result
    from jsonb_array_elements(
      (select rules from public.invest_strategies where id = 'bbbbbbbb-1111-4111-8111-111111111111')
    ) with ordinality as elems(elem, ord);
  perform rlstest.expect('strategy rule tune preserves rule order', patch_result = 'rule-one,rule-two', patch_result);

  perform public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'scope_add', null, null, '["A.TO","B.TO"]'::jsonb);
  perform public.invest_patch_strategy(
    '11111111-1111-4111-8111-111111111111',
    'bbbbbbbb-1111-4111-8111-111111111111',
    'scope_add', null, null, '["B.TO","C.TO"]'::jsonb);
  select count(*) into n from jsonb_array_elements_text(
    (select scope->'symbols' from public.invest_strategies where id = 'bbbbbbbb-1111-4111-8111-111111111111')
  ) sym;
  perform rlstest.expect('scope patch merges without duplicates', n = 3, n::text);
  perform rlstest.expect_err('cross-owner strategy patch is refused',
    $t$select public.invest_patch_strategy(
      '22222222-2222-4222-8222-222222222222',
      'bbbbbbbb-1111-4111-8111-111111111111',
      'rule_add', '{"id":"stolen"}'::jsonb, null, null)$t$);
end $$;

-- ---------- 1. member reads their own rows -------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare
  t text;
  n int;
  member_tables text[] := array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_check_answers','invest_thesis_events','invest_goals',
    'invest_decisions','invest_charters','invest_scan_items','invest_memories',
    'invest_memory_items','invest_user_profile','invest_book_snapshots',
    'invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments','profiles','invest_access',
    'invest_sync_tombstones','ai_usage_claims','ai_telemetry_events'
  ];
begin
  foreach t in array member_tables loop
    execute format('select count(*) from public.%I where user_id = ''11111111-1111-4111-8111-111111111111''', t) into n;
    perform rlstest.expect(format('member reads own %s', t), n >= 1, format('%s rows', n));
  end loop;
end $$;
reset role;

-- ---------- 2. a member reads none of another member's rows --------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"22222222-2222-4222-8222-222222222222"}', false);
do $$
declare
  t text;
  n int;
  member_tables text[] := array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_check_answers','invest_thesis_events','invest_goals',
    'invest_decisions','invest_charters','invest_scan_items','invest_memories',
    'invest_memory_items','invest_user_profile','invest_book_snapshots',
    'invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments','profiles','invest_access',
    'invest_sync_tombstones','ai_usage_claims','ai_telemetry_events'
  ];
begin
  foreach t in array member_tables loop
    execute format('select count(*) from public.%I where user_id = ''11111111-1111-4111-8111-111111111111''', t) into n;
    perform rlstest.expect(format('member reads none of another''s %s', t), n = 0, format('%s rows', n));
  end loop;
  -- Their own vault rows, and no one else's.
  select count(*) into n from public.invest_memory_items;
  perform rlstest.expect('member''s vault holds only their rows', n = 1, format('%s rows', n));
end $$;
reset role;

-- ---------- 3. a stranger reaches nothing --------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"33333333-3333-4333-8333-333333333333"}', false);
do $$
declare
  t text;
  n int;
  member_tables text[] := array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_check_answers','invest_thesis_events','invest_goals',
    'invest_decisions','invest_charters','invest_scan_items','invest_memories',
    'invest_memory_items','invest_user_profile','invest_book_snapshots',
    'invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments','profiles','invest_access',
    'invest_sync_tombstones','ai_usage_claims','ai_telemetry_events'
  ];
begin
  foreach t in array member_tables loop
    execute format('select count(*) from public.%I', t) into n;
    perform rlstest.expect(format('stranger reads no %s', t), n = 0, format('%s rows', n));
  end loop;
  select count(*) into n from public.invest_market_news;
  perform rlstest.expect('stranger reads no shared news', n = 0, format('%s rows', n));
  select count(*) into n from public.fx_rates;
  perform rlstest.expect('stranger reads no fx rates', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_benchmark_marks;
  perform rlstest.expect('stranger reads no benchmark marks', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_invite_requests;
  perform rlstest.expect('stranger reads no invite requests', n = 0, format('%s rows', n));
  select count(*) into n from storage.objects;
  perform rlstest.expect('stranger reads no chat objects', n = 0, format('%s rows', n));
  perform rlstest.expect_err('stranger cannot insert a watchlist row',
    $t$insert into public.invest_watchlist (user_id, asset_class, symbol)
      values ('33333333-3333-4333-8333-333333333333', 'etf', 'X.TO')$t$,
    '42501');
end $$;
reset role;

-- ---------- 4. the public key alone reaches nothing ----------------------------
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare
  t text;
  n int;
  member_tables text[] := array[
    'invest_accounts','invest_positions','invest_watchlist',
    'invest_news_source_mutes','invest_strategies','invest_signals',
    'invest_orders','invest_order_fills','invest_bot_runs','invest_theses',
    'invest_check_answers','invest_thesis_events','invest_goals',
    'invest_decisions','invest_charters','invest_scan_items','invest_memories',
    'invest_memory_items','invest_user_profile','invest_book_snapshots',
    'invest_cash_events','invest_recurring_contributions',
    'invest_stress_scenarios','agent_suggestions','invest_chat_threads',
    'invest_chat_messages','invest_chat_attachments','profiles','invest_access',
    'invest_sync_tombstones','ai_usage_claims','ai_telemetry_events'
  ];
begin
  foreach t in array member_tables loop
    -- The vault revokes ALL from anon: permission denied, not empty rows.
    continue when t = 'invest_memory_items';
    execute format('select count(*) from public.%I', t) into n;
    perform rlstest.expect(format('anon reads no %s', t), n = 0, format('%s rows', n));
  end loop;
  perform rlstest.expect_err('anon is denied the memory vault outright',
    'select * from public.invest_memory_items limit 1', '42501');
  select count(*) into n from public.invest_market_news;
  perform rlstest.expect('anon reads no shared news', n = 0, format('%s rows', n));
  perform rlstest.expect_err('anon is denied invite requests outright',
    'select count(*) from public.invest_invite_requests', '42501');
  perform rlstest.expect_err('anon cannot call the memory RPCs',
    'select public.invest_memory_revoke_all()', '42501');
  perform rlstest.expect_err('anon cannot confirm a memory',
    $t$select public.invest_memory_confirm('17171717-2222-4222-8222-222222222222')$t$, '42501');
  select count(*) into n from storage.objects;
  perform rlstest.expect('anon reads no chat objects', n = 0, format('%s rows', n));
end $$;
reset role;

-- ---------- 5. a member writes only as themselves -------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"22222222-2222-4222-8222-222222222222"}', false);
do $$
declare n int;
begin
  perform rlstest.expect_err('member cannot insert as another user',
    $t$insert into public.invest_watchlist (user_id, asset_class, symbol)
      values ('11111111-1111-4111-8111-111111111111', 'etf', 'X.TO')$t$,
    '42501');
  update public.invest_watchlist set created_at = now() where true;
  get diagnostics n = row_count;
  perform rlstest.expect('member update touches only own rows', n = 0, format('%s rows', n));
  delete from public.invest_watchlist where true;
  get diagnostics n = row_count;
  perform rlstest.expect('member delete touches only own rows', n = 0, format('%s rows', n));
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
select rlstest.expect_err('member direct recurring write repeats the cash precision boundary',
  $t$insert into public.invest_recurring_contributions
    (user_id, account_id, amount, cadence, next_run_on)
  values ('11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', 1.001, 'monthly', '2026-12-01')$t$,
  '23514');
reset role;

-- ---------- 6. ledger tables are read-only to clients --------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
begin
  perform rlstest.expect_err('client cannot insert a cash event',
    $t$insert into public.invest_cash_events (user_id, account_id, kind, amount, currency)
      values ('11111111-1111-4111-8111-111111111111',
              'aaaaaaaa-1111-4111-8111-111111111111', 'deposit', 1, 'CAD')$t$);
  perform rlstest.expect_err('client cannot update a cash event',
    $t$update public.invest_cash_events set amount = 2
      where user_id = '11111111-1111-4111-8111-111111111111'$t$);
  perform rlstest.expect_err('client cannot delete a cash event',
    $t$delete from public.invest_cash_events
      where user_id = '11111111-1111-4111-8111-111111111111'$t$);
  perform rlstest.expect_err('client cannot insert a fill',
    $t$insert into public.invest_order_fills (user_id, order_id, account_id, asset_class, symbol, side, quantity, price)
      values ('11111111-1111-4111-8111-111111111111',
              'cccccccc-2222-4222-8222-222222222222',
              'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'XEQT.TO', 'buy', 1, 1)$t$);
  perform rlstest.expect_err('client cannot insert a bot run',
    $t$insert into public.invest_bot_runs (user_id, strategy_id, status)
      values ('11111111-1111-4111-8111-111111111111',
              'bbbbbbbb-1111-4111-8111-111111111111', 'done')$t$);
  perform rlstest.expect_err('client cannot insert a position',
    $t$insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency)
      values ('11111111-1111-4111-8111-111111111111',
              'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'FORGED.TO', 1, 1, 'CAD')$t$);
  perform rlstest.expect_err('client cannot update a position',
    $t$update public.invest_positions set quantity = 999999
      where user_id = '11111111-1111-4111-8111-111111111111'$t$);
  perform rlstest.expect_err('client cannot delete a position',
    $t$delete from public.invest_positions
      where user_id = '11111111-1111-4111-8111-111111111111'$t$);
  perform rlstest.expect_err('member cannot call the atomic split RPC',
    $t$select * from public.invest_apply_split(
      '11111111-1111-4111-8111-111111111111',
      'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLIT3.TO', 2,
      'abababab-0000-4000-8000-000000000056')$t$,
    '42501');
  perform rlstest.expect_err('client cannot write book history',
    $t$insert into public.invest_book_snapshots (user_id, mark_date, value, currency)
      values ('11111111-1111-4111-8111-111111111111', '2026-11-02', 999999, 'CAD')$t$);
  perform rlstest.expect_err('client cannot delete an account ledger',
    $t$delete from public.invest_accounts
      where id = 'aaaaaaaa-9999-4999-8999-999999999999'$t$);
end $$;
reset role;

-- ---------- 7. verdicts and transitions ----------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare
  st text; ep numeric; n int; v int;
begin
  -- Orders: a client files drafts only; approve/cancel from draft/queued.
  insert into public.invest_orders (user_id, account_id, asset_class, symbol, side, quantity, mode, status, executed_price)
  values ('11111111-1111-4111-8111-111111111111',
          'aaaaaaaa-1111-4111-8111-111111111111', 'etf', 'VFV.TO', 'buy', 1, 'paper', 'executed', 42)
  returning status, coalesce(executed_price, -1) into st, ep;
  perform rlstest.expect('client order insert is forced to draft, no fill price',
    st = 'draft' and ep = -1, format('status=%s executed_price=%s', st, ep));

  update public.invest_orders set status = 'queued'
   where id = 'cccccccc-1111-4111-8111-111111111111';
  get diagnostics n = row_count;
  perform rlstest.expect('member can queue a draft order', n = 1, format('%s rows', n));

  update public.invest_orders set status = 'cancelled'
   where id = 'cccccccc-1111-4111-8111-111111111111';
  get diagnostics n = row_count;
  perform rlstest.expect('member can cancel an open order', n = 1, format('%s rows', n));

  perform rlstest.expect_err('a closed order stays closed (order_not_open)',
    $t$update public.invest_orders set status = 'queued'
      where id = 'cccccccc-1111-4111-8111-111111111111'$t$,
    '23514');
  perform rlstest.expect_err('an executed order cannot be reopened',
    $t$update public.invest_orders set status = 'cancelled'
      where id = 'cccccccc-2222-4222-8222-222222222222'$t$,
    '23514');

  -- Theses: a client cannot write a verdict.
  insert into public.invest_theses (user_id, asset_class, symbol, thesis, intent, checks, status)
  values ('11111111-1111-4111-8111-111111111111', 'etf', 'Z.TO', 'x', 'core', '[]', 'broken')
  returning status into st;
  perform rlstest.expect('client thesis insert starts unscanned', st = 'unscanned', st);

  update public.invest_theses set status = 'broken'
   where id = 'dddddddd-1111-4111-8111-111111111111' returning status into st;
  perform rlstest.expect('client cannot write a thesis verdict', st = 'healthy', st);

  -- Signals: triage columns only.
  update public.invest_signals set status = 'acknowledged', title = 'forged'
   where user_id = '11111111-1111-4111-8111-111111111111'
     and title = 't' returning title into st;
  perform rlstest.expect('signal triage keeps server fields', st = 't', st);
  perform rlstest.expect_err('client cannot insert a signal',
    $t$insert into public.invest_signals (user_id, kind, title, body, status)
      values ('11111111-1111-4111-8111-111111111111', 'alert', 'x', 'y', 'new')$t$);

  -- Suggestions: pending <-> dismissed only.
  update public.agent_suggestions set status = 'dismissed'
   where id = '13131313-1111-4111-8111-111111111111';
  get diagnostics n = row_count;
  perform rlstest.expect('member can dismiss a suggestion', n = 1, format('%s rows', n));
  perform rlstest.expect_err('a suggestion cannot take another transition',
    $t$update public.agent_suggestions set status = 'accepted'
      where id = '13131313-1111-4111-8111-111111111111'$t$,
    '23514');

  -- Accounts: cash_balance is server-written only.
  update public.invest_accounts set cash_balance = 999999
   where id = 'aaaaaaaa-1111-4111-8111-111111111111' returning cash_balance into ep;
  perform rlstest.expect('client cannot write cash_balance', ep = 1000, ep::text);

  -- Charters: direct draft writes are closed; admission is the compare-write
  -- RPC (covered in charter_draft_sync_test.sql). A signed version is a record.
  perform rlstest.expect_err('client charter insert is closed',
    $t$insert into public.invest_charters (user_id, version, status, body)
     values ('11111111-1111-4111-8111-111111111111', 9, 'signed', '{"forged":true}'::jsonb)$t$);
  update public.invest_charters set body = '{"forged":true}'::jsonb
   where id = 'ffffffff-1111-4111-8111-111111111111';
  get diagnostics n = row_count;
  perform rlstest.expect('a signed charter is not a client draft', n = 0, format('%s rows', n));
end $$;
reset role;

-- ---------- 8. shared reads gate on the grant -----------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_market_news;
  perform rlstest.expect('member reads the shared news', n >= 1, format('%s rows', n));
  select count(*) into n from public.invest_market_snapshots where source = 'feed';
  perform rlstest.expect('member reads shared snapshots', n >= 1, format('%s rows', n));
  select count(*) into n from public.invest_market_snapshots where source = 'manual';
  perform rlstest.expect('member reads own manual snapshots', n >= 1, format('%s rows', n));
  perform rlstest.expect_err('member cannot write a feed snapshot',
    $t$insert into public.invest_market_snapshots (asset_class, symbol, source, price)
      values ('etf', 'XEQT.TO', 'feed', 1)$t$,
    '42501');
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"22222222-2222-4222-8222-222222222222"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_market_snapshots where source = 'manual';
  perform rlstest.expect('member reads no other member''s manual snapshots', n = 0, format('%s rows', n));
end $$;
reset role;

-- ---------- 9. AI usage reads are owner-only; writes stay service-only ---------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.ai_usage_claims;
  perform rlstest.expect('member reads own usage claims', n = 1, format('%s rows', n));
  select count(*) into n from public.ai_telemetry_events;
  perform rlstest.expect('member reads own telemetry', n = 1, format('%s rows', n));
  perform rlstest.expect_err('member cannot insert a usage claim',
    $t$insert into public.ai_usage_claims (user_id, route)
      values ('11111111-1111-4111-8111-111111111111', 'chat')$t$,
    '42501');
  perform rlstest.expect_err('member cannot call ai_claim_usage',
    $t$select public.ai_claim_usage('11111111-1111-4111-8111-111111111111', 'chat', 1, 10, 400)$t$,
    '42501');
  select count(*) into n from public.ai_model_providers;
  perform rlstest.expect('member reads no provider rows', n = 0, format('%s rows', n));
  select count(*) into n from public.ai_staff_notices;
  perform rlstest.expect('member reads no staff notices', n = 0, format('%s rows', n));
end $$;
reset role;

-- ---------- 10. the grant is checked live ----------------------------------------
-- Delete u2's grant: the same claims stop reaching even their own rows.
delete from public.invest_access where user_id = '22222222-2222-4222-8222-222222222222';
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"22222222-2222-4222-8222-222222222222"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_watchlist;
  perform rlstest.expect('a lapsed grant reads nothing', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_memory_items;
  perform rlstest.expect('a lapsed grant''s vault reads nothing', n = 0, format('%s rows', n));
  perform rlstest.expect_err('a lapsed grant writes nothing',
    $t$insert into public.invest_watchlist (user_id, asset_class, symbol)
      values ('22222222-2222-4222-8222-222222222222', 'etf', 'X.TO')$t$,
    '42501');
end $$;
reset role;
insert into public.invest_access (user_id, role, granted_by)
values ('22222222-2222-4222-8222-222222222222', 'client', 'test')
on conflict (user_id) do nothing;

-- ---------- 11. the memory vault -------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare
  r jsonb; s jsonb; e bigint; rev bigint; before_rev bigint; before_epoch bigint;
  n int; ok boolean; seq_after_grant bigint; seq_after_replay bigint;
begin
  -- Client INSERT privilege is retired: creation is the versioned RPC.
  perform rlstest.expect_err('direct memory table insert is retired',
    $t$insert into public.invest_memory_items (id, user_id, domain, kind, text, source)
      values ('17171717-4444-4444-8444-444444444444',
              '11111111-1111-4111-8111-111111111111', 'invest', 'fact', 'typed', 'member_entered')$t$,
    '42501');

  -- Column grants: consent and confirmation never move by a plain update.
  perform rlstest.expect_err('consent is RPC-only (memory column grant)',
    $t$update public.invest_memory_items set assistant_consent_at = now()
      where id = '17171717-1111-4111-8111-111111111111'$t$,
    '42501');
  perform rlstest.expect_err('confirmation is RPC-only',
    $t$update public.invest_memory_items set confirmed_at = now()
      where id = '17171717-2222-4222-8222-222222222222'$t$,
    '42501');

  -- Legacy positive RPCs fail closed. Legacy withdrawal still works because
  -- it can only reduce access and it advances the same row revision.
  perform rlstest.expect_err('legacy confirmation requires the versioned RPC',
    $t$select public.invest_memory_confirm('17171717-1111-4111-8111-111111111111')$t$,
    'P0001');
  perform rlstest.expect_err('legacy positive consent requires the versioned RPC',
    $t$select public.invest_memory_set_consent('17171717-1111-4111-8111-111111111111', true)$t$,
    'P0001');
  perform public.invest_memory_set_consent('17171717-1111-4111-8111-111111111111', false);
  select assistant_consent_at is null and confirmed_at is not null and consent_revision = 1 into ok
    from public.invest_memory_items where id = '17171717-1111-4111-8111-111111111111';
  perform rlstest.expect('legacy withdrawal clears consent and advances revision', ok);

  -- A versioned grant carries the account epoch and the row revision the
  -- caller actually observed.
  s := public.invest_memory_v2_state('17171717-1111-4111-8111-111111111111');
  e := (s->>'epoch')::bigint;
  rev := (s#>>'{state,revision}')::bigint;
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000001',
    'grant', '17171717-1111-4111-8111-111111111111', e, rev, null);
  perform rlstest.expect('versioned grant is accepted', r->>'result' = 'ok', r::text);
  select consent_revision, change_seq into before_rev, seq_after_grant
    from public.invest_memory_items where id = '17171717-1111-4111-8111-111111111111';
  perform rlstest.expect('versioned grant advances the row revision', before_rev = rev + 1,
    format('before %s after %s', rev, before_rev));

  -- Exact replay returns the recorded receipt but performs no second write.
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000001',
    'grant', '17171717-1111-4111-8111-111111111111', e, rev, null);
  select change_seq into seq_after_replay from public.invest_memory_items
    where id = '17171717-1111-4111-8111-111111111111';
  perform rlstest.expect('exact grant replay does not mutate again',
    r->>'result' = 'ok' and seq_after_replay = seq_after_grant, r::text);

  -- Withdrawal is unconditional. Replaying the earlier exact grant after it
  -- returns the historical receipt, but cannot resurrect authorization.
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000002',
    'withdraw', '17171717-1111-4111-8111-111111111111', null, null, null);
  perform rlstest.expect('versioned withdrawal is accepted', r->>'result' = 'ok', r::text);
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000001',
    'grant', '17171717-1111-4111-8111-111111111111', e, rev, null);
  select assistant_consent_at is null and consent_revision = before_rev + 1 into ok
    from public.invest_memory_items where id = '17171717-1111-4111-8111-111111111111';
  perform rlstest.expect('grant replay after withdrawal cannot restore access', ok, r::text);

  -- Reusing the operation identity with altered versions is a key conflict.
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000001',
    'grant', '17171717-1111-4111-8111-111111111111', e, rev + 1, null);
  perform rlstest.expect('altered operation identity is a key conflict',
    r->>'result' = 'key_conflict', r::text);

  -- A different positive operation based on the pre-withdrawal row version
  -- is stale and cannot restore access either.
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000003',
    'grant', '17171717-1111-4111-8111-111111111111', e, rev, null);
  perform rlstest.expect('stale positive grant is rejected', r->>'result' = 'stale', r::text);
  select assistant_consent_at is null into ok from public.invest_memory_items
    where id = '17171717-1111-4111-8111-111111111111';
  perform rlstest.expect('stale positive grant leaves access withdrawn', ok);

  -- Account-wide withdrawal increments the product-local epoch. A positive
  -- operation carrying the old epoch is then stale even if its row revision
  -- happens to match.
  s := public.invest_memory_v2_state(null);
  before_epoch := (s->>'epoch')::bigint;
  perform public.invest_memory_revoke_all();
  s := public.invest_memory_v2_state(null);
  e := (s->>'epoch')::bigint;
  perform rlstest.expect('legacy revoke all advances the account epoch',
    e = before_epoch + 1, format('before %s after %s', before_epoch, e));
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000004',
    'grant', '17171717-1111-4111-8111-111111111111', before_epoch, before_rev + 1, null);
  perform rlstest.expect('positive grant with a pre-revocation epoch is stale',
    r->>'result' = 'stale', r::text);

  -- Versioned creation derives ownership, product, scope and authorization
  -- timestamps server-side. The receipt records a digest, never the text.
  s := public.invest_memory_v2_state(null);
  e := (s->>'epoch')::bigint;
  r := public.invest_memory_v2_create('aaaaaaaa-0000-4000-8000-000000000010',
    '17171717-4444-4444-8444-444444444444', e, true,
    '{"kind":"fact","text":"versioned create","source":"member_entered","provenance":[]}'::jsonb);
  perform rlstest.expect('versioned positive creation is accepted', r->>'result' = 'ok', r::text);
  select confirmed_at is not null and assistant_consent_at is not null and consent_revision = 0
    into ok from public.invest_memory_items
   where id = '17171717-4444-4444-8444-444444444444';
  perform rlstest.expect('versioned creation writes explicit consent state', ok);

  r := public.invest_memory_v2_create('aaaaaaaa-0000-4000-8000-000000000010',
    '17171717-4444-4444-8444-444444444444', e, true,
    '{"kind":"fact","text":"versioned create","source":"member_entered","provenance":[]}'::jsonb);
  perform rlstest.expect('exact creation replay returns the receipt', r->>'result' = 'ok', r::text);
  r := public.invest_memory_v2_create('aaaaaaaa-0000-4000-8000-000000000010',
    '17171717-4444-4444-8444-444444444444', e, false,
    '{"kind":"fact","text":"versioned create","source":"member_entered","provenance":[]}'::jsonb);
  perform rlstest.expect('altered creation operation identity is a key conflict',
    r->>'result' = 'key_conflict', r::text);

  r := public.invest_memory_v2_create('aaaaaaaa-0000-4000-8000-000000000011',
    '17171717-5555-4555-8555-555555555555', e + 99, true,
    '{"kind":"fact","text":"stale create","source":"member_entered"}'::jsonb);
  perform rlstest.expect('stale positive creation is rejected', r->>'result' = 'stale', r::text);
  select count(*) into n from public.invest_memory_items
   where id = '17171717-5555-4555-8555-555555555555';
  perform rlstest.expect('stale creation stores no server row', n = 0, format('%s rows', n));

  r := public.invest_memory_v2_create('aaaaaaaa-0000-4000-8000-000000000012',
    '17171717-6666-4666-8666-666666666666', e, true,
    '{"kind":"fact","text":"imported","source":"imported"}'::jsonb);
  perform rlstest.expect('imported positive creation is denied', r->>'result' = 'denied', r::text);
  select count(*) into n from public.invest_memory_items
   where id = '17171717-6666-4666-8666-666666666666';
  perform rlstest.expect('denied imported creation stores no server row', n = 0, format('%s rows', n));

  -- Confirmation of the model-proposed fixture is versioned too; it carries
  -- the row revision advanced by the account-wide withdrawal.
  s := public.invest_memory_v2_state('17171717-2222-4222-8222-222222222222');
  e := (s->>'epoch')::bigint;
  rev := (s#>>'{state,revision}')::bigint;
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000020',
    'confirm', '17171717-2222-4222-8222-222222222222', e, rev, true);
  perform rlstest.expect('versioned confirmation with consent is accepted', r->>'result' = 'ok', r::text);
  select confirmed_at is not null and assistant_consent_at is not null into ok
    from public.invest_memory_items where id = '17171717-2222-4222-8222-222222222222';
  perform rlstest.expect('versioned confirmation writes confirmation and consent', ok);

  -- Context remains exactly confirmed + consented + live.
  select count(*) into n from public.invest_memory_context;
  perform rlstest.expect('context view holds consented confirmed rows', n >= 2, format('%s rows', n));
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000021',
    'withdraw', '17171717-2222-4222-8222-222222222222', null, null, null);
  select count(*) into n from public.invest_memory_context
   where id = '17171717-2222-4222-8222-222222222222';
  perform rlstest.expect('withdrawn versioned confirmation leaves context', n = 0, format('%s rows', n));

  -- Another member's row is not visible to the versioned writer.
  s := public.invest_memory_v2_state(null);
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000030',
    'grant', '17171717-3333-4333-8333-333333333333', (s->>'epoch')::bigint, 0, null);
  perform rlstest.expect('cross-owner versioned operation is not found', r->>'result' = 'not_found', r::text);

  -- Deletion is a versioned, receipted tombstone. Repeating it is safe; the
  -- tombstone itself remains final.
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000040',
    'delete', '17171717-4444-4444-8444-444444444444', null, null, null);
  perform rlstest.expect('versioned deletion is accepted', r->>'result' = 'ok', r::text);
  r := public.invest_memory_v2_apply('aaaaaaaa-0000-4000-8000-000000000040',
    'delete', '17171717-4444-4444-8444-444444444444', null, null, null);
  perform rlstest.expect('exact deletion replay is safe', r->>'result' = 'ok', r::text);
  perform rlstest.expect_err('a tombstone is final (memory_deleted)',
    $t$update public.invest_memory_items set text = 'back'
      where id = '17171717-4444-4444-8444-444444444444'$t$,
    'P0001');
  perform rlstest.expect_err('direct memory delete privilege is retired',
    $t$delete from public.invest_memory_items
      where id = '17171717-1111-4111-8111-111111111111'$t$,
    '42501');

  -- Neither consent epoch nor receipt internals are client-readable tables.
  perform rlstest.expect_err('consent epoch table is not client-readable',
    $t$select count(*) from public.invest_memory_consent_epoch$t$,
    '42501');
  perform rlstest.expect_err('consent receipts are not client-readable',
    $t$select count(*) from public.invest_memory_consent_receipts$t$,
    '42501');

  -- Both pull feeds carry only the caller's rows; the v2 feed is ordered by
  -- a mutation sequence rather than wall-clock update time.
  select count(*) into n
    from public.invest_memory_changes()
   where user_id = '22222222-2222-4222-8222-222222222222';
  perform rlstest.expect('legacy changes feed carries only the caller''s rows', n = 0, format('%s rows', n));
  select count(*) into n
    from public.invest_memory_v2_changes(0, 500)
   where user_id = '22222222-2222-4222-8222-222222222222';
  perform rlstest.expect('versioned changes feed carries only the caller''s rows', n = 0, format('%s rows', n));
  select count(*) into n from (
    select change_seq, lag(change_seq) over (order by change_seq) as prior
      from public.invest_memory_v2_changes(0, 500)
  ) ordered where prior is not null and change_seq <= prior;
  perform rlstest.expect('versioned changes feed is sequence ordered', n = 0, format('%s rows', n));
end $$;
reset role;

-- ---------- 12. chat storage -----------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);
do $$
declare n int;
begin
  select count(*) into n from storage.objects;
  perform rlstest.expect('member reads objects under their folder', n >= 1, format('%s rows', n));
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"22222222-2222-4222-8222-222222222222"}', false);
do $$
declare n int;
begin
  select count(*) into n from storage.objects;
  perform rlstest.expect('member reads no other member''s objects', n = 0, format('%s rows', n));
end $$;
reset role;


-- ---------- 13. ADR-0036 internal tier ---------------------------------------
set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111","email":"u1@test.dev"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform rlstest.expect('external holder reads no calls, even their own row', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_call_scores;
  perform rlstest.expect('external holder reads no call scores', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_idea_themes;
  perform rlstest.expect('external holder reads no idea themes', n = 0, format('%s rows', n));
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform rlstest.expect('external holder reads no idea cards', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_snapshots;
  perform rlstest.expect('external holder reads no expectation snapshots', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_outcomes;
  perform rlstest.expect('external holder reads no expectation outcomes', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_guidance_documents;
  perform rlstest.expect('external holder reads no guidance documents', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_calibration_reports;
  perform rlstest.expect('external holder reads no calibration reports', n = 0, format('%s rows', n));
  perform rlstest.expect_err('external holder cannot write an expectation snapshot',
    $t$insert into public.invest_expectation_snapshots
      (asset_class, symbol, as_of, model_version, inputs, implied, evidence, assessment)
      values ('equity', 'VRT', '2026-11-02', 'expectation_research_v1', '{}', '{}', '{}', '{}')$t$,
    '42501');
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"44444444-4444-4444-8444-444444444444","email":"staff@dutiva.ca"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform rlstest.expect('internal holder reads only their own call', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_call_scores;
  perform rlstest.expect('internal holder reads only their own call score', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_idea_themes;
  perform rlstest.expect('internal holder reads only their own themes', n = 1, format('%s rows', n));
  select count(*) into n from public.agent_suggestions where kind = 'idea';
  perform rlstest.expect('internal holder reads only their own idea card', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_expectation_snapshots;
  perform rlstest.expect('internal holder reads shared expectation snapshots', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_expectation_outcomes;
  perform rlstest.expect('internal holder reads shared expectation outcomes', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_guidance_documents;
  perform rlstest.expect('internal holder reads shared guidance documents', n = 1, format('%s rows', n));
  select count(*) into n from public.invest_expectation_calibration_reports;
  perform rlstest.expect('internal holder reads shared calibration reports', n = 1, format('%s rows', n));
  perform rlstest.expect_err('internal holder cannot write a calibration report',
    $t$insert into public.invest_expectation_calibration_reports
      (as_of, report_version, report)
      values ('2026-12-17', 'expectation_calibration_report_v1', '{"activation":"research_only"}'::jsonb)$t$,
    '42501');
  perform rlstest.expect_err('internal holder cannot write a guidance document',
    $t$insert into public.invest_guidance_documents
      (id, extractor_version, asset_class, symbol, source, title, url, published_at, excerpt)
      values ('guidance:VRT:member-write', 'guidance_excerpt_v1', 'equity', 'VRT', 'sec_edgar',
              'member write', 'https://www.sec.gov/member.htm', '2026-11-01T00:00:00Z',
              'We expect revenue growth of 12%.')$t$,
    '42501');
  perform rlstest.expect_err('internal holder cannot write an expectation outcome',
    $t$insert into public.invest_expectation_outcomes
      (asset_class, symbol, as_of, model_version, horizon_months, expectation_gap,
       implied_status, confidence, benchmark_symbol, issued_mark, closing_mark)
      values ('equity', 'VRT', '2026-11-01', 'expectation_research_v1', 3, 'balanced',
              'cash_generative', 'low', 'XEQT.TO', 100, 102)$t$,
    '42501');
end $$;
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"33333333-3333-4333-8333-333333333333","email":"u3@test.dev"}', false);
do $$
declare n int;
begin
  select count(*) into n from public.invest_calls;
  perform rlstest.expect('stranger reads no calls', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_idea_themes;
  perform rlstest.expect('stranger reads no idea themes', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_snapshots;
  perform rlstest.expect('stranger reads no expectation snapshots', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_outcomes;
  perform rlstest.expect('stranger reads no expectation outcomes', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_guidance_documents;
  perform rlstest.expect('stranger reads no guidance documents', n = 0, format('%s rows', n));
  select count(*) into n from public.invest_expectation_calibration_reports;
  perform rlstest.expect('stranger reads no calibration reports', n = 0, format('%s rows', n));
end $$;
reset role;


-- ---------- invite claim rails -------------------------------------------------
-- The RPC is service-only, and its count+insert decision is one serialized
-- database claim. These assertions use small caps so the test stays fast;
-- the endpoint passes its documented 5/hour and 200/day values.
set role anon;
select rlstest.expect_err(
  'anon cannot call invite claim RPC',
  'select public.invest_claim_invite(''anon@test.dev'', ''en'', null, null, 5, 200)',
  '42501'
);
reset role;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"33333333-3333-4333-8333-333333333333","email":"u3@test.dev"}', false);
select rlstest.expect_err(
  'member cannot call invite claim RPC',
  'select public.invest_claim_invite(''member@test.dev'', ''en'', null, null, 5, 200)',
  '42501'
);
reset role;

do $$
declare
  r text;
  n int;
  all_ok boolean;
begin
  delete from public.invest_invite_requests;

  all_ok := true;
  for i in 1..5 loop
    select public.invest_claim_invite('invite-source-' || i || '@test.dev', 'en', null, 'source-a', 5, 200)
      into r;
    all_ok := all_ok and r = 'ok';
  end loop;
  perform rlstest.expect('invite source rail admits first five', all_ok);

  select public.invest_claim_invite('invite-source-6@test.dev', 'en', null, 'source-a', 5, 200)
    into r;
  perform rlstest.expect('invite source rail refuses sixth concurrent-capable claim', r = 'limited', r);
  select count(*) into n from public.invest_invite_requests where ip_hash = 'source-a';
  perform rlstest.expect('refused invite claim writes no row', n = 5, format('%s rows', n));

  delete from public.invest_invite_requests;
  select public.invest_claim_invite('invite-day-1@test.dev', 'en', null, null, 5, 2) into r;
  perform rlstest.expect('invite day rail admits first', r = 'ok', r);
  select public.invest_claim_invite('invite-day-2@test.dev', 'en', null, null, 5, 2) into r;
  perform rlstest.expect('invite day rail admits second at cap', r = 'ok', r);
  select public.invest_claim_invite('invite-day-3@test.dev', 'en', null, null, 5, 2) into r;
  perform rlstest.expect('invite day rail refuses beyond cap', r = 'limited', r);

  delete from public.invest_invite_requests;
end $$;

-- ---------- report ---------------------------------------------------------------
do $$
declare
  failed int; total int; line text;
begin
  select count(*), count(*) filter (where not pass) into total, failed from rlstest.results;
  for line in select format('FAIL %s — %s', label, coalesce(detail, ''))
                from rlstest.results where not pass order by label loop
    raise warning '%', line;
  end loop;
  raise notice 'rls_enumeration: % checks, % failed', total, failed;
  if failed > 0 then
    raise exception 'rls_enumeration failed: % of % checks', failed, total;
  end if;
end $$;
