-- 0020_thesis_principles — check-ups follow the investment thesis
-- principles (docs/THESIS-PRINCIPLES.md, docs/EXPERIENCE.md D17).
--
-- 1. The thesis structure: archetype, drivers, expected drawdown, next
--    review, "not betting on", the last review behind "I still agree" and
--    the reason for a rewrite.
-- 2. Roles gain Hedge.
-- 3. broken_since is stamped by the database whenever a check-up turns
--    Off track, so the 14-day decision runs from one clock for every
--    writer (sweep, answers, accepts).
-- 4. History: field changes are logged as before; a change to a check-up
--    that is Off track is a 'rewritten' event carrying its reason.
-- 5. Price rules leave check-ups (P2, L6). Each check-up's number rules
--    move to one alert scoped to that holding — the holder's position
--    rules — and the check-up keeps only business triggers. The move is
--    logged in the check-up's history with the rules it had.

begin;

alter table public.invest_theses
  add column if not exists archetype text check (archetype in
    ('compounder','cyclical','priced_for_perfection','milestone','cash_option','crypto_network','index')),
  add column if not exists drivers jsonb not null default '[]'::jsonb,
  add column if not exists expected_drawdown jsonb,
  add column if not exists next_review jsonb,
  add column if not exists not_betting_on text,
  add column if not exists broken_since timestamptz,
  add column if not exists last_review jsonb,
  add column if not exists last_rewrite jsonb;

alter table public.invest_theses drop constraint if exists invest_theses_intent_check;
alter table public.invest_theses add constraint invest_theses_intent_check
  check (intent in ('core','growth','income','speculative','hedge'));

alter table public.invest_thesis_events
  drop constraint if exists invest_thesis_events_kind_check;
alter table public.invest_thesis_events
  add constraint invest_thesis_events_kind_check
  check (kind in ('filed','edited','reaffirmed','evaluated','deleted','answered','rewritten'));

-- 3. The decision clock.
create or replace function public.invest_thesis_broken_since()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.status <> 'broken' then
    new.broken_since := null;
  elsif tg_op = 'INSERT' then
    new.broken_since := now();
  elsif old.status is distinct from 'broken' then
    new.broken_since := now();
  end if;
  return new;
end $$;

drop trigger if exists invest_theses_broken_since on public.invest_theses;
create trigger invest_theses_broken_since
  before insert or update of status on public.invest_theses
  for each row execute function public.invest_thesis_broken_since();

-- 4. History learns the new fields and rewrites (0019's function, extended).
create or replace function public.invest_thesis_audit()
returns trigger
language plpgsql security definer set search_path = public as $$
declare
  changed text[] := '{}';
  prev jsonb := '{}'::jsonb;
begin
  if tg_op = 'INSERT' then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'filed',
            jsonb_build_object('intent', new.intent, 'thesis', new.thesis,
                               'archetype', new.archetype));
    return new;
  elsif tg_op = 'DELETE' then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (old.user_id, old.id, old.asset_class, old.symbol, 'deleted',
            jsonb_build_object('thesis', old.thesis, 'intent', old.intent,
                               'breakRules', old.break_rules,
                               'driftRules', old.drift_rules,
                               'checks', old.checks,
                               'drivers', old.drivers));
    return old;
  end if;

  if new.thesis is distinct from old.thesis then
    changed := array_append(changed, 'thesis');
    prev := prev || jsonb_build_object('thesis', old.thesis);
  end if;
  if new.intent is distinct from old.intent then
    changed := array_append(changed, 'intent');
    prev := prev || jsonb_build_object('intent', old.intent);
  end if;
  if new.archetype is distinct from old.archetype then
    changed := array_append(changed, 'archetype');
    prev := prev || jsonb_build_object('archetype', old.archetype);
  end if;
  if new.break_rules is distinct from old.break_rules then
    changed := array_append(changed, 'breakRules');
    prev := prev || jsonb_build_object('breakRules', old.break_rules);
  end if;
  if new.drift_rules is distinct from old.drift_rules then
    changed := array_append(changed, 'driftRules');
    prev := prev || jsonb_build_object('driftRules', old.drift_rules);
  end if;
  if new.checks is distinct from old.checks then
    changed := array_append(changed, 'checks');
    prev := prev || jsonb_build_object('checks', old.checks);
  end if;
  if new.drivers is distinct from old.drivers then
    changed := array_append(changed, 'drivers');
    prev := prev || jsonb_build_object('drivers', old.drivers);
  end if;
  if new.expected_drawdown is distinct from old.expected_drawdown then
    changed := array_append(changed, 'expectedDrawdown');
    prev := prev || jsonb_build_object('expectedDrawdown', old.expected_drawdown);
  end if;
  if new.next_review is distinct from old.next_review then
    changed := array_append(changed, 'nextReview');
    prev := prev || jsonb_build_object('nextReview', old.next_review);
  end if;
  if new.not_betting_on is distinct from old.not_betting_on then
    changed := array_append(changed, 'notBettingOn');
    prev := prev || jsonb_build_object('notBettingOn', old.not_betting_on);
  end if;
  if new.swot is distinct from old.swot then
    changed := array_append(changed, 'swot');
    prev := prev || jsonb_build_object('swot', old.swot);
  end if;

  if array_length(changed, 1) is not null then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol,
            -- P8: changing a check-up that is Off track is a rewrite.
            case when old.status = 'broken' then 'rewritten' else 'edited' end,
            jsonb_build_object('fields', to_jsonb(changed), 'prev', prev,
              'status', jsonb_build_object('from', old.status, 'to', new.status),
              'reason', new.last_rewrite -> 'reason'));
  elsif new.status is distinct from old.status then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'evaluated',
            jsonb_build_object('status',
              jsonb_build_object('from', old.status, 'to', new.status)));
  elsif new.reaffirmed_at is distinct from old.reaffirmed_at then
    -- "I still agree" is a review: its answers ride the event (§7.2).
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'reaffirmed',
            coalesce(new.last_review, '{}'::jsonb));
  end if;
  return new;
end $$;

-- 5. Price rules to Alerts: one alert per check-up that had any.
insert into public.invest_strategies
  (user_id, name, description, rules, enabled, cadence, scope)
select t.user_id,
       t.symbol || ' — price alerts',
       'Moved from your ' || t.symbol || ' check-up on 2026-11-02. Price rules say how much to hold, '
         || 'not whether your reason still holds (docs/THESIS-PRINCIPLES.md).',
       (select jsonb_agg(r || '{"type":"signal","severity":"alert"}'::jsonb)
          from jsonb_array_elements(t.break_rules || t.drift_rules) r),
       true,
       'daily',
       jsonb_build_object('watchlist', false, 'symbols', jsonb_build_array(t.symbol))
from public.invest_theses t
where jsonb_array_length(t.break_rules) + jsonb_array_length(t.drift_rules) > 0;

-- The check-up keeps business triggers only; with none yet it waits as
-- Not checked yet rather than keep a verdict its old rules made.
update public.invest_theses t
set break_rules = '[]'::jsonb,
    drift_rules = '[]'::jsonb,
    status = case when jsonb_array_length(t.checks) > 0 then t.status else 'unscanned' end,
    last_evaluated_at = case when jsonb_array_length(t.checks) > 0 then t.last_evaluated_at else null end
where jsonb_array_length(t.break_rules) + jsonb_array_length(t.drift_rules) > 0;

commit;
