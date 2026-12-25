-- ADR-0028/0029 migration 20261217110000: item sync admission follows the
-- recompaction invariant. A chunk id names one plaintext chunk independent of
-- its compression generation, so a committed manifest remains usable when the
-- ledger's valid rewrite generation has a different sealed byte length. The
-- byte length still binds upload completion and quota accounting at admission;
-- it is not the identity of an already-ledgered chunk.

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
        select state, item_id into manifest_state, manifest_item
        from public.shelf_manifests
        where user_id = p_user_id and manifest_id = p_manifest_id;
        if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
        if manifest_item <> p_target_id or manifest_state <> 'committed' then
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
        delete from public.shelf_item_chunks
        where user_id = p_user_id and item_id = p_target_id;
        insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
        select p_user_id, p_target_id, chunk_id
        from public.shelf_manifest_chunks
        where user_id = p_user_id and manifest_id = p_manifest_id
        on conflict do nothing;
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
  'Atomic conditional exact-once admission of sealed item/collection sync writes with per-member serialization and generation-independent chunk identity.';
