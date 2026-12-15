/* 0299_signing_invite_reservation.sql

   Reserve the initial signing invite before calling the external email
   provider. Resend's idempotency key is retained for only twenty-four hours,
   so a missing local receipt cannot automatically be retried after that
   window as if the first send certainly did not happen. A leftover
   reservation means the external effect is unconfirmed: automatic reminder
   recovery must fail closed rather than risk a duplicate initial invite. */

begin;

alter table public.hr_document_recipients
  add column if not exists initial_invite_started_at timestamptz,
  add column if not exists initial_invite_operation_key text
    check (initial_invite_operation_key is null or char_length(initial_invite_operation_key) <= 256);

comment on column public.hr_document_recipients.initial_invite_started_at is
  'Durable pre-provider reservation for the initial invite. Null once the send receipt commits; a leftover value means the external effect is unconfirmed.';
comment on column public.hr_document_recipients.initial_invite_operation_key is
  'Exact recipient/content provider idempotency key reserved with initial_invite_started_at; a different fact set cannot reuse or bypass the reservation.';

create or replace function public.hr_signing_recipients_needing_reminder()
returns table (
  recipient_id uuid,
  organization_id uuid,
  document_id uuid
)
language sql
security definer
set search_path = public
stable
as $$
  with active as (
    select
      r.id,
      r.organization_id,
      r.document_id,
      r.signing_order,
      r.last_invite_sent_at,
      r.last_reminder_sent_at,
      r.invite_delivery_status,
      s.sent_at,
      greatest(1, least(14, coalesce(o.signing_reminder_days, 3))) as reminder_days,
      min(r.signing_order) over (partition by r.signature_id) as turn_order
    from public.hr_document_recipients r
    join public.hr_generated_documents d on d.id = r.document_id
    join public.hr_document_signatures s on s.id = r.signature_id
    join public.organizations o on o.id = r.organization_id
    where r.status in ('pending', 'sent', 'viewed')
      and r.token_revoked_at is null
      and (r.token_expires_at is null or r.token_expires_at > now())
      and r.initial_invite_started_at is null
      and (
        (
          r.last_invite_sent_at is null
          and s.sent_at < now() - interval '15 minutes'
          and (
            r.last_reminder_sent_at is null
            or r.last_reminder_sent_at < now() - (greatest(1, least(14, coalesce(o.signing_reminder_days, 3))) * interval '1 day')
          )
        )
        or (
          r.last_invite_sent_at is not null
          and r.last_invite_sent_at < now() - (greatest(1, least(14, coalesce(o.signing_reminder_days, 3))) * interval '1 day')
          and (
            r.last_reminder_sent_at is null
            or r.last_reminder_sent_at < now() - (greatest(1, least(14, coalesce(o.signing_reminder_days, 3))) * interval '1 day')
          )
        )
      )
      and coalesce(r.invite_delivery_status, '') not in ('bounced', 'complained')
      and d.signature_status in ('sent', 'viewed', 'pending', 'partially_signed')
      and s.status in ('sent', 'viewed', 'pending', 'partially_signed')
  )
  select id, organization_id, document_id
  from active
  where signing_order = turn_order;
$$;

revoke execute on function public.hr_signing_recipients_needing_reminder() from public, anon, authenticated;
grant execute on function public.hr_signing_recipients_needing_reminder() to service_role;

commit;
