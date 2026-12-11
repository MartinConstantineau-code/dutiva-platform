-- Corpus commercial-use license hold.
--
-- The 2026-12-10 platform audit found that much of the corpus was adapted
-- from CC BY-NC / CC BY-NC-SA textbooks while Deep knowledge is presented as part
-- of a paid plan. The same review found government or public-education copies
-- whose reproduction terms are non-commercial or not clear enough to prove
-- paid-product redistribution rights.
--
-- This migration does not delete evidence or adapted rows. It retracts the
-- affected sources, which every retrieval path already honors by joining
-- portal_knowledge_sources and requiring status='active'. Reactivation must
-- be source-by-source after counsel or the rights holder confirms the exact
-- license, attribution, adaptation and share-alike obligations for commercial
-- use. Sources under licenses that permit commercial use (for example CC BY,
-- CC BY-SA where its share-alike duties are met, and Open Government Licence)
-- are not part of this hold.

update public.portal_knowledge_sources
set
  status = 'retracted',
  status_note = '2026-12-10 license audit: commercial-use rights are non-commercial, unclear or unverified; do not reactivate until counsel or the rights holder clears exact commercial, attribution, adaptation and share-alike obligations.',
  updated_at = now()
where key in (
  -- Creative Commons NonCommercial textbooks and adaptations.
  'libretexts-intro-psych',
  'nichol-mdcjs',
  'bccampus-social-psych',
  'libretexts-lifespan-dev',
  'rotel-biological-psych',
  'bccampus-research-methods',
  'bazan-drug-use',
  'goerling-human-sexuality',
  'berardi-trauma-informed',

  -- Non-commercial or insufficiently verified public/government copies.
  'ontario-mental-health-act',
  'gc-mental-health-help',
  'sk-mental-health-act',
  'mb-mental-health-act',
  'nb-mental-health-act',
  'nl-mental-health-act',
  'pe-mental-health-act',
  'qc-protection-persons',
  'ns-involuntary-treatment',
  'nt-mental-health-act',
  'yukon-mha-guides'
);
