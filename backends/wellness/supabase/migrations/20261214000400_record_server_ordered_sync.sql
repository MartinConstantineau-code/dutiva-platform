-- Server-ordered, idempotent health-record admission. This also generalizes
-- the journal operation receipt ledger and row-admission triggers instead of
-- multiplying one metadata table and three trigger bodies per collection.
begin;

-- ---------- shared server-order machinery ---------------------------------
create or replace function public.portal_member_row_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  new.sync_revision := nextval('public.portal_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.portal_member_row_block_deleted()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if exists (
    select 1 from public.portal_sync_tombstones
     where user_id = new.user_id
       and coll = TG_TABLE_NAME
       and row_id = new.id::text
  ) then
    raise exception 'member_row_deleted' using errcode = '22023';
  end if;
  return new;
end;
$$;

create or replace function public.portal_member_row_mark_deleted()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  insert into public.portal_sync_tombstones (user_id, coll, row_id)
  values (old.user_id, TG_TABLE_NAME, old.id::text)
  on conflict (user_id, coll, row_id) do update set deleted_at = now();
  return old;
end;
$$;

-- The journal keeps the same externally raised code as its first rollout.
create or replace function public.portal_journal_entries_block_deleted()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if exists (
    select 1 from public.portal_sync_tombstones
     where user_id = new.user_id
       and coll = 'portal_journal_entries'
       and row_id = new.id::text
  ) then
    raise exception 'journal_entry_deleted' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists portal_journal_entries_sync_stamp on public.portal_journal_entries;
create trigger portal_journal_entries_sync_stamp
  before insert or update on public.portal_journal_entries
  for each row execute function public.portal_member_row_sync_stamp();

drop trigger if exists portal_journal_entries_mark_deleted on public.portal_journal_entries;
create trigger portal_journal_entries_mark_deleted
  after delete on public.portal_journal_entries
  for each row execute function public.portal_member_row_mark_deleted();

drop function if exists public.portal_journal_entries_sync_stamp();
drop function if exists public.portal_journal_entries_mark_deleted();

-- ---------- shared durable operation receipts ------------------------------
create table if not exists public.portal_member_sync_operations (
  user_id uuid not null references auth.users (id) on delete cascade,
  operation_id uuid not null,
  coll text not null check (coll in ('portal_journal_entries', 'portal_health_items')),
  row_id uuid not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

insert into public.portal_member_sync_operations
  (user_id, operation_id, coll, row_id, result, created_at)
select user_id, operation_id, 'portal_journal_entries', entry_id, result, created_at
  from public.portal_journal_sync_operations
on conflict (user_id, operation_id) do nothing;

drop table if exists public.portal_journal_sync_operations;

alter table public.portal_member_sync_operations enable row level security;

drop policy if exists portal_member_sync_operations_select on public.portal_member_sync_operations;
create policy portal_member_sync_operations_select on public.portal_member_sync_operations
  for select using ((select auth.uid()) = user_id);

revoke insert, update, delete on public.portal_member_sync_operations from anon, authenticated;

create or replace function public.portal_journal_sync_write(
  p_operation_id uuid,
  p_entry_id uuid,
  p_body text,
  p_shared_at timestamptz,
  p_created_at timestamptz,
  p_local_day date,
  p_deleted boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_entry_id is null or p_deleted is null then
    raise exception 'bad_journal_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if p_deleted then
    delete from public.portal_journal_entries
     where id = p_entry_id and user_id = v_user;
    insert into public.portal_sync_tombstones (user_id, coll, row_id)
    values (v_user, 'portal_journal_entries', p_entry_id::text)
    on conflict (user_id, coll, row_id) do update set deleted_at = now()
    returning sync_revision into v_revision;
  else
    if p_body is null or btrim(p_body) = '' or char_length(p_body) > 20000 then
      raise exception 'bad_journal_body' using errcode = '22023';
    end if;
    if exists (
      select 1 from public.portal_sync_tombstones
       where user_id = v_user
         and coll = 'portal_journal_entries'
         and row_id = p_entry_id::text
    ) then
      raise exception 'journal_entry_deleted' using errcode = '22023';
    end if;

    insert into public.portal_journal_entries (
      id, user_id, body, shared_with_mira_at, created_at, local_day
    ) values (
      p_entry_id, v_user, p_body, p_shared_at,
      coalesce(p_created_at, now()), p_local_day
    )
    on conflict (id) do update set
      body = excluded.body,
      shared_with_mira_at = excluded.shared_with_mira_at
      where public.portal_journal_entries.user_id = v_user
    returning sync_revision into v_revision;

    if v_revision is null then
      raise exception 'access_denied' using errcode = '42501';
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'entry_id', p_entry_id,
    'deleted', p_deleted
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_journal_entries', p_entry_id, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  from public, anon, authenticated;
grant execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  to authenticated;

-- ---------- health-record rows ---------------------------------------------
alter table public.portal_health_items
  add column if not exists sync_revision bigint;

update public.portal_health_items
   set sync_revision = nextval('public.portal_sync_revision_seq')
 where sync_revision is null;

alter table public.portal_health_items
  alter column sync_revision set not null;

drop trigger if exists portal_health_items_sync_stamp on public.portal_health_items;
create trigger portal_health_items_sync_stamp
  before insert or update on public.portal_health_items
  for each row execute function public.portal_member_row_sync_stamp();

drop trigger if exists portal_health_items_block_deleted on public.portal_health_items;
create trigger portal_health_items_block_deleted
  before insert or update on public.portal_health_items
  for each row execute function public.portal_member_row_block_deleted();

drop trigger if exists portal_health_items_mark_deleted on public.portal_health_items;
create trigger portal_health_items_mark_deleted
  after delete on public.portal_health_items
  for each row execute function public.portal_member_row_mark_deleted();

create or replace function public.portal_record_sync_write(
  p_operation_id uuid,
  p_item_id uuid,
  p_kind text,
  p_title text,
  p_note text,
  p_occurred_on date,
  p_mira_shared boolean,
  p_created_at timestamptz,
  p_deleted boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_result jsonb;
  v_detail jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_item_id is null or p_deleted is null then
    raise exception 'bad_record_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.portal_member_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if p_deleted then
    delete from public.portal_health_items
     where id = p_item_id and user_id = v_user;
    insert into public.portal_sync_tombstones (user_id, coll, row_id)
    values (v_user, 'portal_health_items', p_item_id::text)
    on conflict (user_id, coll, row_id) do update set deleted_at = now()
    returning sync_revision into v_revision;
  else
    if p_kind not in ('condition', 'medication', 'provider', 'treatment', 'event')
       or p_title is null or btrim(p_title) = '' or char_length(p_title) > 300
       or (p_note is not null and char_length(p_note) > 2000)
       or p_mira_shared is null then
      raise exception 'bad_record_item' using errcode = '22023';
    end if;
    if exists (
      select 1 from public.portal_sync_tombstones
       where user_id = v_user
         and coll = 'portal_health_items'
         and row_id = p_item_id::text
    ) then
      raise exception 'member_row_deleted' using errcode = '22023';
    end if;
    v_detail := case when p_note is null then null else jsonb_build_object('note', p_note) end;

    insert into public.portal_health_items (
      id, user_id, kind, title, detail, occurred_on, mira_shared, created_at
    ) values (
      p_item_id, v_user, p_kind, btrim(p_title), v_detail, p_occurred_on,
      p_mira_shared, coalesce(p_created_at, now())
    )
    on conflict (id) do update set
      kind = excluded.kind,
      title = excluded.title,
      detail = excluded.detail,
      occurred_on = excluded.occurred_on,
      mira_shared = excluded.mira_shared
      where public.portal_health_items.user_id = v_user
    returning sync_revision into v_revision;

    if v_revision is null then
      raise exception 'access_denied' using errcode = '42501';
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'item_id', p_item_id,
    'deleted', p_deleted
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_health_items', p_item_id, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  from public, anon, authenticated;
grant execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  to authenticated;

comment on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean) is
  'Atomic idempotent server-ordered health-record upsert/delete admission; delete tombstones are final.';

create or replace function public.erase_member(uid uuid, p_operation_id uuid default null)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
  v_user_tables constant text[] := array[
    'community_checkin_holds',
    'community_checkins',
    'community_handles',
    'member_standing',
    'portal_ai_telemetry',
    'portal_chat_messages',
    'portal_chat_threads',
    'portal_checkins',
    'portal_device_tokens',
    'portal_embeddings',
    'portal_entitlements',
    'portal_exercise_runs',
    'portal_guide_lines',
    'portal_guide_markers',
    'portal_guide_sections',
    'portal_guide_versions',
    'portal_habit_logs',
    'portal_habits',
    'portal_health_items',
    'portal_journal_entries',
    'portal_member_sync_operations',
    'portal_members',
    'portal_memory_consent_epoch',
    'portal_memory_consent_receipts',
    'portal_memory_items',
    'portal_mira_feedback',
    'portal_mira_letters',
    'portal_mira_memories',
    'portal_mira_turns',
    'portal_notification_prefs',
    'portal_path_enrollments',
    'portal_push_subscriptions',
    'portal_rate_events',
    'portal_screenings',
    'portal_sync_tombstones',
    'portal_voice_permits',
    'portal_voice_trusted_texts'
  ];
  v_lock_tables constant text[] := array[
    'community_checkin_holds',
    'community_checkins',
    'community_follows',
    'community_handles',
    'community_holds',
    'community_note_blocks',
    'community_note_messages',
    'community_note_reports',
    'community_note_requests',
    'community_note_threads',
    'community_posts',
    'community_reports',
    'community_saves',
    'community_space_members',
    'member_standing',
    'moderation_events',
    'moderation_queue',
    'portal_ai_telemetry',
    'portal_chat_messages',
    'portal_chat_threads',
    'portal_checkins',
    'portal_device_tokens',
    'portal_embeddings',
    'portal_entitlements',
    'portal_exercise_runs',
    'portal_guide_lines',
    'portal_guide_markers',
    'portal_guide_sections',
    'portal_guide_versions',
    'portal_habit_logs',
    'portal_habits',
    'portal_health_items',
    'portal_journal_entries',
    'portal_member_sync_operations',
    'portal_members',
    'portal_memory_consent_epoch',
    'portal_memory_consent_receipts',
    'portal_memory_items',
    'portal_mira_feedback',
    'portal_mira_letters',
    'portal_mira_memories',
    'portal_mira_turns',
    'portal_notification_prefs',
    'portal_path_enrollments',
    'portal_push_subscriptions',
    'portal_rate_events',
    'portal_screenings',
    'portal_sync_tombstones',
    'portal_voice_permits',
    'portal_voice_trusted_texts'
  ];
  v_table text;
  v_missing text[];
  v_remaining bigint;
begin
  -- Serialize concurrent erasure attempts for this account before taking
  -- the table locks in their deterministic order below.
  perform id from auth.users where id = uid for update;
  if not found then
    raise exception 'erasure_auth_user_missing';
  end if;

  foreach v_table in array v_lock_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'erasure_schema_missing:%', v_table;
    end if;
  end loop;

  -- community_bots.user_id is the bot account's own identity, never a
  -- member's row, and is the one intentional user_id column outside this
  -- boundary. Anything else new fails erasure rather than being forgotten.
  select array_agg(c.relname order by c.relname) into v_missing
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    join pg_attribute a on a.attrelid = c.oid
   where n.nspname = 'public'
     and c.relkind in ('r', 'p')
     and a.attname = 'user_id'
     and a.attnum > 0
     and not a.attisdropped
     and c.relname <> 'community_bots'
     and c.relname <> all (v_user_tables);
  if v_missing is not null then
    raise exception 'erasure_schema_gap:%', array_to_string(v_missing, ',');
  end if;

  -- One deterministic lock order. EXCLUSIVE blocks writer transactions;
  -- rows committed before the lock are inside the purge, and rows after it
  -- cannot appear because the auth identity is deleted in this transaction.
  for v_table in
    select c.relname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (v_lock_tables)
     order by c.relname
  loop
    execute format('lock table public.%I in exclusive mode', v_table);
  end loop;

  insert into public.portal_erasure_cleanups (erased_user_id, storage_prefix)
  values (uid, format('member/%s', uid))
  on conflict (erased_user_id) do update set
    storage_prefix = excluded.storage_prefix,
    attempts = 0,
    last_error = null,
    updated_at = now();

  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    -- Handle subjects are canonically the auth user id; keep both forms
    -- in the sweep so rows written before canonicalization go too.
    union all select user_id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
    union all select id from public.community_checkins where user_id = uid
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
  delete from public.portal_voice_permits where user_id = uid;
  delete from public.portal_voice_trusted_texts where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  delete from public.portal_memory_items where user_id = uid;
  delete from public.portal_memory_consent_receipts where user_id = uid;
  delete from public.portal_memory_consent_epoch where user_id = uid;
  delete from public.portal_mira_letters where user_id = uid;
  delete from public.portal_embeddings where user_id = uid;
  delete from public.portal_screenings where user_id = uid;
  delete from public.portal_exercise_runs where user_id = uid;
  delete from public.portal_path_enrollments where user_id = uid;
  delete from public.portal_journal_entries where user_id = uid;
  delete from public.portal_member_sync_operations where user_id = uid;
  delete from public.portal_health_items where user_id = uid;
  -- Journal and record delete triggers write delete-final tombstones;
  -- remove those markers in the same erasure transaction after both row
  -- purges. Operation receipts are sync metadata and never surviving member content.
  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkins where user_id = uid;
  delete from public.portal_notification_prefs where user_id = uid;
  delete from public.portal_push_subscriptions where user_id = uid;
  delete from public.portal_device_tokens where user_id = uid;
  delete from public.portal_rate_events where user_id = uid;
  -- Operational telemetry is cost/safety metadata, never content. The
  -- schema's own auth cascade unlinks it; do the same inside the one
  -- erasure transaction instead of leaving the member id attached meanwhile.
  update public.portal_ai_telemetry set user_id = null where user_id = uid;

  delete from public.community_checkin_holds where user_id = uid;
  delete from public.community_checkins where user_id = uid;
  delete from public.community_holds where member_id = uid;
  delete from public.community_saves where member_id = uid;
  delete from public.community_follows where follower_id = uid or target_user = uid;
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


  if p_operation_id is not null then
    -- No update here: a receipt never changes the person it names.
    -- A conflicting id is an error and rolls the whole erasure back.
    insert into public.portal_erasure_operations (operation_id, erased_user_id, status)
    values (p_operation_id, uid, 'account_deleted');
  end if;

  delete from auth.users where id = uid;
  if not found then
    raise exception 'erasure_auth_user_missing';
  end if;

  -- Verify after the auth delete, inside the same transaction. Cascades,
  -- trigger mistakes and resurrecting server logic fail the whole erasure
  -- rather than leaving rows keyed to the member behind.
  foreach v_table in array v_user_tables loop
    execute format('select count(*) from public.%I where user_id = $1', v_table)
      into v_remaining
      using uid;
    if v_remaining <> 0 then
      raise exception 'erasure_incomplete:%', v_table;
    end if;
  end loop;

  if exists (
    select 1 from public.community_follows where follower_id = uid or target_user = uid
  ) or exists (
    select 1 from public.community_note_blocks where blocker_id = uid or blocked_id = uid
  ) or exists (
    select 1 from public.community_note_requests where sender_id = uid or recipient_id = uid
  ) or exists (
    select 1 from public.community_note_threads where member_a = uid or member_b = uid
  ) or exists (
    select 1 from public.community_posts where author_id = uid or audience_owner_id = uid
  ) then
    raise exception 'erasure_incomplete:community_relationships';
  end if;

  if exists (select 1 from public.moderation_events where subject_id = any (subjects))
    or exists (select 1 from public.moderation_queue where subject_id = any (subjects)) then
    raise exception 'erasure_incomplete:moderation_subjects';
  end if;
end;
$$;
revoke all on function public.erase_member(uuid, uuid) from public, anon, authenticated;
grant execute on function public.erase_member(uuid, uuid) to service_role;

comment on function public.erase_member(uuid, uuid) is
  'Atomic Wellness erasure with an operation receipt: lock member tables, purge rows and sync metadata, delete the auth user and verify no member-keyed rows remain in one transaction.';

commit;
