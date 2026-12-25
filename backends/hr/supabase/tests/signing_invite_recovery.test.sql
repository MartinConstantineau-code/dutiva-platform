-- A recipient whose first invite never sent becomes due for recovery; one
-- whose invite is still fresh does not.
begin;
set local request.jwt.claim.role = 'service_role';

do $$
declare
  v_user uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_doc uuid := gen_random_uuid();
  v_sig uuid := gen_random_uuid();
  v_recipient uuid;
  v_count integer;
begin
  insert into auth.users(id, email) values (v_user, 'recovery-owner@example.test');
  insert into public.organizations(id, name, legal_name, plan)
    values (v_org, 'Recovery Org', 'Recovery Org Inc.', 'free');
  insert into public.organization_members(organization_id, user_id, role, status)
    values (v_org, v_user, 'owner', 'active');
  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid,
    template_key, template_version, jurisdiction, status, signature_status
  ) values (
    v_doc, v_org, 'DOC-RECOVERY', 'Recovery', 'Reprise', 't01',
    't01', '1', 'ON', 'sent_for_signature', 'sent'
  );
  insert into public.hr_document_signatures(
    id, organization_id, document_id, provider, external_envelope_id, status, sent_at
  ) values (
    v_sig, v_org, v_doc, 'dutiva_embedded', 'recovery', 'sent', now() - interval '20 minutes'
  );
  insert into public.hr_document_recipients(
    id, signature_id, organization_id, document_id, name, email, recipient_type,
    signing_order, status
  ) values (
    gen_random_uuid(), v_sig, v_org, v_doc, 'Signer', 'signer@example.test', 'external',
    1, 'pending'
  ) returning id into v_recipient;

  select count(*) into v_count
  from public.hr_signing_recipients_needing_reminder()
  where recipient_id = v_recipient;
  if v_count <> 1 then raise exception 'unsent invite is not due for recovery'; end if;

  -- A recovery reminder already sent is not resent every sweep merely
  -- because last_invite_sent_at stays null; the ordinary cadence applies.
  update public.hr_document_recipients
  set last_reminder_sent_at = now()
  where id = v_recipient;
  select count(*) into v_count
  from public.hr_signing_recipients_needing_reminder()
  where recipient_id = v_recipient;
  if v_count <> 0 then raise exception 'sent recovery reminder repeats immediately'; end if;

  -- A leftover pre-provider reservation means the first external send is
  -- unconfirmed. Automatic recovery fails closed instead of risking a second
  -- initial invite after the provider's idempotency window.
  update public.hr_document_recipients
  set last_reminder_sent_at = null,
      initial_invite_started_at = now()
  where id = v_recipient;
  select count(*) into v_count
  from public.hr_signing_recipients_needing_reminder()
  where recipient_id = v_recipient;
  if v_count <> 0 then raise exception 'unconfirmed initial invite is automatically resent'; end if;

  update public.hr_document_recipients
  set initial_invite_started_at = null
  where id = v_recipient;
  select count(*) into v_count
  from public.hr_signing_recipients_needing_reminder()
  where recipient_id = v_recipient;
  if v_count <> 1 then raise exception 'cleared invite reservation is not recoverable'; end if;

  update public.hr_document_recipients
  set last_reminder_sent_at = null,
      last_invite_sent_at = now()
  where id = v_recipient;
  select count(*) into v_count
  from public.hr_signing_recipients_needing_reminder()
  where recipient_id = v_recipient;
  if v_count <> 0 then raise exception 'fresh invite is already due for a reminder'; end if;
end $$;

rollback;

select 'signing invite recovery passed' as result;
