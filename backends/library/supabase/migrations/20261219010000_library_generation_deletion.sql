-- ADR-0028/0029 migration 20261219010000: object deletion evidence is
-- generation-specific. Recompaction can retire one ciphertext generation while
-- the same keyed chunk's current rewrite generation remains live. Admission
-- must use the same current-generation deletion test as the storage path; an
-- obsolete generation's pending deletion must not make that live chunk
-- unusable.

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
        where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
          and (c.chunk_id is null
            or public.shelf_chunk_deletion_pending(mc.user_id, mc.chunk_id));
        if missing <> 0 then
          if exists (
            select 1 from public.shelf_manifest_chunks mc
            where mc.user_id = p_user_id and mc.manifest_id = p_manifest_id
              and public.shelf_chunk_deletion_pending(mc.user_id, mc.chunk_id)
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

comment on function public.shelf_apply_sync_write(uuid, uuid, text, uuid, text, bigint, text, uuid, text) is
  'Server-authoritative exact sync admission. Item upserts require an unexpired committed manifest whose current object generations are present and not themselves pending deletion.';
