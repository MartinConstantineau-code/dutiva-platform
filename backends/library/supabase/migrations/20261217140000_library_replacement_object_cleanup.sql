-- ADR-0028/0029 migration 20261217140000: replacement admissions have object
-- lifetimes too. Before this migration the server replaced an item's mutable
-- chunk-reference set without durable evidence of which opaque chunks had been
-- removed, so old ciphertext objects could leak forever even though the new
-- item record was correct. Admission now captures exactly the removed
-- references, and item cleanup preparation uses those rows for live items
-- without ever capturing the item's current live content.

create or replace function public.shelf_apply_sync_write(
  p_user_id uuid,
  p_operation_id uuid,
  p_target_kind text,
  p_target_id uuid,
  p_write_kind text,
  p_base_revision bigint,
  p_ciphertext_base64 text,
  p_manifest_id uuid,
  p_payload_sha256 text
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt record;
  cipher bytea;
  existing_revision bigint;
  revision bigint;
  outcome text;
  hash bytea;
  manifest_state text;
  manifest_item uuid;
  manifest_expires timestamptz;
  manifest_orphaned timestamptz;
  missing integer;
begin
  if p_target_kind is null or p_target_kind not in ('item', 'collection')
    or p_write_kind is null or p_write_kind not in ('upsert', 'delete')
    or p_operation_id is null or p_target_id is null
    or p_base_revision is not null and p_base_revision < 1
    or p_payload_sha256 is null or p_payload_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_target_kind = 'collection' and p_manifest_id is not null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_write_kind = 'delete' and p_manifest_id is not null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if p_target_kind = 'item' and p_write_kind = 'upsert' and p_manifest_id is null then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  cipher := public.shelf_valid_ciphertext(p_target_kind, p_ciphertext_base64);
  hash := decode(p_payload_sha256, 'hex');

  -- This row lock is the per-member admission serialization point. Because it
  -- is held through commit, sequence order and commit order agree for writes
  -- admitted here; the high-watermark feed cannot pass a still-uncommitted
  -- lower revision.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into receipt from public.shelf_sync_operations
  where user_id = p_user_id and operation_id = p_operation_id;
  if found then
    if receipt.target_kind <> p_target_kind
      or receipt.target_id <> p_target_id
      or receipt.write_kind <> p_write_kind
      or receipt.payload_sha256 <> hash then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return jsonb_build_object(
      'outcome', receipt.outcome,
      'serverRevision', receipt.server_revision
    );
  end if;

  if p_target_kind = 'item' then
    select server_revision into existing_revision from public.shelf_items
    where user_id = p_user_id and item_id = p_target_id;
  else
    select server_revision into existing_revision from public.shelf_collections
    where user_id = p_user_id and collection_id = p_target_id;
  end if;

  if p_base_revision is distinct from existing_revision then
    outcome := 'conflict';
    revision := null;
  else
    outcome := 'applied';
    if p_target_kind = 'item' then
      if p_write_kind = 'upsert' then
        select state, item_id, expires_at, orphan_cleaned_at
        into manifest_state, manifest_item, manifest_expires, manifest_orphaned
        from public.shelf_manifests
        where user_id = p_user_id and manifest_id = p_manifest_id;
        if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
        if manifest_item <> p_target_id or manifest_state <> 'committed'
          or manifest_expires <= now() or manifest_orphaned is not null then
          raise exception 'upload_incomplete' using errcode = 'P0001';
        end if;
        -- Dedup identity is the keyed chunk id, not one compression
        -- generation's sealed length. A manifest declared before a valid
        -- recompaction remains complete when the ledger now points at that
        -- generation's different-sized ciphertext.
        select count(*) into missing
        from public.shelf_manifest_chunks mc
        left join public.shelf_chunks c
          on c.user_id = mc.user_id and c.chunk_id = mc.chunk_id
        left join public.shelf_object_deletions d
          on d.user_id = mc.user_id and d.chunk_id = mc.chunk_id
        where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
          and (c.chunk_id is null or d.chunk_id is not null);
        if missing <> 0 then
          if exists (
            select 1 from public.shelf_manifest_chunks mc
            join public.shelf_object_deletions d
              on d.user_id = mc.user_id and d.chunk_id = mc.chunk_id
            where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
          ) then
            raise exception 'chunk_deleting' using errcode = 'P0001';
          end if;
          raise exception 'upload_incomplete' using errcode = 'P0001';
        end if;
      end if;

      -- Use explicit insert/update rather than INSERT ON CONFLICT: PostgreSQL
      -- can fire both before-insert and before-update trigger paths for an
      -- upserted row, which would consume two feed revisions for one logical
      -- write. The member admission lock makes this check/write pair atomic.
      if existing_revision is null then
        insert into public.shelf_items(
          user_id, item_id, record_version, ciphertext, tombstoned_at, operation_id
        ) values (
          p_user_id, p_target_id, 2, cipher,
          case when p_write_kind = 'delete' then now() else null end,
          p_operation_id
        ) returning server_revision into revision;
      else
        update public.shelf_items set
          ciphertext = cipher,
          tombstoned_at = case when p_write_kind = 'delete' then now() else null end,
          operation_id = p_operation_id
        where user_id = p_user_id and item_id = p_target_id
        returning server_revision into revision;
      end if;

      if p_write_kind = 'upsert' then
        -- A replacement admission is the exact moment when the server knows
        -- which opaque chunk references stopped belonging to this item.
        -- Capture that difference before replacing the mutable reference set.
        -- Retained chunks are not cleanup; chunks reused by another live item
        -- or still-useful upload are handled by the ordinary protection pass.
        insert into public.shelf_item_object_cleanup(user_id, item_id, chunk_id, object_key)
        select old_refs.user_id, old_refs.item_id, old_refs.chunk_id,
          coalesce(
            ledger.object_key,
            'owner/' || old_refs.user_id::text || '/chunks/' || old_refs.chunk_id
          )
        from public.shelf_item_chunks old_refs
        left join public.shelf_chunks ledger
          on ledger.user_id = old_refs.user_id and ledger.chunk_id = old_refs.chunk_id
        where old_refs.user_id = p_user_id
          and old_refs.item_id = p_target_id
          and not exists (
            select 1
            from public.shelf_manifest_chunks replacement
            where replacement.user_id = p_user_id
              and replacement.manifest_id = p_manifest_id
              and replacement.chunk_id = old_refs.chunk_id
          )
        on conflict (user_id, item_id, chunk_id) do update set
          object_key = excluded.object_key,
          created_at = now(),
          completed_at = null
        where public.shelf_item_object_cleanup.completed_at is not null;
        delete from public.shelf_item_chunks
        where user_id = p_user_id and item_id = p_target_id;
        insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
        select p_user_id, p_target_id, chunk_id
        from public.shelf_manifest_chunks
        where user_id = p_user_id and manifest_id = p_manifest_id
        on conflict do nothing;
        update public.shelf_manifests
        set item_admitted_at = now()
        where user_id = p_user_id and manifest_id = p_manifest_id
          and item_admitted_at is null;
      end if;
    else
      if existing_revision is null then
        insert into public.shelf_collections(
          user_id, collection_id, record_version, ciphertext, tombstoned_at, operation_id
        ) values (
          p_user_id, p_target_id, 1, cipher,
          case when p_write_kind = 'delete' then now() else null end,
          p_operation_id
        ) returning server_revision into revision;
      else
        update public.shelf_collections set
          ciphertext = cipher,
          tombstoned_at = case when p_write_kind = 'delete' then now() else null end,
          operation_id = p_operation_id
        where user_id = p_user_id and collection_id = p_target_id
        returning server_revision into revision;
      end if;
    end if;
  end if;

  insert into public.shelf_sync_operations(
    user_id, operation_id, target_kind, target_id, write_kind,
    payload_sha256, outcome, server_revision
  ) values (
    p_user_id, p_operation_id, p_target_kind, p_target_id, p_write_kind,
    hash, outcome, revision
  );
  return jsonb_build_object('outcome', outcome, 'serverRevision', revision);
end $$;

revoke execute on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text)
  to service_role;
comment on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text) is
  'Atomic conditional exact-once admission of sealed item/collection sync writes with per-member serialization, generation-independent chunk identity and replacement object-cleanup capture.';

create or replace function public.shelf_prepare_item_chunk_deletion(
  p_user_id uuid,
  p_item_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  item_tombstoned timestamptz;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  -- Item admission uses this same account-row serialization point. Cleanup can
  -- therefore never mistake an in-flight admission for absent references.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  select tombstoned_at into item_tombstoned from public.shelf_items
  where user_id = p_user_id and item_id = p_item_id;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  if item_tombstoned is not null then
    -- Capture the item's opaque chunk list before removing its mutable latest
    -- references. Exact retry uses these durable rows, not the item's current
    -- state, to decide whether cleanup still has work.
    insert into public.shelf_item_object_cleanup(user_id, item_id, chunk_id, object_key)
    select ic.user_id, ic.item_id, ic.chunk_id,
      coalesce(
        ledger.object_key,
        'owner/' || ic.user_id::text || '/chunks/' || ic.chunk_id
      )
    from public.shelf_item_chunks ic
    left join public.shelf_chunks ledger
      on ledger.user_id = ic.user_id and ledger.chunk_id = ic.chunk_id
    where ic.user_id = p_user_id and ic.item_id = p_item_id
    on conflict (user_id, item_id, chunk_id) do update set
      object_key = excluded.object_key,
      created_at = now(),
      completed_at = null
    where public.shelf_item_object_cleanup.completed_at is not null;
    delete from public.shelf_item_chunks
    where user_id = p_user_id and item_id = p_item_id;
  end if;

  -- A chunk referenced by a non-tombstoned item is live content for that item;
  -- this item no longer owns a deletion obligation for it. References on
  -- tombstoned items do not complete cleanup: those rows are removed by their
  -- own tombstone preparation and must not become a circular reason to do nothing.
  update public.shelf_item_object_cleanup cleanup
  set completed_at = now()
  where cleanup.user_id = p_user_id
    and cleanup.item_id = p_item_id
    and cleanup.completed_at is null
    and exists (
      select 1
      from public.shelf_item_chunks referenced
      join public.shelf_items owner
        on owner.user_id = referenced.user_id
       and owner.item_id = referenced.item_id
      where referenced.user_id = p_user_id
        and referenced.chunk_id = cleanup.chunk_id
        and owner.tombstoned_at is null
    );

  -- Keep the cleanup row's object key aligned with the current ledger
  -- generation. A rewrite cannot occur while no live item references the
  -- chunk; when one already exists, deleting the current generation is the
  -- logical cleanup object.
  update public.shelf_item_object_cleanup cleanup
  set object_key = ledger.object_key
  from public.shelf_chunks ledger
  where cleanup.user_id = p_user_id
    and cleanup.item_id = p_item_id
    and cleanup.completed_at is null
    and ledger.user_id = cleanup.user_id
    and ledger.chunk_id = cleanup.chunk_id
    and ledger.object_key <> cleanup.object_key;

  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with pending_chunks as (
    select cleanup.chunk_id, cleanup.object_key,
      exists (
        select 1
        from public.shelf_item_chunks referenced
        join public.shelf_items owner
          on owner.user_id = referenced.user_id
         and owner.item_id = referenced.item_id
        where referenced.user_id = p_user_id
          and referenced.chunk_id = cleanup.chunk_id
          and owner.tombstoned_at is null
      ) as referenced,
      exists (
        select 1
        from public.shelf_manifest_chunks expected
        join public.shelf_manifests upload
          on upload.user_id = expected.user_id
         and upload.manifest_id = expected.manifest_id
        where expected.user_id = p_user_id
          and expected.chunk_id = cleanup.chunk_id
          and (
            upload.state = 'open'
            or (
              upload.state = 'committed'
              and upload.item_admitted_at is null
              and (
                upload.expires_at > now()
                or upload.orphan_cleaned_at is null
              )
            )
          )
      ) as upload_protected
    from public.shelf_item_object_cleanup cleanup
    where cleanup.user_id = p_user_id
      and cleanup.item_id = p_item_id
      and cleanup.completed_at is null
  )
  select p_user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, rows.chunk_id) + interval '16 minutes', now())),
    true
  from pending_chunks rows
  where not rows.referenced and not rows.upload_protected
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;
  get diagnostics prepared = row_count;
  return prepared;
end $$;

revoke execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) from public, anon, authenticated;
grant execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) to service_role;
comment on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) is
  'Service-only exact preparation of captured replacement or tombstoned-item object cleanup. Live item content is never captured as deletion evidence.';

-- Batched exact cleanup evidence keeps a second device from making one
-- mutation-shaped object-cleanup call for every ordinary live item it pulls.
-- Tombstones still call the mutation endpoint because their references are not
-- captured until preparation; live rows need that call only when replacement
-- evidence is actually pending.
alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account', 'put_recovery_key',
    'sign_rewrite', 'complete_rewrite', 'cleanup_status'
  ));

create or replace function public.shelf_claim_storage_rate(
  p_user_id uuid,
  p_action text
) returns boolean
language plpgsql set search_path = pg_catalog, public as $$
declare
  hourly integer;
  claimed integer;
begin
  hourly := case p_action
    when 'open_upload' then 60
    when 'add_chunks' then 600
    when 'sign_upload' then 5000
    when 'complete_chunk' then 5000
    when 'commit_upload' then 120
    when 'sign_download' then 10000
    when 'delete_item_chunks' then 120
    when 'sync_write' then 300
    when 'sync_feed' then 600
    when 'register_device' then 60
    when 'export' then 120
    when 'export_chunks' then 600
    when 'erase_account' then 12
    when 'put_recovery_key' then 60
    when 'sign_rewrite' then 5000
    when 'complete_rewrite' then 5000
    when 'cleanup_status' then 600
    else 0
  end;
  if hourly = 0 then return false; end if;
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  insert into public.shelf_rate_windows(user_id, action, window_started_at, request_count)
  values (p_user_id, p_action, now(), 1)
  on conflict (user_id, action) do update set
    window_started_at = case
      when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
        then now()
      else public.shelf_rate_windows.window_started_at
    end,
    request_count = case
      when public.shelf_rate_windows.window_started_at + interval '1 hour' <= now()
        then 1
      else case
        when public.shelf_rate_windows.request_count >= hourly then hourly + 1
        else public.shelf_rate_windows.request_count + 1
      end
    end
  returning request_count into claimed;
  return claimed <= hourly;
end $$;
revoke execute on function public.shelf_claim_storage_rate(uuid, text) from public, anon, authenticated;
grant execute on function public.shelf_claim_storage_rate(uuid, text) to service_role;

create or replace function public.shelf_item_object_cleanup_pending_many(
  p_user_id uuid,
  p_item_ids uuid[]
) returns table(item_id uuid, item_remaining bigint)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_user_id is null or p_item_ids is null
    or cardinality(p_item_ids) < 1 or cardinality(p_item_ids) > 200
    or array_position(p_item_ids, null) is not null then
    raise exception 'invalid_cleanup_status' using errcode = 'P0001';
  end if;
  perform 1 from public.shelf_accounts where user_id = p_user_id;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  return query
  select ids.item_id, count(cleanup.chunk_id)::bigint
  from (
    select distinct input_ids.item_id
    from unnest(p_item_ids) as input_ids(item_id)
  ) ids
  left join public.shelf_item_object_cleanup cleanup
    on cleanup.user_id = p_user_id
   and cleanup.item_id = ids.item_id
   and cleanup.completed_at is null
  group by ids.item_id;
end $$;
revoke execute on function public.shelf_item_object_cleanup_pending_many(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.shelf_item_object_cleanup_pending_many(uuid, uuid[]) to service_role;
comment on function public.shelf_item_object_cleanup_pending_many(uuid, uuid[]) is
  'Service-only batched exact pending object-cleanup counts for at most 200 Library items.';
