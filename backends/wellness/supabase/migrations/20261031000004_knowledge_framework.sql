-- Knowledge framework: one corpus, two consumers.
--
-- kind='member'  → curated reads on the Library shelf (hedged prose).
-- kind='corpus'  → dense retrieval chunks feeding Mira (mechanical
--                  extraction, source-tagged — never rendered on the shelf).
--
-- theme is the shared taxonomy with the exercise categories; a read can
-- point at the exercise that practices it (exercise_slug) so the shelf
-- cross-links instead of dead-ending.
--
-- Retrieval: match_portal_knowledge is service-role only — the corpus
-- stays server-side plumbing, matching match_portal_embeddings' shape.
-- Members never bulk-read corpus chunks.

alter table public.portal_knowledge
  add column if not exists kind text not null default 'member' check (kind in ('member','corpus')),
  add column if not exists theme text,
  add column if not exists exercise_slug text,
  add column if not exists section_ref text,
  add column if not exists chunk_index int not null default 0,
  add column if not exists embedding_model text;

-- 1536→768 to match the nomic-embed-text rung; every value is null
-- today so the alter is a relabel.
alter table public.portal_knowledge alter column embedding type vector(768);

/* Member reads → themes (+ the exercise each one feeds into). */
update public.portal_knowledge set theme = 'sleep', exercise_slug = 'wind-down'
  where slug in ('sleep-hygiene','circadian-rhythm','sleep-hygiene-fr','circadian-rhythm-fr');
update public.portal_knowledge set theme = 'worry', exercise_slug = 'grounding-54321' where slug in ('anxiety-general','anxiety-general-fr');
update public.portal_knowledge set theme = 'worry', exercise_slug = 'thought-record'
  where slug in ('suppressing-thoughts','worry-time','thought-records','suppressing-thoughts-fr','worry-time-fr','thought-records-fr');
update public.portal_knowledge set theme = 'motivation', exercise_slug = 'behavioral-activation'
  where slug in ('behavioral-activation','energy-and-rest','self-efficacy','behavioral-activation-fr','energy-and-rest-fr','self-efficacy-fr');
update public.portal_knowledge set theme = 'emotions', exercise_slug = 'values-check'
  where slug in ('writing-it-out','emotion-appraisal','writing-it-out-fr','emotion-appraisal-fr');
update public.portal_knowledge set theme = 'habits'
  where slug in ('nonlinear-days','reinforcement-basics','spacing-practice','nonlinear-days-fr','reinforcement-basics-fr','spacing-practice-fr');
update public.portal_knowledge set theme = 'connection'
  where slug in ('social-support','social-support-fr');

/* Semantic match over the shared corpus — corpus chunks in either
   language plus member reads in the caller's language. */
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
  where k.embedding is not null
    and (k.kind = 'corpus' or (k.kind = 'member' and k.lang = match_lang))
  order by k.embedding <=> query_embedding
  limit match_count;
$$;
revoke all on function public.match_portal_knowledge(vector, text, int) from public, anon, authenticated;
grant execute on function public.match_portal_knowledge(vector, text, int) to service_role;
