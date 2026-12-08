-- Thesis audit trail — an append-only event log beside the filed artifact.
-- Written by a row trigger so every writer is captured with no call-site
-- wiring: manual edits, proposal accepts through the edge, sweep verdicts,
-- and deletes all land in the same log. thesis_id stays a plain uuid —
-- history must outlive the row it describes.

begin;

create table if not exists public.invest_thesis_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  thesis_id uuid not null,
  asset_class text not null,
  symbol text not null,
  kind text not null check (kind in ('filed','edited','reaffirmed','evaluated','deleted')),
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists invest_thesis_events_thesis
  on public.invest_thesis_events (thesis_id, created_at desc);
create index if not exists invest_thesis_events_user
  on public.invest_thesis_events (user_id, created_at desc);

alter table public.invest_thesis_events enable row level security;
drop policy if exists invest_thesis_events_self on public.invest_thesis_events;
create policy invest_thesis_events_self on public.invest_thesis_events
  for select using (auth.uid() = user_id);
-- No write policies: the trigger inserts security-definer, so the log
-- stays append-only — no client path can rewrite or erase history.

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
            jsonb_build_object('intent', new.intent, 'thesis', new.thesis));
    return new;
  elsif tg_op = 'DELETE' then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (old.user_id, old.id, old.asset_class, old.symbol, 'deleted',
            jsonb_build_object('thesis', old.thesis, 'intent', old.intent,
                               'breakRules', old.break_rules,
                               'driftRules', old.drift_rules));
    return old;
  end if;

  -- UPDATE: name what moved and keep the prior values. An artifact-field
  -- move is 'edited' even when status rides along (a rule change that
  -- resets to unscanned is one event, not two).
  if new.thesis is distinct from old.thesis then
    changed := array_append(changed, 'thesis');
    prev := prev || jsonb_build_object('thesis', old.thesis);
  end if;
  if new.intent is distinct from old.intent then
    changed := array_append(changed, 'intent');
    prev := prev || jsonb_build_object('intent', old.intent);
  end if;
  if new.break_rules is distinct from old.break_rules then
    changed := array_append(changed, 'breakRules');
    prev := prev || jsonb_build_object('breakRules', old.break_rules);
  end if;
  if new.drift_rules is distinct from old.drift_rules then
    changed := array_append(changed, 'driftRules');
    prev := prev || jsonb_build_object('driftRules', old.drift_rules);
  end if;
  if new.swot is distinct from old.swot then
    changed := array_append(changed, 'swot');
    prev := prev || jsonb_build_object('swot', old.swot);
  end if;

  if array_length(changed, 1) is not null then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'edited',
            jsonb_build_object('fields', to_jsonb(changed), 'prev', prev,
              'status', jsonb_build_object('from', old.status, 'to', new.status)));
  elsif new.status is distinct from old.status then
    -- Sweep verdicts: transitions are the story — a re-observation that
    -- keeps the same status is noise, so eval_detail and
    -- last_evaluated_at moves alone log nothing.
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'evaluated',
            jsonb_build_object('status',
              jsonb_build_object('from', old.status, 'to', new.status)));
  elsif new.reaffirmed_at is distinct from old.reaffirmed_at then
    insert into public.invest_thesis_events
      (user_id, thesis_id, asset_class, symbol, kind, detail)
    values (new.user_id, new.id, new.asset_class, new.symbol, 'reaffirmed', '{}'::jsonb);
  end if;
  return new;
end $$;

drop trigger if exists invest_theses_audit on public.invest_theses;
create trigger invest_theses_audit
  after insert or update or delete on public.invest_theses
  for each row execute function public.invest_thesis_audit();

-- Backfill: rows that predate the trigger get their filed event at the
-- original created_at, so history starts at the true filing, not now.
insert into public.invest_thesis_events
  (user_id, thesis_id, asset_class, symbol, kind, detail, created_at)
select user_id, id, asset_class, symbol, 'filed',
       jsonb_build_object('intent', intent, 'thesis', thesis),
       created_at
from public.invest_theses t
where not exists (
  select 1 from public.invest_thesis_events e
  where e.thesis_id = t.id and e.kind = 'filed'
);

commit;
