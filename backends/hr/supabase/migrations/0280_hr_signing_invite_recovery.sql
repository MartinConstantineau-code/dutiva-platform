/* 0280_hr_signing_invite_recovery.sql
   An invite provider can fail after the atomic envelope commits. That failure
   is intentionally not rolled back, but the reminder query previously required
   last_invite_sent_at, so a recipient whose first invite never sent was never
   recovered. The turn holder becomes due for the reminder sweep fifteen
   minutes after the envelope's sent_at when no invite is recorded; once a
   send succeeds the ordinary reminder cadence resumes. */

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
