/* 0272_hr_signing_submission_validation.sql

   Server-side validation for the public signing RPC. Until now the only
   PNG structure, byte and pixel dimensions, consent-version and name-length checks lived in the clients;
   a caller can invoke the token-scoped RPC directly, so the server must
   enforce the same contract. The public page always renders the typed or
   drawn signature to a PNG data URL before submission. */

create or replace function public._hr_signing_valid_png_data_url(p_signature_image text)
returns boolean
language plpgsql
immutable
set search_path = pg_catalog
as $$
declare
  v_payload text;
  v_bytes bytea;
  v_width bigint;
  v_height bigint;
begin
  -- 1 MiB of binary is 1,398,104 base64 characters plus the 22-character
  -- data-URL prefix. Reject larger text before decoding it into memory.
  if p_signature_image is null
     or not starts_with(p_signature_image, 'data:image/png;base64,')
     or length(p_signature_image) > 1398126 then
    return false;
  end if;

  v_payload := substring(p_signature_image from 23);
  begin
    v_bytes := decode(v_payload, 'base64');
  exception when others then
    return false;
  end;

  if octet_length(v_bytes) not between 33 and 1048576
     or encode(substring(v_bytes from 1 for 8), 'hex') <> '89504e470d0a1a0a'
     or substring(v_bytes from 13 for 4) <> 'IHDR'::bytea then
    return false;
  end if;

  /* A signature never needs poster dimensions, and a small compressed PNG
     can otherwise decode to an enormous bitmap in the browser that opens it.
     The IHDR width and height are big-endian unsigned integers immediately
     after the eight-byte magic, chunk length and chunk type. */
  v_width := (get_byte(v_bytes, 16)::bigint << 24)
    | (get_byte(v_bytes, 17)::bigint << 16)
    | (get_byte(v_bytes, 18)::bigint << 8)
    | get_byte(v_bytes, 19)::bigint;
  v_height := (get_byte(v_bytes, 20)::bigint << 24)
    | (get_byte(v_bytes, 21)::bigint << 16)
    | (get_byte(v_bytes, 22)::bigint << 8)
    | get_byte(v_bytes, 23)::bigint;
  return v_width between 1 and 2048
     and v_height between 1 and 2048
     and v_width * v_height <= 4000000;
end;
$$;

revoke execute on function public._hr_signing_valid_png_data_url(text) from public, anon, authenticated;

create or replace function public.apply_hr_document_signature_by_token(
  p_token uuid,
  p_signed_name text,
  p_signature_image text default null,
  p_signature_text text default null,
  p_consent_version text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipient public.hr_document_recipients;
  v_now timestamptz := now();
  v_all_signed boolean;
  v_some_signed boolean;
  v_signature_status text;
  v_doc_status text;
  v_ip text := public._hr_signing_request_ip_hash();
begin
  perform public._hr_signing_check_rate_limit('ip:' || v_ip || ':mutate', 60, 20);
  perform public._hr_signing_check_rate_limit('token:' || coalesce(p_token::text, 'null') || ':mutate', 60, 10);

  if coalesce(trim(p_signed_name), '') = '' then
    raise exception 'Signed name is required';
  end if;
  if char_length(trim(p_signed_name)) > 200 then
    raise exception 'Signed name is too long';
  end if;
  if p_consent_version is distinct from '2026-08-23' then
    raise exception 'Current electronic signature consent is required';
  end if;
  if not public._hr_signing_valid_png_data_url(p_signature_image) then
    raise exception 'A PNG signature image is required';
  end if;
  if p_signature_text is not null and char_length(p_signature_text) > 200 then
    raise exception 'Signature text is too long';
  end if;

  v_recipient := public._hr_signing_recipient_for_token(p_token);

  if v_recipient.status in ('signed', 'declined') then
    raise exception 'Recipient has already completed this envelope';
  end if;

  perform public._hr_signing_assert_turn(v_recipient.signature_id, v_recipient.signing_order);

  update public.hr_document_recipients
  set status = 'signed',
      signed_at = v_now,
      viewed_at = coalesce(viewed_at, v_now),
      signed_name = trim(p_signed_name),
      signature_image = p_signature_image,
      signature_text = nullif(trim(p_signature_text), ''),
      consent_at = v_now,
      consent_version = p_consent_version
  where id = v_recipient.id;

  select bool_and(status = 'signed'), bool_or(status = 'signed')
  into v_all_signed, v_some_signed
  from public.hr_document_recipients
  where signature_id = v_recipient.signature_id;

  if v_all_signed then
    v_signature_status := 'signed';
    v_doc_status := 'signed';
  elsif v_some_signed then
    v_signature_status := 'partially_signed';
    v_doc_status := 'partially_signed';
  else
    v_signature_status := 'sent';
    v_doc_status := 'sent_for_signature';
  end if;

  update public.hr_document_signatures
  set status = v_signature_status,
      signed_at = case when v_all_signed then v_now else signed_at end
  where id = v_recipient.signature_id;

  update public.hr_generated_documents
  set status = v_doc_status,
      signature_status = v_signature_status,
      updated_at = v_now
  where id = v_recipient.document_id;

  insert into public.hr_document_audit_events (
    organization_id, document_id, event_type, actor_label, meta
  )
  values (
    v_recipient.organization_id,
    v_recipient.document_id,
    'signature_applied',
    trim(p_signed_name),
    v_recipient.email || ' · external link'
  );

  if v_all_signed then
    insert into public.hr_document_audit_events (
      organization_id, document_id, event_type, actor_label, meta
    )
    values (
      v_recipient.organization_id,
      v_recipient.document_id,
      'signature_completed',
      trim(p_signed_name),
      'all recipients signed'
    );
    perform public._hr_signing_notify_admins(v_recipient.document_id, 'completed');
  end if;

  if not v_all_signed and v_some_signed then
    perform public._hr_signing_notify_next_signer(v_recipient.document_id);
  end if;

  return jsonb_build_object(
    'document_id', v_recipient.document_id,
    'signature_status', v_signature_status
  );
end;
$$;

create or replace function public.decline_hr_document_signature_by_token(
  p_token uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipient public.hr_document_recipients;
  v_now timestamptz := now();
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_ip text := public._hr_signing_request_ip_hash();
begin
  perform public._hr_signing_check_rate_limit('ip:' || v_ip || ':mutate', 60, 20);
  perform public._hr_signing_check_rate_limit('token:' || coalesce(p_token::text, 'null') || ':mutate', 60, 10);

  if v_reason is not null and char_length(v_reason) > 1000 then
    raise exception 'Decline reason is too long';
  end if;

  v_recipient := public._hr_signing_recipient_for_token(p_token);

  if v_recipient.status in ('signed', 'declined') then
    raise exception 'Recipient has already completed this envelope';
  end if;

  perform public._hr_signing_assert_turn(v_recipient.signature_id, v_recipient.signing_order);

  update public.hr_document_recipients
  set status = 'declined',
      viewed_at = coalesce(viewed_at, v_now),
      decline_reason = v_reason
  where id = v_recipient.id;

  update public.hr_document_signatures
  set status = 'declined', declined_at = v_now
  where id = v_recipient.signature_id;

  update public.hr_generated_documents
  set status = 'sent_for_signature',
      signature_status = 'declined',
      updated_at = v_now
  where id = v_recipient.document_id;

  insert into public.hr_document_audit_events (
    organization_id, document_id, event_type, actor_label, meta
  )
  values (
    v_recipient.organization_id,
    v_recipient.document_id,
    'signature_declined',
    v_recipient.name,
    coalesce(v_reason, v_recipient.email) || ' · external link'
  );

  perform public._hr_signing_notify_admins(v_recipient.document_id, 'declined');

  return jsonb_build_object(
    'document_id', v_recipient.document_id,
    'signature_status', 'declined'
  );
end;
$$;

grant execute on function public.apply_hr_document_signature_by_token(uuid, text, text, text, text) to anon, authenticated;
grant execute on function public.decline_hr_document_signature_by_token(uuid, text) to anon, authenticated;
