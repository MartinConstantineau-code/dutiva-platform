-- Keep other signers' email addresses out of an unauthenticated signing
-- package. The link holder needs the document, their own recipient row and
-- the order/status of the other parties; it does not need every party's
-- personal email address. The signer's own row still carries their email,
-- and the organization's signed-in members keep seeing the full table under
-- their existing RLS.
--
-- Rollback: restore the recipients array's email field from migration 0085.

create or replace function public.get_hr_signing_package_by_token(p_token uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipient public.hr_document_recipients;
  v_sig public.hr_document_signatures;
  v_doc public.hr_generated_documents;
  v_content jsonb;
  v_turn_order integer;
  v_ip text := public._hr_signing_request_ip_hash();
begin
  perform public._hr_signing_check_rate_limit('ip:' || v_ip || ':get', 60, 60);
  perform public._hr_signing_check_rate_limit('token:' || coalesce(p_token::text, 'null') || ':get', 60, 30);

  v_recipient := public._hr_signing_recipient_for_token(p_token);

  select s.* into v_sig from public.hr_document_signatures s where s.id = v_recipient.signature_id;
  select d.* into v_doc from public.hr_generated_documents d where d.id = v_recipient.document_id;
  select v.content_json into v_content from public.hr_document_versions v
    where v.document_id = v_doc.id and v.version_number = v_doc.current_version limit 1;
  select min(signing_order) into v_turn_order from public.hr_document_recipients
    where signature_id = v_recipient.signature_id and status in ('pending', 'sent', 'viewed');

  return jsonb_build_object(
    'document', jsonb_build_object(
      'id', v_doc.id, 'ref', v_doc.ref, 'title_en', v_doc.title_en, 'title_fr', v_doc.title_fr,
      'language', v_doc.language, 'jurisdiction', v_doc.jurisdiction,
      'signature_status', v_doc.signature_status, 'current_version', v_doc.current_version,
      'content', coalesce(v_content, '{}'::jsonb)
    ),
    'recipient', jsonb_build_object(
      'id', v_recipient.id, 'name', v_recipient.name, 'email', v_recipient.email,
      'type', v_recipient.recipient_type, 'order', v_recipient.signing_order, 'status', v_recipient.status
    ),
    'signature', jsonb_build_object(
      'envelope_id', v_sig.external_envelope_id, 'status', v_sig.status, 'content_hash', v_sig.content_hash
    ),
    'turn_order', v_turn_order,
    'recipients', (
      select coalesce(jsonb_agg(
        jsonb_build_object('order', r.signing_order, 'name', r.name, 'status', r.status)
        order by r.signing_order
      ), '[]'::jsonb)
      from public.hr_document_recipients r where r.signature_id = v_recipient.signature_id
    )
  );
end;
$$;

grant execute on function public.get_hr_signing_package_by_token(uuid) to anon, authenticated;
