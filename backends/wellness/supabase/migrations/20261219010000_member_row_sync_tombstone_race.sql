-- Close the delete/upsert tombstone race in member-row sync.
--
-- A BEFORE INSERT trigger can check the tombstone, then wait behind a row
-- being deleted by a concurrent transaction. PostgreSQL does not run that
-- trigger again when the wait ends, so without an AFTER write recheck the
-- upsert can resurrect the row after the delete committed. The AFTER check
-- runs after conflict resolution and raises inside the upsert transaction,
-- rolling its row write back. The BEFORE checks stay as the immediate error
-- path. These triggers also guard legacy direct writes for existing-row
-- conflicts, while the server-ordered RPCs below serialize row admission before
-- writing so a delete of a not-yet-present row cannot bypass the tombstone
-- barrier.

drop trigger if exists portal_journal_entries_deleted_after_check on public.portal_journal_entries;
create trigger portal_journal_entries_deleted_after_check
  after insert or update on public.portal_journal_entries
  for each row execute function public.portal_journal_entries_block_deleted();

drop trigger if exists portal_health_items_deleted_after_check on public.portal_health_items;
create trigger portal_health_items_deleted_after_check
  after insert or update on public.portal_health_items
  for each row execute function public.portal_member_row_block_deleted();

-- Serialize independent server-ordered operations for the same member row.
-- Exact receipt retries return before taking this lock; new delete and upsert
-- admissions cannot overlap in a way that bypasses the tombstone check.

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
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_journal_entries', p_entry_id, v_result);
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
  insert into public.portal_member_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, 'portal_health_items', p_item_id, v_result);
  return v_result;
end;
$$;
