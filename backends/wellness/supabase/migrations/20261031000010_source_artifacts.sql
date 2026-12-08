-- Long-term preservation for corpus sources.
--
-- Two copies per source, recorded on the registry row:
--   artifact_path — the ORIGINAL in the private `corpus-sources`
--     storage bucket (PDF or raw fetch; survives link rot)
--   corpus/sources/<key>.txt in the repo — the exact text extract the
--     ingest script consumed (byte-reproducible regeneration, kept in
--     git so it versions with the code that parsed it)
--
-- Regeneration runbook: repo text -> scripts/ingest_*.py -> SQL
-- migration -> db push -> portal-embed corpus backfill. The original
-- is for audit/re-extraction only.

alter table public.portal_knowledge_sources
  add column if not exists artifact_path text;

update public.portal_knowledge_sources set artifact_path = 'corpus-sources/libretexts-intro-psych.pdf' where key = 'libretexts-intro-psych';
update public.portal_knowledge_sources set artifact_path = 'corpus-sources/nichol-mdcjs.pdf' where key = 'nichol-mdcjs';
update public.portal_knowledge_sources set artifact_path = 'corpus-sources/alberta-ccrb-guide.pdf' where key = 'alberta-ccrb-guide';
update public.portal_knowledge_sources set artifact_path = 'corpus-sources/wikibooks-can-crim-mi.txt' where key = 'wikibooks-can-crim-mi';
