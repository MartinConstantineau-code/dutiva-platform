-- Migration 0269: token-scoped signing validates the signature payload at
-- the server, not only in the public page's client. Synthetic rows only;
-- run against a disposable database after the full migration replay.
\set ON_ERROR_STOP on

begin;
set local request.jwt.claim.role = 'service_role';

do $$
declare
  v_org uuid := gen_random_uuid();
  v_doc uuid := gen_random_uuid();
  v_sig uuid := gen_random_uuid();
  v_rec uuid := gen_random_uuid();
  v_token uuid := gen_random_uuid();
  v_img text := 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
begin
  insert into public.organizations(id, name)
  values (v_org, 'Signing validation test');

  insert into public.hr_generated_documents(
    id, organization_id, ref, title_en, title_fr, template_tid, template_key,
    template_version, jurisdiction, status, signature_status
  ) values (
    v_doc, v_org, 'DOC-SIGN-TEST', 'Test', 'Test', 'T01', 'test', '1',
    'ON', 'sent_for_signature', 'sent'
  );

  insert into public.hr_document_signatures(
    id, organization_id, document_id, provider, external_envelope_id, status
  ) values (
    v_sig, v_org, v_doc, 'dutiva_embedded', 'ENV-SIGN-TEST', 'sent'
  );

  insert into public.hr_document_recipients(
    id, organization_id, document_id, signature_id, name, email,
    signing_order, status, signing_token
  ) values (
    v_rec, v_org, v_doc, v_sig, 'Signer', 'signer@example.test',
    1, 'pending', v_token
  );

  insert into public.hr_document_recipients(
    organization_id, document_id, signature_id, name, email,
    signing_order, status, signing_token
  ) values (
    v_org, v_doc, v_sig, 'Second signer', 'second@example.test',
    2, 'pending', gen_random_uuid()
  );

  -- Migration 0273: other recipients remain visible by name/order/status,
  -- never by email, while the token holder's own row still carries theirs.
  assert (
    select coalesce(jsonb_agg(x) filter (where x ? 'email'), '[]'::jsonb)
    from jsonb_array_elements(
      (select public.get_hr_signing_package_by_token(v_token) -> 'recipients')
    ) as x
  ) = '[]'::jsonb,
    'public signing package exposes another recipient email';
  assert (select public.get_hr_signing_package_by_token(v_token) -> 'recipient' ->> 'email')
    = 'signer@example.test',
    'public signing package omits the token holder email';

  begin
    perform public.apply_hr_document_signature_by_token(
      v_token, 'Signer', null, null, '2026-08-23'
    );
    raise exception 'missing image accepted';
  exception when others then
    if sqlerrm <> 'A PNG signature image is required' then raise; end if;
  end;

  begin
    perform public.apply_hr_document_signature_by_token(
      v_token, 'Signer', 'data:image/png;base64,AAAA', null, '2026-08-23'
    );
    raise exception 'invalid image accepted';
  exception when others then
    if sqlerrm <> 'A PNG signature image is required' then raise; end if;
  end;

  begin
    perform public.apply_hr_document_signature_by_token(
      v_token, 'Signer',
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAC7gAAAu4CAYAAAAAAAAA',
      null, '2026-08-23'
    );
    raise exception 'oversized image accepted';
  exception when others then
    if sqlerrm <> 'A PNG signature image is required' then raise; end if;
  end;

  begin
    perform public.apply_hr_document_signature_by_token(
      v_token, 'Signer', v_img, null, 'anything'
    );
    raise exception 'wrong consent accepted';
  exception when others then
    if sqlerrm <> 'Current electronic signature consent is required' then raise; end if;
  end;

  begin
    perform public.apply_hr_document_signature_by_token(
      v_token, repeat('x', 201), v_img, null, '2026-08-23'
    );
    raise exception 'long name accepted';
  exception when others then
    if sqlerrm <> 'Signed name is too long' then raise; end if;
  end;

  assert exists (
    select 1 from public.hr_document_recipients
    where id = v_rec and status = 'pending' and signed_at is null
  ), 'a refused payload must not sign the recipient';

  perform public.apply_hr_document_signature_by_token(
    v_token, 'Signer', v_img, null, '2026-08-23'
  );
  assert exists (
    select 1 from public.hr_document_recipients
    where id = v_rec
      and status = 'signed'
      and signed_name = 'Signer'
      and signature_image = v_img
      and consent_version = '2026-08-23'
  ), 'a valid signature is accepted';

  -- The second recipient exercises the decline path.
  begin
    perform public.decline_hr_document_signature_by_token(
      (select signing_token from public.hr_document_recipients
        where signature_id = v_sig and signing_order = 2),
      repeat('x', 1001)
    );
    raise exception 'long decline reason accepted';
  exception when others then
    if sqlerrm <> 'Decline reason is too long' then raise; end if;
  end;

  perform public.decline_hr_document_signature_by_token(
    (select signing_token from public.hr_document_recipients
      where signature_id = v_sig and signing_order = 2),
    'No longer needed'
  );
  assert exists (
    select 1 from public.hr_document_recipients
    where signature_id = v_sig and signing_order = 2
      and status = 'declined' and decline_reason = 'No longer needed'
  ), 'a valid decline is accepted';
end $$;

rollback;

select 'signing submission validation passed' as result;
