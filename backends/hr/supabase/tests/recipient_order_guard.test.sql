-- A signing order names one recipient's turn; duplicates are rejected without
-- scanning or rewriting legacy rows at migration time.
begin;
set local request.jwt.claim.role = 'service_role';

do $$
declare
  v_user uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_doc uuid := gen_random_uuid();
  v_sig uuid := gen_random_uuid();
  v_count integer;
begin
  insert into auth.users(id, email) values (v_user, 'order-owner@example.test');
  insert into public.organizations(id, name, legal_name, plan)
    values (v_org, 'Order Org', 'Order Org Inc.', 'free');
  insert into public.organization_members(organization_id, user_id, role, status)
    values (v_org, v_user, 'owner', 'active');
  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid,
    template_key, template_version, jurisdiction, status
  ) values (
    v_doc, v_org, 'DOC-ORDER', 'Order', 'Ordre', 't01',
    't01', '1', 'ON', 'approved'
  );
  insert into public.hr_document_signatures(
    id, organization_id, document_id, provider, external_envelope_id, status
  ) values (
    v_sig, v_org, v_doc, 'dutiva', 'order-test', 'pending'
  );

  insert into public.hr_document_recipients(
    signature_id, organization_id, document_id, name, email, recipient_type,
    signing_order, status
  ) values (
    v_sig, v_org, v_doc, 'One', 'one@example.test', 'external', 1, 'pending'
  );

  begin
    insert into public.hr_document_recipients(
      signature_id, organization_id, document_id, name, email, recipient_type,
      signing_order, status
    ) values (
      v_sig, v_org, v_doc, 'Again', 'again@example.test', 'external', 1, 'pending'
    );
    raise exception 'duplicate signing order was accepted';
  exception when others then
    if sqlerrm <> 'duplicate_recipient_order' then raise; end if;
  end;

  insert into public.hr_document_recipients(
    signature_id, organization_id, document_id, name, email, recipient_type,
    signing_order, status
  ) values (
    v_sig, v_org, v_doc, 'Two', 'two@example.test', 'external', 2, 'pending'
  );

  select count(*) into v_count from public.hr_document_recipients
    where signature_id = v_sig;
  if v_count <> 2 then raise exception 'distinct signing order was rejected'; end if;
end $$;

select 'recipient order guard passed' as result;
rollback;
