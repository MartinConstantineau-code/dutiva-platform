-- Forward-only legacy-cutover measurement and dormant enforcement for
-- member-row synchronization.
--
-- Earlier conditional-write migrations are already pushed and remain unchanged.
-- This migration therefore replaces only their thin public RPC wrappers. The
-- implementations and exact receipt fingerprints stay intact; wrappers add the
-- RPC/direct admission marker and label only receipts newly written by their own
-- admission contract. Exact pre-measurement receipts remain null rather than
-- being guessed or rewritten by a retry.
--
-- The control is installed as true, preserving current cutover behavior. Flipping
-- it is a rollout decision outside this migration. Exact receipts remain stronger
-- than the cutoff: when enforcement is enabled, an operation already present in
-- the durable receipt ledger still enters the implementation so exact retry
-- reconciles and altered reuse remains key_conflict. Only a first-use legacy
-- operation is refused with the stable sync_upgrade_required code.

insert into public.portal_settings (key, value)
values ('member_sync_legacy_writes_allowed', 'true'::jsonb)
on conflict (key) do nothing;

alter table public.portal_member_sync_operations
  add column if not exists admission_contract text;

alter table public.portal_member_sync_operations
  drop constraint if exists portal_member_sync_operations_contract_check;
alter table public.portal_member_sync_operations
  add constraint portal_member_sync_operations_contract_check
  check (admission_contract in ('legacy', 'conditional'));

comment on column public.portal_member_sync_operations.admission_contract is
  'Which member-row sync admission contract wrote this receipt; null for receipts written before contract measurement existed.';

-- Direct authenticated table writes do not carry operation ids, so receipt
-- measurement cannot describe them. Aggregate member-scoped counts keep that
-- legacy write path measurable without turning non-retryable table mutations
-- into fake exact-operation receipts. The table is server-only; the helper is
-- callable only while a row trigger has marked this transaction as a real
-- direct write, so a member cannot inflate the measurement through the API.
create table if not exists public.portal_member_sync_direct_write_counts (
  user_id uuid not null references auth.users (id) on delete cascade,
  coll text not null,
  write_kind text not null check (write_kind in ('insert', 'update', 'delete')),
  write_count bigint not null check (write_count >= 0),
  first_write_at timestamptz not null default now(),
  last_write_at timestamptz not null default now(),
  primary key (user_id, coll, write_kind)
);
alter table public.portal_member_sync_direct_write_counts enable row level security;

comment on table public.portal_member_sync_direct_write_counts is
  'Server-only aggregate measurement of admitted legacy direct member-row writes; not member-readable operation content.';

create or replace function public.portal_member_sync_measure_direct_write(
  p_coll text,
  p_write_kind text
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid;
begin
  if coalesce(current_setting('portal.member_row_direct_measurement', true), '') <> 'on' then
    raise exception 'direct_write_measurement_forbidden' using errcode = '42501';
  end if;
  v_user := auth.uid();
  if v_user is null then
    return;
  end if;
  insert into public.portal_member_sync_direct_write_counts
    (user_id, coll, write_kind, write_count)
  values (v_user, p_coll, p_write_kind, 1)
  on conflict (user_id, coll, write_kind) do update set
    write_count = public.portal_member_sync_direct_write_counts.write_count + 1,
    last_write_at = now();
end;
$$;

revoke execute on function public.portal_member_sync_measure_direct_write(text, text)
  from public, anon;
grant execute on function public.portal_member_sync_measure_direct_write(text, text)
  to authenticated;

create or replace function public.portal_member_sync_legacy_writes_allowed()
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_value jsonb;
begin
  select value into v_value
    from public.portal_settings
   where key = 'member_sync_legacy_writes_allowed';
  if not found then
    -- A missing row is the pre-cutover behavior.
    return true;
  end if;
  return coalesce((v_value #>> '{}')::boolean, false);
exception when others then
  -- A malformed server control must fail closed rather than silently admit
  -- the unsafe contract forever.
  return false;
end;
$$;

revoke execute on function public.portal_member_sync_legacy_writes_allowed()
  from public, anon;
grant execute on function public.portal_member_sync_legacy_writes_allowed()
  to authenticated;

-- Serialize one operation id before checking whether its receipt already
-- existed. The implementation takes the same advisory lock re-entrantly, so
-- no concurrent exact retry can make a pre-existing receipt look new. The
-- boolean result tells the public wrapper whether it may label a receipt: a
-- pre-existing pre-measurement receipt is never rewritten by reconciliation.
create or replace function public.portal_member_sync_begin_admission(
  p_operation_id uuid,
  p_legacy_gate boolean
) returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid;
  v_existing boolean;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_legacy_gate is null then
    raise exception 'bad_sync_admission' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select exists (
    select 1 from public.portal_member_sync_operations
     where user_id = v_user and operation_id = p_operation_id
  ) into v_existing;
  if p_legacy_gate
     and not v_existing
     and not public.portal_member_sync_legacy_writes_allowed() then
    raise exception 'sync_upgrade_required' using errcode = '22023';
  end if;
  perform set_config('portal.member_row_rpc_admission', 'on', true);
  return v_existing;
end;
$$;

create or replace function public.portal_member_sync_finish_admission(
  p_operation_id uuid,
  p_contract text,
  p_preexisting boolean
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_preexisting then
    return;
  end if;
  if p_contract not in ('legacy', 'conditional') then
    raise exception 'bad_sync_admission_contract' using errcode = '22023';
  end if;
  update public.portal_member_sync_operations
     set admission_contract = p_contract
   where user_id = auth.uid()
     and operation_id = p_operation_id
     and admission_contract is null;
  if not found then
    -- Losing measurement after a mutation would make the rollout evidence
    -- untrustworthy. Raising here rolls the write back instead.
    raise exception 'sync_admission_measurement_failed' using errcode = '22023';
  end if;
end;
$$;

revoke execute on function public.portal_member_sync_begin_admission(uuid, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_member_sync_finish_admission(uuid, text, boolean)
  from public, anon, authenticated;

create or replace function public.portal_member_row_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null
     and coalesce(current_setting('portal.member_row_rpc_admission', true), '') <> 'on' then
    perform set_config('portal.member_row_direct_measurement', 'on', true);
    perform public.portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP));
    if not public.portal_member_sync_legacy_writes_allowed() then
      raise exception 'sync_upgrade_required' using errcode = '22023';
    end if;
  end if;
  new.updated_at := now();
  new.sync_revision := nextval('public.portal_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.portal_member_row_order_stamp()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null
     and coalesce(current_setting('portal.member_row_rpc_admission', true), '') <> 'on' then
    perform set_config('portal.member_row_direct_measurement', 'on', true);
    perform public.portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP));
    if not public.portal_member_sync_legacy_writes_allowed() then
      raise exception 'sync_upgrade_required' using errcode = '22023';
    end if;
  end if;
  new.user_id := auth.uid();
  new.updated_at := now();
  new.sync_revision := nextval('public.portal_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.portal_members_journey_order_stamp()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    new.journey_updated_at := now();
    new.journey_sync_revision := nextval('public.portal_sync_revision_seq');
  elsif new.journey_mood_chart is distinct from old.journey_mood_chart
     or new.journey_milestones is distinct from old.journey_milestones
     or new.journey_journal is distinct from old.journey_journal
     or new.journey_patterns is distinct from old.journey_patterns then
    if auth.uid() is not null
       and coalesce(current_setting('portal.member_row_rpc_admission', true), '') <> 'on' then
      perform set_config('portal.member_row_direct_measurement', 'on', true);
      perform public.portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP));
      if not public.portal_member_sync_legacy_writes_allowed() then
        raise exception 'sync_upgrade_required' using errcode = '22023';
      end if;
    end if;
    -- Caller-supplied stamps and revisions are never ordering authority.
    new.journey_updated_at := now();
    new.journey_sync_revision := nextval('public.portal_sync_revision_seq');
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
  if auth.uid() is not null
     and coalesce(current_setting('portal.member_row_rpc_admission', true), '') <> 'on' then
    perform set_config('portal.member_row_direct_measurement', 'on', true);
    perform public.portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP));
    if not public.portal_member_sync_legacy_writes_allowed() then
      raise exception 'sync_upgrade_required' using errcode = '22023';
    end if;
  end if;
  insert into public.portal_sync_tombstones (user_id, coll, row_id)
  values (old.user_id, TG_TABLE_NAME, old.id::text)
  on conflict (user_id, coll, row_id) do update set deleted_at = now();
  return old;
end;
$$;

-- Habit ticks use physical deletion for authoritative absent state. The same
-- dormant gate covers direct member deletes while allowing RPC cleanup.
create or replace function public.portal_habit_logs_cutover_delete_gate()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null
     and coalesce(current_setting('portal.member_row_rpc_admission', true), '') <> 'on' then
    perform set_config('portal.member_row_direct_measurement', 'on', true);
    perform public.portal_member_sync_measure_direct_write(TG_TABLE_NAME, lower(TG_OP));
    if not public.portal_member_sync_legacy_writes_allowed() then
      raise exception 'sync_upgrade_required' using errcode = '22023';
    end if;
  end if;
  return old;
end;
$$;

drop trigger if exists portal_habit_logs_cutover_delete_gate on public.portal_habit_logs;
create trigger portal_habit_logs_cutover_delete_gate
before delete on public.portal_habit_logs
for each row execute function public.portal_habit_logs_cutover_delete_gate();

-- The direct-write measurement table is member-keyed synchronization metadata.
-- Replace erasure forward-only so it is inside the same atomic boundary as the
-- habit-tick, check-in and journey synchronization state tables.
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
    'portal_checkin_sync_states',
    'portal_device_tokens',
    'portal_embeddings',
    'portal_entitlements',
    'portal_exercise_runs',
    'portal_guide_lines',
    'portal_guide_markers',
    'portal_guide_sections',
    'portal_guide_versions',
    'portal_habit_logs',
    'portal_habit_log_states',
    'portal_habits',
    'portal_health_items',
    'portal_journal_entries',
    'portal_member_sync_direct_write_counts',
    'portal_member_sync_operations',
    'portal_members',
    'portal_journey_privacy_states',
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
    'portal_checkin_sync_states',
    'portal_device_tokens',
    'portal_embeddings',
    'portal_entitlements',
    'portal_exercise_runs',
    'portal_guide_lines',
    'portal_guide_markers',
    'portal_guide_sections',
    'portal_guide_versions',
    'portal_habit_logs',
    'portal_habit_log_states',
    'portal_habits',
    'portal_health_items',
    'portal_journal_entries',
    'portal_member_sync_direct_write_counts',
    'portal_member_sync_operations',
    'portal_members',
    'portal_journey_privacy_states',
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
  delete from public.portal_habit_log_states where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkin_sync_states where user_id = uid;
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

  delete from public.portal_journey_privacy_states where user_id = uid;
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


-- Legacy and conditional public admissions for portal_journal_sync_write.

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
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_journal_sync_write_impl(
    p_operation_id, p_entry_id, p_body, p_shared_at, p_created_at, p_local_day, p_deleted, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_journal_sync_write(
  p_operation_id uuid,
  p_entry_id uuid,
  p_body text,
  p_shared_at timestamptz,
  p_created_at timestamptz,
  p_local_day date,
  p_deleted boolean,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_journal_sync_write_impl(
    p_operation_id, p_entry_id, p_body, p_shared_at, p_created_at, p_local_day, p_deleted, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_record_sync_write.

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
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_record_sync_write_impl(
    p_operation_id, p_item_id, p_kind, p_title, p_note, p_occurred_on, p_mira_shared, p_created_at, p_deleted, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_record_sync_write(
  p_operation_id uuid,
  p_item_id uuid,
  p_kind text,
  p_title text,
  p_note text,
  p_occurred_on date,
  p_mira_shared boolean,
  p_created_at timestamptz,
  p_deleted boolean,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_record_sync_write_impl(
    p_operation_id, p_item_id, p_kind, p_title, p_note, p_occurred_on, p_mira_shared, p_created_at, p_deleted, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_guide_line_write.

create or replace function public.portal_guide_line_write(
  p_operation_id uuid,
  p_line_id uuid,
  p_section text,
  p_kind text,
  p_body text,
  p_mode text,
  p_sort_order integer,
  p_source text,
  p_affirmed_at timestamptz,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_link_type text,
  p_link_ref text,
  p_pair_id uuid,
  p_provider_include boolean
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_guide_line_write_impl(
    p_operation_id, p_line_id, p_section, p_kind, p_body, p_mode, p_sort_order, p_source, p_affirmed_at, p_created_at, p_archived_at, p_link_type, p_link_ref, p_pair_id, p_provider_include, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_guide_line_write(
  p_operation_id uuid,
  p_line_id uuid,
  p_section text,
  p_kind text,
  p_body text,
  p_mode text,
  p_sort_order integer,
  p_source text,
  p_affirmed_at timestamptz,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_link_type text,
  p_link_ref text,
  p_pair_id uuid,
  p_provider_include boolean,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_guide_line_write_impl(
    p_operation_id, p_line_id, p_section, p_kind, p_body, p_mode, p_sort_order, p_source, p_affirmed_at, p_created_at, p_archived_at, p_link_type, p_link_ref, p_pair_id, p_provider_include, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_guide_section_write.

create or replace function public.portal_guide_section_write(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_guide_section_write_impl(
    p_operation_id, p_section, p_mira_shared_at, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_guide_section_write(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_guide_section_write_impl(
    p_operation_id, p_section, p_mira_shared_at, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_habit_sync_write.

create or replace function public.portal_habit_sync_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_name text,
  p_small_version text,
  p_sort_order integer,
  p_created_at timestamptz,
  p_archived_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_habit_sync_write_impl(
    p_operation_id, p_habit_id, p_name, p_small_version, p_sort_order, p_created_at, p_archived_at, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_habit_sync_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_name text,
  p_small_version text,
  p_sort_order integer,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_habit_sync_write_impl(
    p_operation_id, p_habit_id, p_name, p_small_version, p_sort_order, p_created_at, p_archived_at, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_habit_tick_write.

create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_checkin_sync_write.

create or replace function public.portal_checkin_sync_write(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_checkin_sync_write_impl(
    p_operation_id, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads, p_note, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_checkin_sync_write(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_checkin_sync_write_impl(
    p_operation_id, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads, p_note, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_checkin_mode_write.

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_checkin_mode_write_impl(
    p_operation_id, p_day, p_mode, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_checkin_mode_write_impl(
    p_operation_id, p_day, p_mode, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

-- Legacy and conditional public admissions for portal_journey_privacy_write.

create or replace function public.portal_journey_privacy_write(
  p_operation_id uuid,
  p_part text,
  p_allowed boolean
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, true);
  v_result := public.portal_journey_privacy_write_impl(
    p_operation_id, p_part, p_allowed, null, false
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'legacy', v_preexisting
  );
  return v_result;
end;
$$;

create or replace function public.portal_journey_privacy_write(
  p_operation_id uuid,
  p_part text,
  p_allowed boolean,
  p_base_revision bigint
) returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_preexisting boolean;
  v_result jsonb;
begin
  v_preexisting := public.portal_member_sync_begin_admission(p_operation_id, false);
  v_result := public.portal_journey_privacy_write_impl(
    p_operation_id, p_part, p_allowed, p_base_revision, true
  );
  perform public.portal_member_sync_finish_admission(
    p_operation_id, 'conditional', v_preexisting
  );
  return v_result;
end;
$$;

revoke execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  from public, anon;

grant execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  to authenticated;

revoke execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint)
  from public, anon;

grant execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint)
  to authenticated;

revoke execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  from public, anon;

grant execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  to authenticated;

revoke execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint)
  from public, anon;

grant execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint)
  to authenticated;

revoke execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean)
  from public, anon;

grant execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean)
  to authenticated;

revoke execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint)
  from public, anon;

grant execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint)
  to authenticated;

revoke execute on function public.portal_guide_section_write(uuid, text, timestamptz)
  from public, anon;

grant execute on function public.portal_guide_section_write(uuid, text, timestamptz)
  to authenticated;

revoke execute on function public.portal_guide_section_write(uuid, text, timestamptz, bigint)
  from public, anon;

grant execute on function public.portal_guide_section_write(uuid, text, timestamptz, bigint)
  to authenticated;

revoke execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  from public, anon;

grant execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  to authenticated;

revoke execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint)
  from public, anon;

grant execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint)
  to authenticated;

revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  from public, anon;

grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  to authenticated;

revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  from public, anon;

grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  to authenticated;

revoke execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  from public, anon;

grant execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  to authenticated;

revoke execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text, bigint)
  from public, anon;

grant execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text, bigint)
  to authenticated;

revoke execute on function public.portal_checkin_mode_write(uuid, date, text)
  from public, anon;

grant execute on function public.portal_checkin_mode_write(uuid, date, text)
  to authenticated;

revoke execute on function public.portal_checkin_mode_write(uuid, date, text, bigint)
  from public, anon;

grant execute on function public.portal_checkin_mode_write(uuid, date, text, bigint)
  to authenticated;

revoke execute on function public.portal_journey_privacy_write(uuid, text, boolean)
  from public, anon;

grant execute on function public.portal_journey_privacy_write(uuid, text, boolean)
  to authenticated;

revoke execute on function public.portal_journey_privacy_write(uuid, text, boolean, bigint)
  from public, anon;

grant execute on function public.portal_journey_privacy_write(uuid, text, boolean, bigint)
  to authenticated;
