-- 0023_charter — the Charter, a plan that runs (docs/CHARTER.md, D33).
--
-- One row per version. The holder writes the one working draft under RLS;
-- signing, confirming a stress edit and withdrawing one are server
-- actions (invest-bot sign-charter / confirm-charter / withdraw-charter),
-- which re-run the shared lint before anything is signed. The daily check
-- writes the plan state (eval_state, eval_detail) — the server writes
-- verdicts, the UI renders them.
--
-- Signed versions are immutable: a client can't touch them at all, and
-- even the server can only move status forward (signed → superseded),
-- set the confirm time, and write the evaluation.

begin;

create table if not exists public.invest_charters (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  version integer not null default 0,
  status text not null default 'draft'
    check (status in ('draft', 'signed', 'superseded')),
  body jsonb not null default '{}'::jsonb,
  rules_pack text not null default '',
  change_reason text,
  signed_at timestamptz,
  signed_name text,
  stress_edit boolean not null default false,
  effective_at timestamptz,
  confirmed_at timestamptz,
  eval_state text
    check (eval_state is null or eval_state in
      ('draft', 'in_policy', 'drifting', 'breach', 'stale', 'stress')),
  eval_detail jsonb,
  last_evaluated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- One working draft per holder; one number per signed version.
create unique index if not exists invest_charters_one_draft
  on public.invest_charters (user_id) where status = 'draft';
create unique index if not exists invest_charters_version
  on public.invest_charters (user_id, version) where status <> 'draft';

alter table public.invest_charters enable row level security;
drop policy if exists invest_charters_self on public.invest_charters;
create policy invest_charters_self on public.invest_charters
  for select using ((select auth.uid()) = user_id and (select public.invest_has_access()));
drop policy if exists invest_charters_draft_write on public.invest_charters;
create policy invest_charters_draft_write on public.invest_charters
  for insert with check (
    (select auth.uid()) = user_id and (select public.invest_has_access()) and status = 'draft');
drop policy if exists invest_charters_draft_update on public.invest_charters;
create policy invest_charters_draft_update on public.invest_charters
  for update using ((select auth.uid()) = user_id and (select public.invest_has_access()) and status = 'draft')
  with check ((select auth.uid()) = user_id and status = 'draft');
drop policy if exists invest_charters_draft_delete on public.invest_charters;
create policy invest_charters_draft_delete on public.invest_charters
  for delete using ((select auth.uid()) = user_id and (select public.invest_has_access()) and status = 'draft');

create or replace function public.invest_charter_guard() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    if public.invest_is_client() then
      -- A client files a draft and nothing else.
      new.status := 'draft';
      new.version := 0;
      new.signed_at := null;
      new.signed_name := null;
      new.stress_edit := false;
      new.effective_at := null;
      new.confirmed_at := null;
      new.eval_state := 'draft';
      new.eval_detail := null;
      new.last_evaluated_at := null;
    end if;
    return new;
  end if;
  if old.status = 'draft' then
    if public.invest_is_client() then
      -- Drafts edit their body only; signing is the server's.
      new.status := 'draft';
      new.version := old.version;
      new.signed_at := old.signed_at;
      new.signed_name := old.signed_name;
      new.stress_edit := old.stress_edit;
      new.effective_at := old.effective_at;
      new.confirmed_at := old.confirmed_at;
      new.eval_state := old.eval_state;
      new.eval_detail := old.eval_detail;
      new.last_evaluated_at := old.last_evaluated_at;
    end if;
    return new;
  end if;
  -- A signed version is a record: its words never change.
  if new.body is distinct from old.body
     or new.version is distinct from old.version
     or new.signed_at is distinct from old.signed_at
     or new.signed_name is distinct from old.signed_name
     or new.change_reason is distinct from old.change_reason
     or new.stress_edit is distinct from old.stress_edit
     or new.effective_at is distinct from old.effective_at
     or new.rules_pack is distinct from old.rules_pack then
    raise exception 'a signed Charter version cannot be edited';
  end if;
  if old.status = 'superseded' and new.status <> 'superseded' then
    raise exception 'a superseded Charter version stays superseded';
  end if;
  if new.status = 'draft' then
    raise exception 'a signed Charter version cannot return to draft';
  end if;
  return new;
end;
$$;

drop trigger if exists invest_charters_guard on public.invest_charters;
create trigger invest_charters_guard
  before insert or update on public.invest_charters
  for each row execute function public.invest_charter_guard();

-- Signed versions are kept for good — only the account's deletion removes them.
create or replace function public.invest_charter_keep() returns trigger
language plpgsql as $$
begin
  if old.status <> 'draft' and public.invest_is_client() then
    raise exception 'a signed Charter version cannot be deleted';
  end if;
  return old;
end;
$$;

drop trigger if exists invest_charters_keep on public.invest_charters;
create trigger invest_charters_keep
  before delete on public.invest_charters
  for each row execute function public.invest_charter_keep();

create index if not exists invest_charters_user
  on public.invest_charters (user_id, version desc);

commit;
