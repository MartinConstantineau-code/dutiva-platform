-- Pinned posts: the standing room welcome (and later founder pins) must
-- not sink under newer threads. Sort key only — no RLS impact.
alter table public.community_posts
  add column pinned boolean not null default false;

create index community_posts_space_pinned_idx
  on public.community_posts (space_id, pinned desc, published_at desc)
  where parent_id is null;
