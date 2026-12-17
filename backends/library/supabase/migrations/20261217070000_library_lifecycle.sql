-- Library ciphertext-object lifecycle: expired upload cleanup and the 30-day
-- Recently-deleted boundary. Deduplicated chunks expected by an open upload
-- are protected until that upload commits or is itself swept; rows in the
-- durable deletion outbox also prevent a later upload batch from depending on
-- bytes that are already being removed.

alter table public.shelf_manifests
  add column if not exists aborted_at timestamptz;
alter table public.shelf_manifests
  drop constraint if exists shelf_manifests_aborted_at_check;
alter table public.shelf_manifests
  add constraint shelf_manifests_aborted_at_check
  check ((state = 'aborted') = (aborted_at is not null));


-- Object-removal rows normally become claimable immediately. A row can be
-- delayed when a presigned PUT is still usable: such URLs are valid for at
-- most 900 seconds and cannot be revoked. `last_signed_at` is database-side
-- evidence of the latest issuance; the one-minute margin covers clock and
-- transport skew, making the drain boundary 16 minutes after issuance.
alter table public.shelf_object_deletions
  add column if not exists not_before timestamptz not null default now();
alter table public.shelf_manifest_chunks
  add column if not exists last_signed_at timestamptz;

create or replace function public.shelf_add_manifest_chunks(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunks jsonb
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  chunk_count integer;
  distinct_count integer;
  bad_count integer;
  total_count integer;
  conflicting integer;
  deleting integer;
  inserted integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state = 'committed' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' or manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_chunks) <> 'array' then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*), count(distinct value->>'chunkId'),
    count(*) filter (where
      coalesce(value->>'chunkId', '') !~ '^[0-9a-f]{64}$'
      or case
        when coalesce(value->>'sealedBytes', '') !~ '^[0-9]+$' then true
        when (value->>'sealedBytes')::bigint < 43 then true
        when (value->>'sealedBytes')::bigint > 262186 then true
        else false
      end
    )
    into chunk_count, distinct_count, bad_count
  from jsonb_array_elements(p_chunks);
  if chunk_count < 1 or chunk_count > 512 or distinct_count <> chunk_count or bad_count <> 0 then
    raise exception 'invalid_chunk_batch' using errcode = 'P0001';
  end if;
  select count(*) into conflicting
  from jsonb_array_elements(p_chunks) input
  join public.shelf_manifest_chunks existing on
    existing.user_id = p_user_id
    and existing.manifest_id = p_manifest_id
    and existing.chunk_id = input.value->>'chunkId'
    and existing.sealed_bytes <> (input.value->>'sealedBytes')::bigint;
  if conflicting <> 0 then raise exception 'operation_conflict' using errcode = 'P0001'; end if;
  select count(*) into deleting
  from jsonb_array_elements(p_chunks) input
  join public.shelf_object_deletions deletion on
    deletion.user_id = p_user_id
    and deletion.chunk_id = input.value->>'chunkId';
  if deleting <> 0 then raise exception 'chunk_deleting' using errcode = 'P0001'; end if;
  select count(*) into total_count from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id;
  if total_count + chunk_count - (
    select count(*)
    from jsonb_array_elements(p_chunks) input
    join public.shelf_manifest_chunks existing on
      existing.user_id = p_user_id
      and existing.manifest_id = p_manifest_id
      and existing.chunk_id = input.value->>'chunkId'
  ) > manifest.expected_chunks then
    raise exception 'manifest_overflow' using errcode = 'P0001';
  end if;
  insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
  select p_user_id, p_manifest_id, value->>'chunkId', (value->>'sealedBytes')::bigint
  from jsonb_array_elements(p_chunks)
  on conflict (user_id, manifest_id, chunk_id) do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;
revoke execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) from public, anon, authenticated;

create or replace function public.shelf_mark_chunk_sign(
  p_user_id uuid,
  p_manifest_id uuid,
  p_chunk_id text
) returns bigint
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  declared bigint;
begin
  if p_chunk_id is null or p_chunk_id !~ '^[0-9a-f]{64}$' then
    raise exception 'unexpected_chunk' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'manifest_not_found' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' then raise exception 'manifest_not_open' using errcode = 'P0001'; end if;
  if manifest.expires_at <= now() then
    raise exception 'manifest_expired' using errcode = 'P0001';
  end if;
  select sealed_bytes into declared from public.shelf_manifest_chunks
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id
  for update;
  if declared is null then raise exception 'unexpected_chunk' using errcode = 'P0001'; end if;
  if exists (
    select 1 from public.shelf_object_deletions
    where user_id = p_user_id and chunk_id = p_chunk_id
  ) then
    raise exception 'chunk_deleting' using errcode = 'P0001';
  end if;
  update public.shelf_manifest_chunks
  set last_signed_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id and chunk_id = p_chunk_id;
  return declared;
end $$;
revoke execute on function public.shelf_mark_chunk_sign(uuid, uuid, text) from public, anon, authenticated;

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
  select tombstoned_at into item_tombstoned from public.shelf_items
  where user_id = p_user_id and item_id = p_item_id;
  if not found then raise exception 'item_not_found' using errcode = 'P0001'; end if;
  if item_tombstoned is null then raise exception 'item_not_tombstoned' using errcode = 'P0001'; end if;
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before)
  select distinct c.user_id, c.chunk_id, c.object_key,
    greatest(now(), coalesce(signed.last_signed_at + interval '16 minutes', now()))
  from public.shelf_item_chunks ic
  join public.shelf_chunks c on c.user_id = ic.user_id and c.chunk_id = ic.chunk_id
  left join (
    select user_id, chunk_id, max(last_signed_at) as last_signed_at
    from public.shelf_manifest_chunks
    where user_id = p_user_id
    group by user_id, chunk_id
  ) signed on signed.user_id = ic.user_id and signed.chunk_id = ic.chunk_id
  where ic.user_id = p_user_id and ic.item_id = p_item_id
    and not exists (
      select 1 from public.shelf_item_chunks other
      where other.user_id = ic.user_id and other.chunk_id = ic.chunk_id
        and other.item_id <> ic.item_id
    )
    and not exists (
      select 1
      from public.shelf_manifest_chunks expected
      join public.shelf_manifests upload
        on upload.user_id = expected.user_id
       and upload.manifest_id = expected.manifest_id
      where expected.user_id = ic.user_id
        and expected.chunk_id = ic.chunk_id
        and upload.state = 'open'
    )
  on conflict (user_id, chunk_id) do nothing;
  get diagnostics prepared = row_count;
  delete from public.shelf_item_chunks
  where user_id = p_user_id and item_id = p_item_id;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_prepare_expired_upload(
  p_user_id uuid,
  p_manifest_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  manifest record;
  prepared integer;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into manifest from public.shelf_manifests
  where user_id = p_user_id and manifest_id = p_manifest_id for update;
  if not found then raise exception 'invalid_lifecycle' using errcode = 'P0001'; end if;
  if manifest.state <> 'open' then return 0; end if;
  if manifest.expires_at > now() then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  update public.shelf_manifests
  set state = 'aborted', aborted_at = now()
  where user_id = p_user_id and manifest_id = p_manifest_id;

  -- Queue the deterministic object key even when no ledger row exists: a PUT
  -- may have landed while its completion response was lost. Chunks still used
  -- by an item or expected by another open upload are never deleted here.
  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before)
  select distinct p_user_id, expected.chunk_id,
    'owner/' || p_user_id::text || '/chunks/' || expected.chunk_id,
    greatest(now(), coalesce(signed.last_signed_at + interval '16 minutes', now()))
  from public.shelf_manifest_chunks expected
  left join (
    select user_id, chunk_id, max(last_signed_at) as last_signed_at
    from public.shelf_manifest_chunks
    where user_id = p_user_id
    group by user_id, chunk_id
  ) signed on signed.user_id = expected.user_id and signed.chunk_id = expected.chunk_id
  where expected.user_id = p_user_id
    and expected.manifest_id = p_manifest_id
    and not exists (
      select 1 from public.shelf_item_chunks referenced
      where referenced.user_id = p_user_id
        and referenced.chunk_id = expected.chunk_id
    )
    and not exists (
      select 1
      from public.shelf_manifest_chunks other_expected
      join public.shelf_manifests other_upload
        on other_upload.user_id = other_expected.user_id
       and other_upload.manifest_id = other_expected.manifest_id
      where other_expected.user_id = p_user_id
        and other_expected.chunk_id = expected.chunk_id
        and other_expected.manifest_id <> p_manifest_id
        and other_upload.state = 'open'
    )
  on conflict (user_id, chunk_id) do nothing;
  get diagnostics prepared = row_count;
  return prepared;
end $$;
revoke execute on function public.shelf_prepare_expired_upload(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_prepare_item_retention(
  p_user_id uuid,
  p_item_id uuid
) returns integer
language plpgsql set search_path = pg_catalog, public as $$
declare
  item_tombstoned timestamptz;
begin
  select tombstoned_at into item_tombstoned from public.shelf_items
  where user_id = p_user_id and item_id = p_item_id;
  if not found or item_tombstoned is null or item_tombstoned + interval '30 days' > now() then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  return public.shelf_prepare_item_chunk_deletion(p_user_id, p_item_id);
end $$;
revoke execute on function public.shelf_prepare_item_retention(uuid, uuid) from public, anon, authenticated;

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
  item_count integer := 0;
  queued_count integer := 0;
begin
  if p_item_limit is null or p_item_limit < 1 or p_item_limit > 256
    or p_manifest_limit is null or p_manifest_limit < 1 or p_manifest_limit > 256 then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;

  for manifest in
    select user_id, manifest_id
    from public.shelf_manifests
    where state = 'open' and expires_at <= now()
    order by user_id, manifest_id
    limit p_manifest_limit
  loop
    select public.shelf_prepare_expired_upload(manifest.user_id, manifest.manifest_id)
      into prepared;
    upload_count := upload_count + 1;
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
    'retentionItems', item_count,
    'queuedChunks', queued_count,
    'hasMore',
      exists (
        select 1 from public.shelf_manifests
        where state = 'open' and expires_at <= now()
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

create or replace function public.shelf_object_deletion_users(
  p_after_user uuid,
  p_limit integer
) returns table(user_id uuid, has_more boolean)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 64 then
    raise exception 'invalid_lifecycle' using errcode = 'P0001';
  end if;
  return query
  with candidates as (
    select distinct d.user_id
    from public.shelf_object_deletions d
    where p_after_user is null or d.user_id > p_after_user
    order by d.user_id
    limit p_limit + 1
  ), numbered as (
    select candidates.user_id,
      row_number() over (order by candidates.user_id) as row_index,
      count(*) over () as candidate_count
    from candidates
  )
  select numbered.user_id, numbered.candidate_count > p_limit
  from numbered
  where numbered.row_index <= p_limit
  order by numbered.user_id;
end $$;
revoke execute on function public.shelf_object_deletion_users(uuid, integer) from public, anon, authenticated;


create or replace function public.shelf_claim_object_deletions(
  p_user_id uuid,
  p_lease_token uuid,
  p_limit integer,
  p_lease_seconds integer
) returns table(chunk_id text, object_key text)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_limit < 1 or p_limit > 64 or p_lease_seconds < 60 or p_lease_seconds > 900 then
    raise exception 'invalid_deletion_claim' using errcode = 'P0001';
  end if;
  return query
  with candidates as (
    select d.user_id, d.chunk_id
    from public.shelf_object_deletions d
    where d.user_id = p_user_id
      and d.not_before <= now()
      and (d.lease_expires_at is null or d.lease_expires_at <= now() or d.lease_token = p_lease_token)
    order by d.requested_at, d.chunk_id
    limit p_limit
    for update skip locked
  ), updated as (
    update public.shelf_object_deletions d
    set lease_token = p_lease_token,
      lease_expires_at = now() + make_interval(secs => p_lease_seconds)
    from candidates
    where d.user_id = candidates.user_id and d.chunk_id = candidates.chunk_id
    returning d.chunk_id, d.object_key
  )
  select updated.chunk_id, updated.object_key from updated;
end $$;
revoke execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) from public, anon, authenticated;

create or replace function public.shelf_begin_account_erasure(
  p_user_id uuid,
  p_operation_id uuid
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt public.shelf_erasure_operations%rowtype;
  chunk_total bigint;
  byte_total bigint;
begin
  if p_user_id is null or p_operation_id is null then
    raise exception 'invalid_erasure' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  select * into receipt from public.shelf_erasure_operations
  where user_id = p_user_id;
  if found then
    if receipt.operation_id <> p_operation_id then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return public.shelf_erasure_result(receipt);
  end if;

  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  -- Count and queue the union of ledgered chunks and chunks expected by an
  -- upload. A signed PUT may have landed while its completion response was
  -- lost, so the absence of a ledger row is not proof that no object exists.
  select count(*), coalesce(sum(coalesce(c.sealed_bytes, expected.sealed_bytes)), 0)
    into chunk_total, byte_total
  from (
    select chunk_id, sealed_bytes from public.shelf_chunks
    where user_id = p_user_id
  ) c
  full join (
    select chunk_id, max(sealed_bytes) as sealed_bytes
    from public.shelf_manifest_chunks
    where user_id = p_user_id
    group by chunk_id
  ) expected using (chunk_id);

  insert into public.shelf_object_deletions(user_id, chunk_id, object_key, not_before)
  with object_ids as (
    select chunk_id from public.shelf_chunks where user_id = p_user_id
    union
    select chunk_id from public.shelf_manifest_chunks where user_id = p_user_id
  )
  select p_user_id, object_ids.chunk_id,
    'owner/' || p_user_id::text || '/chunks/' || object_ids.chunk_id,
    greatest(now(), coalesce(signed.last_signed_at + interval '16 minutes', now()))
  from object_ids
  left join (
    select chunk_id, max(last_signed_at) as last_signed_at
    from public.shelf_manifest_chunks
    where user_id = p_user_id
    group by chunk_id
  ) signed on signed.chunk_id = object_ids.chunk_id
  on conflict (user_id, chunk_id) do update set
    object_key = excluded.object_key,
    not_before = greatest(public.shelf_object_deletions.not_before, excluded.not_before),
    lease_token = null,
    lease_expires_at = null;

  -- Explicit ordering makes the boundary auditable rather than depending on
  -- cascade order. Chunk rows are removed only after every reference table;
  -- their trigger deducts usage before the usage row itself disappears.
  delete from public.shelf_item_chunks where user_id = p_user_id;
  delete from public.shelf_manifest_chunks where user_id = p_user_id;
  delete from public.shelf_manifests where user_id = p_user_id;
  delete from public.shelf_sync_operations where user_id = p_user_id;
  delete from public.shelf_items where user_id = p_user_id;
  delete from public.shelf_collections where user_id = p_user_id;
  delete from public.shelf_devices where user_id = p_user_id;
  delete from public.shelf_keys where user_id = p_user_id;
  delete from public.shelf_rate_windows where user_id = p_user_id;
  delete from public.shelf_chunks where user_id = p_user_id;
  delete from public.shelf_usage where user_id = p_user_id;
  delete from public.shelf_accounts where user_id = p_user_id;

  insert into public.shelf_erasure_operations(
    user_id, operation_id, stage, chunk_count, sealed_bytes
  ) values (
    p_user_id, p_operation_id, 'objects_pending', chunk_total, byte_total
  );
  return jsonb_build_object(
    'stage', 'objects_pending',
    'chunkCount', chunk_total,
    'sealedBytes', byte_total
  );
end $$;
revoke execute on function public.shelf_begin_account_erasure(uuid, uuid) from public, anon, authenticated;

create or replace function public.shelf_finish_account_erasure(
  p_user_id uuid,
  p_operation_id uuid
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt public.shelf_erasure_operations%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into receipt from public.shelf_erasure_operations
  where user_id = p_user_id for update;
  if not found then raise exception 'erasure_not_found' using errcode = 'P0001'; end if;
  if receipt.operation_id <> p_operation_id then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'erasure_incomplete' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_object_deletions where user_id = p_user_id) then
    if receipt.stage = 'finished' then
      raise exception 'deletion_incomplete' using errcode = 'P0001';
    end if;
    return public.shelf_erasure_result(receipt);
  end if;
  if receipt.stage <> 'finished' then
    update public.shelf_erasure_operations
    set stage = 'finished', updated_at = now()
    where user_id = p_user_id
    returning * into receipt;
  end if;
  return public.shelf_erasure_result(receipt);
end $$;
revoke execute on function public.shelf_finish_account_erasure(uuid, uuid) from public, anon, authenticated;

grant execute on function public.shelf_add_manifest_chunks(uuid, uuid, jsonb) to service_role;
grant execute on function public.shelf_prepare_item_chunk_deletion(uuid, uuid) to service_role;
grant execute on function public.shelf_prepare_expired_upload(uuid, uuid) to service_role;
grant execute on function public.shelf_prepare_item_retention(uuid, uuid) to service_role;
grant execute on function public.shelf_prepare_lifecycle(integer, integer) to service_role;
grant execute on function public.shelf_object_deletion_users(uuid, integer) to service_role;
grant execute on function public.shelf_claim_object_deletions(uuid, uuid, integer, integer) to service_role;
grant execute on function public.shelf_mark_chunk_sign(uuid, uuid, text) to service_role;
grant execute on function public.shelf_begin_account_erasure(uuid, uuid) to service_role;
grant execute on function public.shelf_finish_account_erasure(uuid, uuid) to service_role;

comment on function public.shelf_prepare_expired_upload(uuid, uuid) is
  'Aborts one expired upload and queues deterministic ciphertext objects not protected by items or other open uploads.';
comment on function public.shelf_prepare_item_retention(uuid, uuid) is
  'Prepares one 30-day tombstoned Library item for ciphertext-object removal.';
comment on function public.shelf_prepare_lifecycle(integer, integer) is
  'Bounded preparation of expired uploads and 30-day tombstoned item object deletion.';
comment on function public.shelf_object_deletion_users(uuid, integer) is
  'Bounded keyset page of user identities with durable ciphertext-object deletion work.';
