-- 0019_business_checks — deal-breakers and early warnings the holder
-- answers (docs/EXPERIENCE.md D15, docs/BUSINESS-CHECKS.md step 1).
--
-- A business check is a yes-or-no question in the holder's words, kept on
-- the check-up beside its number rules. Answers live in their own
-- append-only table: the server writes them (invest-bot answer-check) and
-- re-evaluates the check-up, so the verdict stays server-written. Each
-- answer lands in the check-up's history; a changed question is an
-- 'edited' event like any rule change.

begin;

alter table public.invest_theses
  add column if not exists checks jsonb not null default '[]'::jsonb;

create table if not exists public.invest_check_answers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  thesis_id uuid not null references public.invest_theses (id) on delete cascade,
  check_id text not null,
  answer text not null check (answer in ('yes', 'no', 'unsure')),
  created_at timestamptz not null default now()
);

create index if not exists invest_check_answers_thesis
  on public.invest_check_answers (thesis_id, check_id, created_at desc);
create index if not exists invest_check_answers_user
  on public.invest_check_answers (user_id, created_at desc);

alter table public.invest_check_answers enable row level security;
drop policy if exists invest_check_answers_self on public.invest_check_answers;
create policy invest_check_answers_self on public.invest_check_answers
  for select using (auth.uid() = user_id and public.invest_has_access());
-- No write policies: answers go through the server, which re-evaluates.

-- History: a new event kind for answers.
alter table public.invest_thesis_events
  drop constraint if exists invest_thesis_events_kind_check;
alter table public.invest_thesis_events
  add constraint invest_thesis_events_kind_check
  check (kind in ('filed','edited','reaffirmed','evaluated','deleted','answered'));

create or replace function public.invest_check_answer_audit()
returns trigger
language plpgsql security definer set search_path = public as $$
declare
  t public.invest_theses%rowtype;
  q jsonb;
begin
  select * into t from public.invest_theses where id = new.thesis_id;
  if not found then return new; end if;
  select c into q from jsonb_array_elements(t.checks) c
   where c ->> 'id' = new.check_id limit 1;
  insert into public.invest_thesis_events
    (user_id, thesis_id, asset_class, symbol, kind, detail)
  values (new.user_id, new.thesis_id, t.asset_class, t.symbol, 'answered',
          jsonb_build_object('checkId', new.check_id, 'answer', new.answer,
                             'question', q -> 'question'));
  return new;
end $$;

drop trigger if exists invest_check_answers_audit on public.invest_check_answers;
create trigger invest_check_answers_audit
  after insert on public.invest_check_answers
  for each row execute function public.invest_check_answer_audit();

-- The thesis audit learns the checks column (0009's function, plus one
-- field). Everything else is unchanged.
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
                               'driftRules', old.drift_rules,
                               'checks', old.checks));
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

commit;
