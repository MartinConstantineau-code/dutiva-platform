/* 0005_press_newsroom — each organization's own public newsroom
   (NEWSROOM.md; dutiva-platform ADR-0022): press.dutiva.ca/newsroom/<org>
   and /fr/salle-de-presse/<org>, rendered on request from anonymous reads.

   - press_orgs.newsroom_email: the press contact the newsroom shows as a
     mailto (empty: no contact line). Set by owners and admins through
     press_set_newsroom_email.
   - press_newsroom(org slug) and press_newsroom_release(org slug, release
     slug): the newsroom's only reads. One organization at a time, published
     releases dated now or earlier and visible press-kit assets only, capped,
     and never an id, an author or a desk column. An unknown organization, an
     organization with nothing public, and an unknown, unpublished or
     future-dated release all answer null, so the page 404s the same way for
     each (no existence leak).

   - 0002's two anon select policies ("Anyone reads a published release",
     "Anyone reads a visible press-kit asset") are dropped and anon's grants
     on press_releases and press_assets revoked: they let the anon key read
     every organization's published rows directly, every column included
     (created_by, org_id, future-dated rows). Amended into this migration
     before anything was deployed (2026-11-23), not a new one.

   The anon key's total reach after this migration: these two functions, and
   no table. press_test.sql enumerates it. */

alter table public.press_orgs
  add column if not exists newsroom_email text not null default ''
  constraint press_orgs_newsroom_email_check check (
    newsroom_email = ''
    or (length(newsroom_email) <= 254
        and newsroom_email ~ '^[A-Za-z0-9._%+-]+@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$')
  );

-- ── The public reads ────────────────────────────────────────────────────────

-- Times leave as UTC ISO strings so every reader sees the same instant.
create or replace function public.press_newsroom_time(p_at timestamptz)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select to_char(p_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
$$;

/* {org:{name, slug, newsroom_email},
    releases:[{slug, title_en, title_fr, body_en, body_fr, published_at}],  -- newest first, ≤100
    assets:[{kind, title, body_en, body_fr, storage_key}]}                 -- ≤50
   or null. */
create or replace function public.press_newsroom(p_org text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with o as (
    select id, name, slug, newsroom_email from public.press_orgs where slug = p_org
  ),
  r as (
    select r.slug, r.title_en, r.title_fr, r.body_en, r.body_fr, r.published_at
      from public.press_releases r join o on r.org_id = o.id
     where r.newsroom_state = 'published' and r.published_at <= now()
     order by r.published_at desc, r.slug
     limit 100
  ),
  a as (
    select a.kind, a.title, a.body_en, a.body_fr, a.storage_key, a.created_at
      from public.press_assets a join o on a.org_id = o.id
     where a.newsroom_visible
     order by case a.kind when 'boilerplate' then 0 when 'fact_sheet' then 1 when 'logo' then 2
                          when 'photo' then 3 else 4 end, a.created_at, a.title
     limit 50
  )
  select jsonb_build_object(
           'org', jsonb_build_object('name', o.name, 'slug', o.slug,
                                     'newsroom_email', o.newsroom_email),
           'releases', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'slug', r.slug, 'title_en', r.title_en, 'title_fr', r.title_fr,
                      'body_en', r.body_en, 'body_fr', r.body_fr,
                      'published_at', public.press_newsroom_time(r.published_at))
                    order by r.published_at desc, r.slug)
               from r), '[]'::jsonb),
           'assets', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'kind', a.kind, 'title', a.title, 'body_en', a.body_en,
                      'body_fr', a.body_fr, 'storage_key', a.storage_key)
                    order by case a.kind when 'boilerplate' then 0 when 'fact_sheet' then 1
                                         when 'logo' then 2 when 'photo' then 3 else 4 end,
                             a.created_at, a.title)
               from a), '[]'::jsonb))
    from o
   where exists (select 1 from r) or exists (select 1 from a);
$$;

/* {org:{name, slug, newsroom_email},
    release:{slug, title_en, title_fr, body_en, body_fr, published_at}}
   or null. */
create or replace function public.press_newsroom_release(p_org text, p_slug text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
           'org', jsonb_build_object('name', o.name, 'slug', o.slug,
                                     'newsroom_email', o.newsroom_email),
           'release', jsonb_build_object(
             'slug', r.slug, 'title_en', r.title_en, 'title_fr', r.title_fr,
             'body_en', r.body_en, 'body_fr', r.body_fr,
             'published_at', public.press_newsroom_time(r.published_at)))
    from public.press_orgs o
    join public.press_releases r on r.org_id = o.id
   where o.slug = p_org and r.slug = p_slug
     and r.newsroom_state = 'published' and r.published_at <= now();
$$;

-- ── The contact line ────────────────────────────────────────────────────────

-- {"ok":true} or {"error": "not_allowed" | "bad_email"}. Empty clears it.
create or replace function public.press_set_newsroom_email(p_org uuid, p_email text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := btrim(coalesce(p_email, ''));
  v_at integer;
begin
  if auth.uid() is null or p_org is null or not public.is_press_admin(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_email <> '' then
    if strpos(v_email, '@') = 0 then
      return jsonb_build_object('error', 'bad_email');
    end if;
    -- The domain is case-insensitive: keep it lower-cased.
    v_at := length(v_email) - strpos(reverse(v_email), '@') + 1;
    v_email := left(v_email, v_at) || lower(substr(v_email, v_at + 1));
    if length(v_email) > 254
       or v_email !~ '^[A-Za-z0-9._%+-]+@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' then
      return jsonb_build_object('error', 'bad_email');
    end if;
  end if;
  update public.press_orgs set newsroom_email = v_email where id = p_org;
  return jsonb_build_object('ok', true);
end;
$$;

-- ── Grants: anon reaches the two reads and nothing else ─────────────────────

drop policy if exists "Anyone reads a published release" on public.press_releases;
drop policy if exists "Anyone reads a visible press-kit asset" on public.press_assets;
revoke all on public.press_releases, public.press_assets from anon;

revoke all on function public.press_newsroom(text), public.press_newsroom_release(text, text),
  public.press_newsroom_time(timestamptz), public.press_set_newsroom_email(uuid, text)
  from public, anon, authenticated;
grant execute on function public.press_newsroom(text), public.press_newsroom_release(text, text)
  to anon, authenticated, service_role;
grant execute on function public.press_set_newsroom_email(uuid, text) to authenticated;

-- Earlier helpers that were left executable by PUBLIC: the trigger helper is
-- fired by its triggers, not called; the slug fold is called inside
-- press_create_org.
revoke all on function public.set_updated_at(), public.press_slug(text) from public, anon;
grant execute on function public.press_slug(text) to authenticated, service_role;
