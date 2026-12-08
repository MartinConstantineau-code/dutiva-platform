-- ADR-0009, server topic tags: the fixed, moderated topic list and the
-- judge's labels on each post.
-- * community_topics — the canonical bilingual list members pick from in
--   Story and the judge labels with. Fixed and moderated: members read
--   the active rows, only the service writes. French self-authored.
-- * community_posts.topics — the judge's labels from that list, written
--   at moderation. They ride the row into for_you_pool, so the device's
--   ranking never asks the server what the member is working on.

create table public.community_topics (
  key text primary key check (key ~ '^[a-z][a-z0-9_]{1,30}$'),
  name_en text not null,
  name_fr text not null,
  position int not null default 0,
  active boolean not null default true
);
alter table public.community_topics enable row level security;

comment on table public.community_topics is
  'The fixed, moderated topic list (ADR-0009 decision 2): members pick theirs in Story — kept in the vault on the device, never sent — and the judge labels each post from this list. French names self-authored.';

create policy community_topics_select
  on public.community_topics for select to authenticated
  using (active or public.is_staff());

insert into public.community_topics (key, name_en, name_fr, position) values
  ('sleep',         'Sleep',          'Sommeil',          1),
  ('anxiety',       'Anxiety',        'Anxiété',          2),
  ('low_mood',      'Low mood',       'Humeur basse',     3),
  ('grief',         'Grief',          'Deuil',            4),
  ('work',          'Work',           'Travail',          5),
  ('relationships', 'Relationships',  'Relations',        6),
  ('loneliness',    'Loneliness',     'Solitude',         7),
  ('stress',        'Stress',         'Stress',           8),
  ('self_worth',    'Self-worth',     'Estime de soi',    9),
  ('habits',        'Habits',         'Habitudes',       10),
  ('family',        'Family',         'Famille',         11),
  ('money',         'Money',          'Argent',          12),
  ('health',        'Health',         'Santé',           13),
  ('meaning',       'Meaning',        'Sens',            14),
  ('gratitude',     'Gratitude',      'Gratitude',       15);

-- The judge's labels, validated against the list at write time.
alter table public.community_posts
  add column topics text[] not null default '{}';

comment on column public.community_posts.topics is
  'The judge''s labels from community_topics, written at moderation. The device ranks For you by overlap with the member''s vault topics; the server never learns them.';
