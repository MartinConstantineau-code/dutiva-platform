-- The 1024-dim embedding columns — staged, nothing switched.
--
-- Every vector today is 768 (nomic-embed-text on the founder's box),
-- both corpus chunks (portal_knowledge.embedding) and members' own
-- consented content (portal_embeddings.embedding). Cohere Embed
-- Multilingual — the Canadian bedrock rung — is 1024-dim, so each
-- table gains a sibling column plus its index. The old column keeps
-- serving until the switch; dropping it is a later migration.
--
-- portal_settings.embedding_dims (768|1024) is the switch — data, not
-- a deploy. match_portal_knowledge, match_portal_embeddings and
-- knowledge_index_pending all read it; portal-embed writes the column
-- it names. Switching back is the same UPDATE. See
-- docs/wiki/Knowledge.md for the runbook (backfill -> check -> switch).

create table if not exists public.portal_settings (
  key text primary key,
  value jsonb not null
);
alter table public.portal_settings enable row level security;

comment on table public.portal_settings is
  'Server-side feature switches as data — service-role only, read by security-definer functions. embedding_dims picks the live embedding column.';

insert into public.portal_settings (key, value)
values ('embedding_dims', '768')
on conflict (key) do nothing;

alter table public.portal_embeddings
  add column if not exists embedding_1024 vector(1024);
alter table public.portal_knowledge
  add column if not exists embedding_1024 vector(1024);

create index if not exists portal_embeddings_embedding_1024_idx
  on public.portal_embeddings using hnsw (embedding_1024 vector_cosine_ops);
create index if not exists portal_knowledge_embedding_1024_idx
  on public.portal_knowledge using hnsw (embedding_1024 vector_cosine_ops);

comment on column public.portal_embeddings.embedding_1024 is
  'Cohere Embed Multilingual vector (1024d) beside the 768d original — populated by portal-embed backfill_1024, live only after portal_settings.embedding_dims flips.';
comment on column public.portal_knowledge.embedding_1024 is
  'Cohere Embed Multilingual vector (1024d) beside the 768d original — populated by portal-embed backfill_1024, live only after portal_settings.embedding_dims flips.';

-- The setting reader every switch-aware function shares. SECURITY
-- DEFINER so it can see the service-role table. VOLATILE on purpose:
-- this is a live switch and a STABLE marking would let the planner
-- reuse a stale read inside a query — a one-row lookup is cheap.
create or replace function public.embedding_dims()
returns int
language sql
volatile
security definer
set search_path = public
as $$
  select coalesce((select (value #>> '{}')::int from public.portal_settings where key = 'embedding_dims'), 768)
$$;

-- The member-side match — same signature bar the now-unsized vector,
-- so the caller passes whichever dims the live embed rung produced.
drop function public.match_portal_embeddings(vector(768), uuid, text, int);
create function public.match_portal_embeddings(
  query_embedding vector,
  match_user uuid,
  match_scope text,
  match_count int default 6
)
returns table (source_table text, source_id uuid, content text, similarity float)
-- volatile: a STABLE marking freezes embedding_dims()'s read for the
-- statement, so a live switch would not take (verified locally).
language plpgsql volatile security definer set search_path = public
as $$
begin
  -- the else matters: `return query` appends and falls through, so
  -- both branches must be exclusive or a live flip throws a
  -- dimension mismatch on the second query.
  if public.embedding_dims() = 1024 then
    return query
      select e.source_table, e.source_id, e.content,
             1 - (e.embedding_1024 <=> query_embedding) as similarity
        from public.portal_embeddings e
       where e.user_id = match_user
         and e.scope = match_scope
         and e.embedding_1024 is not null
       order by e.embedding_1024 <=> query_embedding
       limit match_count;
  else
    return query
    select e.source_table, e.source_id, e.content,
           1 - (e.embedding <=> query_embedding) as similarity
      from public.portal_embeddings e
     where e.user_id = match_user
       and e.scope = match_scope
       and e.embedding is not null
     order by e.embedding <=> query_embedding
     limit match_count;
  end if;
end;
$$;
revoke all on function public.match_portal_embeddings(vector, uuid, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_embeddings(vector, uuid, text, int) to service_role;

-- The corpus match — the same body, twice: the 1024 column when the
-- setting says, the 768 column otherwise.
drop function public.match_portal_knowledge(vector(768), text, int);
create function public.match_portal_knowledge(
  query_embedding vector,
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
  appraisal jsonb,
  topic_slug text
)
language plpgsql volatile security definer set search_path = public
as $$
begin
  if public.embedding_dims() = 1024 then
    return query
      select k.slug, k.title, k.body, k.kind, k.source_label, k.source_url,
             1 - (k.embedding_1024 <=> query_embedding) as similarity,
             k.source_key,
             case when a.status = 'approved' then jsonb_build_object(
               'published', a.published,
               'jurisdiction', a.jurisdiction,
               'limits', a.limits,
               'not_for', a.not_for
             ) end as appraisal,
             k.topic_slug
      from public.portal_knowledge k
      left join public.portal_knowledge_sources s on s.key = k.source_key
      left join public.portal_knowledge_appraisals a on a.source_key = k.source_key
      where k.embedding_1024 is not null
        and k.status = 'active'
        and (s.status is null or s.status = 'active')
        and (k.kind = 'corpus' or (k.kind in ('member','topic') and k.lang = match_lang))
        and (k.kind <> 'topic' or (
          exists (
            select 1 from public.portal_knowledge_topics t
            where t.slug = k.topic_slug and t.status = 'published'
          ) and not exists (
            select 1 from public.portal_knowledge_topic_sources ts
            join public.portal_knowledge_sources cited on cited.key = ts.source_key
            where ts.topic_slug = k.topic_slug and cited.status <> 'active'
          )
        ))
      order by k.embedding_1024 <=> query_embedding
      limit match_count;
  else
    return query
    select k.slug, k.title, k.body, k.kind, k.source_label, k.source_url,
           1 - (k.embedding <=> query_embedding) as similarity,
           k.source_key,
           case when a.status = 'approved' then jsonb_build_object(
             'published', a.published,
             'jurisdiction', a.jurisdiction,
             'limits', a.limits,
             'not_for', a.not_for
           ) end as appraisal,
           k.topic_slug
    from public.portal_knowledge k
    left join public.portal_knowledge_sources s on s.key = k.source_key
    left join public.portal_knowledge_appraisals a on a.source_key = k.source_key
    where k.embedding is not null
      and k.status = 'active'
      and (s.status is null or s.status = 'active')
      and (k.kind = 'corpus' or (k.kind in ('member','topic') and k.lang = match_lang))
      and (k.kind <> 'topic' or (
        exists (
          select 1 from public.portal_knowledge_topics t
          where t.slug = k.topic_slug and t.status = 'published'
        ) and not exists (
          select 1 from public.portal_knowledge_topic_sources ts
          join public.portal_knowledge_sources cited on cited.key = ts.source_key
          where ts.topic_slug = k.topic_slug and cited.status <> 'active'
        )
      ))
    order by k.embedding <=> query_embedding
    limit match_count;
  end if;
end;
$$;
revoke all on function public.match_portal_knowledge(vector, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_knowledge(vector, text, int) to service_role;

-- Consent-checked swap-in now writes whichever embedding key the row
-- json carries — 'embedding' today, 'embedding_1024' after the switch.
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
      (user_id, scope, source_table, source_id, chunk_index, content, embedding, embedding_1024, embedding_model)
    select uid, 'mira', src_table, src_id,
           (r->>'chunk_index')::int,
           r->>'content',
           (r->>'embedding')::vector,
           (r->>'embedding_1024')::vector,
           r->>'embedding_model'
      from jsonb_array_elements(rows) r;
    get diagnostics n = row_count;
  end if;
  return n;
end;
$$;

revoke all on function public.replace_embeddings(uuid, text, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.replace_embeddings(uuid, text, uuid, jsonb) to service_role;

-- The desk's "waiting for the index" count follows the live column too.
create or replace function public.knowledge_index_pending()
returns int
language plpgsql
volatile
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int;
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  if public.embedding_dims() = 1024 then
    select count(*) into v_count
      from public.portal_knowledge k
      left join public.portal_knowledge_sources s on s.key = k.source_key
      where k.embedding_1024 is null and k.status = 'active'
        and (s.status is null or s.status = 'active');
  else
    select count(*) into v_count
      from public.portal_knowledge k
      left join public.portal_knowledge_sources s on s.key = k.source_key
      where k.embedding is null and k.status = 'active'
        and (s.status is null or s.status = 'active');
  end if;
  return v_count;
end;
$$;
