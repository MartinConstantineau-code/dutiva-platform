/* Organization deletion emails (RET-REQ-022; follows 0249).

   When an owner asks to delete an organization, or keeps it, its owners and
   admins are told by email (organization-deletion-notify). The call is
   queued through pg_net in the same transaction, so it goes only if the
   change commits. The purge worker sends the last email itself.

   The call presents the same vault key as the purge
   (organization_purge_service_key); with none set it is skipped, with a
   warning, and the change itself is never refused.

   Rollback:
     drop trigger if exists organizations_deletion_notify on public.organizations;
     drop function if exists public.notify_organization_deletion(); */

create or replace function public.notify_organization_deletion()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_event text;
  v_key text;
begin
  if old.deletion_requested_at is null and new.deletion_requested_at is not null then
    v_event := 'requested';
  elsif old.deletion_requested_at is not null and new.deletion_requested_at is null then
    v_event := 'kept';
  else
    return new;
  end if;

  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'organization_purge_service_key';
  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[organization-deletion] vault secret "organization_purge_service_key" is not set; no email';
    return new;
  end if;

  perform net.http_post(
    url     := 'https://khtwpxnvziiyplaflwru.supabase.co/functions/v1/organization-deletion-notify',
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body                 := jsonb_build_object('organization_id', new.id, 'event', v_event),
    timeout_milliseconds := 30000
  );
  return new;
exception when others then
  -- An email is never a reason to refuse the change itself.
  raise warning '[organization-deletion] notify failed: %', sqlerrm;
  return new;
end;
$$;

revoke execute on function public.notify_organization_deletion() from public, anon, authenticated;

drop trigger if exists organizations_deletion_notify on public.organizations;
create trigger organizations_deletion_notify
  after update of deletion_requested_at on public.organizations
  for each row execute function public.notify_organization_deletion();
