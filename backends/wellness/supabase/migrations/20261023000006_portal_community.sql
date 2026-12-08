-- Community v1: pseudonymous spaces + the AI moderation pipeline.
-- Design notes:
-- * Members appear by handle only. community_handles maps account↔handle
--   and is owner+staff readable — other members only ever see the
--   handle_text snapshot denormalized onto each post. No member directory.
-- * All writes to community_posts go through the community-submit edge
--   function (the status machine is service-owned). RLS scopes reads:
--   published + space membership, own rows any status, staff everything.
-- * moderation_events is an append-only ledger (staff-readable via RLS);
--   moderation_queue is the founder's digest — fail-closed: unreviewed
--   holds expire, they never auto-publish.
-- * member_standing holds tier/sanctions — member reads own row only.
-- * is_staff on portal_members gates the staff console; the founder is
--   flagged via SQL, never app code.
-- * Reports are plain member inserts — the trigger increments
--   report_count, auto-hides at threshold, and opens the queue row.

alter table public.portal_members
  add column if not exists is_staff boolean not null default false;

create or replace function public.is_staff() returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select coalesce(
    (select is_staff from public.portal_members where user_id = auth.uid()),
    false
  )
$$;
revoke all on function public.is_staff() from public;
revoke all on function public.is_staff() from anon;
grant execute on function public.is_staff() to authenticated;

-- ── Handles ────────────────────────────────────────────────────────────
create table public.community_handles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  handle text not null,
  status text not null default 'active' check (status in ('active', 'held', 'rejected')),
  accepted_policy int not null default 1,
  created_at timestamptz not null default now()
);
alter table public.community_handles enable row level security;
create unique index community_handles_handle_lower
  on public.community_handles (lower(handle));

create policy community_handles_select
  on public.community_handles for select to authenticated
  using (user_id = auth.uid() or public.is_staff());

-- ── Spaces ─────────────────────────────────────────────────────────────
create table public.community_spaces (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  kind text not null check (kind in ('prompted', 'open')),
  name_en text not null,
  name_fr text not null,
  desc_en text not null default '',
  desc_fr text not null default '',
  prompt_en text,
  prompt_fr text,
  member_cap int not null default 40,
  position int not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.community_spaces enable row level security;

create policy community_spaces_select
  on public.community_spaces for select to authenticated
  using (active or public.is_staff());

insert into public.community_spaces
  (slug, kind, name_en, name_fr, desc_en, desc_fr, prompt_en, prompt_fr, position)
values
  ('open-floor', 'open', 'The public square', 'La place publique',
   'The shared room — whatever is on your mind, say it here. Open to every member.',
   'La salle commune — ce qui vous occupe, dites-le ici. Ouverte à tous les membres.',
   null, null, 0),
  ('small-wins', 'prompted', 'Small wins', 'Petites victoires',
   'One good thing, however small — said out loud.',
   'Une bonne chose, si petite soit-elle — dite à voix haute.',
   'What is one small thing that went okay lately?',
   'Qu''est-ce qui a été correct dernièrement, même un petit quelque chose ?', 1);

-- ── Space membership (no directory — members see only their own rows) ───
create table public.community_space_members (
  space_id uuid not null references public.community_spaces (id) on delete cascade,
  member_id uuid not null references auth.users (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (space_id, member_id)
);
alter table public.community_space_members enable row level security;

create policy csm_select_own
  on public.community_space_members for select to authenticated
  using (member_id = auth.uid() or public.is_staff());

create policy csm_insert_own
  on public.community_space_members for insert to authenticated
  with check (
    member_id = auth.uid()
    and exists (
      select 1 from public.community_spaces s
      where s.id = space_id and s.active
    )
    and exists (
      select 1 from public.community_handles h
      where h.user_id = auth.uid() and h.status = 'active'
    )
    and (
      select count(*) from public.community_space_members sm
      where sm.space_id = space_id
    ) < (select member_cap from public.community_spaces s where s.id = space_id)
  );

create policy csm_delete_own
  on public.community_space_members for delete to authenticated
  using (member_id = auth.uid());

-- ── Posts (writes via function only) ───────────────────────────────────
create table public.community_posts (
  id uuid primary key default gen_random_uuid(),
  space_id uuid not null references public.community_spaces (id) on delete cascade,
  parent_id uuid references public.community_posts (id) on delete cascade,
  author_id uuid not null references auth.users (id) on delete cascade,
  handle_text text not null,
  body text not null,
  lang text not null default 'en' check (lang in ('en', 'fr')),
  status text not null default 'held'
    check (status in ('held', 'published', 'removed', 'rejected', 'hidden', 'expired')),
  status_reason text,
  category text,
  severity text,
  confidence numeric,
  report_count int not null default 0,
  is_prompt boolean not null default false,
  content_hash text not null default '',
  policy_version int not null default 1,
  edited_at timestamptz,
  created_at timestamptz not null default now(),
  published_at timestamptz,
  resolved_at timestamptz,
  resolved_by text
);
alter table public.community_posts enable row level security;

create index community_posts_space_top
  on public.community_posts (space_id, published_at desc) where parent_id is null;
create index community_posts_parent
  on public.community_posts (parent_id, published_at) where parent_id is not null;
create index community_posts_open
  on public.community_posts (status, created_at) where status in ('held', 'hidden');
create index community_posts_author
  on public.community_posts (author_id, created_at desc);

create policy cp_select
  on public.community_posts for select to authenticated
  using (
    public.is_staff()
    or author_id = auth.uid()
    or (
      status = 'published'
      and exists (
        select 1 from public.community_space_members m
        where m.space_id = community_posts.space_id
          and m.member_id = auth.uid()
      )
    )
  );

create policy cp_delete_own
  on public.community_posts for delete to authenticated
  using (author_id = auth.uid());

-- ── Reports (member insert → trigger does the escalation) ──────────────
create table public.community_reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.community_posts (id) on delete cascade,
  reporter_id uuid not null references auth.users (id) on delete cascade,
  reason text not null default 'other',
  note text,
  created_at timestamptz not null default now(),
  unique (post_id, reporter_id)
);
alter table public.community_reports enable row level security;

create policy cr_insert_own
  on public.community_reports for insert to authenticated
  with check (
    reporter_id = auth.uid()
    and exists (
      select 1 from public.community_posts p
      where p.id = post_id and p.status = 'published'
    )
  );

create policy cr_select
  on public.community_reports for select to authenticated
  using (reporter_id = auth.uid() or public.is_staff());

-- ── Moderation ledger + queue + standing + policy ──────────────────────
create table public.moderation_events (
  id bigint generated always as identity primary key,
  subject_type text not null check (subject_type in ('post', 'handle')),
  subject_id uuid not null,
  stage text not null,
  actor text not null,
  category text,
  severity text,
  confidence numeric,
  action text not null,
  rationale text,
  model text,
  policy_version int,
  created_at timestamptz not null default now()
);
alter table public.moderation_events enable row level security;
create index me_subject on public.moderation_events (subject_id, created_at desc);
create index me_recent on public.moderation_events (created_at desc);

create policy me_select_staff
  on public.moderation_events for select to authenticated
  using (public.is_staff());

create table public.moderation_queue (
  id uuid primary key default gen_random_uuid(),
  subject_type text not null check (subject_type in ('post', 'handle')),
  subject_id uuid not null,
  kind text not null check (kind in ('held', 'report', 'appeal', 'crisis', 'flag', 'audit')),
  severity text not null default 's3',
  state text not null default 'open' check (state in ('open', 'resolved')),
  opened_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_action text,
  resolved_by uuid references auth.users (id)
);
alter table public.moderation_queue enable row level security;
-- One open item per (subject, kind) — repeat reports fold into the same row.
create unique index mq_open_dedupe
  on public.moderation_queue (subject_id, kind) where state = 'open';
create index mq_open on public.moderation_queue (opened_at) where state = 'open';

create policy mq_select_staff
  on public.moderation_queue for select to authenticated
  using (public.is_staff());
create policy mq_update_staff
  on public.moderation_queue for update to authenticated
  using (public.is_staff()) with check (public.is_staff());

create table public.member_standing (
  user_id uuid primary key references auth.users (id) on delete cascade,
  tier text not null default 'new' check (tier in ('new', 'established', 'restricted')),
  strikes int not null default 0,
  muted_until timestamptz,
  suspended boolean not null default false,
  published_count int not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.member_standing enable row level security;

create policy ms_select_own
  on public.member_standing for select to authenticated
  using (user_id = auth.uid() or public.is_staff());

create table public.moderation_policies (
  version int primary key,
  body_en text not null,
  body_fr text not null,
  thresholds jsonb not null default '{}'::jsonb,
  active boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.moderation_policies enable row level security;

create policy mp_select
  on public.moderation_policies for select to authenticated
  using (active or public.is_staff());

insert into public.moderation_policies (version, body_en, body_fr, thresholds, active)
values (
  1,
  'Community rules — the short version
1. Be kind. This is a support space, not a debate stage.
2. Share experience, not instructions. "What helped me" is welcome; telling someone to start, stop, or change a treatment is not.
3. Keep it anonymous. No real names — yours or anyone''s — no contact details, no identifying details.
4. No harassment, hate, or sexual content. No spam, selling, or recruiting.
5. In crisis? Call or text 9-8-8, or 911 if you are in immediate danger. This space is not a crisis service.
Posts that break the rules may be held, removed, or hidden. You can appeal any removal — a person reviews it.',
  'Règles de la communauté — la version courte
1. Soyez bienveillant·e·s. C''est un espace de soutien, pas une arène de débat.
2. Partagez des expériences, pas des consignes. « Ce qui m''a aidé·e » est bienvenu; dire à quelqu''un de commencer, d''arrêter ou de changer un traitement ne l''est pas.
3. Restez anonyme. Pas de vrais noms — ni le vôtre ni celui des autres —, pas de coordonnées, pas de détails identifiants.
4. Pas de harcèlement, de haine ni de contenu sexuel. Pas de spam, de vente ni de sollicitation.
5. En crise ? Appelez ou textez le 9-8-8, ou le 911 en danger immédiat. Cet espace n''est pas un service de crise.
Les publications qui enfreignent les règles peuvent être retenues, retirées ou masquées. Vous pouvez contester tout retrait — une personne le révise.',
  '{"holdExpireHours": 72, "reportHideThreshold": 2, "postsPerDay": {"new": 3, "established": 10, "restricted": 2}, "promoteAfterCount": 10, "promoteAfterDays": 14}'::jsonb,
  true
);

-- ── Report trigger: count, auto-hide at threshold, queue, ledger ───────
create or replace function public.on_community_report() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_count int;
  v_threshold int;
begin
  update public.community_posts
     set report_count = report_count + 1
   where id = new.post_id
  returning report_count into v_count;

  select coalesce(
    (select (thresholds ->> 'reportHideThreshold')::int
       from public.moderation_policies where active limit 1),
    2
  ) into v_threshold;

  insert into public.moderation_events
    (subject_type, subject_id, stage, actor, action, rationale)
  values
    ('post', new.post_id, 'report', 'member', 'note', new.reason);

  if v_count >= v_threshold then
    update public.community_posts
       set status = 'hidden', resolved_by = 'reports', resolved_at = now()
     where id = new.post_id and status = 'published';
    insert into public.moderation_queue (subject_type, subject_id, kind, severity)
    values ('post', new.post_id, 'report', 's2')
    on conflict do nothing;
  else
    insert into public.moderation_queue (subject_type, subject_id, kind, severity)
    values ('post', new.post_id, 'report', 's3')
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create trigger community_reports_after_insert
  after insert on public.community_reports
  for each row execute function public.on_community_report();

-- ── Cron → community-moderate (sweeps held-expiry, judge retries) ──────
-- Same wiring as trigger_portal_notify: pg_cron → SECURITY DEFINER →
-- vault key → net.http_post. Requires the vault secret:
--   select vault.create_secret('<COMMUNITY_CRON_KEY>', 'community_moderate_key',
--          'Cron key used by the community-moderate trigger');
create or replace function public.trigger_community_moderate() returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_key text;
begin
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'community_moderate_key';

  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[community-moderate] vault secret "community_moderate_key" is not set; skipping run';
    return;
  end if;

  perform net.http_post(
    url     := 'https://oxvlggxlovwcdrzfgmcm.supabase.co/functions/v1/community-moderate',
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer sb_publishable_QKsu3lAn0COaR8RPwr5rXw_OWm02K__',
      'x-community-key', v_key
    ),
    body    := '{}'::jsonb,
    timeout_milliseconds := 20000
  );
end;
$$;

revoke all on function public.trigger_community_moderate() from public;
revoke all on function public.trigger_community_moderate() from anon, authenticated;
grant execute on function public.trigger_community_moderate() to service_role;

-- Every 30 min, offset from portal-notify's */15 ticks.
select cron.schedule('community-moderate', '7,37 * * * *', $$select public.trigger_community_moderate()$$);

comment on table public.community_posts is
  'Pseudonymous community content. Status machine is service-owned (community-submit). Members read published posts in joined spaces plus all their own rows.';
comment on table public.community_handles is
  'Account↔handle mapping. Owner+staff only — other members see the handle_text snapshot on posts, never this table.';
comment on table public.moderation_events is
  'Append-only verdict ledger: stage, actor, category/severity/confidence, action, rationale, model, policy_version.';
comment on table public.moderation_queue is
  'The founder digest — one open item per (subject, kind). Fail-closed: unreviewed holds expire via community-moderate.';
