/* 0002_press — the desk (DATA_MODEL.md, as dutiva-platform ADR-0022 amends
   it). Ported from Dutiva Web's PR lineage (0192, 0194, 0195, 0198, 0203,
   0207, 0210, 0214, 0215, 0231, 0232, 0234) with the spec's deltas:
   per-user → per-organization (`org_id` + `created_by`), bilingual `_en`/
   `_fr` pairs, releases first-class, the new entities. Every desk row is
   its organization's, read and written by its members; chats, memories and
   attachments stay their author's. The newsroom's published releases and
   visible assets are the only rows anyone may read without signing in. */

-- ── Organizations and membership ────────────────────────────────────────────

create table if not exists public.press_orgs (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200),
  slug text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.press_access (
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','admin','member')),
  granted_by uuid references auth.users(id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (org_id, user_id)
);

create index if not exists press_access_user_idx on public.press_access (user_id);

create or replace function public.is_press_member(check_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.press_access a
    where a.org_id = check_org and a.user_id = auth.uid()
  );
$$;

create or replace function public.is_press_admin(check_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.press_access a
    where a.org_id = check_org and a.user_id = auth.uid() and a.role in ('owner','admin')
  );
$$;

revoke all on function public.is_press_member(uuid), public.is_press_admin(uuid) from public, anon;
grant execute on function public.is_press_member(uuid), public.is_press_admin(uuid) to authenticated;

alter table public.press_orgs enable row level security;
create policy "Members read their organization" on public.press_orgs
  for select to authenticated using (public.is_press_member(id));
create policy "Admins rename their organization" on public.press_orgs
  for update to authenticated using (public.is_press_admin(id)) with check (public.is_press_admin(id));

alter table public.press_access enable row level security;
create policy "Members see their organization's members" on public.press_access
  for select to authenticated using (public.is_press_member(org_id));
-- Roles change and members leave through 0003's functions only.

-- ── The desk's tables ───────────────────────────────────────────────────────

create table if not exists public.press_campaigns (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  name text not null check (length(btrim(name)) between 1 and 200),
  channel text not null default 'mixed'
    check (channel in ('mixed','social','search','display','email','press','events','other')),
  status text not null default 'draft' check (status in ('draft','active','paused','done')),
  objective text not null default '',
  budget_cad numeric(12,2) check (budget_cad is null or budget_cad >= 0),
  starts_on date,
  ends_on date check (ends_on is null or starts_on is null or ends_on >= starts_on),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.press_content_items (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  campaign_id uuid references public.press_campaigns(id) on delete set null,
  kind text not null default 'post' check (kind in ('post','ad','article','brief')),
  title_en text not null default '',
  title_fr text not null default '',
  body_en text not null default '',
  body_fr text not null default '',
  channel text not null default '',
  status text not null default 'draft' check (status in ('draft','scheduled','published')),
  scheduled_for timestamptz,
  published_url text not null default '',
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.press_releases (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  campaign_id uuid references public.press_campaigns(id) on delete set null,
  slug text not null check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  title_en text not null default '',
  title_fr text not null default '',
  body_en text not null default '',
  body_fr text not null default '',
  state text not null default 'draft' check (state in ('draft','scheduled','newsroom')),
  scheduled_for timestamptz,
  published_at timestamptz,
  newsroom_state text not null default 'internal' check (newsroom_state in ('internal','published')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (org_id, slug),
  -- Published to the newsroom only by the human act that also sets the time.
  check (newsroom_state = 'internal' or (state = 'newsroom' and published_at is not null))
);

create table if not exists public.press_outlets (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  name text not null check (length(btrim(name)) between 1 and 200),
  kind text not null default 'online'
    check (kind in ('print','broadcast','online','podcast','newsletter','other')),
  market text not null default 'national' check (market in ('national','regional','local')),
  language text not null default 'en' check (language in ('en','fr','bilingual')),
  website text not null default '',
  note text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.press_media_contacts (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  outlet_id uuid references public.press_outlets(id) on delete set null,
  name text not null check (length(btrim(name)) between 1 and 200),
  beat text not null default '',
  email text not null default '',
  note text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.press_lists (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  name text not null check (length(btrim(name)) between 1 and 200),
  note text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.press_list_members (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  list_id uuid not null references public.press_lists(id) on delete cascade,
  contact_id uuid not null references public.press_media_contacts(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (list_id, contact_id)
);

create table if not exists public.press_pitches (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  contact_id uuid references public.press_media_contacts(id) on delete set null,
  outlet_id uuid references public.press_outlets(id) on delete set null,
  campaign_id uuid references public.press_campaigns(id) on delete set null,
  subject_en text not null default '',
  subject_fr text not null default '',
  body_en text not null default '',
  body_fr text not null default '',
  status text not null default 'drafted'
    check (status in ('drafted','sent','replied','coverage','declined','none')),
  -- Human-marked: the desk never sends.
  sent_at timestamptz,
  outcome_note text not null default '',
  follow_up_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status = 'drafted' or sent_at is not null)
);

create table if not exists public.press_keywords (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  keyword text not null check (length(btrim(keyword)) between 1 and 200),
  target_url text not null default '',
  position smallint check (position is null or position between 1 and 100),
  previous_position smallint check (previous_position is null or previous_position between 1 and 100),
  checked_at timestamptz,
  created_at timestamptz not null default now()
);

create unique index if not exists press_keywords_org_keyword_uniq
  on public.press_keywords (org_id, lower(btrim(keyword)));

create table if not exists public.press_mentions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  outlet_id uuid references public.press_outlets(id) on delete set null,
  campaign_id uuid references public.press_campaigns(id) on delete set null,
  source text not null default '',
  title text not null check (length(btrim(title)) >= 1),
  url text not null default '',
  sentiment text not null default 'neutral' check (sentiment in ('positive','neutral','negative')),
  -- Machine tone: shown as a suggestion, never blended into the human mark.
  sentiment_auto text check (sentiment_auto is null or sentiment_auto in ('positive','neutral','negative')),
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create unique index if not exists press_mentions_org_url_uniq
  on public.press_mentions (org_id, url) where url <> '';

create table if not exists public.press_geo_prompts (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  prompt text not null check (length(btrim(prompt)) >= 1),
  engine text not null default 'chatgpt'
    check (engine in ('chatgpt','perplexity','gemini','copilot','other')),
  result text not null default 'unchecked'
    check (result in ('unchecked','cited','mentioned','absent')),
  note text not null default '',
  note_source text not null default 'manual' check (note_source in ('manual','auto')),
  checked_at timestamptz,
  checked_via text not null default 'manual' check (checked_via in ('manual','auto')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists press_geo_prompts_org_prompt_uniq
  on public.press_geo_prompts (org_id, lower(btrim(prompt)));

create table if not exists public.press_feeds (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  url text not null check (url ~* '^https?://'),
  label text not null default '',
  last_synced_at timestamptz,
  last_item_count integer,
  created_at timestamptz not null default now(),
  unique (org_id, url)
);

create table if not exists public.press_connections (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  provider text not null check (provider in ('buffer','linkedin','meta','search_console')),
  -- A designed seam: v1 shows `pending` only.
  status text not null default 'pending' check (status in ('pending','connected','error','disconnected')),
  account_label text not null default '',
  connected_at timestamptz,
  created_at timestamptz not null default now(),
  unique (org_id, provider)
);

create table if not exists public.press_briefs (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  kind text not null check (kind in ('interview_prep','crisis','coverage_summary')),
  title_en text not null default '',
  title_fr text not null default '',
  body_en text not null default '',
  body_fr text not null default '',
  related jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.press_assets (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  kind text not null check (kind in ('logo','boilerplate','photo','fact_sheet','other')),
  title text not null default '',
  body_en text not null default '',
  body_fr text not null default '',
  storage_key text,
  newsroom_visible boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.press_suggestions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  kind text not null,
  title_en text not null default '',
  title_fr text not null default '',
  payload jsonb not null default '{}'::jsonb,
  source text not null default 'model' check (source in ('model','cron','rule')),
  status text not null default 'pending' check (status in ('pending','accepted','dismissed')),
  dedupe_key text,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references auth.users(id) on delete set null,
  resolved_action text
);

create unique index if not exists press_suggestions_pending_dedupe
  on public.press_suggestions (org_id, kind, dedupe_key)
  where status = 'pending' and dedupe_key is not null;

create table if not exists public.press_desk_runs (
  id uuid primary key default gen_random_uuid(),
  org_id uuid references public.press_orgs(id) on delete cascade,
  kind text not null check (kind in ('feeds','prompts','daily','manual')),
  feeds_polled integer not null default 0,
  items_added integer not null default 0,
  prompts_checked integer not null default 0,
  warnings jsonb not null default '[]'::jsonb,
  duration_ms integer,
  status text not null default 'ok' check (status in ('ok','partial','failed')),
  created_at timestamptz not null default now()
);

-- ── What is the member's own inside the shared desk ─────────────────────────

create table if not exists public.press_memories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  kind text not null default 'note',
  text_en text not null default '',
  text_fr text not null default '',
  source text not null default 'model' check (source in ('model','human')),
  created_at timestamptz not null default now()
);

create table if not exists public.press_chat_threads (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  title text,
  created_at timestamptz not null default now()
);

create table if not exists public.press_chat_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  thread_id uuid references public.press_chat_threads(id) on delete cascade,
  role text not null check (role in ('user','assistant')),
  content text not null,
  action jsonb,
  sources jsonb,
  reasoning text,
  feedback smallint check (feedback in (-1, 1)),
  feedback_reason text,
  created_at timestamptz not null default now()
);

create table if not exists public.press_chat_attachments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  message_id uuid references public.press_chat_messages(id) on delete cascade,
  storage_key text not null,
  mime text not null,
  size_bytes integer not null check (size_bytes >= 0),
  extraction text not null default 'pending' check (extraction in ('pending','done','failed','skipped')),
  created_at timestamptz not null default now()
);

-- ── Timestamps, indexes, row security ───────────────────────────────────────

do $$
declare t text;
begin
  foreach t in array array['press_campaigns','press_content_items','press_releases',
    'press_pitches','press_geo_prompts','press_briefs','press_assets']
  loop
    execute format('create trigger %I before update on public.%I for each row execute function public.set_updated_at()',
      t || '_updated_at', t);
  end loop;
  foreach t in array array['press_campaigns','press_content_items','press_releases',
    'press_outlets','press_media_contacts','press_lists','press_list_members','press_pitches',
    'press_keywords','press_mentions','press_geo_prompts','press_feeds','press_connections',
    'press_briefs','press_assets','press_suggestions','press_desk_runs']
  loop
    execute format('create index if not exists %I on public.%I (org_id, created_at desc)', t || '_org_idx', t);
    execute format('alter table public.%I enable row level security', t);
  end loop;
  -- The desk: every member reads and writes the organization's book.
  foreach t in array array['press_campaigns','press_content_items','press_releases',
    'press_outlets','press_media_contacts','press_lists','press_list_members','press_pitches',
    'press_keywords','press_mentions','press_geo_prompts','press_feeds','press_connections',
    'press_briefs','press_assets']
  loop
    execute format('create policy "Members work the desk" on public.%I for all to authenticated using (public.is_press_member(org_id)) with check (public.is_press_member(org_id))', t);
  end loop;
  -- The member's own.
  foreach t in array array['press_memories','press_chat_threads','press_chat_messages','press_chat_attachments']
  loop
    execute format('create index if not exists %I on public.%I (user_id, created_at desc)', t || '_user_idx', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy "A member keeps their own" on public.%I for all to authenticated using ((select auth.uid()) = user_id and public.is_press_member(org_id)) with check ((select auth.uid()) = user_id and public.is_press_member(org_id))', t);
  end loop;
end
$$;

-- The review queue: filed by the server (service role), read and resolved
-- by members; resolving can't touch what was filed.
create policy "Members read the review queue" on public.press_suggestions
  for select to authenticated using (public.is_press_member(org_id));
create policy "Members resolve the review queue" on public.press_suggestions
  for update to authenticated using (public.is_press_member(org_id)) with check (public.is_press_member(org_id));
revoke all on public.press_suggestions from authenticated;
grant select on public.press_suggestions to authenticated;
grant update (status, resolved_at, resolved_by, resolved_action) on public.press_suggestions to authenticated;

-- The sweep's record: written by the server, read by members.
create policy "Members read the sweep's runs" on public.press_desk_runs
  for select to authenticated using (org_id is not null and public.is_press_member(org_id));
revoke insert, update, delete on public.press_desk_runs from authenticated;

-- ── The newsroom: what a human published, and nothing else ──────────────────

create policy "Anyone reads a published release" on public.press_releases
  for select to anon using (newsroom_state = 'published');
create policy "Anyone reads a visible press-kit asset" on public.press_assets
  for select to anon using (newsroom_visible = true);
grant select on public.press_releases, public.press_assets to anon;

-- ── A keyword's check: the old position kept as the previous one ────────────

create or replace function public.press_keyword_check(p_keyword uuid, p_position integer)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if p_position is not null and (p_position < 1 or p_position > 100) then
    raise exception 'bad_position';
  end if;
  update public.press_keywords
     set previous_position = position, position = p_position, checked_at = now()
   where id = p_keyword;
end;
$$;

revoke execute on function public.press_keyword_check(uuid, integer) from public, anon;
grant execute on function public.press_keyword_check(uuid, integer) to authenticated;
