-- Library wrapped recovery-code envelope writes. The envelope ciphertext is
-- written only through a service RPC after member/device checks; durable
-- operation receipts are separate from the mutable latest envelope so exact
-- retry remains stable even after a later recovery-code replacement.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account', 'put_recovery_key'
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

create table if not exists public.shelf_key_operations (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  operation_id uuid not null,
  payload_sha256 bytea not null check (octet_length(payload_sha256) = 32),
  outcome text not null check (outcome in ('inserted', 'replaced')),
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);
alter table public.shelf_key_operations enable row level security;
drop policy if exists shelf_key_operations_select on public.shelf_key_operations;
create policy shelf_key_operations_select on public.shelf_key_operations
  for select to authenticated using ((select auth.uid()) = user_id);

create or replace function public.shelf_valid_recovery_key(
  p_ciphertext_base64 text
) returns bytea
language plpgsql immutable set search_path = pg_catalog as $$
declare
  bytes bytea;
begin
  if p_ciphertext_base64 is null
    or length(p_ciphertext_base64) % 4 <> 0
    or p_ciphertext_base64 !~ '^[A-Za-z0-9+/]*={0,2}$' then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  bytes := decode(p_ciphertext_base64, 'base64');
  -- PostgreSQL's encoder emits MIME line breaks; the transport contract is
  -- one continuous canonical base64 value, so strip only generated newlines
  -- before the canonical comparison.
  if replace(encode(bytes, 'base64'), chr(10), '') <> p_ciphertext_base64 then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  if octet_length(bytes) < 32 or octet_length(bytes) > 4096 then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  return bytes;
end $$;
revoke execute on function public.shelf_valid_recovery_key(text) from public, anon, authenticated;

create or replace function public.shelf_put_recovery_key(
  p_user_id uuid,
  p_operation_id uuid,
  p_ciphertext_base64 text,
  p_payload_sha256 text
) returns jsonb
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt record;
  cipher bytea;
  hash bytea;
  outcome text;
begin
  if p_user_id is null or p_operation_id is null
    or p_payload_sha256 is null or p_payload_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;
  cipher := public.shelf_valid_recovery_key(p_ciphertext_base64);
  hash := decode(p_payload_sha256, 'hex');
  if hash <> sha256(cipher) then
    raise exception 'invalid_write' using errcode = 'P0001';
  end if;

  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into receipt from public.shelf_key_operations
  where user_id = p_user_id and operation_id = p_operation_id;
  if found then
    if receipt.payload_sha256 <> hash then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return jsonb_build_object('outcome', receipt.outcome);
  end if;

  if exists (select 1 from public.shelf_keys where user_id = p_user_id) then
    outcome := 'replaced';
    update public.shelf_keys
    set format = 1, ciphertext = cipher, updated_at = now()
    where user_id = p_user_id;
  else
    outcome := 'inserted';
    insert into public.shelf_keys(user_id, format, ciphertext)
    values (p_user_id, 1, cipher);
  end if;

  insert into public.shelf_key_operations(
    user_id, operation_id, payload_sha256, outcome
  ) values (
    p_user_id, p_operation_id, hash, outcome
  );
  return jsonb_build_object('outcome', outcome);
end $$;
revoke execute on function public.shelf_put_recovery_key(uuid, uuid, text, text) from public, anon, authenticated;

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
  delete from public.shelf_key_operations where user_id = p_user_id;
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

revoke all on public.shelf_key_operations from public, anon, authenticated;
grant select on public.shelf_key_operations to authenticated;
grant select, insert, update, delete on public.shelf_key_operations to service_role;
grant execute on function public.shelf_valid_recovery_key(text) to service_role;
grant execute on function public.shelf_put_recovery_key(uuid, uuid, text, text) to service_role;
grant execute on function public.shelf_begin_account_erasure(uuid, uuid) to service_role;

comment on table public.shelf_key_operations is 'Durable exact-retry receipts for wrapped recovery-envelope writes; no recovery code or unwrapped key.';
comment on function public.shelf_put_recovery_key(uuid, uuid, text, text) is
  'Stores one wrapped recovery-code envelope exactly once per operation id.';
