-- Conditional health-record writes on server-issued revisions.
--
-- The legacy nine-argument RPC remains during client cutover and keeps its
-- historic unconditional behavior, including its exact-receipt fingerprint.
-- The ten-argument form is the safe client contract: a write to a row the
-- server already holds must name the server revision the member's change was
-- based on. A stale base is `sync_conflict`, never silent last-writer-wins.
--
-- Receipt lookup uses the shared compatibility exception established for
-- journal admission: a receipt written by the pre-conditional nine-argument
-- RPC cannot contain a base revision, because that fact did not exist on the
-- wire. The helper replays such a legacy receipt for the upgraded retry's
-- otherwise identical mutation facts. It does not weaken new conditional
-- receipts: those are stored under the base-bearing fingerprint; changing only the base remains `key_conflict`.

create or replace function public.portal_record_sync_write_impl(
  p_operation_id uuid,
  p_item_id uuid,
  p_kind text,
  p_title text,
  p_note text,
  p_occurred_on date,
  p_mira_shared boolean,
  p_created_at timestamptz,
  p_deleted boolean,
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
  v_detail jsonb;
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_item_id is null or p_deleted is null
     or p_enforce_base is null then
    raise exception 'bad_record_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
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
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_record_sync_write',
      'item_id', p_item_id,
      'kind', p_kind,
      'title', p_title,
      'note', p_note,
      'occurred_on', p_occurred_on,
      'mira_shared', p_mira_shared,
      'created_at', extract(epoch from p_created_at),
      'deleted', p_deleted,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_health_items', p_item_id::text,
    case when p_enforce_base then v_legacy_fingerprint end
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
    if p_enforce_base then
      select sync_revision into v_current
        from public.portal_health_items
       where id = p_item_id and user_id = v_user
       for update;
      if found then
        if p_base_revision is distinct from v_current then
          raise exception 'sync_conflict' using errcode = '22023';
        end if;
        delete from public.portal_health_items
         where id = p_item_id and user_id = v_user;
      elsif p_base_revision is not null and not exists (
        select 1 from public.portal_sync_tombstones
         where user_id = v_user
           and coll = 'portal_health_items'
           and row_id = p_item_id::text
      ) then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    else
      delete from public.portal_health_items
       where id = p_item_id and user_id = v_user;
    end if;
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

    if p_enforce_base then
      select sync_revision into v_current
        from public.portal_health_items
       where id = p_item_id and user_id = v_user
       for update;
      if found then
        if p_base_revision is distinct from v_current then
          raise exception 'sync_conflict' using errcode = '22023';
        end if;
      elsif p_base_revision is not null then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    end if;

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
        and (not p_enforce_base
             or public.portal_health_items.sync_revision = p_base_revision)
    returning sync_revision into v_revision;

    if v_revision is null then
      if p_enforce_base then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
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

revoke execute on function public.portal_record_sync_write_impl(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint, boolean)
  from public, anon, authenticated;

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
begin
  return public.portal_record_sync_write_impl(
    p_operation_id, p_item_id, p_kind, p_title, p_note, p_occurred_on,
    p_mira_shared, p_created_at, p_deleted, null, false
  );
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
set search_path = public
as $$
begin
  return public.portal_record_sync_write_impl(
    p_operation_id, p_item_id, p_kind, p_title, p_note, p_occurred_on,
    p_mira_shared, p_created_at, p_deleted, p_base_revision, true
  );
end;
$$;

revoke execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  from public, anon;
revoke execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint)
  from public, anon;
grant execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean)
  to authenticated;
grant execute on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint)
  to authenticated;

comment on function public.portal_record_sync_write(uuid, uuid, text, text, text, date, boolean, timestamptz, boolean, bigint) is
  'Server-ordered conditional health-record write. Exact operation receipts replay durable results; updates and deletes must name the authoritative base server revision, and stale writes fail with sync_conflict rather than silently overwriting another device.';
