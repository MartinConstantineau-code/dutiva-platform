-- Knowledge provenance + self-correction.
--
-- portal_knowledge_sources is the ledger of external resources — one
-- row per book/article/site fed into the corpus. Status answers "was
-- this fed, is it still true":
--   pending    — registered, not yet ingested (the "wasn't fed" list)
--   active     — retrievable
--   declined   — considered and rejected (scope/license) — stays listed
--   retracted  — later found wrong/harmful; chunks drop out instantly
--   superseded — replaced by a corrected edition (superseded_by links)
--
-- Row-level status on portal_knowledge corrects a single bad chunk
-- without retracting the whole source. Retrieval excludes anything
-- whose row or source isn't active — soft correction, audit stays.
--
-- Registry is service-role ops metadata; member reads keep their
-- inline source_label attribution.

create table if not exists public.portal_knowledge_sources (
  key           text primary key,
  title         text not null,
  author        text,
  publisher     text,
  source_url    text,
  license       text,
  lang          text not null default 'en',
  status        text not null default 'pending'
                check (status in ('pending','active','declined','retracted','superseded')),
  status_note   text,
  superseded_by text references public.portal_knowledge_sources(key),
  ingested_at   timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

alter table public.portal_knowledge_sources enable row level security;
-- No member policy — provenance is operational, not a surface.

alter table public.portal_knowledge
  add column if not exists source_key text references public.portal_knowledge_sources(key),
  add column if not exists status text not null default 'active'
    check (status in ('active','retracted')),
  add column if not exists status_note text;

insert into public.portal_knowledge_sources
  (key, title, author, publisher, source_url, license, status, ingested_at)
values
  ('libretexts-intro-psych',
   'Introduction to Psychology', 'LibreTexts', 'LibreTexts',
   'https://socialsci.libretexts.org/Bookshelves/Psychology/Introductory_Psychology/Introduction_to_Psychology_1e_(OpenStax)',
   'CC BY-NC-SA 3.0', 'active', now()),
  ('dutiva-authored',
   'Dutiva-authored reads', null, 'Dutiva', null,
   null, 'active', now()),
  ('nichol-mdcjs',
   'Mental Disorders and the Criminal Justice System', 'Anne Nichol',
   'Open Oregon Educational Resources',
   'https://openoregon.pressbooks.pub/mdcjs/',
   'CC BY-NC 4.0', 'pending', null)
on conflict (key) do nothing;

-- Corpus chunks derive from the LibreTexts book; so do the member
-- reads it was adapted into (retraction must cascade to both).
update public.portal_knowledge
  set source_key = 'libretexts-intro-psych'
  where source_key is null
    and (kind = 'corpus' or source_label ilike '%LibreTexts%');

update public.portal_knowledge
  set source_key = 'dutiva-authored'
  where source_key is null;

-- Retrieval honors both correction points: a retracted row drops out,
-- and so does every row whose source was retracted/superseded.
create or replace function public.match_portal_knowledge(
  query_embedding vector(768),
  match_lang text default 'en',
  match_count int default 6
)
returns table (slug text, title text, body text, kind text, source_label text, source_url text, similarity float)
language sql stable security definer set search_path = public
as $$
  select k.slug, k.title, k.body, k.kind, k.source_label, k.source_url,
         1 - (k.embedding <=> query_embedding) as similarity
  from public.portal_knowledge k
  left join public.portal_knowledge_sources s on s.key = k.source_key
  where k.embedding is not null
    and k.status = 'active'
    and (s.status is null or s.status = 'active')
    and (k.kind = 'corpus' or (k.kind = 'member' and k.lang = match_lang))
  order by k.embedding <=> query_embedding
  limit match_count;
$$;
revoke all on function public.match_portal_knowledge(vector, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_knowledge(vector, text, int) to service_role;
