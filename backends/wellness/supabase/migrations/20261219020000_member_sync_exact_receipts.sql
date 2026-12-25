-- Bind Wellness member-sync receipts to the exact mutation they admitted.
--
-- Receipts written before this migration do not carry enough facts to make
-- that distinction. They remain replayable only for the same collection and
-- row during cutover. New receipts carry the exact request fingerprint: an
-- exact retry replays the durable receipt, while reusing the operation id for
-- altered facts is `key_conflict`, never false evidence of success.

alter table public.portal_member_sync_operations
  add column if not exists request_fingerprint text;

create or replace function public.portal_member_sync_fingerprint(p_facts jsonb)
returns text
language sql
security definer
set search_path = public
as $$
  select pg_catalog.encode(extensions.digest(p_facts::text, 'sha256'), 'hex');
$$;

create or replace function public.portal_member_sync_replay(
  p_user_id uuid,
  p_operation_id uuid,
  p_request_fingerprint text,
  p_coll text,
  p_row_id text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb;
  v_receipt_fingerprint text;
  v_receipt_coll text;
  v_receipt_row text;
begin
  select result, request_fingerprint, coll, row_id
    into v_result, v_receipt_fingerprint, v_receipt_coll, v_receipt_row
    from public.portal_member_sync_operations
   where user_id = p_user_id
     and operation_id = p_operation_id;

  if not found then
    return null;
  end if;

  if v_receipt_fingerprint is not null then
    if v_receipt_fingerprint is distinct from p_request_fingerprint then
      raise exception 'key_conflict';
    end if;
  elsif v_receipt_coll is distinct from p_coll
     or v_receipt_row is distinct from p_row_id then
    raise exception 'key_conflict';
  end if;

  return v_result;
end;
$$;

revoke execute on function public.portal_member_sync_fingerprint(jsonb)
  from public, anon, authenticated;
revoke execute on function public.portal_member_sync_replay(uuid, uuid, text, text, text)
  from public, anon, authenticated;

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
  v_request_fingerprint text;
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
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_journal_sync_write',
    'entry_id', p_entry_id,
    'body', p_body,
    'shared_at', extract(epoch from p_shared_at),
    'created_at', extract(epoch from p_created_at),
    'local_day', p_local_day,
    'deleted', p_deleted
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_journal_entries', p_entry_id::text
  );
  if v_existing is not null then
    return v_existing;
  end if;

  -- Independent operations for one member row serialize here. Without this
  -- admission lock, a delete of a row not yet present on the server could be
  -- inside its tombstone write while an upsert commits: neither write would
  -- wait on the other, and the result would not match either serial order.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_journal_entries:' || p_entry_id::text));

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
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_journal_entries', p_entry_id::text, v_request_fingerprint, v_result);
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
  p_deleted boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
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
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_record_sync_write',
    'item_id', p_item_id,
    'kind', p_kind,
    'title', p_title,
    'note', p_note,
    'occurred_on', p_occurred_on,
    'mira_shared', p_mira_shared,
    'created_at', extract(epoch from p_created_at),
    'deleted', p_deleted
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_health_items', p_item_id::text
  );
  if v_existing is not null then
    return v_existing;
  end if;

  -- Independent operations for one member row serialize here. Without this
  -- admission lock, a delete of a row not yet present on the server could be
  -- inside its tombstone write while an upsert commits: neither write would
  -- wait on the other, and the result would not match either serial order.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_health_items:' || p_item_id::text));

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
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_health_items', p_item_id::text, v_request_fingerprint, v_result);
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
  p_archived_at timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null then
    raise exception 'bad_habit_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_habit_sync_write',
    'habit_id', p_habit_id,
    'name', p_name,
    'small_version', p_small_version,
    'sort_order', p_sort_order,
    'created_at', extract(epoch from p_created_at),
    'archived_at', extract(epoch from p_archived_at)
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_habits', p_habit_id::text
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if p_name is null or btrim(p_name) = '' or char_length(p_name) > 200
     or (p_small_version is not null and char_length(p_small_version) > 200)
     or p_sort_order is null then
    raise exception 'bad_habit' using errcode = '22023';
  end if;

  insert into public.portal_habits (
    id, user_id, name, small_version, sort_order, created_at, archived_at
  ) values (
    p_habit_id, v_user, btrim(p_name), nullif(btrim(p_small_version), ''),
    p_sort_order, coalesce(p_created_at, now()), p_archived_at
  )
  on conflict (id) do update set
    name = excluded.name,
    small_version = excluded.small_version,
    sort_order = excluded.sort_order,
    archived_at = excluded.archived_at
    where public.portal_habits.user_id = v_user
  returning sync_revision into v_revision;

  if v_revision is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_habits', p_habit_id::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.portal_habit_tick_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_day date,
  p_done boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_result jsonb;
  v_row_key text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null or p_day is null or p_done is null then
    raise exception 'bad_habit_tick_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_habit_tick_write',
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_habit_logs', p_habit_id::text || ':' || p_day::text
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if not exists (
    select 1 from public.portal_habits
     where id = p_habit_id and user_id = v_user
  ) then
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_row_key := p_habit_id::text || ':' || p_day::text;
  if p_done then
    insert into public.portal_habit_logs (habit_id, user_id, day)
    values (p_habit_id, v_user, p_day)
    on conflict (habit_id, day) do update set
      user_id = public.portal_habit_logs.user_id
    returning sync_revision into v_revision;
  else
    delete from public.portal_habit_logs
     where habit_id = p_habit_id and day = p_day and user_id = v_user;
    -- An absent tick is the intended state too. The operation still needs
    -- a server-ordered receipt even when there was no row left to delete.
    v_revision := nextval('public.portal_sync_revision_seq');
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id,
    'day', p_day,
    'done', p_done
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_habit_logs', v_row_key, v_request_fingerprint, v_result);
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
  p_note text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_checkin_id uuid;
  v_result jsonb;
  v_mode text;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null or p_mira_reads is null then
    raise exception 'bad_checkin_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_checkin_sync_write',
    'day', p_day,
    'mood', p_mood,
    'energy', p_energy,
    'sensory_load', p_sensory_load,
    'mira_reads', p_mira_reads,
    'note', p_note
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_checkins', p_day::text
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if (p_mood is not null and p_mood not between 1 and 5)
     or (p_energy is not null and p_energy not between 1 and 5)
     or (p_sensory_load is not null and p_sensory_load not between 1 and 5) then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

  select day_mode into v_mode
    from public.portal_checkins
   where user_id = v_user and day = p_day;
  if p_mood is null and p_energy is null and p_sensory_load is null
     and nullif(btrim(p_note), '') is null and v_mode is null then
    raise exception 'bad_checkin' using errcode = '22023';
  end if;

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
  returning id, sync_revision into v_checkin_id, v_revision;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'checkin_id', v_checkin_id,
    'day', p_day
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_checkins', p_day::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

create or replace function public.portal_checkin_mode_write(
  p_operation_id uuid,
  p_day date,
  p_mode text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_result jsonb;
  v_has_content boolean;
  v_found boolean;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_day is null then
    raise exception 'bad_checkin_mode_write' using errcode = '22023';
  end if;
  if p_mode is not null and p_mode not in ('full', 'steady', 'low') then
    raise exception 'bad_day_mode' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_checkin_mode_write',
    'day', p_day,
    'mode', p_mode
  ));
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_checkins', p_day::text || ':mode'
  );
  if v_existing is not null then
    return v_existing;
  end if;

  if p_mode is not null then
    insert into public.portal_checkins (user_id, day, day_mode)
    values (v_user, p_day, p_mode)
    on conflict (user_id, day) do update set
      day_mode = excluded.day_mode
    returning sync_revision into v_revision;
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
       where user_id = v_user and day = p_day
      returning sync_revision into v_revision;
    elsif coalesce(v_found, false) then
      -- The mode was the only thing on the day. Clearing it leaves no
      -- check-in row at all; this is not a member hard-delete path.
      perform set_config('portal.allow_checkin_delete', 'on', true);
      delete from public.portal_checkins
       where user_id = v_user and day = p_day;
      perform set_config('portal.allow_checkin_delete', '', true);
      v_revision := nextval('public.portal_sync_revision_seq');
    else
      -- Clearing an absent mode is already the intended state.
      v_revision := nextval('public.portal_sync_revision_seq');
    end if;
  end if;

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
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_kinds text[];
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_line_id is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_guide_line_write',
    'line_id', p_line_id,
    'section', p_section,
    'kind', p_kind,
    'body', p_body,
    'mode', p_mode,
    'sort_order', p_sort_order,
    'source', p_source,
    'affirmed_at', extract(epoch from p_affirmed_at),
    'created_at', extract(epoch from p_created_at),
    'archived_at', extract(epoch from p_archived_at),
    'link_type', p_link_type,
    'link_ref', p_link_ref,
    'pair_id', p_pair_id,
    'provider_include', p_provider_include
  ));
  v_receipt := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_guide_lines', p_line_id::text
  );
  if v_receipt is not null then
    return v_receipt;
  end if;

  if p_section not in ('s1','s2','s3','s4','s5','s6','s7','s8','s9') then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;
  v_kinds := case p_section
    when 's1' then array['note','reason']
    when 's2' then array['reason']
    when 's3' then array['sign','move']
    when 's4' then array['move','note']
    when 's5' then array['sign','move']
    when 's6' then array['move','note','letter']
    else array['note']
  end;
  if not (p_kind = any(v_kinds))
     or nullif(btrim(coalesce(p_body, '')), '') is null
     or char_length(p_body) > 4000
     or coalesce(p_source, '') not in ('member', 'mira_proposed')
     or (p_section = 's6' and p_source = 'mira_proposed')
     or (p_mode is not null and (p_mode not in ('full','steady','low') or p_section <> 's4'))
     or (coalesce(p_provider_include, false) and p_section not in ('s5','s8','s9'))
     or ((p_link_type is null) <> (p_link_ref is null)) then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;

  -- A pair reference must stay inside the member's own guide. Whether it
  -- still names a live sign is a product display rule the core already
  -- applies; an archived sign may remain referenced by an archived move.
  if p_pair_id is not null and not exists (
    select 1 from public.portal_guide_lines
     where id = p_pair_id and user_id = v_user
  ) then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.portal_guide_lines
     where id = p_line_id and user_id is distinct from v_user
  ) then
    raise exception 'foreign_row' using errcode = '42501';
  end if;

  insert into public.portal_guide_lines as row (
    id, user_id, section, kind, body, mode, sort_order, pair_id,
    link_type, link_ref, provider_include, source, affirmed_at,
    created_at, archived_at
  ) values (
    p_line_id, v_user, p_section, p_kind, btrim(p_body), p_mode,
    coalesce(p_sort_order, 0), p_pair_id, p_link_type, p_link_ref,
    coalesce(p_provider_include, false), p_source,
    coalesce(p_affirmed_at, now()), coalesce(p_created_at, now()), p_archived_at
  )
  on conflict (id) do update set
    section = excluded.section,
    kind = excluded.kind,
    body = excluded.body,
    mode = excluded.mode,
    sort_order = excluded.sort_order,
    pair_id = excluded.pair_id,
    link_type = excluded.link_type,
    link_ref = excluded.link_ref,
    provider_include = excluded.provider_include,
    source = excluded.source,
    affirmed_at = excluded.affirmed_at,
    archived_at = excluded.archived_at;

  select sync_revision into v_revision
    from public.portal_guide_lines
   where id = p_line_id and user_id = v_user;

  v_receipt := jsonb_build_object(
    'line_id', p_line_id,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_guide_lines', p_line_id::text, v_request_fingerprint, v_receipt);
  return v_receipt;
end;
$$;

create or replace function public.portal_guide_section_write(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_request_fingerprint text;
  v_revision bigint;
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;
  if p_section not in ('s1','s2','s3','s4','s5','s6','s7','s8','s9')
     or (p_section = 's6' and p_mira_shared_at is not null) then
    raise exception 'invalid_guide_section' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_guide_section_write',
    'section', p_section,
    'mira_shared_at', extract(epoch from p_mira_shared_at)
  ));
  v_receipt := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_guide_sections', p_section
  );
  if v_receipt is not null then
    return v_receipt;
  end if;

  insert into public.portal_guide_sections as row (user_id, section, mira_shared_at)
  values (v_user, p_section, p_mira_shared_at)
  on conflict (user_id, section) do update
    set mira_shared_at = excluded.mira_shared_at;

  select sync_revision into v_revision
    from public.portal_guide_sections
   where user_id = v_user and section = p_section;

  v_receipt := jsonb_build_object(
    'section', p_section,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_guide_sections', p_section, v_request_fingerprint, v_receipt);
  return v_receipt;
end;
$$;

create or replace function public.portal_journey_privacy_write(
  p_operation_id uuid,
  p_part text,
  p_allowed boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_request_fingerprint text;
  v_revision bigint;
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_allowed is null
     or p_part not in ('mood_chart', 'milestones', 'journal', 'patterns') then
    raise exception 'invalid_journey_privacy' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));

  v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_journey_privacy_write',
    'part', p_part,
    'allowed', p_allowed
  ));
  v_receipt := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_members', 'journey:' || p_part
  );
  if v_receipt is not null then
    return v_receipt;
  end if;

  -- Four static updates keep the write surface column-exact; the member
  -- cannot use this consent RPC to alter profile fields.
  if p_part = 'mood_chart' then
    update public.portal_members
       set journey_mood_chart = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  elsif p_part = 'milestones' then
    update public.portal_members
       set journey_milestones = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  elsif p_part = 'journal' then
    update public.portal_members
       set journey_journal = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  else
    update public.portal_members
       set journey_patterns = p_allowed
     where user_id = v_user
    returning journey_sync_revision into v_revision;
  end if;

  if v_revision is null then
    raise exception 'member_not_found' using errcode = '42501';
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'part', p_part,
    'allowed', p_allowed,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (
    v_user, p_operation_id, 'portal_members', 'journey:' || p_part, v_request_fingerprint, v_result
  );
  return v_result;
end;
$$;
