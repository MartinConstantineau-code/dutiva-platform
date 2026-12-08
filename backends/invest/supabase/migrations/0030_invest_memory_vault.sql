-- 0030 — the member memory vault (dutiva-platform
-- docs/specs/memory-record.md; the reviewed draft
-- docs/specs/memory/invest.sql, sections 1-4). The native app's core
-- syncs memories through this table and its functions; without them
-- every memory call answers 404, which the core reads as
-- "vault absent" — never a refusal, but nothing syncs either.
--
-- 1. invest_memory_items, its invariants, RLS and grants
-- 2. confirm / set_consent / revoke_all / changes / housekeeping
--    functions, the context view
-- 3. Backfill from invest_memories (ids kept)
-- 4. Mirror triggers while the web app still writes invest_memories
--
-- Not here: archiving or dropping invest_memories (it deletes live
-- data; the draft's cutover section), scheduling
-- invest_memory_housekeeping() (a founder action), and the
-- delete-account table list in invest-bot (a companion change in the
-- same MR). The web's chat still reads invest_memories; a memory kept
-- on the native app reaches Tally's context once it reads
-- invest_memory_items.

begin;

-- ---------- 1. the table -----------------------------------------------------

create table if not exists public.invest_memory_items (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  domain text not null default 'invest' check (domain = 'invest'),
  kind text check (kind in ('fact', 'preference', 'goal', 'plan', 'philosophy', 'pattern', 'event')),
  subject_kind text check (subject_kind in ('symbol', 'account', 'goal')),
  subject_ref text,
  text text check (char_length(btrim(text)) between 1 and 4000),
  source text not null check (source in ('member_entered', 'model_proposed', 'imported')),
  provenance jsonb not null default '[]'::jsonb check (jsonb_typeof(provenance) = 'array'),
  -- Device-only memories never reach the server (invariant 9).
  scope text not null default 'synced' check (scope = 'synced'),
  assistant_consent_at timestamptz,
  confirmed_at timestamptz,
  review_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,

  -- 1: a live memory has text and a kind; a tombstone has neither.
  constraint invest_memory_live_has_text check ((deleted_at is null) = (text is not null)),
  constraint invest_memory_live_has_kind check (deleted_at is not null or kind is not null),
  -- 2: what the member wrote is confirmed by writing it.
  constraint invest_memory_entered_is_confirmed
    check (deleted_at is not null or source <> 'member_entered' or confirmed_at is not null),
  -- 3: only the model's and imports' memories can be drafts.
  constraint invest_memory_drafts_from_model
    check (deleted_at is not null or confirmed_at is not null or source in ('model_proposed', 'imported')),
  -- 4: the assistant never reads a draft.
  constraint invest_memory_no_consent_on_draft check (confirmed_at is not null or assistant_consent_at is null),
  constraint invest_memory_subject_pair check ((subject_kind is null) = (subject_ref is null))
);

comment on table public.invest_memory_items is
  'Member memories (spec: dutiva-platform docs/specs/memory-record.md). Confirmed rows with assistant_consent_at set ride Tally''s context; deleted_at marks a content-free tombstone.';

-- The pull cursor: (updated_at, id).
create index if not exists invest_memory_items_changes_idx
  on public.invest_memory_items (user_id, updated_at, id);
-- The context query.
create index if not exists invest_memory_items_context_idx
  on public.invest_memory_items (user_id, updated_at desc)
  where deleted_at is null and confirmed_at is not null and assistant_consent_at is not null;

alter table public.invest_memory_items enable row level security;

-- Tombstones are readable too: that is how a delete reaches other devices.
create policy invest_memory_items_self on public.invest_memory_items
  for select to authenticated
  using (user_id = (select auth.uid()) and public.invest_has_access());
create policy invest_memory_items_insert_own on public.invest_memory_items
  for insert to authenticated
  with check (user_id = (select auth.uid()) and public.invest_has_access());
create policy invest_memory_items_update_own on public.invest_memory_items
  for update to authenticated
  using (user_id = (select auth.uid()) and public.invest_has_access())
  with check (user_id = (select auth.uid()) and public.invest_has_access());
-- No delete policy: a delete is an update that sets deleted_at (invariant 7).

-- Invariant 11: consent and confirmation never change through a plain update.
revoke update on public.invest_memory_items from authenticated, anon;
grant update (kind, subject_kind, subject_ref, text, review_at, expires_at, deleted_at)
  on public.invest_memory_items to authenticated;
revoke all on public.invest_memory_items from anon;

-- Trusted callers: anyone who is not a PostgREST client role — edge
-- functions (service role) and sessions with no JWT at all (migrations
-- run by the owner).
create or replace function public.invest_memory_trusted() returns boolean
language sql stable set search_path = public
as $$ select auth.role() is distinct from 'anon'
        and auth.role() is distinct from 'authenticated' $$;

create or replace function public.invest_memory_items_before_insert() returns trigger
language plpgsql set search_path = public
as $$
begin
  -- 8: a client never creates an unconfirmed draft.
  if not public.invest_memory_trusted() then
    if new.confirmed_at is null and new.deleted_at is null then
      if new.source = 'member_entered' then
        new.confirmed_at := now();
      else
        raise exception 'memory_draft_server_only' using errcode = 'P0001';
      end if;
    end if;
    -- 10: the server's clock, not the client's.
    new.updated_at := now();
    new.created_at := least(coalesce(new.created_at, now()), now());
    -- Plans and goals go stale: asked about 90 days after confirmation
    -- unless the member set a date (spec, answered question 3). Backfilled
    -- rows (trusted) keep what they had.
    if new.deleted_at is null and new.confirmed_at is not null and new.review_at is null
       and new.kind in ('plan', 'goal') then
      new.review_at := new.confirmed_at + interval '90 days';
    end if;
  end if;
  if new.deleted_at is not null then
    new.text := null; new.kind := null; new.subject_kind := null; new.subject_ref := null;
    new.provenance := '[]'::jsonb; new.assistant_consent_at := null; new.confirmed_at := null;
    new.review_at := null; new.expires_at := null;
  end if;
  return new;
end $$;

create or replace function public.invest_memory_items_before_update() returns trigger
language plpgsql set search_path = public
as $$
begin
  -- 7: a tombstone is final.
  if old.deleted_at is not null then
    raise exception 'memory_deleted' using errcode = 'P0001';
  end if;
  -- 5: the author and owner never change.
  if new.id is distinct from old.id or new.user_id is distinct from old.user_id
     or new.domain is distinct from old.domain or new.source is distinct from old.source
     or new.created_at is distinct from old.created_at then
    raise exception 'memory_fixed_field' using errcode = 'P0001';
  end if;
  -- 6: confirmation is one way.
  if old.confirmed_at is not null and new.confirmed_at is distinct from old.confirmed_at
     and new.deleted_at is null then
    raise exception 'memory_confirmed' using errcode = 'P0001';
  end if;
  if new.deleted_at is not null then
    -- "Tombstoned, then purged": the content goes at once.
    new.deleted_at := least(new.deleted_at, now());
    new.text := null; new.kind := null; new.subject_kind := null; new.subject_ref := null;
    new.provenance := '[]'::jsonb; new.assistant_consent_at := null; new.confirmed_at := null;
    new.review_at := null; new.expires_at := null;
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger invest_memory_items_before_insert before insert on public.invest_memory_items
  for each row execute function public.invest_memory_items_before_insert();
create trigger invest_memory_items_before_update before update on public.invest_memory_items
  for each row execute function public.invest_memory_items_before_update();

-- ---------- 2. functions and the context view --------------------------------

-- Confirm a draft: one way, and consent with it (spec section 4).
create or replace function public.invest_memory_confirm(memory_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.invest_memory_items
     set confirmed_at = coalesce(confirmed_at, now()),
         assistant_consent_at = coalesce(assistant_consent_at, now()),
         review_at = coalesce(review_at,
           case when confirmed_at is null and kind in ('plan', 'goal') then now() + interval '90 days' end)
   where id = memory_id and user_id = auth.uid() and deleted_at is null;
  if not found then raise exception 'memory_not_found' using errcode = 'P0001'; end if;
end $$;

-- Let the assistant read a memory, or stop it. Only for confirmed memories.
create or replace function public.invest_memory_set_consent(memory_id uuid, allow boolean) returns void
language plpgsql security definer set search_path = public
as $$
begin
  update public.invest_memory_items
     set assistant_consent_at = case when allow then coalesce(assistant_consent_at, now()) end
   where id = memory_id and user_id = auth.uid() and deleted_at is null
     and (not allow or confirmed_at is not null);
  if not found then raise exception 'memory_not_found' using errcode = 'P0001'; end if;
end $$;

-- Withdraw consent from every memory at once ("revoke all").
create or replace function public.invest_memory_revoke_all() returns void
language sql security definer set search_path = public
as $$
  update public.invest_memory_items set assistant_consent_at = null
   where user_id = auth.uid() and deleted_at is null and assistant_consent_at is not null;
$$;

-- The pull: changes after the cursor, tombstones included, in a stable order.
create or replace function public.invest_memory_changes(
  since_at timestamptz default '-infinity', since_id uuid default '00000000-0000-0000-0000-000000000000',
  page int default 500
) returns setof public.invest_memory_items
language sql stable security invoker set search_path = public
as $$
  select * from public.invest_memory_items
   where user_id = auth.uid() and (updated_at, id) > (since_at, since_id)
   order by updated_at, id
   limit least(greatest(page, 1), 500);
$$;

-- What Tally may read (spec section 5). security_invoker keeps RLS in force.
create or replace view public.invest_memory_context with (security_invoker = true) as
  select id, user_id, kind, subject_kind, subject_ref, text, updated_at
    from public.invest_memory_items
   where deleted_at is null
     and confirmed_at is not null
     and assistant_consent_at is not null
     and (expires_at is null or expires_at > now())
     and (review_at is null or review_at > now());

-- Daily: lapsed memories and stale drafts become tombstones. Schedule with
-- pg_cron or the existing nightly job; run as the owner.
create or replace function public.invest_memory_housekeeping() returns void
language sql security definer set search_path = public
as $$
  update public.invest_memory_items set deleted_at = now()
   where deleted_at is null
     and ((expires_at is not null and expires_at <= now())
       or (confirmed_at is null and created_at < now() - interval '30 days'));
$$;

revoke all on function public.invest_memory_housekeeping() from public, anon, authenticated;
-- invest_memory_trusted() stays executable by authenticated: the insert
-- trigger calls it as the member. It only reports the caller's role.
grant execute on function public.invest_memory_confirm(uuid) to authenticated;
grant execute on function public.invest_memory_set_consent(uuid, boolean) to authenticated;
grant execute on function public.invest_memory_revoke_all() to authenticated;
grant execute on function public.invest_memory_changes(timestamptz, uuid, int) to authenticated;
grant select on public.invest_memory_context to authenticated;

-- ---------- 3. backfill (spec section 7) -------------------------------------
-- Every invest_memories row was accepted by the holder, and every one
-- rides chat turns today: confirmed and consented as of when it was
-- written.

insert into public.invest_memory_items
  (id, user_id, domain, kind, subject_kind, subject_ref, text, source, provenance,
   scope, assistant_consent_at, confirmed_at, created_at, updated_at)
select m.id, m.user_id, 'invest', m.kind,
       case when m.symbol is not null and btrim(m.symbol) <> '' then 'symbol' end,
       case when m.symbol is not null and btrim(m.symbol) <> '' then upper(btrim(m.symbol)) end,
       left(btrim(m.text), 4000),
       case m.source when 'manual' then 'member_entered' else 'model_proposed' end,
       '[]'::jsonb, 'synced', m.created_at, m.created_at, m.created_at, m.created_at
  from public.invest_memories m
 where btrim(m.text) <> ''
on conflict (id) do nothing;

-- ---------- 4. mirror while the web app writes the old table ------------------
-- Drop these two triggers once the web app and Tally read and write
-- invest_memory_items; then archive and drop invest_memories.

create or replace function public.invest_memories_mirror_insert() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if btrim(new.text) = '' then return new; end if;
  insert into public.invest_memory_items
    (id, user_id, domain, kind, subject_kind, subject_ref, text, source, provenance,
     scope, assistant_consent_at, confirmed_at, created_at, updated_at)
  values (new.id, new.user_id, 'invest', new.kind,
          case when new.symbol is not null and btrim(new.symbol) <> '' then 'symbol' end,
          case when new.symbol is not null and btrim(new.symbol) <> '' then upper(btrim(new.symbol)) end,
          left(btrim(new.text), 4000),
          case new.source when 'manual' then 'member_entered' else 'model_proposed' end,
          '[]'::jsonb, 'synced', new.created_at, new.created_at, new.created_at, now())
  on conflict (id) do nothing;
  return new;
end $$;

create or replace function public.invest_memories_mirror_delete() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  update public.invest_memory_items set deleted_at = now()
   where id = old.id and deleted_at is null;
  return old;
end $$;

create trigger invest_memories_mirror_insert after insert on public.invest_memories
  for each row execute function public.invest_memories_mirror_insert();
create trigger invest_memories_mirror_delete after delete on public.invest_memories
  for each row execute function public.invest_memories_mirror_delete();

commit;
