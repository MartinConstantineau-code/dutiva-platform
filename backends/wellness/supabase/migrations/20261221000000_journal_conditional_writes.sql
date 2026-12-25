-- Conditional journal writes on server-issued revisions.
--
-- The legacy seven-argument RPC remains during client cutover and keeps its
-- historic unconditional behavior, including its exact-receipt fingerprint.
-- The eight-argument form is the safe client contract: a write to a row the
-- server already holds must name the server revision the member's edit was
-- based on. A stale base is `sync_conflict`, never silent last-writer-wins.

-- Receipt lookup normally has one exact fingerprint. Journal admission needs
-- one narrow compatibility exception: a receipt written by the pre-conditional
-- seven-argument RPC cannot contain a base revision, because that fact did not
-- exist on the wire. The six-argument helper replays such a legacy receipt for
-- the upgraded retry's otherwise identical mutation facts. It does not weaken
-- new conditional receipts: those are stored under the base-bearing fingerprint,
-- so changing only the base remains `key_conflict`.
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
begin
  return public.portal_member_sync_replay(
    p_user_id, p_operation_id, p_request_fingerprint, p_coll, p_row_id, null
  );
end;
$$;

create or replace function public.portal_member_sync_replay(
  p_user_id uuid,
  p_operation_id uuid,
  p_request_fingerprint text,
  p_coll text,
  p_row_id text,
  p_compatible_legacy_fingerprint text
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
    if v_receipt_fingerprint is distinct from p_request_fingerprint
       and (p_compatible_legacy_fingerprint is null
            or v_receipt_fingerprint is distinct from p_compatible_legacy_fingerprint) then
      raise exception 'key_conflict';
    end if;
  elsif v_receipt_coll is distinct from p_coll
     or v_receipt_row is distinct from p_row_id then
    raise exception 'key_conflict';
  end if;

  return v_result;
end;
$$;

revoke execute on function public.portal_member_sync_replay(uuid, uuid, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.portal_member_sync_replay(uuid, uuid, text, text, text, text)
  from public, anon, authenticated;

create or replace function public.portal_journal_sync_write_impl(
  p_operation_id uuid,
  p_entry_id uuid,
  p_body text,
  p_shared_at timestamptz,
  p_created_at timestamptz,
  p_local_day date,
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
begin
  v_user := auth.uid();
  if v_user is null then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_entry_id is null or p_deleted is null
     or p_enforce_base is null then
    raise exception 'bad_journal_sync_write' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  -- Keep the legacy fingerprint byte-for-byte compatible with receipts
  -- written before conditional writes existed.
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_journal_sync_write',
    'entry_id', p_entry_id,
    'body', p_body,
    'shared_at', extract(epoch from p_shared_at),
    'created_at', extract(epoch from p_created_at),
    'local_day', p_local_day,
    'deleted', p_deleted
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_journal_sync_write',
      'entry_id', p_entry_id,
      'body', p_body,
      'shared_at', extract(epoch from p_shared_at),
      'created_at', extract(epoch from p_created_at),
      'local_day', p_local_day,
      'deleted', p_deleted,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_existing := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_journal_entries', p_entry_id::text,
    case when p_enforce_base then v_legacy_fingerprint end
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
    if p_enforce_base then
      select sync_revision into v_current
        from public.portal_journal_entries
       where id = p_entry_id and user_id = v_user
       for update;
      if found then
        if p_base_revision is distinct from v_current then
          raise exception 'sync_conflict' using errcode = '22023';
        end if;
        delete from public.portal_journal_entries
         where id = p_entry_id and user_id = v_user;
      elsif p_base_revision is not null and not exists (
        select 1 from public.portal_sync_tombstones
         where user_id = v_user
           and coll = 'portal_journal_entries'
           and row_id = p_entry_id::text
      ) then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    else
      delete from public.portal_journal_entries
       where id = p_entry_id and user_id = v_user;
    end if;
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

    if p_enforce_base then
      select sync_revision into v_current
        from public.portal_journal_entries
       where id = p_entry_id and user_id = v_user
       for update;
      if found then
        if p_base_revision is distinct from v_current then
          raise exception 'sync_conflict' using errcode = '22023';
        end if;
      elsif p_base_revision is not null then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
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
        and (not p_enforce_base
             or public.portal_journal_entries.sync_revision = p_base_revision)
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
    'entry_id', p_entry_id,
    'deleted', p_deleted
  );
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values (v_user, p_operation_id, 'portal_journal_entries', p_entry_id::text, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

revoke execute on function public.portal_journal_sync_write_impl(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint, boolean)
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
begin
  return public.portal_journal_sync_write_impl(
    p_operation_id, p_entry_id, p_body, p_shared_at, p_created_at,
    p_local_day, p_deleted, null, false
  );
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
set search_path = public
as $$
begin
  return public.portal_journal_sync_write_impl(
    p_operation_id, p_entry_id, p_body, p_shared_at, p_created_at,
    p_local_day, p_deleted, p_base_revision, true
  );
end;
$$;

revoke execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  from public, anon;
revoke execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint)
  from public, anon;
grant execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean)
  to authenticated;
grant execute on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint)
  to authenticated;

comment on function public.portal_journal_sync_write(uuid, uuid, text, timestamptz, timestamptz, date, boolean, bigint) is
  'Server-ordered conditional journal write. Exact operation receipts replay durable results; updates and deletes must name the authoritative base server revision, and stale writes fail with sync_conflict rather than silently overwriting another device.';
