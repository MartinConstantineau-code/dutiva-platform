-- portal memory consent v2 — versioned memory consent and creation (ADR-0002 and the
-- round-12/13 contract candidates, reviewed for production). Positive
-- authorization now moves only through operation-identified, epoch- and
-- revision-checked RPCs. Legacy unversioned positive paths fail closed;
-- legacy withdrawals remain available because they can only reduce access.
--
-- Also adds a monotonically ordered change sequence for version-aware pull.
-- The legacy (updated_at,id) feed remains for old readers during cutover.

begin;

-- pgcrypto supplies the per-account keyed receipt digest. Supabase keeps
-- extensions in the extensions schema; move an existing installation there
-- rather than depending on whichever schema happened to hold it.
create schema if not exists extensions;
do $$
declare
  v_ext_schema text;
begin
  select n.nspname into v_ext_schema
    from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace
   where e.extname = 'pgcrypto';
  if v_ext_schema is null then
    execute 'create extension pgcrypto with schema extensions';
  elsif v_ext_schema <> 'extensions' then
    execute 'alter extension pgcrypto set schema extensions';
  end if;
end $$;

alter table public.portal_memory_items
  add column consent_revision bigint not null default 0 check (consent_revision >= 0);

create sequence public.portal_memory_items_change_seq;
alter table public.portal_memory_items
  add column change_seq bigint;

-- PostgreSQL rewrites a table for a volatile ADD COLUMN default such as
-- nextval(). Add the column first, backfill existing rows as rows, then make
-- the sequence the default. This keeps the production cutover from rewriting
-- the whole memory table in one AccessExclusive operation; large-table timing
-- still belongs in the deployment runbook because the backfill updates rows.
update public.portal_memory_items
   set change_seq = nextval('public.portal_memory_items_change_seq')
 where change_seq is null;
alter table public.portal_memory_items
  alter column change_seq set default nextval('public.portal_memory_items_change_seq'),
  alter column change_seq set not null;
alter sequence public.portal_memory_items_change_seq
  owned by public.portal_memory_items.change_seq;
create index portal_memory_items_change_seq_idx
  on public.portal_memory_items (user_id, change_seq);

create table public.portal_memory_consent_epoch (
  user_id uuid primary key references auth.users(id) on delete cascade,
  epoch bigint not null default 0 check (epoch >= 0),
  receipt_salt bytea not null default extensions.gen_random_bytes(32)
);

create table public.portal_memory_consent_receipts (
  user_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  -- The operation's action, memory id, versions, explicit intent and a
  -- keyed digest for creates. Raw memory text is never copied here.
  request jsonb not null,
  result text not null check (result in ('ok','already_confirmed','stale','denied','not_found')),
  recorded_at timestamptz not null default clock_timestamp(),
  primary key(user_id, operation_id)
);

alter table public.portal_memory_consent_epoch enable row level security;
alter table public.portal_memory_consent_receipts enable row level security;
revoke all on public.portal_memory_consent_epoch, public.portal_memory_consent_receipts
  from public, anon, authenticated, service_role;

-- Version-aware pull: one monotonically increasing sequence per mutation.
-- Unlike wall-clock updated_at, sequence order cannot be inverted by two
-- transactions that wrote before committing.
create function public.portal_memory_v2_changes(
  since_seq bigint default 0,
  page int default 500
) returns setof public.portal_memory_items
language sql stable security invoker set search_path = pg_catalog, public
as $$
  select * from public.portal_memory_items
   where user_id = auth.uid() and change_seq > greatest(coalesce(since_seq, 0), 0)
   order by change_seq
   limit least(greatest(page, 1), 500);
$$;

-- A consistent account/row snapshot. The account lock is taken here in the
-- same order as every writer (account, then row), so a state read used for
-- a following operation cannot interleave halfway through one.
create function public.portal_memory_v2_state(p_memory_id uuid)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_row public.portal_memory_items%rowtype;
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch from public.portal_memory_consent_epoch
    where user_id = v_owner for update;
  if p_memory_id is not null then
    select * into v_row from public.portal_memory_items
      where user_id = v_owner and id = p_memory_id for update;
  end if;
  return jsonb_build_object('epoch', v_epoch::text,
    'state', case when v_row.id is not null then jsonb_build_object(
      'epoch', v_epoch::text,
      'revision', v_row.consent_revision::text,
      'confirmed', v_row.confirmed_at is not null,
      'consent', v_row.assistant_consent_at is not null,
      'deleted', v_row.deleted_at is not null,
      'change_seq', v_row.change_seq::text) else null end);
end $$;

-- Existing-row consent operations and deletion. Positive operations carry
-- the caller's last acknowledged account epoch and row revision; a stale
-- one is recorded and refused without touching authorization. Withdrawal
-- and deletion are deliberately unconditional: they can only reduce access.
create function public.portal_memory_v2_apply(
  p_operation_id uuid, p_action text, p_memory_id uuid,
  p_expected_epoch bigint, p_expected_revision bigint, p_allow boolean
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_row public.portal_memory_items%rowtype;
  v_old public.portal_memory_consent_receipts%rowtype;
  v_request jsonb;
  v_result text;
  v_snapshot jsonb;
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_operation_id is null or p_action is null
    or p_action not in ('confirm','grant','withdraw','revoke_all','delete')
    or ((p_memory_id is null) <> (p_action = 'revoke_all'))
    or ((p_allow is not null) <> (p_action = 'confirm'))
    or (p_action in ('confirm','grant') and
        (p_expected_epoch is null or p_expected_epoch < 0
         or p_expected_revision is null or p_expected_revision < 0))
    or (p_action in ('withdraw','revoke_all','delete') and
        (p_expected_epoch is not null or p_expected_revision is not null))
  then raise exception 'invalid_consent_operation' using errcode = '22023'; end if;

  v_request := jsonb_build_array(p_action, p_memory_id, p_expected_epoch,
    p_expected_revision, p_allow);
  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch from public.portal_memory_consent_epoch
    where user_id = v_owner for update;
  -- The row triggers otherwise refuse positive authorization from a client
  -- role. This transaction-local mark is set only inside the versioned RPC;
  -- direct client INSERT privilege is revoked independently.
  perform set_config('app.memory_consent_v2', '1', true);

  select * into v_old from public.portal_memory_consent_receipts
    where user_id = v_owner and operation_id = p_operation_id;
  if found then
    v_result := case when v_old.request = v_request then v_old.result else 'key_conflict' end;
  elsif p_action = 'revoke_all' then
    update public.portal_memory_consent_epoch set epoch = epoch + 1
      where user_id = v_owner;
    update public.portal_memory_items
      set assistant_consent_at = null, consent_revision = consent_revision + 1
      where user_id = v_owner and deleted_at is null;
    v_result := 'ok';
  else
    select * into v_row from public.portal_memory_items
      where user_id = v_owner and id = p_memory_id for update;
    if not found then
      v_result := 'not_found';
    elsif p_action = 'delete' then
      if v_row.deleted_at is null then
        update public.portal_memory_items
          set deleted_at = clock_timestamp(), consent_revision = consent_revision + 1
          where user_id = v_owner and id = p_memory_id;
      end if;
      -- Retrying deletion of an existing tombstone is success: the privacy
      -- outcome the caller asked for already holds.
      v_result := 'ok';
    elsif v_row.deleted_at is not null then
      v_result := 'not_found';
    elsif p_action = 'withdraw' then
      -- A distinct withdrawal invalidates previously observed row versions
      -- even when consent was already absent.
      update public.portal_memory_items
        set assistant_consent_at = null, consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    elsif p_expected_epoch <> v_epoch or p_expected_revision <> v_row.consent_revision then
      v_result := 'stale';
    elsif p_action = 'confirm' then
      -- Confirmation is one-way, but when the row was confirmed elsewhere
      -- this version-checked operation may still carry the member's explicit
      -- consent choice. Exact replay cannot restore access because the
      -- receipt above returns before any mutation.
      update public.portal_memory_items set
        confirmed_at = coalesce(confirmed_at, clock_timestamp()),
        assistant_consent_at = case when p_allow
          then coalesce(assistant_consent_at, clock_timestamp()) end,
        review_at = coalesce(review_at, case when confirmed_at is null and kind in ('plan','goal')
          then clock_timestamp() + interval '90 days' end),
        consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    elsif p_action = 'grant' and v_row.confirmed_at is not null then
      update public.portal_memory_items set
        assistant_consent_at = coalesce(assistant_consent_at, clock_timestamp()),
        consent_revision = consent_revision + 1
        where user_id = v_owner and id = p_memory_id;
      v_result := 'ok';
    else
      v_result := 'denied';
    end if;
  end if;

  -- An identical retry returns the historical outcome without mutating
  -- authorization; an altered payload under the same operation id is a
  -- conflict and is never written as a second receipt.
  if v_old.operation_id is null then
    insert into public.portal_memory_consent_receipts(user_id, operation_id, request, result)
      values (v_owner, p_operation_id, v_request, v_result);
  end if;
  v_snapshot := public.portal_memory_v2_state(p_memory_id);
  return jsonb_build_object('operation_id', p_operation_id, 'memory_id', p_memory_id,
    'result', v_result, 'epoch', v_snapshot->'epoch', 'state', v_snapshot->'state');
end $$;

-- Versioned creation. The server derives owner, product, scope and all
-- authorization timestamps. The receipt carries a keyed digest of the
-- canonical field object rather than memory text.
create function public.portal_memory_v2_create(
  p_operation_id uuid, p_memory_id uuid, p_expected_epoch bigint,
  p_allow boolean, p_fields jsonb
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_salt bytea;
  v_request jsonb;
  v_prior public.portal_memory_consent_receipts%rowtype;
  v_result text;
  v_snapshot jsonb;
  v_review timestamptz;
  v_expiry timestamptz;
  v_at timestamptz := clock_timestamp();
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_operation_id is null or p_memory_id is null or p_expected_epoch is null
    or p_expected_epoch < 0 or p_allow is null
    or jsonb_typeof(p_fields) is distinct from 'object'
  then raise exception 'invalid_create' using errcode = '22023'; end if;

  if exists (select 1 from jsonb_object_keys(p_fields) as k(key)
    where k.key not in ('kind','text','source','subject_kind','subject_ref','review_at','expires_at','provenance'))
    or jsonb_typeof(p_fields->'text') is distinct from 'string'
    or char_length(btrim(p_fields->>'text')) not between 1 and 4000
    or jsonb_typeof(p_fields->'kind') is distinct from 'string'
    or p_fields->>'kind' not in ('fact','preference','goal','plan','philosophy','pattern','event')
    or jsonb_typeof(p_fields->'source') is distinct from 'string'
    or p_fields->>'source' not in ('member_entered','model_proposed','imported')
    or exists (select 1 from jsonb_each(p_fields) as f(key,value)
      where f.key in ('subject_kind','subject_ref','review_at','expires_at')
        and jsonb_typeof(f.value) not in ('string','null'))
    or ((p_fields->>'subject_kind' is null) <> (p_fields->>'subject_ref' is null))
    or (p_fields->>'subject_kind' is not null and p_fields->>'subject_kind' not in ('habit','guide_section','goal'))
    or (p_fields->>'subject_ref' is not null and char_length(btrim(p_fields->>'subject_ref')) not between 1 and 400)
    or (p_fields ? 'provenance' and jsonb_typeof(p_fields->'provenance') is distinct from 'array')
  then raise exception 'invalid_create_fields' using errcode = '22023'; end if;

  v_review := (p_fields->>'review_at')::timestamptz;
  v_expiry := (p_fields->>'expires_at')::timestamptz;
  if (v_review is not null and not isfinite(v_review))
    or (v_expiry is not null and not isfinite(v_expiry))
  then raise exception 'invalid_create_dates' using errcode = '22023'; end if;

  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch, receipt_salt into strict v_epoch, v_salt
    from public.portal_memory_consent_epoch where user_id = v_owner for update;
  perform set_config('app.memory_consent_v2', '1', true);

  v_request := jsonb_build_array('create-v2', p_memory_id, p_expected_epoch, p_allow,
    encode(extensions.hmac(convert_to(p_fields::text, 'UTF8'), v_salt, 'sha256'), 'hex'));

  select * into v_prior from public.portal_memory_consent_receipts
    where user_id = v_owner and operation_id = p_operation_id;
  if found then
    v_result := case when v_prior.request = v_request then v_prior.result else 'key_conflict' end;
  elsif p_expected_epoch <> v_epoch then
    -- The client keeps the content for explicit reconciliation; a stale
    -- positive create is never refreshed and resent automatically.
    v_result := 'stale';
  elsif (p_fields->>'source' = 'imported' and p_allow)
    or (p_fields->>'kind' = 'pattern' and p_fields->>'source' = 'model_proposed')
  then
    v_result := 'denied';
  else
    insert into public.portal_memory_items (
      id,user_id,domain,kind,subject_kind,subject_ref,text,source,provenance,scope,
      confirmed_at,assistant_consent_at,review_at,expires_at,created_at,updated_at,consent_revision)
    values (p_memory_id,v_owner,'wellness',p_fields->>'kind',p_fields->>'subject_kind',
      p_fields->>'subject_ref',btrim(p_fields->>'text'),p_fields->>'source',
      coalesce(p_fields->'provenance','[]'::jsonb),'synced',
      v_at,case when p_allow then v_at end,
      coalesce(v_review,case when p_fields->>'kind' in ('plan','goal') then v_at + interval '90 days' end),
      v_expiry,v_at,v_at,0)
    on conflict (id) do nothing;
    v_result := case when found then 'ok' else 'denied' end;
  end if;

  if v_prior.operation_id is null then
    insert into public.portal_memory_consent_receipts(user_id,operation_id,request,result)
      values(v_owner,p_operation_id,v_request,v_result);
  end if;
  v_snapshot := public.portal_memory_v2_state(p_memory_id);
  return jsonb_build_object('operation_id',p_operation_id,'memory_id',p_memory_id,
    'result',v_result,'epoch',v_snapshot->'epoch','state',v_snapshot->'state');
end $$;

-- Legacy paths. A positive unversioned operation is no longer representable.
-- Negative operations stay available to old clients because they cannot
-- enlarge access; they advance the same versions the v2 protocol checks.
create or replace function public.portal_memory_confirm(memory_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
begin
  raise exception 'memory_consent_version_required' using errcode = 'P0001';
end $$;

create or replace function public.portal_memory_set_consent(memory_id uuid, allow boolean) returns void
language plpgsql security definer set search_path = public
as $$
begin
  if allow is null then
    raise exception 'invalid_consent_operation' using errcode = '22023';
  end if;
  if allow then
    raise exception 'memory_consent_version_required' using errcode = 'P0001';
  end if;
  update public.portal_memory_items
     set assistant_consent_at = null,
         consent_revision = consent_revision + 1
   where id = memory_id and user_id = auth.uid() and deleted_at is null;
  if not found then raise exception 'memory_not_found' using errcode = 'P0001'; end if;
end $$;

create or replace function public.portal_memory_revoke_all() returns void
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.portal_memory_consent_epoch(user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  update public.portal_memory_consent_epoch set epoch = epoch + 1
   where user_id = auth.uid();
  update public.portal_memory_items
     set assistant_consent_at = null,
         consent_revision = consent_revision + 1
   where user_id = auth.uid() and deleted_at is null;
end $$;

-- Direct table insertion is retired for client roles. Ordinary content
-- patches and tombstoning remain column-limited updates during cutover;
-- consent and confirmation columns are not in those grants.
revoke insert, delete on public.portal_memory_items from public, anon, authenticated;

-- The legacy web mirror remains useful while the old table exists, but it
-- can no longer manufacture assistant consent. Rows it mirrors are confirmed
-- by the member-facing legacy act that wrote them, with consent off until a
-- versioned explicit grant.
create or replace function public.portal_mira_memories_mirror() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.portal_memory_items
      (id, user_id, domain, kind, text, source, provenance, scope,
       assistant_consent_at, confirmed_at, created_at, updated_at)
    values (new.id, new.user_id, 'wellness',
            case when new.kind = 'pattern' and new.source <> 'member' then 'fact'
                 when new.kind in ('fact', 'preference', 'goal', 'plan', 'philosophy', 'pattern', 'event')
                 then new.kind else 'fact' end,
            left(btrim(new.content), 4000),
            case new.source when 'member' then 'member_entered' else 'model_proposed' end,
            '[]'::jsonb, 'synced', null, new.created_at, new.created_at, clock_timestamp())
    on conflict (id) do nothing;
    return new;
  elsif tg_op = 'UPDATE' then
    if new.forgotten_at is not null and old.forgotten_at is null then
      update public.portal_memory_items set deleted_at = new.forgotten_at
       where id = new.id and deleted_at is null;
    elsif new.forgotten_at is null and new.content is distinct from old.content then
      update public.portal_memory_items set text = left(btrim(new.content), 4000)
       where id = new.id and deleted_at is null;
    end if;
    return new;
  else -- DELETE
    update public.portal_memory_items set deleted_at = clock_timestamp()
     where id = old.id and deleted_at is null;
    return old;
  end if;
end $$;

-- The versioned RPC marks its own transaction before writing. Trusted
-- non-client sessions keep their existing migration/service-role meaning.
create or replace function public.portal_memory_trusted() returns boolean
language sql stable set search_path = public
as $$ select (auth.role() is distinct from 'anon'
        and auth.role() is distinct from 'authenticated')
        or current_setting('app.memory_consent_v2', true) = '1' $$;

-- Belt and suspenders for any direct client INSERT privilege accidentally
-- restored later: a non-trusted caller can never write positive consent as
-- a table field. The v2 RPC is the only positive path.
create or replace function public.portal_memory_items_before_insert() returns trigger
language plpgsql set search_path = public
as $$
begin
  if not public.portal_memory_trusted() then
    if new.assistant_consent_at is not null then
      raise exception 'memory_consent_version_required' using errcode = 'P0001';
    end if;
    if new.confirmed_at is null and new.deleted_at is null then
      if new.source = 'member_entered' then
        new.confirmed_at := now();
      else
        raise exception 'memory_draft_server_only' using errcode = 'P0001';
      end if;
    end if;
    new.updated_at := clock_timestamp();
    new.created_at := least(coalesce(new.created_at, clock_timestamp()), clock_timestamp());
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

create or replace function public.portal_memory_items_before_update() returns trigger
language plpgsql set search_path = public
as $$
begin
  if old.deleted_at is not null then
    raise exception 'memory_deleted' using errcode = 'P0001';
  end if;
  if new.id is distinct from old.id or new.user_id is distinct from old.user_id
     or new.domain is distinct from old.domain or new.source is distinct from old.source
     or new.created_at is distinct from old.created_at then
    raise exception 'memory_fixed_field' using errcode = 'P0001';
  end if;
  if old.confirmed_at is not null and new.confirmed_at is distinct from old.confirmed_at
     and new.deleted_at is null then
    raise exception 'memory_confirmed' using errcode = 'P0001';
  end if;
  if new.deleted_at is not null then
    new.deleted_at := least(new.deleted_at, clock_timestamp());
    new.text := null; new.kind := null; new.subject_kind := null; new.subject_ref := null;
    new.provenance := '[]'::jsonb; new.assistant_consent_at := null; new.confirmed_at := null;
    new.review_at := null; new.expires_at := null;
  end if;
  new.updated_at := clock_timestamp();
  new.change_seq := nextval('public.portal_memory_items_change_seq');
  return new;
end $$;

-- Account erasure takes the exact-operation receipts and account epoch with
-- the vault. Receipts contain no memory text, but they are still member data.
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
  -- After the old table: its mirror trigger leaves tombstones here, and
  -- they go too.
  delete from public.portal_memory_items where user_id = uid;
  delete from public.portal_memory_consent_receipts where user_id = uid;
  delete from public.portal_memory_consent_epoch where user_id = uid;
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
  delete from public.portal_device_tokens where user_id = uid;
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

-- Only authenticated members call the versioned endpoints. Service-role
-- writers that need drafts already have table privileges; they do not need
-- a positive consent path.
revoke all on function public.portal_memory_v2_state(uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_memory_v2_apply(uuid,text,uuid,bigint,bigint,boolean)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_memory_v2_create(uuid,uuid,bigint,boolean,jsonb)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_memory_v2_changes(bigint,int)
  from public, anon, authenticated, service_role;
grant execute on function public.portal_memory_v2_state(uuid) to authenticated;
grant execute on function public.portal_memory_v2_apply(uuid,text,uuid,bigint,bigint,boolean) to authenticated;
grant execute on function public.portal_memory_v2_create(uuid,uuid,bigint,boolean,jsonb) to authenticated;
grant execute on function public.portal_memory_v2_changes(bigint,int) to authenticated;

commit;
