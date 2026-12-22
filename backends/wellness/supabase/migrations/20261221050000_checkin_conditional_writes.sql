-- Conditional check-in content and day-mode writes on server-issued
-- column-group revisions.
--
-- Content and mode are independent member queues, but they share one legacy
-- physical row. A single whole-row revision would therefore create false
-- conflicts between independent edits, while no revision at all reproduces
-- silent last-writer-wins. This migration keeps one synchronization state row
-- per member/day with separate content and mode revisions. The state row
-- survives the narrow mode-only physical-row cleanup, so clearing a mode is
-- durable absent-state authority rather than an ambiguous missing row.
--
-- The legacy seven-argument content RPC and three-argument mode RPC remain
-- during client cutover and keep their historic unconditional behavior,
-- including their exact-receipt fingerprints. The eight-argument content and
-- four-argument mode forms are the safe client contracts. Changing only the
-- base on a new conditional receipt remains `key_conflict`; an otherwise
-- identical upgraded retry may replay a pre-conditional legacy receipt
-- because that receipt could not contain a base revision.

create table public.portal_checkin_sync_states (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  content_revision bigint,
  mode_revision bigint,
  updated_at timestamptz not null default now(),
  primary key (user_id, day)
);

insert into public.portal_checkin_sync_states
  (user_id, day, content_revision, mode_revision, updated_at)
select user_id, day,
       case when mood is not null or energy is not null or sensory_load is not null
                 or nullif(btrim(note), '') is not null or mira_reads is false
            then sync_revision end,
       case when day_mode is not null then sync_revision end,
       now()
  from public.portal_checkins
on conflict (user_id, day) do nothing;

alter table public.portal_checkin_sync_states enable row level security;
create policy portal_checkin_sync_states_select_own
  on public.portal_checkin_sync_states for select to authenticated
  using (user_id = auth.uid());
revoke all on table public.portal_checkin_sync_states from public, anon, authenticated;
grant select on table public.portal_checkin_sync_states to authenticated;
comment on table public.portal_checkin_sync_states is
  'Server synchronization authority for independent check-in content and day-mode column groups; not member-editable content.';

create or replace function public.portal_checkin_content_state_write(
  p_user_id uuid,
  p_day date
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_revision bigint;
begin
  insert into public.portal_checkin_sync_states as state
    (user_id, day, content_revision, updated_at)
  values
    (p_user_id, p_day, nextval('public.portal_sync_revision_seq'), now())
  on conflict (user_id, day) do update set
    content_revision = nextval('public.portal_sync_revision_seq'),
    updated_at = now()
  returning content_revision into v_revision;
  if v_revision is null then
    raise exception 'checkin_content_state_failed' using errcode = '22023';
  end if;
  return v_revision;
end;
$$;

create or replace function public.portal_checkin_mode_state_write(
  p_user_id uuid,
  p_day date
) returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_revision bigint;
begin
  insert into public.portal_checkin_sync_states as state
    (user_id, day, mode_revision, updated_at)
  values
    (p_user_id, p_day, nextval('public.portal_sync_revision_seq'), now())
  on conflict (user_id, day) do update set
    mode_revision = nextval('public.portal_sync_revision_seq'),
    updated_at = now()
  returning mode_revision into v_revision;
  if v_revision is null then
    raise exception 'checkin_mode_state_failed' using errcode = '22023';
  end if;
  return v_revision;
end;
$$;

create or replace function public.portal_checkin_sync_state_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(current_setting('portal.skip_checkin_state_trigger', true), '') = 'on' then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.mood is not null or new.energy is not null or new.sensory_load is not null
       or nullif(btrim(new.note), '') is not null or new.mira_reads is false then
      perform public.portal_checkin_content_state_write(new.user_id, new.day);
    end if;
    if new.day_mode is not null then
      perform public.portal_checkin_mode_state_write(new.user_id, new.day);
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if old.mood is distinct from new.mood
       or old.energy is distinct from new.energy
       or old.sensory_load is distinct from new.sensory_load
       or old.note is distinct from new.note
       or old.mira_reads is distinct from new.mira_reads then
      perform public.portal_checkin_content_state_write(new.user_id, new.day);
    end if;
    if old.day_mode is distinct from new.day_mode then
      perform public.portal_checkin_mode_state_write(new.user_id, new.day);
    end if;
    return new;
  end if;

  if old.mood is not null or old.energy is not null or old.sensory_load is not null
     or nullif(btrim(old.note), '') is not null or old.mira_reads is false then
    perform public.portal_checkin_content_state_write(old.user_id, old.day);
  end if;
  if old.day_mode is not null then
    perform public.portal_checkin_mode_state_write(old.user_id, old.day);
  end if;
  return old;
end;
$$;

drop trigger if exists portal_checkin_sync_state_trigger on public.portal_checkins;
create trigger portal_checkin_sync_state_trigger
after insert or update or delete on public.portal_checkins
for each row execute function public.portal_checkin_sync_state_trigger();

create or replace function public.portal_checkin_sync_write_impl(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text,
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
  v_checkin_id uuid;
  v_result jsonb;
  v_mode text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null or p_mira_reads is null
     or p_enforce_base is null then
    raise exception 'bad_checkin_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_checkin_sync_write',
    'day', p_day,
    'mood', p_mood,
    'energy', p_energy,
    'sensory_load', p_sensory_load,
    'mira_reads', p_mira_reads,
    'note', p_note
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_checkin_sync_write',
      'day', p_day,
      'mood', p_mood,
      'energy', p_energy,
      'sensory_load', p_sensory_load,
      'mira_reads', p_mira_reads,
      'note', p_note,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_checkins', p_day::text,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if (p_mood is not null and p_mood not between 1 and 5)
     or (p_energy is not null and p_energy not between 1 and 5)
     or (p_sensory_load is not null and p_sensory_load not between 1 and 5) then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  -- Content and mode compare independently, but share one physical row and
  -- therefore serialize their admission transactions for that row.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_checkins:' || p_day::text));
  if p_enforce_base then
    select content_revision into v_current
      from public.portal_checkin_sync_states
     where user_id = v_user and day = p_day
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  select day_mode into v_mode
    from public.portal_checkins
   where user_id = v_user and day = p_day;
  if p_mood is null and p_energy is null and p_sensory_load is null
     and nullif(btrim(p_note), '') is null and v_mode is null then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  perform set_config('portal.skip_checkin_state_trigger', 'on', true);
  insert into public.portal_checkins (
    user_id, day, mood, energy, sensory_load, mira_reads, note
  ) values (
    v_user, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads,
    nullif(btrim(p_note), '')
  )
  on conflict (user_id, day) do update set
    mood = excluded.mood,
    energy = excluded.energy,
    sensory_load = excluded.sensory_load,
    mira_reads = excluded.mira_reads,
    note = excluded.note
  returning id into v_checkin_id;
  v_revision := public.portal_checkin_content_state_write(v_user, p_day);

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'checkin_id', v_checkin_id,
    'day', p_day
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.portal_checkin_mode_write_impl(
  p_operation_id uuid,
  p_day date,
  p_mode text,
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
  v_has_content boolean;
  v_found boolean;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null or p_enforce_base is null then
    raise exception 'bad_checkin_mode_write' using errcode = '22023';
  end if;
  if p_mode is not null and p_mode not in ('full', 'steady', 'low') then
    raise exception 'bad_day_mode' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_checkin_mode_write',
    'day', p_day,
    'mode', p_mode
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_checkin_mode_write',
      'day', p_day,
      'mode', p_mode,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_checkins', p_day::text || ':mode',
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_checkins:' || p_day::text));
  if p_enforce_base then
    select mode_revision into v_current
      from public.portal_checkin_sync_states
     where user_id = v_user and day = p_day
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  perform set_config('portal.skip_checkin_state_trigger', 'on', true);
  if p_mode is not null then
    insert into public.portal_checkins (user_id, day, day_mode)
    values (v_user, p_day, p_mode)
    on conflict (user_id, day) do update set
      day_mode = excluded.day_mode;
  else
    select true,
           mood is not null or energy is not null or sensory_load is not null
             or nullif(btrim(note), '') is not null
      into v_found, v_has_content
      from public.portal_checkins
     where user_id = v_user and day = p_day;

    if coalesce(v_found, false) and v_has_content then
      update public.portal_checkins
         set day_mode = null
       where user_id = v_user and day = p_day;
    elsif coalesce(v_found, false) then
      -- The mode was the only thing on the day. Clearing it leaves no
      -- check-in row at all; this is not a member hard-delete path.
      perform set_config('portal.allow_checkin_delete', 'on', true);
      delete from public.portal_checkins
       where user_id = v_user and day = p_day;
      perform set_config('portal.allow_checkin_delete', '', true);
    end if;
  end if;
  v_revision := public.portal_checkin_mode_state_write(v_user, p_day);

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'day', p_day,
    'mode', p_mode
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text || ':mode', v_request_fingerprint, v_result);
  return v_result;
end;
$$;

-- The pre-conditional contracts remain during client cutover.
create or replace function public.portal_checkin_sync_write(
  p_operation_id uuid,
  p_day date,
  p_mood integer,
  p_energy integer,
  p_sensory_load integer,
  p_mira_reads boolean,
  p_note text
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_checkin_sync_write_impl(
    p_operation_id, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads,
    p_note, null, false
  );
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
language sql
security definer
set search_path = public
as $$
  select public.portal_checkin_sync_write_impl(
    p_operation_id, p_day, p_mood, p_energy, p_sensory_load, p_mira_reads,
    p_note, p_base_revision, true
  );
$$;

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_checkin_mode_write_impl(
    p_operation_id, p_day, p_mode, null, false
  );
$$;

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text,
  p_base_revision bigint
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_checkin_mode_write_impl(
    p_operation_id, p_day, p_mode, p_base_revision, true
  );
$$;

revoke execute on function public.portal_checkin_content_state_write(uuid, date)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_mode_state_write(uuid, date)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_sync_write_impl(uuid, date, integer, integer, integer, boolean, text, bigint, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_mode_write_impl(uuid, date, text, bigint, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text, bigint)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_mode_write(uuid, date, text)
  from public, anon, authenticated;
revoke execute on function public.portal_checkin_mode_write(uuid, date, text, bigint)
  from public, anon, authenticated;
grant execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text)
  to authenticated;
grant execute on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text, bigint)
  to authenticated;
grant execute on function public.portal_checkin_mode_write(uuid, date, text)
  to authenticated;
grant execute on function public.portal_checkin_mode_write(uuid, date, text, bigint)
  to authenticated;

comment on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text) is
  'Legacy unconditional idempotent check-in content admission during client cutover.';
comment on function public.portal_checkin_sync_write(uuid, date, integer, integer, integer, boolean, text, bigint) is
  'Conditional check-in content admission on its authoritative content revision; stale bases are sync_conflict.';
comment on function public.portal_checkin_mode_write(uuid, date, text) is
  'Legacy unconditional idempotent day-mode admission during client cutover.';
comment on function public.portal_checkin_mode_write(uuid, date, text, bigint) is
  'Conditional day-mode admission on its authoritative mode revision; stale bases are sync_conflict.';

-- Check-in synchronization state is member-keyed erasure scope too. This
-- definition also keeps the habit-tick state table introduced by the previous
-- migration inside the same atomic boundary.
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
