-- Index-on-share without the share/revoke race.
--
-- portal-embed used to check consent, spend seconds embedding, then
-- delete + insert with no re-check. Share → un-share within those
-- seconds: the revoke found nothing to delete, then the late insert
-- wrote vectors for content the member had just taken back — and Mira
-- kept retrieving it.
--
-- replace_embeddings() does the swap in one transaction, serialized per
-- source by an advisory lock, and re-reads the consent marker inside
-- it. No consent at commit time → the source's vectors are deleted and
-- nothing is written. Service role only (portal-embed).

create or replace function public.replace_embeddings(
  uid uuid,
  src_table text,
  src_id uuid,
  rows jsonb
)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  consented boolean;
  n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext(uid::text || ':' || src_table || ':' || src_id::text));

  if src_table = 'portal_journal_entries' then
    select shared_with_mira_at is not null into consented
      from public.portal_journal_entries where id = src_id and user_id = uid;
  elsif src_table = 'portal_checkins' then
    select coalesce(btrim(note), '') <> '' into consented
      from public.portal_checkins where id = src_id and user_id = uid;
  else
    raise exception 'unsupported source table %', src_table;
  end if;

  delete from public.portal_embeddings
    where user_id = uid and scope = 'mira' and source_table = src_table and source_id = src_id;

  if coalesce(consented, false) then
    insert into public.portal_embeddings
      (user_id, scope, source_table, source_id, chunk_index, content, embedding, embedding_model)
    select uid, 'mira', src_table, src_id,
           (r->>'chunk_index')::int,
           r->>'content',
           (r->>'embedding')::vector,
           r->>'embedding_model'
      from jsonb_array_elements(rows) r;
    get diagnostics n = row_count;
  end if;
  return n;
end;
$$;

revoke all on function public.replace_embeddings(uuid, text, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.replace_embeddings(uuid, text, uuid, jsonb) to service_role;
