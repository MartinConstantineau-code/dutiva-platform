-- Library device registration. Device labels are ciphertext; no pairing key or
-- unwrapped library key crosses this RPC. Client-generated device ids make a
-- lost response retryable: repeating the same id and label returns the existing
-- registration, while a different label or a revoked id fails closed.

alter table public.shelf_rate_windows drop constraint if exists shelf_rate_windows_action_check;
alter table public.shelf_rate_windows add constraint shelf_rate_windows_action_check
  check (action in (
    'open_upload', 'add_chunks', 'sign_upload', 'complete_chunk',
    'commit_upload', 'sign_download', 'delete_item_chunks', 'sync_write', 'sync_feed',
    'register_device'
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

create or replace function public.shelf_register_device(
  p_user_id uuid,
  p_device_id uuid,
  p_label_ciphertext_base64 text
) returns text
language plpgsql set search_path = pg_catalog, public as $$
declare
  bytes bytea;
  existing record;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  if not exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'account_required' using errcode = 'P0001';
  end if;
  if p_label_ciphertext_base64 is null
    or length(p_label_ciphertext_base64) % 4 <> 0
    or p_label_ciphertext_base64 !~ '^[A-Za-z0-9+/]*={0,2}$' then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;
  bytes := decode(p_label_ciphertext_base64, 'base64');
  if replace(encode(bytes, 'base64'), chr(10), '') <> p_label_ciphertext_base64
    or octet_length(bytes) < 40 or octet_length(bytes) > 1024 then
    raise exception 'invalid_device' using errcode = 'P0001';
  end if;

  insert into public.shelf_devices(user_id, device_id, label_ciphertext)
  values (p_user_id, p_device_id, bytes)
  on conflict (user_id, device_id) do nothing;
  if found then
    return 'registered';
  end if;

  select label_ciphertext, revoked_at into existing
  from public.shelf_devices
  where user_id = p_user_id and device_id = p_device_id;
  if existing.revoked_at is not null then
    raise exception 'device_revoked' using errcode = 'P0001';
  end if;
  if existing.label_ciphertext is distinct from bytes then
    raise exception 'device_conflict' using errcode = 'P0001';
  end if;
  return 'registered';
end $$;
revoke execute on function public.shelf_register_device(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.shelf_register_device(uuid, uuid, text) to service_role;

comment on function public.shelf_register_device(uuid, uuid, text) is
  'Exact-retry registration of one ciphertext-labelled Library device; stores no key material.';
