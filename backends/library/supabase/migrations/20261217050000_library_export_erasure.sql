-- Library ciphertext export and account-data erasure. Export returns only the
-- ciphertext and opaque lifecycle/quota metadata the server is permitted to
-- hold. Erasure first moves every chunk object into the durable deletion
-- outbox, then removes the member's database rows in one transaction; object
-- removal itself remains an external retryable effect.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account'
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

-- One durable erasure receipt per member identity. The row deliberately has no
-- account foreign key: it is the minimal operational evidence needed to finish
-- object cleanup after the account rows have already been removed.
create table if not exists public.shelf_erasure_operations (
  user_id uuid primary key,
  operation_id uuid not null,
  stage text not null check (stage in ('objects_pending', 'finished')),
  chunk_count bigint not null check (chunk_count >= 0),
  sealed_bytes bigint not null check (sealed_bytes >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.shelf_erasure_operations enable row level security;

create or replace function public.shelf_export_metadata(
  p_user_id uuid
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  result jsonb;
begin
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  select jsonb_build_object(
    'allowanceBytes', a.allowance_bytes,
    'storedBytes', coalesce(u.stored_bytes, 0),
    'usageUpdatedAt', u.updated_at,
    'devices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'deviceId', d.device_id,
        'labelCiphertext', replace(encode(d.label_ciphertext, 'base64'), chr(10), ''),
        'registeredAt', d.registered_at,
        'revokedAt', d.revoked_at
      ) order by d.registered_at, d.device_id)
      from public.shelf_devices d
      where d.user_id = p_user_id
    ), '[]'::jsonb),
    'recoveryKey', (
      select jsonb_build_object(
        'format', k.format,
        'ciphertext', replace(encode(k.ciphertext, 'base64'), chr(10), ''),
        'createdAt', k.created_at,
        'updatedAt', k.updated_at
      )
      from public.shelf_keys k
      where k.user_id = p_user_id
    )
  ) into result
  from public.shelf_accounts a
  left join public.shelf_usage u on u.user_id = a.user_id
  where a.user_id = p_user_id;
  return result;
end $$;
revoke execute on function public.shelf_export_metadata(uuid) from public, anon, authenticated;

create or replace function public.shelf_export_chunks(
  p_user_id uuid,
  p_after_chunk text,
  p_limit integer
) returns table(
  chunk_id text,
  object_key text,
  sealed_bytes bigint,
  has_more boolean
)
language plpgsql set search_path = pg_catalog, public as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 256
    or (p_after_chunk is not null and p_after_chunk !~ '^[0-9a-f]{64}$') then
    raise exception 'invalid_export' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  return query
  with candidates as (
    select c.chunk_id, c.object_key, c.sealed_bytes
    from public.shelf_chunks c
    where c.user_id = p_user_id
      and (p_after_chunk is null or c.chunk_id > p_after_chunk)
    order by c.chunk_id
    limit p_limit + 1
  ), numbered as (
    select candidates.*,
      row_number() over (order by candidates.chunk_id) as row_index,
      count(*) over () as candidate_count
    from candidates
  )
  select numbered.chunk_id, numbered.object_key, numbered.sealed_bytes,
    numbered.candidate_count > p_limit
  from numbered
  where numbered.row_index <= p_limit
  order by numbered.chunk_id;
end $$;
revoke execute on function public.shelf_export_chunks(uuid, text, integer) from public, anon, authenticated;

create or replace function public.shelf_erasure_result(
  receipt public.shelf_erasure_operations
) returns jsonb
language plpgsql immutable set search_path = pg_catalog as $$
begin
  return jsonb_build_object(
    'stage', receipt.stage,
    'chunkCount', receipt.chunk_count,
    'sealedBytes', receipt.sealed_bytes
  );
end $$;
revoke execute on function public.shelf_erasure_result(public.shelf_erasure_operations)
  from public, anon, authenticated;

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

  select count(*), coalesce(sum(sealed_bytes), 0) into chunk_total, byte_total
  from public.shelf_chunks
  where user_id = p_user_id;

  insert into public.shelf_object_deletions(user_id, chunk_id, object_key)
  select user_id, chunk_id, object_key
  from public.shelf_chunks
  where user_id = p_user_id
  on conflict (user_id, chunk_id) do nothing;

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
    raise exception 'deletion_incomplete' using errcode = 'P0001';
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

revoke all on public.shelf_erasure_operations from public, anon, authenticated;
grant select, insert, update, delete on public.shelf_erasure_operations to service_role;
grant execute on function public.shelf_claim_storage_rate(uuid, text) to service_role;
grant execute on function public.shelf_export_metadata(uuid) to service_role;
grant execute on function public.shelf_export_chunks(uuid, text, integer) to service_role;
grant execute on function public.shelf_begin_account_erasure(uuid, uuid) to service_role;
grant execute on function public.shelf_finish_account_erasure(uuid, uuid) to service_role;

comment on table public.shelf_erasure_operations is
  'Minimal exact-retry evidence for Library account-data erasure while ciphertext object cleanup completes.';
comment on function public.shelf_export_metadata(uuid) is
  'Ciphertext-only Library account metadata export: encrypted labels/keys plus quota and lifecycle metadata.';
comment on function public.shelf_export_chunks(uuid, text, integer) is
  'Bounded opaque chunk-object export page for one Library member.';
comment on function public.shelf_begin_account_erasure(uuid, uuid) is
  'Atomically queues every ciphertext object and removes Library database rows for one member.';
comment on function public.shelf_finish_account_erasure(uuid, uuid) is
  'Marks exact erasure evidence finished only after the object-deletion outbox is empty.';
