-- ADR-0037 migration 0028: separate receipt evidence admission from command
-- admission. The receipt endpoint needs an enrolled device key lookup and the
-- receipt RPC only. Giving its database principal signer lookup and command
-- admission authority made one credential broader than its proof boundary.

do $$
begin
  create role sentinel_receipt_verifier nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_receipt_verifier to authenticator';
  end if;
end $$;

grant usage on schema sentinel_private to sentinel_receipt_verifier;

revoke all on function
  sentinel_private.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  sentinel_private.sentinel_managed_receipt_device_key(uuid,uuid),
  public.sentinel_managed_receipt_device_key(uuid,uuid)
  from public, anon, authenticated, service_role, sentinel_command_verifier, sentinel_enrollment_verifier;

grant execute on function
  sentinel_private.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz),
  sentinel_private.sentinel_managed_receipt_device_key(uuid,uuid),
  public.sentinel_managed_receipt_device_key(uuid,uuid)
  to sentinel_receipt_verifier;

comment on function public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz) is
  'ADR-0037 inert receipt evidence boundary for the dedicated receipt verifier; no command-admission authority is attached.';
