-- Mira reads a retrieved passage with its source's appraisal: date, place,
-- limits, and what it shouldn't be used for. Only appraisals a person has
-- approved come through; a draft reaches her as nothing at all.
--
-- The arguments are unchanged and the new columns are extra, so a deployed
-- mira-chat keeps working before and after this runs. Changing the return
-- type needs a drop, and the transaction keeps that invisible to callers.

drop function public.match_portal_knowledge(vector, text, int);

create function public.match_portal_knowledge(
  query_embedding vector(768),
  match_lang text default 'en',
  match_count int default 6
)
returns table (
  slug text,
  title text,
  body text,
  kind text,
  source_label text,
  source_url text,
  similarity float,
  source_key text,
  appraisal jsonb
)
language sql stable security definer set search_path = public
as $$
  select k.slug, k.title, k.body, k.kind, k.source_label, k.source_url,
         1 - (k.embedding <=> query_embedding) as similarity,
         k.source_key,
         case when a.status = 'approved' then jsonb_build_object(
           'published', a.published,
           'jurisdiction', a.jurisdiction,
           'limits', a.limits,
           'not_for', a.not_for
         ) end as appraisal
  from public.portal_knowledge k
  left join public.portal_knowledge_sources s on s.key = k.source_key
  left join public.portal_knowledge_appraisals a on a.source_key = k.source_key
  where k.embedding is not null
    and k.status = 'active'
    and (s.status is null or s.status = 'active')
    and (k.kind = 'corpus' or (k.kind = 'member' and k.lang = match_lang))
  order by k.embedding <=> query_embedding
  limit match_count;
$$;
revoke all on function public.match_portal_knowledge(vector, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_knowledge(vector, text, int) to service_role;
