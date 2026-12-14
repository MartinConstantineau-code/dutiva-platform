/* 0013_org_closing — self-serve organization deletion with a 30-day keep,
   as ADR-0022 decision 1 records. An owner closes the organization only by
   typing its name. It then opens to no member through the row-security
   helpers; the door's privileged membership read still lists it so an owner
   can take the closing back before its purge day. The sweep purges it after
   30 days: every organization-keyed row cascades, usage evidence loses the
   organization key, and a tombstone keeps only the id and dates. */

alter table public.press_orgs
  add column if not exists closing_requested_at timestamptz,
  add column if not exists closing_requested_by uuid references auth.users(id) on delete set null,
  add column if not exists purge_after timestamptz;
alter table public.press_orgs drop constraint if exists press_orgs_closing_pair;
alter table public.press_orgs add constraint press_orgs_closing_pair
  check ((closing_requested_at is null) = (purge_after is null));

create index if not exists press_orgs_purge_after_idx on public.press_orgs (purge_after)
  where purge_after is not null;

create table if not exists public.press_org_deletions (
  id uuid primary key,
  requested_at timestamptz not null,
  purged_at timestamptz not null default now()
);
alter table public.press_org_deletions enable row level security;
revoke all on public.press_org_deletions from anon, authenticated;

create or replace function press_private.press_org_open(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.press_orgs o
                  where o.id = p_org and o.closing_requested_at is null);
$$;

revoke all on function press_private.press_org_open(uuid) from public, anon, authenticated, service_role;
grant execute on function press_private.press_org_open(uuid) to authenticated, service_role;

-- A closing organization is out of reach to every member, exactly as a
-- non-member's is. The door's own RPC below bypasses RLS narrowly and still
-- lists it with its purge day so an owner can cancel.
create or replace function press_private.is_press_member(check_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.press_access a
    where a.org_id = check_org and a.user_id = auth.uid()
      and press_private.press_org_open(check_org)
  );
$$;

create or replace function press_private.is_press_admin(check_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.press_access a
    where a.org_id = check_org and a.user_id = auth.uid() and a.role in ('owner','admin')
      and press_private.press_org_open(check_org)
  );
$$;

-- The door's read. Unlike the PostgREST membership rows it replaces, this
-- includes a closing organization (and only its public profile fields), so
-- its owner can still cancel while there is time.
create or replace function press_private.press_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'name', o.name,
           'slug', o.slug,
           'website', coalesce(o.website, ''),
           'newsroom_email', coalesce(o.newsroom_email, ''),
           'agent_ceiling', coalesce(o.agent_ceiling, '{}'::jsonb),
           'role', a.role,
           'closing', o.closing_requested_at is not null,
           'purge_after', o.purge_after)
         order by lower(o.name), o.id), '[]'::jsonb)
    from public.press_access a
    join public.press_orgs o on o.id = a.org_id
   where a.user_id = auth.uid();
$$;

create or replace function public.press_memberships()
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return press_private.press_memberships();
end;
$$;

revoke all on function press_private.press_memberships() from public, anon, authenticated, service_role;
grant execute on function press_private.press_memberships() to authenticated, service_role;
revoke all on function public.press_memberships() from public, anon;
grant execute on function public.press_memberships() to authenticated, service_role;

create or replace function press_private.press_close_org(p_org uuid, p_confirm_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org record;
  v_after timestamptz := now() + interval '30 days';
begin
  if auth.uid() is null or not exists (
    select 1 from public.press_access
     where org_id = p_org and user_id = auth.uid() and role = 'owner'
  ) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select id, name, closing_requested_at into v_org
    from public.press_orgs where id = p_org for update;
  if v_org.id is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.closing_requested_at is not null then
    return jsonb_build_object('error', 'already_closing');
  end if;
  if lower(btrim(coalesce(p_confirm_name, ''))) <> lower(btrim(v_org.name)) then
    return jsonb_build_object('error', 'wrong_name');
  end if;
  perform pg_catalog.set_config('press.org_closing_write', 'on', true);
  update public.press_orgs
     set closing_requested_at = now(), closing_requested_by = auth.uid(), purge_after = v_after
   where id = p_org;
  return jsonb_build_object('purge_after', v_after);
end;
$$;

create or replace function press_private.press_cancel_close(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org record;
begin
  if auth.uid() is null or not exists (
    select 1 from public.press_access
     where org_id = p_org and user_id = auth.uid() and role = 'owner'
  ) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select id, closing_requested_at, purge_after into v_org
    from public.press_orgs where id = p_org for update;
  if v_org.id is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.closing_requested_at is null then
    return jsonb_build_object('error', 'not_closing');
  end if;
  if v_org.purge_after <= now() then
    return jsonb_build_object('error', 'too_late');
  end if;
  perform pg_catalog.set_config('press.org_closing_write', 'on', true);
  update public.press_orgs
     set closing_requested_at = null, closing_requested_by = null, purge_after = null
   where id = p_org;
  return '{}'::jsonb;
end;
$$;

create or replace function public.press_close_org(p_org uuid, p_confirm_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return press_private.press_close_org(p_org, p_confirm_name);
end;
$$;

create or replace function public.press_cancel_close(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return press_private.press_cancel_close(p_org);
end;
$$;

revoke all on function press_private.press_close_org(uuid, text),
  press_private.press_cancel_close(uuid)
  from public, anon, authenticated, service_role;
grant execute on function press_private.press_close_org(uuid, text),
  press_private.press_cancel_close(uuid) to authenticated, service_role;
revoke all on function public.press_close_org(uuid, text), public.press_cancel_close(uuid)
  from public, anon;
grant execute on function public.press_close_org(uuid, text), public.press_cancel_close(uuid)
  to authenticated, service_role;

create or replace function press_private.press_orgs_due_for_purge()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select o.id from public.press_orgs o
   where o.closing_requested_at is not null and o.purge_after <= now()
   order by o.purge_after, o.id
   limit 20;
$$;

-- The public-row keeper rightly refuses ordinary deletes of a published
-- release, visible asset or sent pitch. An organization purge is the one
-- deletion that must still cascade them away, so only it carries this
-- transaction-local bypass.
create or replace function public.press_external_row_kept()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if pg_catalog.current_setting('press.org_purge', true) = 'on' then
    return old;
  end if;
  if tg_table_name = 'press_releases' and (to_jsonb(old) ->> 'newsroom_state') = 'published' then
    raise exception 'published' using errcode = '23514';
  end if;
  if tg_table_name = 'press_assets' and (to_jsonb(old) ->> 'newsroom_visible')::boolean then
    raise exception 'published' using errcode = '23514';
  end if;
  if tg_table_name = 'press_pitches' and (to_jsonb(old) ->> 'sent_at') is not null then
    raise exception 'sent_kept' using errcode = '23514';
  end if;
  return old;
end;
$$;

revoke execute on function public.press_external_row_kept()
  from public, anon, authenticated;

/* The lifecycle columns are the close/cancel/account-deletion functions'
   alone. A direct PostgREST update otherwise lets any admin cancel — or
   worse, backdate — a closing without the owner's typed act. The bypass is
   transaction-local and set only inside those functions; PostgREST exposes
   no way to set it before a table write. */
create or replace function public.press_org_closing_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if ((to_jsonb(new) -> 'closing_requested_at') is distinct from (to_jsonb(old) -> 'closing_requested_at')
      or (to_jsonb(new) -> 'closing_requested_by') is distinct from (to_jsonb(old) -> 'closing_requested_by')
      or (to_jsonb(new) -> 'purge_after') is distinct from (to_jsonb(old) -> 'purge_after'))
     and pg_catalog.current_setting('press.org_closing_write', true) is distinct from 'on' then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  -- The organization token ceiling protects the platform's spend; raising
  -- it is operations' act (the service role), never a member's direct write.
  if (to_jsonb(new) -> 'ai_daily_token_cap') is distinct from (to_jsonb(old) -> 'ai_daily_token_cap')
     and auth.uid() is not null then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  return new;
end;
$$;

revoke execute on function public.press_org_closing_guard() from public, anon, authenticated;

drop trigger if exists press_org_closing_guard on public.press_orgs;
create trigger press_org_closing_guard
  before update on public.press_orgs
  for each row execute function public.press_org_closing_guard();

create or replace function press_private.press_purge_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_requested timestamptz;
begin
  select closing_requested_at into v_requested from public.press_orgs
   where id = p_org and closing_requested_at is not null and purge_after <= now()
   for update;
  if v_requested is null then
    return jsonb_build_object('error', 'not_due');
  end if;
  perform pg_catalog.set_config('press.org_purge', 'on', true);
  update public.ai_telemetry_events set org_id = null where org_id = p_org;
  update public.ai_usage_claims set org_id = null where org_id = p_org;
  delete from public.press_orgs where id = p_org;
  insert into public.press_org_deletions (id, requested_at) values (p_org, v_requested)
  on conflict (id) do nothing;
  return '{}'::jsonb;
end;
$$;

revoke all on function press_private.press_orgs_due_for_purge(),
  press_private.press_purge_org(uuid)
  from public, anon, authenticated, service_role;
grant execute on function press_private.press_orgs_due_for_purge(),
  press_private.press_purge_org(uuid) to service_role;

-- An account deletion may be the only member of an organization. Its desk is
-- organization evidence, not the person's own rows, so it is not deleted with
-- the sign-in; but neither may it become an ownerless record nobody can ever
-- reach or erase. As in HR, losing its last member closes it for the same
-- 30-day purge. (An owner with a team behind them is still refused above.)
create or replace function press_private.press_delete_account_access(p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v record;
  v_blocked uuid[] := '{}'::uuid[];
  v_orgs uuid[] := '{}'::uuid[];
begin
  if p_user is null then
    return jsonb_build_object('error', 'user_required');
  end if;
  for v in
    select org_id, role from public.press_access
     where user_id = p_user
     order by org_id
  loop
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || v.org_id::text, 0));
    v_orgs := v_orgs || v.org_id;
    if v.role = 'owner'
       and exists (select 1 from public.press_access
                    where org_id = v.org_id and user_id is distinct from p_user)
       and not exists (select 1 from public.press_access
                        where org_id = v.org_id and user_id is distinct from p_user and role = 'owner') then
      v_blocked := v_blocked || v.org_id;
    end if;
  end loop;
  if array_length(v_blocked, 1) is not null then
    return jsonb_build_object('error', 'last_owner', 'org_ids', v_blocked);
  end if;
  delete from public.press_access where user_id = p_user;
  perform pg_catalog.set_config('press.org_closing_write', 'on', true);
  update public.press_orgs o
     set closing_requested_at = now(), closing_requested_by = p_user,
         purge_after = now() + interval '30 days'
   where o.id = any(v_orgs)
     and o.closing_requested_at is null
     and not exists (select 1 from public.press_access a where a.org_id = o.id);
  return jsonb_build_object('ok', true);
end;
$$;

-- Closing is public as well as private: the organization cannot edit or
-- retract its newsroom while it is closed, so the only reads that power it
-- answer nothing until an owner keeps the organization. The purge removes
-- the rows themselves after the 30 days.
create or replace function public.press_newsroom(p_org text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with o as (
    select id, name, slug, newsroom_email from public.press_orgs
     where slug = p_org and closing_requested_at is null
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
   where o.slug = p_org and r.slug = p_slug and o.closing_requested_at is null
     and r.newsroom_state = 'published' and r.published_at <= now();
$$;
