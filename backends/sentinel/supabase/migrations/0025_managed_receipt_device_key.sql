-- ADR-0037 migration 0025: narrow receipt device-key lookup.
-- The lookup returns only the enrolled public key bound to one admitted
-- command. It deliberately does not filter enrollment currency: SQL receipt
-- admission remains authoritative for currency and exact retry reconciliation,
-- including exact evidence retried after later revocation.

create function sentinel_private.sentinel_managed_receipt_device_key(
  p_org uuid, p_command uuid
) returns table(public_key_hex text, key_fingerprint text)
language sql
security definer
stable
set search_path = ''
as $$
  select e.public_key_hex,e.key_fingerprint
    from public.sentinel_managed_commands c
    join public.sentinel_managed_enrollments e
      on e.organization_id=c.organization_id
     and e.asset_id=c.asset_id
     and e.id=c.enrollment_id
   where c.organization_id=p_org and c.id=p_command;
$$;

create function public.sentinel_managed_receipt_device_key(
  p_org uuid, p_command uuid
) returns table(public_key_hex text, key_fingerprint text)
language sql
security invoker
stable
set search_path = ''
as $$
  select * from sentinel_private.sentinel_managed_receipt_device_key(p_org,p_command);
$$;

revoke all on function
  sentinel_private.sentinel_managed_receipt_device_key(uuid,uuid),
  public.sentinel_managed_receipt_device_key(uuid,uuid)
  from public, anon, authenticated, service_role;

grant execute on function
  sentinel_private.sentinel_managed_receipt_device_key(uuid,uuid),
  public.sentinel_managed_receipt_device_key(uuid,uuid)
  to sentinel_command_verifier;

comment on function public.sentinel_managed_receipt_device_key(uuid,uuid) is
  'ADR-0037 narrow enrolled-device public-key lookup for the dedicated receipt verifier; no table scan or private material.';
