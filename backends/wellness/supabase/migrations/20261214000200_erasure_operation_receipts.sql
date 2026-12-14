-- Durable operation receipts for Wellness erasure retries after lost
-- responses. The operation row commits in the same transaction as the auth
-- deletion, so a retry can tell post-commit recovery from a pre-commit failure.
begin;

drop function if exists public.erase_member(uuid);

create table if not exists public.portal_erasure_operations (
  operation_id uuid primary key,
  erased_user_id uuid not null,
  status text not null check (status in ('account_deleted', 'complete')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.portal_erasure_operations enable row level security;
revoke all on public.portal_erasure_operations from public, anon, authenticated;
grant select, insert, update, delete on public.portal_erasure_operations to service_role;

comment on table public.portal_erasure_operations is
  'Bearer-operation receipts for reconciling Wellness account-erasure retries after lost responses; service-role only.';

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
  delete from public.portal_health_items where user_id = uid;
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
  'Atomic Wellness erasure with an operation receipt: lock member tables, purge rows, delete the auth user and verify no member-keyed rows remain in one transaction.';

commit;
