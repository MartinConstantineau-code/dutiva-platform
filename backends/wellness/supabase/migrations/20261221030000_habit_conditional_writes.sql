-- Conditional habit writes on server-issued revisions.
--
-- The legacy seven-argument RPC remains during client cutover and keeps its
-- historic unconditional behavior, including its exact-receipt fingerprint.
-- The eight-argument form is the safe client contract: a write to a habit the
-- server already holds must name the server revision the member's change was
-- based on. A stale base is `sync_conflict`, never silent last-writer-wins.
--
-- Receipt lookup uses the shared compatibility exception established for the
-- other member rows: a receipt written by a pre-conditional RPC cannot
-- contain a base revision, because that fact did not exist on the wire. The
-- helper replays such a legacy receipt for the upgraded retry's otherwise
-- identical mutation facts. It does not weaken new conditional receipts:
-- those are stored under the base-bearing fingerprint; changing only the base remains `key_conflict`.

create or replace function public.portal_habit_sync_write_impl(
  p_operation_id uuid,
  p_habit_id uuid,
  p_name text,
  p_small_version text,
  p_sort_order integer,
  p_created_at timestamptz,
  p_archived_at timestamptz,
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
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_habit_id is null or p_enforce_base is null then
    raise exception 'bad_habit_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_habit_sync_write',
    'habit_id', p_habit_id,
    'name', p_name,
    'small_version', p_small_version,
    'sort_order', p_sort_order,
    'created_at', extract(epoch from p_created_at),
    'archived_at', extract(epoch from p_archived_at)
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_habit_sync_write',
      'habit_id', p_habit_id,
      'name', p_name,
      'small_version', p_small_version,
      'sort_order', p_sort_order,
      'created_at', extract(epoch from p_created_at),
      'archived_at', extract(epoch from p_archived_at),
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_habits', p_habit_id::text,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_existing is not null then
    return v_existing;
  end if;

  -- Independent operations for one member row serialize here before either
  -- the compare-write check or the upsert.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_habits:' || p_habit_id::text));
  if p_enforce_base then
    select sync_revision into v_current
      from public.portal_habits
     where user_id = v_user and id = p_habit_id
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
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
      and (not p_enforce_base
           or public.portal_habits.sync_revision = p_base_revision)
  returning sync_revision into v_revision;

  if v_revision is null then
    if p_enforce_base then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'habit_id', p_habit_id
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_habits', p_habit_id::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

-- The pre-conditional seven-argument contract remains during client cutover.
create or replace function public.portal_habit_sync_write(
  p_operation_id uuid,
  p_habit_id uuid,
  p_name text,
  p_small_version text,
  p_sort_order integer,
  p_created_at timestamptz,
  p_archived_at timestamptz
) returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_sync_write_impl(
    p_operation_id, p_habit_id, p_name, p_small_version, p_sort_order,
    p_created_at, p_archived_at, null, false
  );
$$;

-- The conditional client contract.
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
language sql
security definer
set search_path = public
as $$
  select public.portal_habit_sync_write_impl(
    p_operation_id, p_habit_id, p_name, p_small_version, p_sort_order,
    p_created_at, p_archived_at, p_base_revision, true
  );
$$;

revoke execute on function public.portal_habit_sync_write_impl(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint, boolean)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  from public, anon, authenticated;
revoke execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint)
  from public, anon, authenticated;
grant execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz)
  to authenticated;
grant execute on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint)
  to authenticated;

comment on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz) is
  'Legacy unconditional idempotent habit admission during client cutover.';
comment on function public.portal_habit_sync_write(uuid, uuid, text, text, integer, timestamptz, timestamptz, bigint) is
  'Conditional habit admission on the authoritative server revision; stale bases are sync_conflict.';
