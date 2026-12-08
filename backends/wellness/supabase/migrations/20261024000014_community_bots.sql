-- Community bots (spec: docs/wiki/Community-Bots.md) — local-model
-- personas acting inside the community under bounded roles. Config
-- rows, not code: roles/scopes/caps grow toward fuller participants
-- over time. Bots are real auth users that never sign in — posts ride
-- the same table/RLS/standing machinery; is_bot marks their content
-- and feeds the member-facing badge + mute.

create table public.community_bots (
  id uuid primary key default gen_random_uuid(),
  -- Lazily created by the worker on first sweep (admin user + handle).
  user_id uuid references auth.users (id) on delete set null,
  handle_text text not null,
  role text not null check (role in ('listener', 'house')),
  -- null = the public square only; set = those room ids.
  space_scope uuid[],
  reply_delay_hours int not null default 12,
  daily_cap int not null default 5,
  model_name text, -- null → MOD_MODEL_NAME at sweep time
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.community_bots enable row level security;
-- Staff-only: members never read bot config — the visible marker
-- lives on the posts themselves.
create policy community_bots_staff on public.community_bots
  for all to authenticated
  using (public.is_staff()) with check (public.is_staff());

alter table public.community_posts
  add column if not exists is_bot boolean not null default false;
create index if not exists community_posts_bot_idx
  on public.community_posts (is_bot) where is_bot;

-- The house bot posts one standing welcome per room.
alter table public.community_spaces
  add column if not exists welcome_posted_at timestamptz;

-- Member-facing "hide bot replies" — honest pref, syncs across devices.
alter table public.portal_members
  add column if not exists community_hide_bots boolean not null default false;

-- The first personas: one presence, two bounded jobs. Hazelbrook is
-- deliberately bot-named — warm but never pretend-human.
insert into public.community_bots
  (handle_text, role, reply_delay_hours, daily_cap)
values
  ('Hazelbrook', 'house', 1, 3),
  ('Hazelbrook', 'listener', 12, 5);
