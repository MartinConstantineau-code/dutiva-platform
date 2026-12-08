-- ADR-0006 (proposed): who pays — the server decides.
--
-- Three pieces, all switched off until the founder sets a value:
--
--   portal_entitlements — one row per member, plan free|plus. A
--     missing row means free. Members select their own row; only the
--     service role writes (a client can never grant itself a plan —
--     AGENTS.md rule 3, ADR-0006 decision 4). entitlement_grant /
--     entitlement_revoke are the staff path for codes and testing.
--
--   portal_mira_turns — the daily allowance's claim ledger, Invest's
--     ai_usage_claims shape: a turn CLAIMS a slot when it starts and
--     SETTLES served|void when it ends, so two tabs can't both take
--     the last turn. A member-initiated chat turn counts once, and
--     only when a server rung actually served it — failed turns,
--     turns no rung served (the legal limit), crisis turns (own or
--     inherited) and greeting/letter never appear here. The day is
--     the member's own; the caller computes it from their timezone.
--     Settings portal_settings.mira_free_daily_turns /
--     mira_plus_fair_use_daily_turns; unset means unlimited.
--
--   mira_ceiling() + portal_staff_notices — the founder's monthly
--     spending ceiling, summed in SQL over portal_ai_telemetry.est_cost
--     across the Toronto calendar month (never read row-wise — API
--     reads cap at 1,000 rows). Settings mira_monthly_ceiling
--     ({amount, currency}) and mira_ceiling_near (default 0.9);
--     unset means no ceiling — answered before the sum is even read,
--     so a spend-read failure can only exist when a ceiling is set.
--     Near, free allowances shrink by mira_ceiling_shrink (default
--     0.5). Unreadable never passes: an RPC error, a set value in the
--     wrong shape, or spend in a currency the ceiling can't read all
--     map to 'reached' for free turns. The sum reads only the
--     ceiling's currency (cost_currency stamps it at insert) and
--     created_at is indexed for the monthly range. portal_staff_notices
--     carries one notice per kind (near|reached|unreadable|config)
--     per Toronto month — amounts/settings and month only, never a
--     member id.
--
-- Erasure covers both member-keyed tables; export covers the
-- entitlement and the turns ledger.

-- ── entitlements ────────────────────────────────────────────────────

create table if not exists public.portal_entitlements (
  user_id uuid primary key references auth.users (id) on delete cascade,
  plan text not null default 'free' check (plan in ('free','plus')),
  source text not null default 'staff' check (source in ('staff','code','store','stripe')),
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.portal_entitlements enable row level security;

comment on table public.portal_entitlements is
  'One row per member — the server-decided plan. Missing row means free; members select their own row and only the service role writes. Never joins another product (ADR-0002).';

drop policy if exists portal_entitlements_select_own on public.portal_entitlements;
create policy portal_entitlements_select_own
  on public.portal_entitlements for select to authenticated
  using (user_id = auth.uid());
-- No insert/update/delete policy: members never write their own plan.

create or replace function public.mira_plan(uid uuid)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  p text;
  exp timestamptz;
begin
  select plan, expires_at into p, exp
    from public.portal_entitlements where user_id = uid;
  if not found or p is null then return 'free'; end if;
  if exp is not null and exp <= now() then return 'free'; end if;
  return p;
end;
$$;

revoke all on function public.mira_plan(uuid) from public, anon, authenticated;
grant execute on function public.mira_plan(uuid) to service_role;

-- The staff path for codes and testing — grant or revoke a plan.
-- is_staff() does the deciding; the member's row changes, nothing else.
create or replace function public.entitlement_grant(
  uid uuid,
  plan text,
  source text default 'staff',
  expires_at timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  if plan not in ('free','plus') then
    raise exception 'unknown plan %', plan;
  end if;
  if source not in ('staff','code','store','stripe') then
    raise exception 'unknown source %', source;
  end if;
  insert into public.portal_entitlements (user_id, plan, source, expires_at, updated_at)
  values (uid, plan, source, expires_at, now())
  on conflict (user_id) do update
    set plan = excluded.plan,
        source = excluded.source,
        expires_at = excluded.expires_at,
        updated_at = now();
end;
$$;

create or replace function public.entitlement_revoke(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  delete from public.portal_entitlements where user_id = uid;
end;
$$;

revoke all on function public.entitlement_grant(uuid, text, text, timestamptz) from public, anon;
revoke all on function public.entitlement_revoke(uuid) from public, anon;
grant execute on function public.entitlement_grant(uuid, text, text, timestamptz) to authenticated;
grant execute on function public.entitlement_revoke(uuid) to authenticated;

-- ── the daily allowance's claim ledger ──────────────────────────────

create table if not exists public.portal_mira_turns (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  -- the member's own day, computed by the caller from their timezone
  day date not null,
  -- claimed = the turn holds a slot; served = a rung answered (counts);
  -- void = failed or no rung served (never counts)
  status text not null default 'claimed' check (status in ('claimed','served','void')),
  created_at timestamptz not null default now(),
  settled_at timestamptz
);
create index if not exists portal_mira_turns_user_day
  on public.portal_mira_turns (user_id, day);
alter table public.portal_mira_turns enable row level security;

drop policy if exists portal_mira_turns_select_own on public.portal_mira_turns;
create policy portal_mira_turns_select_own
  on public.portal_mira_turns for select to authenticated
  using (user_id = auth.uid());
-- Read-own so the export carries the ledger; no insert/update/delete
-- policy: claims and settles are service-role work only, and the live
-- count reaches the member on the reply's own meta, server-computed.

comment on table public.portal_mira_turns is
  'Daily allowance claims — a member-initiated chat turn claims a slot at start and settles served|void at end. Only served turns count; crisis, greeting and letter never enter the table.';

-- Counting rows for the allowance check: settled-served, plus claims
-- still in flight. A claim stale past 15 minutes outlived the turn's
-- own deadline (~100s plus failover) — its caller died unsettled and
-- the slot frees rather than holding forever.
create or replace function public.mira_turns_today(uid uuid, day date)
returns int
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select count(*)::int from public.portal_mira_turns t
   where t.user_id = uid and t.day = mira_turns_today.day
     and (t.status = 'served'
       or (t.status = 'claimed' and t.created_at > now() - interval '15 minutes'));
$$;

revoke all on function public.mira_turns_today(uuid, date) from public, anon, authenticated;
grant execute on function public.mira_turns_today(uuid, date) to service_role;

-- Atomically hold one of the day's slots: the advisory lock per
-- (member, day) serializes the count+insert, so two tabs can't both
-- take the last turn. Returns the claim and the day's count including
-- it; empty when the day is full.
create or replace function public.mira_turn_claim(uid uuid, day date, max_n int)
returns table (claim uuid, used int)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  n int;
  c uuid;
begin
  perform pg_advisory_xact_lock(hashtext(uid::text || ':turns:' || day::text));
  select public.mira_turns_today(uid, day) into n;
  if n >= max_n then
    return;
  end if;
  insert into public.portal_mira_turns (user_id, day) values (uid, day)
    returning id into c;
  return query select c, n + 1;
end;
$$;

revoke all on function public.mira_turn_claim(uuid, date, int) from public, anon, authenticated;
grant execute on function public.mira_turn_claim(uuid, date, int) to service_role;

create or replace function public.mira_turn_settle(claim uuid, served boolean)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  update public.portal_mira_turns
     set status = case when served then 'served' else 'void' end,
         settled_at = now()
   where id = claim and status = 'claimed';
end;
$$;

revoke all on function public.mira_turn_settle(uuid, boolean) from public, anon, authenticated;
grant execute on function public.mira_turn_settle(uuid, boolean) to service_role;

-- The gate's settings, one read. Unset means unlimited / no shrink —
-- the raw values come through and the edge parses them strictly:
-- only unset is unlimited, only the documented shapes are honoured.
-- `ceiling` rides raw so the edge can tell "founder set something"
-- from "nothing set" and only ask mira_ceiling() in the first case.
create or replace function public.mira_allowance_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  cfg jsonb;
begin
  select jsonb_object_agg(key, value) into cfg
    from public.portal_settings
   where key in ('mira_free_daily_turns','mira_plus_fair_use_daily_turns','mira_ceiling_shrink','mira_monthly_ceiling');
  return jsonb_build_object(
    'free_daily', cfg->'mira_free_daily_turns',
    'plus_daily', cfg->'mira_plus_fair_use_daily_turns',
    'shrink', coalesce(cfg->'mira_ceiling_shrink', '0.5'::jsonb),
    'ceiling', cfg->'mira_monthly_ceiling');
end;
$$;

revoke all on function public.mira_allowance_config() from public, anon, authenticated;
grant execute on function public.mira_allowance_config() to service_role;

-- ── the monthly ceiling ─────────────────────────────────────────────

-- A settings value as a number — a jsonb number or a numeric string;
-- anything else is null, never a thrown cast mid-turn.
create or replace function public.mira_setting_num(v jsonb)
returns numeric
language plpgsql
immutable
set search_path = public, pg_temp
as $$
begin
  if v is null or v = 'null'::jsonb then return null; end if;
  if jsonb_typeof(v) = 'number' then return (v #>> '{}')::numeric; end if;
  if jsonb_typeof(v) = 'string' then
    begin
      return (v #>> '{}')::numeric;
    exception when others then
      return null;
    end;
  end if;
  return null;
end;
$$;

revoke all on function public.mira_setting_num(jsonb) from public, anon, authenticated;

-- Month spend over the Toronto calendar month, in the ceiling's own
-- currency. The verdict: 'none' (no ceiling set — returned before the
-- sum is even attempted, so an unreadable spend can only exist when
-- a ceiling is configured), 'under', 'near' (>= amount ×
-- mira_ceiling_near, default 0.9), 'reached' (>= amount), or
-- 'unreadable' — a set value in anything but the documented
-- {amount, currency} shape, or spend in a currency the ceiling can't
-- read. Summed in SQL — row reads cap at 1,000. Unknown never passes.
create or replace function public.mira_ceiling()
returns table (
  verdict text,
  spent numeric,
  amount numeric,
  currency text,
  toronto_month date
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  cfg jsonb;
  v_amount numeric;
  v_currency text;
  v_near numeric;
  v_today date;
  v_month date;
  v_start timestamptz;
  v_end timestamptz;
  v_spent numeric;
  v_other bigint;
begin
  v_today := (now() at time zone 'America/Toronto')::date;
  v_month := date_trunc('month', v_today)::date;

  select value into cfg from public.portal_settings where key = 'mira_monthly_ceiling';
  -- Unset means no ceiling — answered before the spend is touched, so
  -- a sum failure (deploy drift, a timeout) can't pause anyone when
  -- the founder set nothing.
  if cfg is null or cfg = 'null'::jsonb then
    return query select 'none', null::numeric, null::numeric, null::text, v_month;
    return;
  end if;
  -- The documented shape only — {"amount": N, "currency": "USD"}.
  -- A bare number or a missing/garbled field is unreadable: never
  -- silently read as "no ceiling" and never as a guessed amount.
  if jsonb_typeof(cfg) <> 'object' then
    return query select 'unreadable', null::numeric, null::numeric, null::text, v_month;
    return;
  end if;
  v_amount := public.mira_setting_num(cfg->'amount');
  v_currency := cfg->>'currency';
  if v_amount is null or v_amount < 0
     or v_currency is null or btrim(v_currency) = '' then
    return query select 'unreadable', null::numeric, null::numeric, null::text, v_month;
    return;
  end if;

  select public.mira_setting_num(value) into v_near
    from public.portal_settings where key = 'mira_ceiling_near';
  if v_near is null or v_near < 0 or v_near > 1 then v_near := 0.9; end if;

  v_start := (v_month::timestamp at time zone 'America/Toronto');
  v_end := ((v_month + interval '1 month')::timestamp at time zone 'America/Toronto');

  -- Only the ceiling's own currency sums. Spend recorded in any other
  -- currency can't be added honestly — there is no FX path here — so
  -- mixed spend reads as unreadable and the founder hears.
  select coalesce(sum(t.est_cost) filter (where t.cost_currency = v_currency), 0),
         count(*) filter (where t.est_cost is not null
                          and t.cost_currency is distinct from v_currency)
    into v_spent, v_other
    from public.portal_ai_telemetry t
   where t.created_at >= v_start and t.created_at < v_end;

  if v_other > 0 then
    return query select 'unreadable', v_spent, v_amount, v_currency, v_month;
    return;
  end if;

  return query select
    case
      when v_spent >= v_amount then 'reached'
      when v_spent >= v_amount * v_near then 'near'
      else 'under'
    end,
    v_spent,
    v_amount,
    v_currency,
    v_month;
end;
$$;

revoke all on function public.mira_ceiling() from public, anon, authenticated;
grant execute on function public.mira_ceiling() to service_role;

-- ── the sum's currency and index ────────────────────────────────────

-- est_cost is denominated in the price row's currency — stamp it on
-- the telemetry row at insert so the ceiling sums only its own
-- currency instead of trusting "USD today" to stay true forever.
alter table public.portal_ai_telemetry
  add column if not exists cost_currency text;

comment on column public.portal_ai_telemetry.cost_currency is
  'The currency est_cost is denominated in — stamped from the price row at insert. Null when est_cost is null; the ceiling sums only its own currency.';

create or replace function public.telemetry_est_cost()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  price record;
begin
  if new.provider_id is null or (new.prompt_tokens is null and new.completion_tokens is null) then
    new.est_cost := null;
    new.cost_currency := null;
    return new;
  end if;
  select input_per_mtok, output_per_mtok, currency into price
    from public.portal_ai_prices
   where provider_id = new.provider_id;
  if not found then
    new.est_cost := null;
    new.cost_currency := null;
  elsif (coalesce(new.prompt_tokens, 0) > 0 and price.input_per_mtok is null)
     or (coalesce(new.completion_tokens, 0) > 0 and price.output_per_mtok is null) then
    -- a side reported tokens but has no price: pricing only the known
    -- side would understate the call. NULL, not a partial sum.
    new.est_cost := null;
    new.cost_currency := null;
  else
    new.est_cost :=
      (coalesce(new.prompt_tokens, 0) * coalesce(price.input_per_mtok, 0)
     + coalesce(new.completion_tokens, 0) * coalesce(price.output_per_mtok, 0)) / 1000000.0;
    new.cost_currency := price.currency;
  end if;
  return new;
end;
$$;

-- Backfill the rows logged before the column existed — today's prices
-- are all USD, and any row whose currency can't be named simply reads
-- as other-currency (unreadable) rather than guessing.
update public.portal_ai_telemetry t
   set cost_currency = p.currency
  from public.portal_ai_prices p
 where p.provider_id = t.provider_id
   and t.est_cost is not null
   and t.cost_currency is null;

-- The ceiling's monthly sum ranges on created_at alone — the existing
-- (user_id, created_at) index can't serve it without scanning.
create index if not exists portal_ai_telemetry_created_idx
  on public.portal_ai_telemetry (created_at);

-- ── the founder's alert ─────────────────────────────────────────────

create table if not exists public.portal_staff_notices (
  id uuid primary key default gen_random_uuid(),
  -- near|reached|unreadable are the ceiling's; 'config' is a settings
  -- value that had to be defaulted (a misread must never stay silent)
  kind text not null,
  -- the Toronto calendar month the notice covers
  month date not null,
  -- amounts and month only — never a member id, never a body
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);
alter table public.portal_staff_notices
  drop constraint if exists portal_staff_notices_kind_check;
alter table public.portal_staff_notices
  add constraint portal_staff_notices_kind_check
  check (kind in ('near','reached','unreadable','config'));

-- One notice per kind per Toronto month.
create unique index if not exists portal_staff_notices_kind_month
  on public.portal_staff_notices (kind, month);
alter table public.portal_staff_notices enable row level security;

comment on table public.portal_staff_notices is
  'The founder''s ceiling alerts — one notice per kind (near|reached|unreadable|config) per Toronto month. Detail holds amounts/settings and the month only; never member ids or message bodies.';

drop policy if exists portal_staff_notices_select_staff on public.portal_staff_notices;
create policy portal_staff_notices_select_staff
  on public.portal_staff_notices for select to authenticated
  using (public.is_staff());
-- No write policy: notices come from the service role only.

create or replace function public.mira_spend_notice(p_kind text, p_detail jsonb default '{}')
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_kind not in ('near','reached','unreadable','config') then
    raise exception 'unknown notice kind %', p_kind;
  end if;
  insert into public.portal_staff_notices (kind, month, detail)
  values (
    p_kind,
    date_trunc('month', (now() at time zone 'America/Toronto')::date)::date,
    coalesce(p_detail, '{}'::jsonb))
  on conflict (kind, month) do nothing;
end;
$$;

revoke all on function public.mira_spend_notice(text, jsonb) from public, anon, authenticated;
grant execute on function public.mira_spend_notice(text, jsonb) to service_role;

-- ── erasure: every member-keyed row goes with the member ────────────

create or replace function public.erase_member(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
begin
  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
  ) s;

  delete from public.moderation_events where subject_id = any (subjects);
  delete from public.moderation_queue where subject_id = any (subjects);
  update public.moderation_queue set resolved_by = null where resolved_by = uid;

  delete from public.portal_guide_markers where user_id = uid;
  delete from public.portal_guide_versions where user_id = uid;
  delete from public.portal_guide_lines where user_id = uid;
  delete from public.portal_guide_sections where user_id = uid;

  delete from public.portal_entitlements where user_id = uid;
  delete from public.portal_mira_turns where user_id = uid;
  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_mira_feedback where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  delete from public.portal_mira_letters where user_id = uid;
  delete from public.portal_embeddings where user_id = uid;
  delete from public.portal_screenings where user_id = uid;
  delete from public.portal_exercise_runs where user_id = uid;
  delete from public.portal_path_enrollments where user_id = uid;
  delete from public.portal_journal_entries where user_id = uid;
  delete from public.portal_health_items where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkins where user_id = uid;
  delete from public.portal_notification_prefs where user_id = uid;
  delete from public.portal_push_subscriptions where user_id = uid;
  delete from public.portal_rate_events where user_id = uid;

  delete from public.community_note_reports where reporter_id = uid;
  delete from public.community_note_blocks where blocker_id = uid or blocked_id = uid;
  delete from public.community_note_messages where author_id = uid;
  delete from public.community_note_requests where sender_id = uid or recipient_id = uid;
  delete from public.community_note_threads where member_a = uid or member_b = uid;
  delete from public.community_reports where reporter_id = uid;
  delete from public.community_posts where author_id = uid;
  delete from public.community_space_members where member_id = uid;
  delete from public.community_handles where user_id = uid;
  delete from public.member_standing where user_id = uid;

  delete from public.portal_members where user_id = uid;
end;
$$;

revoke all on function public.erase_member(uuid) from public, anon, authenticated;
grant execute on function public.erase_member(uuid) to service_role;
