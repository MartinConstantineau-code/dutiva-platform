-- Local-first embeddings: nomic-embed-text (768d) via the founder's
-- Ollama behind judge.dutiva.ca — no cloud vector calls. The column
-- was sized for OpenAI; the table is unindexed so far, so the narrow
-- is safe. Function arg must be dropped+recreated to change its type.
alter table public.portal_embeddings
  alter column embedding type vector(768);

drop function public.match_portal_embeddings(vector, uuid, text, int);
create function public.match_portal_embeddings(
  query_embedding vector(768),
  match_user uuid,
  match_scope text,
  match_count int default 6
)
returns table (source_table text, source_id uuid, content text, similarity float)
language sql stable security definer set search_path = public
as $$
  select e.source_table, e.source_id, e.content,
         1 - (e.embedding <=> query_embedding) as similarity
  from public.portal_embeddings e
  where e.user_id = match_user
    and e.scope = match_scope
    and e.embedding is not null
  order by e.embedding <=> query_embedding
  limit match_count;
$$;
revoke all on function public.match_portal_embeddings(vector, uuid, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_embeddings(vector, uuid, text, int) to service_role;
