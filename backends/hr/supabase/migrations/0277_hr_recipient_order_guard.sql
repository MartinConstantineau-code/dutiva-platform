/* 0277_hr_recipient_order_guard.sql
   Signing order is a sequence, not a batch label: two recipients holding the
   same order would both become the current turn holder because turn selection
   uses min(signing_order). A plain unique index could fail a production push
   on legacy rows and offers no compatibility path, so new and changed rows
   are guarded instead. The advisory lock serializes same-envelope inserts
   inside the transaction, closing the check-then-insert race for writers
   that pass through this trigger. */

create or replace function public.guard_hr_document_recipient_order()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(new.signature_id::text, 2707)
  );
  if exists (
    select 1
    from public.hr_document_recipients r
    where r.signature_id = new.signature_id
      and r.signing_order = new.signing_order
      and r.id <> new.id
  ) then
    raise exception 'duplicate_recipient_order';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_hr_document_recipient_order()
  from public, anon, authenticated, service_role;

drop trigger if exists guard_hr_document_recipient_order on public.hr_document_recipients;
create trigger guard_hr_document_recipient_order
  before insert or update of signature_id, signing_order
  on public.hr_document_recipients
  for each row execute function public.guard_hr_document_recipient_order();
