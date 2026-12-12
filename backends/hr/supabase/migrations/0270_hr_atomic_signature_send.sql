-- Atomic native signature-send (ADR-0020 decisions 5 and 9).
--
-- The native client and the Advisor previously assembled an envelope with
-- four separate PostgREST writes. A concurrent send could pass the same
-- pre-read, because the document status UPDATE answered success even when
-- its `signature_status = 'not_sent'` predicate matched no row; a failure
-- between writes also left undo code trying to reverse a transaction that
-- had never been one. One RPC now locks the document, validates authority
-- and state, computes the content hash on the server, and writes the
-- envelope, recipients, document status and audit row in one transaction.
-- The invite email stays outside the transaction: a provider response can
-- be uncertain after a send, so the durable envelope is deliberately kept
-- and the caller reports `invite_failed`; 0280 makes the reminder sweep recover it.
--
-- Rollback:
--   drop function if exists public.send_hr_document_for_signature(uuid, jsonb, text, uuid);

create or replace function public.send_hr_document_for_signature(
  p_document_id uuid,
  p_signers jsonb,
  p_actor_label text default null,
  p_agent_proposal_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_doc public.hr_generated_documents;
  v_content jsonb;
  v_signer jsonb;
  v_index integer := 0;
  v_name text;
  v_email text;
  v_kind text;
  v_actor text := left(btrim(coalesce(p_actor_label, '')), 200);
  v_signature_id uuid := gen_random_uuid();
  v_envelope text := 'ENV-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  v_hash text;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = 'P0001';
  end if;
  if p_document_id is null then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  if jsonb_typeof(coalesce(p_signers, 'null'::jsonb)) is distinct from 'array'
     or jsonb_array_length(p_signers) = 0 then
    raise exception 'no_signers' using errcode = 'P0001';
  end if;

  select * into v_doc
  from public.hr_generated_documents
  where id = p_document_id
  for update;

  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  if not public.is_org_admin(v_doc.organization_id, auth.uid()) then
    raise exception 'not_allowed' using errcode = 'P0001';
  end if;
  if v_doc.status is distinct from 'approved'
     or v_doc.signature_status is distinct from 'not_sent' then
    raise exception 'bad_status' using errcode = 'P0001';
  end if;
  /* The audit may name only the exact server-filed proposal for this
     document in this organization. The execution edge has already consumed
     that row; this check stops the authenticated RPC becoming a way to
     attribute a manual send to an unrelated assistant action. */
  if p_agent_proposal_id is not null and not exists (
    select 1
    from public.advisor_agent_proposals ap
    where ap.id = p_agent_proposal_id
      and ap.organization_id = v_doc.organization_id
      and ap.tool_id = 'documents.send_for_signature'
      and ap.payload ->> 'targetId' = v_doc.id::text
  ) then
    raise exception 'bad_param' using errcode = 'P0001';
  end if;

  select v.content_json into v_content
  from public.hr_document_versions v
  where v.document_id = v_doc.id
    and v.organization_id = v_doc.organization_id
    and v.version_number = v_doc.current_version;
  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  /* jsonb's stored representation has one deterministic key order in
     PostgreSQL, so hashing its text is stable for this envelope. It need
     not reproduce a client JSON serializer's byte order; the server is the
     verifier of record. */
  v_hash := encode(extensions.digest(v_content::text, 'sha256'), 'hex');

  insert into public.hr_document_signatures (
    id, organization_id, document_id, provider, external_envelope_id,
    status, sent_at, content_hash
  ) values (
    v_signature_id, v_doc.organization_id, v_doc.id, 'dutiva_embedded',
    v_envelope, 'sent', now(), v_hash
  );

  for v_signer in select value from jsonb_array_elements(p_signers) loop
    v_index := v_index + 1;
    if jsonb_typeof(v_signer) is distinct from 'object' then
      raise exception 'bad_param' using errcode = 'P0001';
    end if;
    v_name := btrim(coalesce(v_signer ->> 'name', ''));
    v_email := btrim(coalesce(v_signer ->> 'email', ''));
    v_kind := coalesce(nullif(btrim(v_signer ->> 'recipient_type'), ''), 'employee');

    if v_name = '' then
      raise exception 'blank_name' using errcode = 'P0001';
    end if;
    if char_length(v_name) > 200 then
      raise exception 'too_long' using errcode = 'P0001';
    end if;
    if char_length(v_email) > 200
       or position('@' in v_email) <= 1
       or position('.' in split_part(v_email, '@', 2)) = 0
       or v_email ~ '\s' then
      raise exception 'bad_email' using errcode = 'P0001';
    end if;
    if v_kind not in ('employer', 'employee', 'manager', 'hr', 'external') then
      raise exception 'bad_param' using errcode = 'P0001';
    end if;

    insert into public.hr_document_recipients (
      organization_id, document_id, signature_id, recipient_type,
      name, email, signing_order, status
    ) values (
      v_doc.organization_id, v_doc.id, v_signature_id, v_kind,
      v_name, v_email, v_index, 'pending'
    );
  end loop;

  update public.hr_generated_documents
  set status = 'sent_for_signature',
      signature_status = 'sent',
      updated_at = now()
  where id = v_doc.id
    and organization_id = v_doc.organization_id;

  insert into public.hr_document_audit_events (
    organization_id, document_id, event_type, actor_label, meta, agent_proposal_id
  ) values (
    v_doc.organization_id,
    v_doc.id,
    'sent_for_signature',
    case when v_actor = '' then 'Admin' else v_actor end,
    v_envelope || ' · hash ' || substr(v_hash, 1, 12),
    p_agent_proposal_id
  );

  return jsonb_build_object(
    'document_id', v_doc.id,
    'signature_id', v_signature_id,
    'envelope_id', v_envelope,
    'content_hash', v_hash,
    'signer_count', v_index
  );
end;
$$;

revoke execute on function public.send_hr_document_for_signature(uuid, jsonb, text, uuid)
  from public, anon;
grant execute on function public.send_hr_document_for_signature(uuid, jsonb, text, uuid)
  to authenticated;
