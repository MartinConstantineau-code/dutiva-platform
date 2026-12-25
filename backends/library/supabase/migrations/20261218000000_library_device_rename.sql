-- ADR-0028 migration 20261218000000: ciphertext device labels need a
-- self-serve correction path. The server still never sees a label; the client
-- seals the replacement under the library key and the database keeps only an
-- opaque exact-retry fingerprint.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account', 'put_recovery_key',
    'sign_rewrite', 'complete_rewrite', 'cleanup_status', 'rename_device'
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
    when 'rename_device' then 120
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

-- Durable device-operation receipts. `payload_sha256` is the endpoint's
-- canonical fingerprint of the encrypted rename, never the label plaintext.
create table if not exists public.shelf_device_operations (
  user_id uuid not null references public.shelf_accounts(user_id) on delete cascade,
  operation_id uuid not null,
  action text not null check (action in ('rename_device')),
  device_id uuid not null,
  payload_sha256 bytea not null check (octet_length(payload_sha256) = 32),
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);
alter table public.shelf_device_operations enable row level security;
drop policy if exists shelf_device_operations_select on public.shelf_device_operations;
create policy shelf_device_operations_select on public.shelf_device_operations
  for select to authenticated using ((select auth.uid()) = user_id);

create or replace function public.shelf_valid_device_label(
  p_label_ciphertext_base64 text
) returns bytea
language plpgsql immutable set search_path = pg_catalog as $$
declare
  bytes bytea;
begin
  if p_label_ciphertext_base64 is null
    or length(p_label_ciphertext_base64) % 4 <> 0
    or p_label_ciphertext_base64 !~ '^[A-Za-z0-9+/]*={0,2}$' then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  bytes := decode(p_label_ciphertext_base64, 'base64');
  -- Re-encoding rejects nonzero unused padding bits. PostgreSQL emits MIME
  -- line breaks; the transport contract is one continuous canonical line.
  if replace(encode(bytes, 'base64'), chr(10), '') <> p_label_ciphertext_base64
    or octet_length(bytes) < 40 or octet_length(bytes) > 1024 then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  return bytes;
end $$;
revoke execute on function public.shelf_valid_device_label(text) from public, anon, authenticated;

create or replace function public.shelf_rename_device(
  p_user_id uuid,
  p_operation_id uuid,
  p_device_id uuid,
  p_label_ciphertext_base64 text,
  p_payload_sha256 text
) returns text
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt record;
  cipher bytea;
  hash bytea;
  existing record;
begin
  if p_operation_id is null or p_device_id is null
    or p_payload_sha256 is null or p_payload_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  cipher := public.shelf_valid_device_label(p_label_ciphertext_base64);
  hash := decode(p_payload_sha256, 'hex');

  -- The account row lock serializes device mutations for one member through
  -- commit. Exact retry evidence is therefore independent of endpoint workers.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into receipt from public.shelf_device_operations
  where user_id = p_user_id and operation_id = p_operation_id;
  if found then
    if receipt.action <> 'rename_device'
      or receipt.device_id <> p_device_id
      or receipt.payload_sha256 <> hash then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return 'replayed';
  end if;

  select label_ciphertext, revoked_at into existing
  from public.shelf_devices
  where user_id = p_user_id and device_id = p_device_id;
  if not found then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  if existing.revoked_at is not null then
    raise exception 'device_revoked' using errcode = 'P0001';
  end if;

  update public.shelf_devices
  set label_ciphertext = cipher
  where user_id = p_user_id and device_id = p_device_id;

  insert into public.shelf_device_operations(
    user_id, operation_id, action, device_id, payload_sha256
  ) values (
    p_user_id, p_operation_id, 'rename_device', p_device_id, hash
  );
  return 'renamed';
end $$;
revoke execute on function public.shelf_rename_device(uuid, uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.shelf_rename_device(uuid, uuid, uuid, text, text) to service_role;

comment on table public.shelf_device_operations is
  'Exact-retry receipts for opaque Library device operations; stores ids and hashes, never label plaintext.';
comment on function public.shelf_rename_device(uuid, uuid, uuid, text, text) is
  'Exact-retry replacement of one active Library device ciphertext label; stores no key material or plaintext label.';
