/* 0003_press_self_serve — anyone creates their organization's desk, invites
   their team and leaves, without Dutiva (dutiva-platform ADR-0022, decision
   1; HR's pattern). Answers are {…} or {error}; the apps map the codes.

   - press_create_org(name): a desk of the caller's own, with them as owner.
   - Invitations: an admin invites an email with a role; whoever signs in
     with that email claims it (claim_press_invitations), once.
   - press_set_role / press_remove_member: admins manage the team; only an
     owner touches an owner; the last owner stays.
   - press_leave_org: a member leaves; the last owner stays. */

-- ── Creating a desk ─────────────────────────────────────────────────────────

create or replace function public.press_slug(p_name text)
returns text
language sql
immutable
as $$
  select coalesce(nullif(trim(both '-' from regexp_replace(
    lower(translate(p_name,
      'àâäáãåçéèêëíìîïñóòôöõúùûüýÿÀÂÄÁÃÅÇÉÈÊËÍÌÎÏÑÓÒÔÖÕÚÙÛÜÝ',
      'aaaaaaceeeeiiiinooooouuuuyyaaaaaaceeeeiiiinooooouuuuy')),
    '[^a-z0-9]+', '-', 'g')), ''), 'desk');
$$;

create or replace function public.press_create_org(p_name text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_base text;
  v_slug text;
  v_n integer := 1;
  v_id uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;
  if length(v_name) = 0 then
    return jsonb_build_object('error', 'blank_name');
  end if;
  if length(v_name) > 200 then
    return jsonb_build_object('error', 'too_long');
  end if;
  v_base := left(public.press_slug(v_name), 60);
  v_slug := v_base;
  while exists (select 1 from public.press_orgs where slug = v_slug) loop
    v_n := v_n + 1;
    v_slug := v_base || '-' || v_n;
  end loop;
  insert into public.press_orgs (name, slug, created_by)
  values (v_name, v_slug, auth.uid())
  returning id into v_id;
  insert into public.press_access (org_id, user_id, role, granted_by)
  values (v_id, auth.uid(), 'owner', auth.uid());
  return jsonb_build_object('id', v_id, 'slug', v_slug);
end;
$$;

-- ── Invitations ─────────────────────────────────────────────────────────────

create table if not exists public.press_invitations (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.press_orgs(id) on delete cascade,
  email text not null check (email = lower(btrim(email)) and email like '%_@_%'),
  role text not null default 'member' check (role in ('admin','member')),
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  claimed_by uuid references auth.users(id) on delete set null
);

create unique index if not exists press_invitations_open_uniq
  on public.press_invitations (org_id, email) where claimed_at is null;

alter table public.press_invitations enable row level security;
create policy "Admins see their organization's invitations" on public.press_invitations
  for select to authenticated using (public.is_press_admin(org_id));
create policy "Admins invite" on public.press_invitations
  for insert to authenticated with check (public.is_press_admin(org_id) and invited_by = (select auth.uid()));
create policy "Admins withdraw an open invitation" on public.press_invitations
  for delete to authenticated using (public.is_press_admin(org_id) and claimed_at is null);

-- The caller's waiting invitations become memberships; how many.
create or replace function public.claim_press_invitations()
returns integer
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_email text := lower(btrim(coalesce(auth.jwt() ->> 'email', '')));
  v_inv record;
  v_count integer := 0;
begin
  if auth.uid() is null or v_email = '' then
    return 0;
  end if;
  for v_inv in
    select * from public.press_invitations
     where email = v_email and claimed_at is null
     for update
  loop
    insert into public.press_access (org_id, user_id, role, granted_by)
    values (v_inv.org_id, auth.uid(), v_inv.role, v_inv.invited_by)
    on conflict (org_id, user_id) do nothing;
    update public.press_invitations
       set claimed_at = now(), claimed_by = auth.uid()
     where id = v_inv.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- ── The team ────────────────────────────────────────────────────────────────

create or replace function public.press_owner_count(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::integer from public.press_access where org_id = p_org and role = 'owner';
$$;

revoke all on function public.press_owner_count(uuid) from public, anon, authenticated;

-- {} or {error}: not_allowed, not_found, bad_role, last_owner.
create or replace function public.press_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
  v_them text;
begin
  if p_role not in ('owner','admin','member') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  select role into v_me from public.press_access where org_id = p_org and user_id = auth.uid();
  if v_me is null or v_me = 'member' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.press_access where org_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (v_them = 'owner' or p_role = 'owner') and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and p_role <> 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  update public.press_access set role = p_role where org_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_allowed, not_found, last_owner.
create or replace function public.press_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
  v_them text;
begin
  select role into v_me from public.press_access where org_id = p_org and user_id = auth.uid();
  if v_me is null or v_me = 'member' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.press_access where org_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_them = 'owner' and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.press_access where org_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_a_member, last_owner.
create or replace function public.press_leave_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
begin
  select role into v_me from public.press_access
   where org_id = p_org and user_id = auth.uid() for update;
  if v_me is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me = 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.press_access where org_id = p_org and user_id = auth.uid();
  return '{}'::jsonb;
end;
$$;

revoke all on function public.press_create_org(text), public.claim_press_invitations(),
  public.press_set_role(uuid, uuid, text), public.press_remove_member(uuid, uuid),
  public.press_leave_org(uuid) from public, anon;
grant execute on function public.press_create_org(text), public.claim_press_invitations(),
  public.press_set_role(uuid, uuid, text), public.press_remove_member(uuid, uuid),
  public.press_leave_org(uuid) to authenticated;
