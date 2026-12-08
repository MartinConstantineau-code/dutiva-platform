/* 0003_ops_self_serve — anyone creates their organization, invites their
   team and leaves, without Dutiva (dutiva-platform ADR-0023, decision 1;
   Press's 0003, HR's 0168 and 0244). No admission row, no seeded
   organization: Dutiva's own are organizations among others.

   The door, in the core's order: ops_claim_invitations() (waiting
   invitations become memberships), ops_memberships() (the caller's
   organizations, an expired one flagged), else ops_create_org(name).

   Answers are jsonb: {…} on success or {"error": code}; the apps map the
   codes to words.

   - ops_create_org(name) → {id} | {error: not_signed_in | blank_name | too_long}
   - org_invites: admins invite an email with a role (never owner), a
     consultant's modules, the invitation's own expiry and the access
     window; whoever signs in with that email claims it, once, before it
     expires.
   - ops_claim_invitations() → integer, how many became memberships.
   - ops_invite(org, email, role, modules, access_expires_at) → {id} |
     {error: not_allowed | bad_email | bad_role | bad_modules | bad_expiry |
     already_member | already_invited}; the only way an invitation is made
     (no REST insert), `invited_by` the caller.
   - ops_memberships() → [{organization_id, member_id, name, legal_name,
     country, default_locale, role, granted_modules, access_expires_at,
     expired}] (the profile blank for an expired member)
   - ops_team(org) → [{member_id, user_id, email, display_name, role,
     granted_modules, access_expires_at, joined_at}], for any member who
     isn't expired; [] for anyone else
   - ops_update_org(org, name, legal_name, country, default_locale) → {} |
     {error: not_allowed | blank_name | too_long | bad_country | bad_locale};
     a null keeps that field
   - ops_record_export(org) → {} | {error: not_allowed}: the trail's
     `export` row when a member takes their copy
   - ops_set_role(org, user, role, modules, access_expires_at) → {} |
     {error: not_allowed | not_found | bad_role | bad_modules | bad_expiry | last_owner}
   - ops_remove_member(org, user) → {} | {error: not_allowed | not_found | last_owner}
   - ops_leave_org(org) → {} | {error: not_a_member | last_owner}
   Admins (owner, admin) manage the team; only an owner touches an owner or
   names one; the last owner stays.

   Amended in place on 2026-11-23, before any deploy: `ops_invite` replaces
   the REST insert on org_invites, the door returns the caller's
   `member_id` and the organization's profile, and the team, the profile's
   edit and the export's trail row are RPCs (ops_team, ops_update_org,
   ops_record_export). */

-- ── Creating an organization ────────────────────────────────────────────────

create or replace function public.ops_create_org(p_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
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
  insert into public.organizations (name, created_by)
  values (v_name, auth.uid())
  returning id into v_id;
  insert into public.organization_members (organization_id, user_id, role, invited_by)
  values (v_id, auth.uid(), 'owner', auth.uid());
  return jsonb_build_object('id', v_id);
end;
$$;

-- ── Invitations ─────────────────────────────────────────────────────────────

create table if not exists public.org_invites (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  email text not null check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
                             and length(email) <= 254),
  role text not null default 'member'
    check (role in ('admin','manager','professional','member','consultant','viewer')),
  granted_modules text[] not null default '{}'
    check (granted_modules <@ array['relationships','work','records','finance','governance']::text[]),
  -- The membership's window once claimed; null: no end.
  access_expires_at timestamptz,
  -- The invitation's own: unclaimed past it, it claims nothing.
  expires_at timestamptz not null default now() + interval '14 days',
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  accepted_by uuid references auth.users(id) on delete set null,
  -- A consultant is invited into at least one module; no one else into any.
  check ((role = 'consultant') = (cardinality(granted_modules) > 0)),
  check (expires_at > created_at),
  check (access_expires_at is null or access_expires_at > created_at)
);

create unique index if not exists org_invites_open_uniq
  on public.org_invites (organization_id, email) where accepted_at is null;

alter table public.org_invites enable row level security;
revoke all on public.org_invites from anon, authenticated;
-- Made only through ops_invite (below); admins read and withdraw open ones.
grant select, delete on public.org_invites to authenticated;
create policy "Admins see their organization's invitations" on public.org_invites
  for select to authenticated using (public.is_ops_admin(organization_id));
create policy "Admins withdraw an open invitation" on public.org_invites
  for delete to authenticated using (public.is_ops_admin(organization_id) and accepted_at is null);

create trigger org_invites_audit after insert or update or delete on public.org_invites
  for each row execute function public.ops_audit();

/* An admin invites an address with a role (never owner), a consultant's
   modules and the access window; `invited_by` is the caller. An open
   invitation to the same address that has run out is replaced (it claimed
   nothing). {id} or {error}: not_allowed, bad_email, bad_role,
   bad_modules (a consultant needs at least one, no one else has any),
   bad_expiry (the window ends in the past), already_member,
   already_invited (an open, unexpired invitation). */
create or replace function public.ops_invite(
  p_org uuid, p_email text, p_role text default 'member',
  p_modules text[] default '{}', p_access_expires_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_modules text[] := coalesce(p_modules, '{}');
  v_id uuid;
begin
  if not public.is_ops_admin(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return jsonb_build_object('error', 'bad_email');
  end if;
  if p_role is null or p_role not in ('admin','manager','professional','member','consultant','viewer') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  if not (v_modules <@ array['relationships','work','records','finance','governance']::text[])
     or (p_role = 'consultant') <> (cardinality(v_modules) > 0) then
    return jsonb_build_object('error', 'bad_modules');
  end if;
  if p_access_expires_at is not null and p_access_expires_at <= now() then
    return jsonb_build_object('error', 'bad_expiry');
  end if;
  if exists (select 1 from public.organization_members m join auth.users u on u.id = m.user_id
              where m.organization_id = p_org and lower(btrim(u.email)) = v_email) then
    return jsonb_build_object('error', 'already_member');
  end if;
  delete from public.org_invites
   where organization_id = p_org and email = v_email and accepted_at is null and expires_at <= now();
  begin
    insert into public.org_invites (organization_id, email, role, granted_modules, access_expires_at, invited_by)
    values (p_org, v_email, p_role, v_modules, p_access_expires_at, auth.uid())
    returning id into v_id;
  exception when unique_violation then
    return jsonb_build_object('error', 'already_invited');
  end;
  return jsonb_build_object('id', v_id);
end;
$$;

/* The caller's waiting, unexpired invitations become memberships, with the
   role, modules and window fixed at invite time; how many. The address is
   the signed-in account's (auth.users), so only the mailbox's owner, who
   completed the email code, claims it. An existing membership is kept as it
   is; the invitation is still spent. */
create or replace function public.ops_claim_invitations()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_email text;
  v_inv record;
  v_count integer := 0;
  v_new integer;
begin
  if auth.uid() is null then
    return 0;
  end if;
  select lower(btrim(u.email)) into v_email from auth.users u where u.id = auth.uid();
  if coalesce(v_email, '') = '' then
    return 0;
  end if;
  for v_inv in
    select * from public.org_invites
     where email = v_email and accepted_at is null and expires_at > now()
     order by created_at
     for update
  loop
    insert into public.organization_members
      (organization_id, user_id, role, granted_modules, access_expires_at, invited_by)
    values (v_inv.organization_id, auth.uid(), v_inv.role, v_inv.granted_modules,
            v_inv.access_expires_at, v_inv.invited_by)
    on conflict (organization_id, user_id) do nothing;
    get diagnostics v_new = row_count;
    update public.org_invites
       set accepted_at = now(), accepted_by = auth.uid()
     where id = v_inv.id;
    v_count := v_count + v_new;
  end loop;
  return v_count;
end;
$$;

-- The door's read: every organization the caller belongs to, an expired one
-- included and flagged (its records stay out of reach).
create or replace function public.ops_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'member_id', m.id,
           'name', o.name,
           'legal_name', case when m.access_expires_at is not null and m.access_expires_at <= now()
                              then '' else o.legal_name end,
           'country', case when m.access_expires_at is not null and m.access_expires_at <= now()
                           then '' else o.country end,
           'default_locale', case when m.access_expires_at is not null and m.access_expires_at <= now()
                                  then '' else o.default_locale end,
           'role', m.role,
           'granted_modules', to_jsonb(m.granted_modules),
           'access_expires_at', m.access_expires_at,
           'expired', m.access_expires_at is not null and m.access_expires_at <= now())
         order by o.name, o.id), '[]'::jsonb)
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
   where m.user_id = auth.uid();
$$;

-- ── The team ────────────────────────────────────────────────────────────────

/* The team as a member sees it: each membership with the person's sign-in
   address (auth.users) and the name they give themselves (profiles), for
   anyone in the organization who isn't expired; [] for anyone else. By role
   (owner first), then joining. */
create or replace function public.ops_team(p_org uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'member_id', m.id,
           'user_id', m.user_id,
           'email', lower(btrim(coalesce(u.email, ''))),
           'display_name', coalesce(p.display_name, ''),
           'role', m.role,
           'granted_modules', to_jsonb(m.granted_modules),
           'access_expires_at', m.access_expires_at,
           'joined_at', m.joined_at)
         order by public.ops_role_rank(m.role) desc, m.joined_at, m.id), '[]'::jsonb)
    from public.organization_members m
    left join auth.users u on u.id = m.user_id
    left join public.profiles p on p.id = m.user_id
   where m.organization_id = p_org and public.is_ops_member(p_org);
$$;

/* The organization's profile, by its owners and admins: a null keeps the
   field. {} or {error}: not_allowed, blank_name, too_long (a name past 200
   or a legal name past 300, after trimming), bad_country (two capital
   letters, ISO 3166-1), bad_locale (en or fr). */
create or replace function public.ops_update_org(
  p_org uuid, p_name text default null, p_legal_name text default null,
  p_country text default null, p_default_locale text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text := btrim(p_name);
  v_legal text := btrim(p_legal_name);
  v_country text := upper(btrim(p_country));
begin
  if not public.is_ops_admin(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_name is not null and length(v_name) = 0 then
    return jsonb_build_object('error', 'blank_name');
  end if;
  if length(v_name) > 200 or length(v_legal) > 300 then
    return jsonb_build_object('error', 'too_long');
  end if;
  if v_country is not null and v_country !~ '^[A-Z]{2}$' then
    return jsonb_build_object('error', 'bad_country');
  end if;
  if p_default_locale is not null and p_default_locale not in ('en','fr') then
    return jsonb_build_object('error', 'bad_locale');
  end if;
  update public.organizations
     set name = coalesce(v_name, name),
         legal_name = coalesce(v_legal, legal_name),
         country = coalesce(v_country, country),
         default_locale = coalesce(p_default_locale, default_locale)
   where id = p_org;
  return '{}'::jsonb;
end;
$$;

/* A member took their copy of the organization's records (an export, made
   on the device from what they reach): one `export` row in the trail
   (MODULES.md, Lifecycle honesty), the actor the caller. {} or
   {error: not_allowed} for anyone not a member, or expired. */
create or replace function public.ops_record_export(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_ops_member(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  insert into public.audit_events (organization_id, actor_user_id, action, entity_type, entity_id, detail)
  values (p_org, auth.uid(), 'export', 'organizations', p_org,
          jsonb_build_object('role', public.ops_role(p_org)));
  return '{}'::jsonb;
end;
$$;

create or replace function public.ops_owner_count(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.organization_members
   where organization_id = p_org and role = 'owner';
$$;

/* A member's role, a consultant's modules and the access window, at once.
   {} or {error}: not_allowed, not_found, bad_role, bad_modules (a consultant
   needs at least one, no one else has any), bad_expiry (an owner has no end),
   last_owner. */
create or replace function public.ops_set_role(
  p_org uuid, p_user uuid, p_role text,
  p_modules text[] default '{}', p_access_expires_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := public.ops_role(p_org);
  v_them text;
  v_modules text[] := coalesce(p_modules, '{}');
begin
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if p_role is null or p_role not in ('owner','admin','manager','professional','member','consultant','viewer') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  if not (v_modules <@ array['relationships','work','records','finance','governance']::text[])
     or (p_role = 'consultant') <> (cardinality(v_modules) > 0) then
    return jsonb_build_object('error', 'bad_modules');
  end if;
  if p_role = 'owner' and p_access_expires_at is not null then
    return jsonb_build_object('error', 'bad_expiry');
  end if;
  select role into v_them from public.organization_members
   where organization_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (v_them = 'owner' or p_role = 'owner') and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and p_role <> 'owner' and public.ops_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  update public.organization_members
     set role = p_role,
         granted_modules = (select coalesce(array_agg(distinct x order by x), '{}') from unnest(v_modules) x),
         access_expires_at = p_access_expires_at
   where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_allowed, not_found, last_owner.
create or replace function public.ops_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := public.ops_role(p_org);
  v_them text;
begin
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.organization_members
   where organization_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_them = 'owner' and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and public.ops_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.organization_members where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_a_member, last_owner. An expired member may still leave.
create or replace function public.ops_leave_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  select role into v_me from public.organization_members
   where organization_id = p_org and user_id = auth.uid() for update;
  if v_me is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me = 'owner' and public.ops_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.organization_members where organization_id = p_org and user_id = auth.uid();
  return '{}'::jsonb;
end;
$$;

revoke all on function public.ops_create_org(text), public.ops_claim_invitations(),
  public.ops_invite(uuid, text, text, text[], timestamptz),
  public.ops_memberships(), public.ops_owner_count(uuid),
  public.ops_team(uuid), public.ops_update_org(uuid, text, text, text, text),
  public.ops_record_export(uuid),
  public.ops_set_role(uuid, uuid, text, text[], timestamptz),
  public.ops_remove_member(uuid, uuid), public.ops_leave_org(uuid)
  from public, anon, authenticated;
grant execute on function public.ops_create_org(text), public.ops_claim_invitations(),
  public.ops_invite(uuid, text, text, text[], timestamptz),
  public.ops_memberships(), public.ops_set_role(uuid, uuid, text, text[], timestamptz),
  public.ops_remove_member(uuid, uuid), public.ops_leave_org(uuid),
  public.ops_team(uuid), public.ops_update_org(uuid, text, text, text, text),
  public.ops_record_export(uuid)
  to authenticated;
