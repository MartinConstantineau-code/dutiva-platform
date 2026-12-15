-- Legal-limit and shape-reshaped replies are fixed server text, not safety
-- fallbacks. The trusted-speech source check must reject guard-intervened
-- model text while still allowing those fixed answers to carry speech
-- authority.

begin;

create or replace function public.portal_voice_record_trusted_text(
  p_user_id uuid,
  p_text text,
  p_trusted_text_id uuid default null,
  p_source_message_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid := coalesce(p_trusted_text_id, gen_random_uuid());
  v_source public.portal_chat_messages%rowtype;
begin
  if p_user_id is null
    or p_text is null or char_length(p_text) not between 1 and 2000 or btrim(p_text) = ''
  then
    raise exception 'invalid_voice_trusted_text' using errcode = '22023';
  end if;

  if p_source_message_id is not null then
    select * into v_source from public.portal_chat_messages where id = p_source_message_id;
    if not found
      or v_source.user_id <> p_user_id
      or v_source.role <> 'mira'
      or v_source.content <> p_text
      or coalesce(v_source.meta->>'crisis', 'false')::boolean
      or coalesce(v_source.meta->>'safetyMark', 'false')::boolean
      or (v_source.meta ? 'safety' and coalesce(v_source.meta->>'safety', '') not in ('legal_limit', 'reshaped'))
    then
      raise exception 'untrusted_voice_text' using errcode = '22023';
    end if;
  end if;

  insert into public.portal_voice_trusted_texts (
    id,user_id,source_message_id,text_digest,expires_at
  ) values (
    v_id,p_user_id,p_source_message_id,
    encode(extensions.digest(convert_to(p_text, 'UTF8'), 'sha256'), 'hex'),
    case when p_source_message_id is null then clock_timestamp() + interval '15 minutes' else null end
  );
  return v_id;
end;
$$;

commit;
