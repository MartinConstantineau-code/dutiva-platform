-- Conditional habit-tick writes on server-issued state revisions.
--
-- A tick is unusual in Wellness because its member-visible fact is physical
-- presence in `portal_habit_logs`: an untick deletes that row. Compare-write
-- safety still needs authority for an intentionally absent tick, so this
-- migration adds `portal_habit_log_states` as synchronization metadata keyed
-- by habit/day. It is select-only to members; the RPC and the legacy-write
-- trigger maintain it atomically with the physical row. It never changes what
-- legacy clients read: a present tick is still exactly a row in
-- `portal_habit_logs`.
--
-- The legacy four-argument RPC remains during client cutover and keeps its
-- historic unconditional behavior, including its exact-receipt fingerprint.
-- The five-argument form is the safe client contract. Changing only the base
-- on a new conditional receipt remains `key_conflict`; an otherwise identical
-- upgraded retry may replay a pre-conditional legacy receipt because that
-- receipt could not contain a base revision.

create table public.portal_habit_log_states (
  habit_id uuid not null references public.portal_habits (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  present boolean not null,
  updated_at timestamptz not null default now(),
  sync_revision bigint not null,
  primary key (habit_id, day)
);

insert into public.portal_habit_log_states
  (habit_id, user_id, day, present, updated_at, sync_revision)
select habit_id, user_id, day, true, updated_at, sync_revision
  from public.portal_habit_logs;

alter table public.portal_habit_log_states enable row level security;
create policy portal_habit_log_states_select_own
  on public.portal_habit_log_states for select to authenticated
  using (user_id = auth.uid());
revoke all on table public.portal_habit_log_states from public, anon, authenticated;
grant select on table public.portal_habit_log_states to authenticated;
comment on table public.portal_habit_log_states is
  'Server synchronization authority for present and intentionally absent habit ticks; not member-editable content.';

create or replace function public.portal_habit_log_state_write(
  p_user_id uuid,
  p_habit_id uuid,
  p_day date,
  p_present boolean
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_revision bigint;
begin
  insert into public.portal_habit_log_states as state
    (habit_id, user_id, day, present, updated_at, sync_revision)
  values
    (p_habit_id, p_user_id, p_day, p_present, now(), nextval('public.portal_sync_revision_seq'))
  on conflict (habit_id, day) do update set
    user_id = excluded.user_id,
    present = excluded.present,
    updated_at = case when state.present is distinct from excluded.present
                      then now() else state.updated_at end,
    sync_revision = case when state.present is distinct from excluded.present
                         then nextval('public.portal_sync_revision_seq')
                         else state.sync_revision end
  returning sync_revision into v_revision;
  if v_revision is null then
    raise exception 'habit_tick_state_failed' using errcode = '22023';
  end if;
  return v_revision;
end;
$$;

create or replace function public.portal_habit_log_state_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public.portal_habit_log_state_write(new.user_id, new.habit_id, new.day, true);
    return new;
  end if;
  perform public.portal_habit_log_state_write(old.user_id, old.habit_id, old.day, false);
  return old;
end;
$$;

drop trigger if exists portal_habit_log_state_trigger on public.portal_habit_logs;
create trigger portal_habit_log_state_trigger
after insert or delete on public.portal_habit_logs
for each row execute function public.portal_habit_log_state_trigger();

create or replace function public.portal_habit_tick_write_impl(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean,
  p_base_revision bigint,
  p_enforce_base boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_legacy_fingerprint text;
  v_revision bigint;
  v_current bigint;
  v_result jsonb;
  v_row_key text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null or p_day is null or p_done is null
     or p_enforce_base is null then
    raise exception 'bad_habit_tick_write' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.portal_habits
     where id = p_habit_id and user_id = v_user
  ) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_habit_tick_write',
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_habit_tick_write',
      'habit_id', p_habit_id,
      'day', p_day,
      'done', p_done,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_row_key := p_habit_id::text || ':' || p_day::text;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_habit_logs', v_row_key,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  -- Independent operations for one member tick state serialize here before
  -- either the compare-write check or the physical/state mutation.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_habit_logs:' || v_row_key));
  if p_enforce_base then
    select sync_revision into v_current
      from public.portal_habit_log_states
     where user_id = v_user and habit_id = p_habit_id and day = p_day
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  -- Write authoritative state first; the physical-row trigger then sees the
  -- same state and does not advance the revision a second time. The whole
  -- pair is one transaction, so a physical-write failure rolls both back.
  v_revision := public.portal_habit_log_state_write(v_user, p_habit_id, p_day, p_done);
  if p_done then
    insert into public.portal_habit_logs (habit_id, user_id, day)
    values (p_habit_id, v_user, p_day)
    on conflict (habit_id, day) do nothing;
  else
    delete from public.portal_habit_logs
     where habit_id = p_habit_id and day = p_day and user_id = v_user;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_habit_logs', v_row_key, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

-- The pre-conditional four-argument contract remains during client cutover.
create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, null, false
  );
$$;

-- The conditional client contract.
create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean,
  p_base_revision bigint
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_tick_write_impl(
    p_operation_id, p_habit_id, p_day, p_done, p_base_revision, true
  );
$$;

revoke execute on function public.portal_habit_log_state_write(uuid, uuid, date, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write_impl(uuid, uuid, date, boolean, bigint, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  from public, anon, authenticated;
grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean)
  to authenticated;
grant execute on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint)
  to authenticated;

comment on function public.portal_habit_tick_write(uuid, uuid, date, boolean) is
  'Legacy unconditional idempotent habit-tick admission during client cutover.';
comment on function public.portal_habit_tick_write(uuid, uuid, date, boolean, bigint) is
  'Conditional habit-tick admission on authoritative present/absent state revision; stale bases are sync_conflict.';

-- Habit-tick synchronization metadata is member-keyed erasure scope too.
-- Keep the erasure boundary in the same migration that introduces it so a
-- scratch schema cannot accept the table while erasure forgets or refuses it.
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
    'portal_habit_log_states',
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
    'portal_habit_log_states',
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
  delete from public.portal_habit_log_states where user_id = uid;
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
