begin;
set local request.jwt.claim.role = 'authenticated';

do $$
declare
  v_user uuid;
  v_org uuid;
  v_doc uuid;
  v_out jsonb;
  v_count integer;
begin
  v_user := gen_random_uuid();
  v_org := gen_random_uuid();
  v_doc := gen_random_uuid();
  insert into auth.users(id, email) values (v_user, 'owner2@example.test');
  insert into public.organizations(id, name, legal_name, plan)
    values (v_org, 'Atomic Org Two', 'Atomic Org Two Inc.', 'free');
  insert into public.organization_members(organization_id, user_id, role, status)
    values (v_org, v_user, 'owner', 'active');
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid,
    template_key, template_version, jurisdiction, status
  ) values (
    v_doc, v_org, 'DOC-ATOMIC-2', 'Atomic', 'Atomique', 't01',
    't01', '1', 'ON', 'approved'
  );
  insert into public.hr_document_versions(
    organization_id, document_id, version_number, content_json
  ) values (
    v_org, v_doc, 1, '{"title":"Atomic"}'::jsonb
  );

  insert into public.advisor_agent_proposals(
    organization_id, requested_by_user_id, tool_id, action_kind,
    payload, payload_digest, authorization_revision
  ) values (
    v_org, v_user, 'tasks.create', 'organize',
    '{"title":"wrong"}'::jsonb,
    '1111111111111111111111111111111111111111111111111111111111111111',
    '2222222222222222222222222222222222222222222222222222222222222222'
  );
  begin
    perform public.send_hr_document_for_signature(
      v_doc,
      jsonb_build_array(jsonb_build_object('name', 'Signer', 'email', 'signer@example.test')),
      'owner2@example.test',
      (select id from public.advisor_agent_proposals where organization_id = v_org)
    );
    raise exception 'an unrelated proposal was accepted as send authority';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'bad_param' then raise; end if;
  end;
  select count(*) into v_count from public.hr_document_signatures where document_id = v_doc;
  if v_count <> 0 then raise exception 'unrelated proposal still wrote an envelope'; end if;

  v_out := public.send_hr_document_for_signature(
    v_doc,
    jsonb_build_array(jsonb_build_object(
      'name', 'Signer', 'email', 'signer@example.test', 'recipient_type', 'external'
    )),
    'owner2@example.test',
    null
  );
  if v_out->>'signature_id' is null then
    raise exception 'send did not return its envelope';
  end if;
  select count(*) into v_count from public.hr_document_signatures
    where document_id = v_doc and status = 'sent';
  if v_count <> 1 then raise exception 'envelope missing'; end if;
  select count(*) into v_count from public.hr_document_recipients
    where document_id = v_doc and signing_order = 1 and status = 'pending';
  if v_count <> 1 then raise exception 'recipient missing'; end if;
  select count(*) into v_count from public.hr_generated_documents
    where id = v_doc and status = 'sent_for_signature' and signature_status = 'sent';
  if v_count <> 1 then raise exception 'document status missing'; end if;
  select count(*) into v_count from public.hr_document_audit_events
    where document_id = v_doc and event_type = 'sent_for_signature';
  if v_count <> 1 then raise exception 'audit event missing'; end if;

  begin
    perform public.send_hr_document_for_signature(
      v_doc,
      jsonb_build_array(jsonb_build_object('name', 'Again', 'email', 'again@example.test')),
      'owner2@example.test',
      null
    );
    raise exception 'a second send was accepted';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'bad_status' then raise; end if;
  end;

  select count(*) into v_count from public.hr_document_signatures where document_id = v_doc;
  if v_count <> 1 then raise exception 'refused retry still wrote an envelope'; end if;
end $$;

do $$
declare
  v_user uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_doc uuid := gen_random_uuid();
  v_count integer;
begin
  insert into auth.users(id, email) values (v_user, 'owner3@example.test');
  insert into public.organizations(id, name, legal_name, plan)
    values (v_org, 'Atomic Org Three', 'Atomic Org Three Inc.', 'free');
  insert into public.organization_members(organization_id, user_id, role, status)
    values (v_org, v_user, 'owner', 'active');
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid,
    template_key, template_version, jurisdiction, status
  ) values (
    v_doc, v_org, 'DOC-ATOMIC-3', 'Atomic', 'Atomique', 't01',
    't01', '1', 'ON', 'approved'
  );
  insert into public.hr_document_versions(
    organization_id, document_id, version_number, content_json
  ) values (
    v_org, v_doc, 1, '{"title":"Atomic"}'::jsonb
  );

  begin
    perform public.send_hr_document_for_signature(
      v_doc,
      jsonb_build_array(jsonb_build_object('name', 'Bad', 'email', 'not-an-email')),
      'owner3@example.test',
      null
    );
    raise exception 'a bad recipient was accepted';
  exception when sqlstate 'P0001' then
    if sqlerrm <> 'bad_email' then raise; end if;
  end;

  select count(*) into v_count from public.hr_document_signatures where document_id = v_doc;
  if v_count <> 0 then raise exception 'bad recipient left an envelope behind'; end if;
  select count(*) into v_count from public.hr_generated_documents
    where id = v_doc and status = 'approved' and signature_status = 'not_sent';
  if v_count <> 1 then raise exception 'bad recipient changed the document'; end if;
end $$;

select 'signature send atomicity passed' as result;
rollback;
