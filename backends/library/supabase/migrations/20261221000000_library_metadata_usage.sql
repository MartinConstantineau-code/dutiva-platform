-- Measure the sealed item/collection record bytes Library stores for one
-- member. This measurement is evidence for the unresolved allowance policy
-- decision only: it is not added to stored_bytes and does not authorize or
-- refuse an upload.

alter table public.shelf_usage
  add column if not exists metadata_bytes bigint not null default 0
    check (metadata_bytes >= 0);

comment on column public.shelf_usage.metadata_bytes is
  'Server-maintained sealed item/collection record ciphertext bytes currently stored; measured separately from chunk stored_bytes and not yet charged against the allowance.';

-- Backfill rows already admitted before this measurement existed. The sum is
-- physical stored ciphertext bytes, so tombstone rows count while they are
-- retained; deleting or erasing those rows subtracts them through the trigger.
update public.shelf_usage usage
set metadata_bytes =
  coalesce((
    select sum(octet_length(item.ciphertext))
    from public.shelf_items item
    where item.user_id = usage.user_id
  ), 0) +
  coalesce((
    select sum(octet_length(collection.ciphertext))
    from public.shelf_collections collection
    where collection.user_id = usage.user_id
  ), 0),
  updated_at = now();

create or replace function public.shelf_metadata_usage_delta() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
declare
  delta bigint := 0;
  owner uuid;
begin
  if tg_op = 'UPDATE' and new.user_id <> old.user_id then
    raise exception 'metadata_identity_immutable';
  end if;
  if tg_op = 'INSERT' then
    delta := octet_length(new.ciphertext);
    owner := new.user_id;
  elsif tg_op = 'UPDATE' then
    delta := octet_length(new.ciphertext) - octet_length(old.ciphertext);
    owner := new.user_id;
  elsif tg_op = 'DELETE' then
    delta := -octet_length(old.ciphertext);
    owner := old.user_id;
  end if;
  if owner is not null and delta <> 0 then
    if delta > 0 then
      insert into public.shelf_usage(user_id, stored_bytes, metadata_bytes)
        values (owner, 0, 0)
        on conflict (user_id) do nothing;
    end if;
    update public.shelf_usage
      set metadata_bytes = metadata_bytes + delta, updated_at = now()
      where user_id = owner;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke execute on function public.shelf_metadata_usage_delta() from public, anon, authenticated;

drop trigger if exists shelf_items_metadata_usage on public.shelf_items;
create trigger shelf_items_metadata_usage
  after insert or update or delete on public.shelf_items
  for each row execute function public.shelf_metadata_usage_delta();

drop trigger if exists shelf_collections_metadata_usage on public.shelf_collections;
create trigger shelf_collections_metadata_usage
  after insert or update or delete on public.shelf_collections
  for each row execute function public.shelf_metadata_usage_delta();

-- The ciphertext export carries the same measurement so a member export can
-- account for every opaque metadata byte the service stores. This addition is
-- reporting only and does not decide the allowance policy.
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
    'metadataBytes', coalesce(u.metadata_bytes, 0),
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
