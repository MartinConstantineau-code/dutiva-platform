-- Shared posts keep a provenance hint for the founder's digest only:
-- 'record_share' = the post was written via the record's share-to-square
-- path. Not a back-reference — just a marker; members never see it.
alter table public.community_posts
  add column if not exists source text
  check (source is null or source = 'record_share');
