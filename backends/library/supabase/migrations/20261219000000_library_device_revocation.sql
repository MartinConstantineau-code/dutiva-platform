-- ADR-0028 migration 20261219000000: device inventory already carries
-- `revoked_at`; this adds the exact-retry service primitive that sets it. The
-- revocation is an access-control/housekeeping boundary for the current
-- registration only. Because device ids are client-generated and every hosted
-- device shares the library key, it is not key-compromise remediation and it
-- deletes neither local files nor ciphertext objects.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device', 'export', 'export_chunks', 'erase_account', 'put_recovery_key',
    'sign_rewrite', 'complete_rewrite', 'cleanup_status', 'rename_device', 'revoke_device'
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
    when 'revoke_device' then 120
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

alter table public.shelf_device_operations drop constraint if exists shelf_device_operations_action_check;
alter table public.shelf_device_operations add constraint shelf_device_operations_action_check
  check (action in ('rename_device', 'revoke_device'));

create or replace function public.shelf_revoke_device(
  p_user_id uuid,
  p_operation_id uuid,
  p_device_id uuid,
  p_payload_sha256 text
) returns text
language plpgsql set search_path = pg_catalog, public as $$
declare
  receipt record;
  hash bytea;
  existing record;
begin
  if p_operation_id is null or p_device_id is null
    or p_payload_sha256 is null or p_payload_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  hash := decode(p_payload_sha256, 'hex');

  -- The account row lock serializes device mutations for one member through
  -- commit. Exact retry evidence is therefore independent of endpoint workers.
  perform 1 from public.shelf_accounts where user_id = p_user_id for update;
  if not found then raise exception 'account_required' using errcode = 'P0001'; end if;

  select * into receipt from public.shelf_device_operations
  where user_id = p_user_id and operation_id = p_operation_id;
  if found then
    if receipt.action <> 'revoke_device'
      or receipt.device_id <> p_device_id
      or receipt.payload_sha256 <> hash then
      raise exception 'operation_conflict' using errcode = 'P0001';
    end if;
    return 'replayed';
  end if;

  select revoked_at into existing
  from public.shelf_devices
  where user_id = p_user_id and device_id = p_device_id;
  if not found then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  if existing.revoked_at is not null then
    raise exception 'device_revoked' using errcode = 'P0001';
  end if;

  update public.shelf_devices
  set revoked_at = now()
  where user_id = p_user_id and device_id = p_device_id;

  insert into public.shelf_device_operations(
    user_id, operation_id, action, device_id, payload_sha256
  ) values (
    p_user_id, p_operation_id, 'revoke_device', p_device_id, hash
  );
  return 'revoked';
end $$;
revoke execute on function public.shelf_revoke_device(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.shelf_revoke_device(uuid, uuid, uuid, text) to service_role;

comment on function public.shelf_revoke_device(uuid, uuid, uuid, text) is
  'Exact-retry revocation of one Library device registration; stores no key material and does not claim key-compromise remediation.';
