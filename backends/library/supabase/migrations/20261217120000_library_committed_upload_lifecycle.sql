-- ADR-0028/0029 migration 20261217120000: committed uploads have an object
-- lifetime too. A committed manifest is evidence that ciphertext bytes reached
-- the object store, but it is not yet part of a hosted item until item sync is
-- admitted. Before this migration such a committed-but-unadmitted upload could
-- remain stored forever, and sync admission accepted it after expiry. The
-- backend now refuses expired manifests and sweeps their objects only after
-- every live item or still-useful upload reference is considered.

alter table public.shelf_manifests
add column orphan_cleaned_at timestamptz,
add column item_admitted_at timestamptz;
alter table public.shelf_manifests
add constraint shelf_manifests_orphan_cleaned_check
check (orphan_cleaned_at is null or state = 'committed');
alter table public.shelf_manifests
add constraint shelf_manifests_item_admitted_check
check (item_admitted_at is null or state = 'committed');
comment on column public.shelf_manifests.orphan_cleaned_at is
  'Lifecycle preparation evidence for an expired committed upload whose item metadata was never admitted. Object deletion rows remain the durable cleanup mechanism.';
comment on column public.shelf_manifests.item_admitted_at is
  'Durable evidence that an applied item upsert admission consumed this committed manifest. Chunk references cannot prove this because within-library deduplication lets chunks move between items.';
create index if not exists shelf_manifests_committed_orphan_idx
on public.shelf_manifests (expires_at, user_id, manifest_id)
where state = 'committed' and orphan_cleaned_at is null and item_admitted_at is null;

create or replace function public.shelf_prepare_committed_upload(
  p_user_id uuid,
  p_manifest_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  -- Item admission serializes on the account row. Take the same row before
  -- deciding that no admitted item exists so an admission which started before
  -- expiry cannot race cleanup preparation after it.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  if manifest.state <> 'committed' then return 0; end if;
  if manifest.expires_at > now() then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  if manifest.orphan_cleaned_at is not null then return 0; end if;
  if manifest.item_admitted_at is not null then return 0; end if;

  update public.shelf_manifests
  set orphan_cleaned_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;

  -- Queue object cleanup only when no admitted item and no still-useful upload
  -- depends on the chunk. An unexpired committed upload, or an expired
  -- committed upload whose own cleanup has not yet been prepared, is still
  -- useful evidence. Once that other upload is admitted, expires or is swept,
  -- its own lifecycle path either creates the item reference or queues the
  -- object. This deterministic handoff prevents mutually referencing expired
  -- uploads from either deleting a needed object or protecting it forever.
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before, delete_ledger)
  with expected_chunks as (
    select distinct expected.chunk_id,
      ledger.object_key,
      'owner/' || p_user_id::text || '/chunks/' || expected.chunk_id as canonical_key,
      exists (
        select 1 from public.shelf_item_chunks referenced
        where referenced.user_id = p_user_id
          and referenced.chunk_id = expected.chunk_id
      ) as referenced,
      exists (
        select 1
        from public.shelf_manifest_chunks other_expected
        join public.shelf_manifests other_upload
          on other_upload.user_id = other_expected.user_id
         and other_upload.manifest_id = other_expected.manifest_id
        where other_expected.user_id = p_user_id
          and other_expected.chunk_id = expected.chunk_id
          and other_expected.manifest_id <> p_manifest_id
          and (
            other_upload.state = 'open'
            or (
              other_upload.state = 'committed'
              and (
                other_upload.expires_at > now()
                or other_upload.orphan_cleaned_at is null
              )
            )
          )
      ) as upload_protected
    from public.shelf_manifest_chunks expected
    left join public.shelf_chunks ledger
      on ledger.user_id = p_user_id and ledger.chunk_id = expected.chunk_id
    where expected.user_id = p_user_id
      and expected.manifest_id = p_manifest_id
  ), deletion_rows as (
    select chunk_id, coalesce(object_key, canonical_key) as object_key, true as delete_ledger
    from expected_chunks
    where not referenced and not upload_protected
    union all
    select chunk_id, canonical_key, false
    from expected_chunks
    where object_key is not null and object_key <> canonical_key
  )
  select p_user_id, rows.chunk_id, rows.object_key,
    greatest(now(), coalesce(public.shelf_latest_chunk_sign(p_user_id, rows.chunk_id) + interval '16 minutes', now())),
    rows.delete_ledger
  from deletion_rows rows
  on conflict (user_id, object_key) do update set
    delete_ledger = public.shelf_object_deletions.delete_ledger or excluded.delete_ledger,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;
  get diagnostics prepared = row_count;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_committed_upload(uuid, uuid) from public, anon, authenticated;
grant execute on function public.shelf_prepare_committed_upload(uuid, uuid) to service_role;
comment on function public.shelf_prepare_committed_upload(uuid, uuid) is
  'Service-only lifecycle preparation for an expired committed upload whose item metadata was never admitted. Exact retry is a no-op after orphan_cleaned_at is written.';

create or replace function public.shelf_prepare_lifecycle(
  p_item_limit integer,
  p_manifest_limit integer
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  item record;
  prepared integer;
  upload_count integer := 0;
  committed_count integer := 0;
  item_count integer := 0;
  queued_count integer := 0;
begin
  if p_item_limit is null or p_item_limit < 1 or p_item_limit > 256
    or p_manifest_limit is null or p_manifest_limit < 1 or p_manifest_limit > 256 then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;

  for manifest in
    select candidates.user_id, candidates.manifest_id, candidates.state
    from (
      select user_id, manifest_id, state
      from public.shelf_manifests
      where state = 'open' and expires_at <= now()
      union all
      select user_id, manifest_id, state
      from public.shelf_manifests
      where state = 'committed'
        and expires_at <= now()
        and orphan_cleaned_at is null
        and item_admitted_at is null
    ) candidates
    order by candidates.user_id, candidates.manifest_id
    limit p_manifest_limit
  loop
    if manifest.state = 'open' then
      select public.shelf_prepare_expired_upload(manifest.user_id, manifest.manifest_id)
        into prepared;
      upload_count := upload_count + 1;
    else
      select public.shelf_prepare_committed_upload(manifest.user_id, manifest.manifest_id)
        into prepared;
      committed_count := committed_count + 1;
    end if;
    queued_count := queued_count + prepared;
  end loop;

  for item in
    select distinct i.user_id, i.item_id
    from public.shelf_items i
    where i.tombstoned_at is not null
      and i.tombstoned_at + interval '30 days' <= now()
      and exists (
        select 1 from public.shelf_item_chunks ic
        where ic.user_id = i.user_id and ic.item_id = i.item_id
      )
    order by i.user_id, i.item_id
    limit p_item_limit
  loop
    select public.shelf_prepare_item_retention(item.user_id, item.item_id)
      into prepared;
    item_count := item_count + 1;
    queued_count := queued_count + prepared;
  end loop;

  return jsonb_build_object(
    'expiredUploads', upload_count,
    'committedUploads', committed_count,
    'retentionItems', item_count,
    'queuedChunks', queued_count,
    'hasMore',
      exists (
        select 1 from public.shelf_manifests
        where state = 'open' and expires_at <= now()
      ) or exists (
        select 1 from public.shelf_manifests
        where state = 'committed'
          and expires_at <= now()
          and orphan_cleaned_at is null
          and item_admitted_at is null
      ) or exists (
        select 1
        from public.shelf_items i
        where i.tombstoned_at is not null
          and i.tombstoned_at + interval '30 days' <= now()
          and exists (
            select 1 from public.shelf_item_chunks ic
            where ic.user_id = i.user_id and ic.item_id = i.item_id
          )
      )
  );
end $$;
revoke execute on function public.shelf_prepare_lifecycle(integer, integer) from public, anon, authenticated;
grant execute on function public.shelf_prepare_lifecycle(integer, integer) to service_role;
comment on function public.shelf_prepare_lifecycle(integer, integer) is
  'Service-only bounded lifecycle preparation. Sweeps expired open uploads, expired committed-but-unadmitted uploads and 30-day item tombstones into the durable object-deletion outbox.';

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
  'Atomic conditional exact-once admission of sealed item/collection sync writes with per-member serialization and generation-independent chunk identity.';
