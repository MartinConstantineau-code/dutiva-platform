-- Mira can find what a person has reviewed. A published topic becomes one
-- portal_knowledge row per language, kind='topic', which the member shelf
-- never reads (its policy and queries take kind='member' only).
--
-- Search decides at read time: a topic that's withdrawn, retired, or citing a
-- source that's no longer active drops out on Mira's next turn, with nothing
-- to clean up. A row with no embedding can't be found, so changed text is
-- never matched by its old meaning. The review desk indexes pending rows
-- through portal-embed.

alter table public.portal_knowledge
  drop constraint if exists portal_knowledge_kind_check;
alter table public.portal_knowledge
  add constraint portal_knowledge_kind_check check (kind in ('member','corpus','topic'));
alter table public.portal_knowledge
  add column topic_slug text references public.portal_knowledge_topics(slug) on delete cascade;

-- Edited text needs a fresh embedding, for every kind of row.
create or replace function public.portal_knowledge_clear_stale_embedding()
returns trigger
language plpgsql
as $$
begin
  if new.title is distinct from old.title or new.body is distinct from old.body then
    new.embedding := null;
    new.embedding_model := null;
  end if;
  return new;
end;
$$;

create trigger portal_knowledge_stale_embedding
  before update of title, body on public.portal_knowledge
  for each row execute function public.portal_knowledge_clear_stale_embedding();

-- The hedge comes first: Mira's context keeps only the start of a long entry.
create or replace function public.portal_knowledge_sync_topic()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_lang text;
  v_slug text;
  v_title text;
  v_body text;
  v_label text;
begin
  if new.status <> 'published' then
    return new;
  end if;
  foreach v_lang in array array['en','fr'] loop
    v_slug := 'topic-' || new.slug || '-' || v_lang;
    v_title := new.title ->> v_lang;
    v_label := case v_lang when 'fr' then 'Centre de savoir Dutiva' else 'Dutiva Knowledge Centre' end;
    v_body := concat_ws(E'\n\n',
      new.summary ->> v_lang,
      case v_lang when 'fr' then 'À quel point est-ce sûr : ' else 'How sure: ' end || (new.sureness ->> v_lang),
      case when new.differences is not null then
        case v_lang when 'fr' then 'Où les sources divergent : ' else 'Where sources differ: ' end || (new.differences ->> v_lang)
      end,
      new.body ->> v_lang
    );
    update public.portal_knowledge
      set title = v_title, body = v_body, source_label = v_label, status = 'active'
      where slug = v_slug;
    if not found then
      insert into public.portal_knowledge (slug, title, body, kind, lang, source_label, source_key, topic_slug)
        values (v_slug, v_title, v_body, 'topic', v_lang, v_label, 'dutiva-authored', new.slug);
    end if;
  end loop;
  return new;
end;
$$;

create trigger portal_knowledge_topic_sync
  after insert or update of status, title, summary, body, sureness, differences
  on public.portal_knowledge_topics
  for each row execute function public.portal_knowledge_sync_topic();

-- Anything already published when this runs.
update public.portal_knowledge_topics set status = status where status = 'published';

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
  appraisal jsonb,
  topic_slug text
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
$$;
revoke all on function public.match_portal_knowledge(vector, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_knowledge(vector, text, int) to service_role;

-- What the review desk needs to know to keep the index current.
create or replace function public.knowledge_index_pending()
returns int
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int;
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  select count(*) into v_count
    from public.portal_knowledge k
    left join public.portal_knowledge_sources s on s.key = k.source_key
    where k.embedding is null and k.status = 'active'
      and (s.status is null or s.status = 'active');
  return v_count;
end;
$$;
revoke all on function public.knowledge_index_pending() from public, anon;
grant execute on function public.knowledge_index_pending() to authenticated;
