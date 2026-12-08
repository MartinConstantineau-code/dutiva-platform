/* 0003_sentinel_self_serve — anyone creates their organization, invites
   their team, proves what it owns and leaves, without Dutiva
   (dutiva-platform ADR-0024, decision 1; Ops's 0003). No access grant, no
   seeded organization: Dutiva's own estate is an organization among others.

   The door, in the core's order: sentinel_claim_invitations() (waiting
   invitations become memberships), sentinel_memberships() (the caller's
   organizations), else sentinel_create_org(name).

   Answers are jsonb: {…} on success or {"error": code}; the apps map the
   codes to words.

   - sentinel_create_org(name) → {id} | {error: not_signed_in | blank_name | too_long}
   - org_invites: admins invite an email with a role (never owner); whoever
     signs in with that email claims it, once, before it expires.
   - sentinel_claim_invitations() → integer, how many became memberships.
   - sentinel_memberships() → [{organization_id, name, role, scan_max_tier,
     deletion_requested_at}]
   - sentinel_team(org) → [{user_id, email, role, joined_at}] (members only)
   - sentinel_set_role(org, user, role) → {} | {error: not_allowed | not_found | bad_role | last_owner}
   - sentinel_remove_member(org, user) → {} | {error: not_allowed | not_found | last_owner}
   - sentinel_leave_org(org) → {} | {error: not_a_member | last_owner}
   - sentinel_start_verification(asset, method) → {verification_id, token,
     record_name, record_value, file_path, expires_at} | {error: not_found |
     archived | verified | bad_method}
   - sentinel_request_deletion(org, typed_name) / sentinel_cancel_deletion(org)
     → {} | {error: not_allowed | name_mismatch | not_requested}
   Admins (owner, admin) manage the team; only an owner touches an owner or
   names one; the last owner stays. */

-- ── Creating an organization ────────────────────────────────────────────────

create or replace function public.sentinel_create_org(p_name text)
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
  role text not null default 'member' check (role in ('admin','member')),
  -- Unclaimed past it, it claims nothing.
  expires_at timestamptz not null default now() + interval '14 days',
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  accepted_by uuid references auth.users(id) on delete set null,
  check (expires_at > created_at)
);

create unique index if not exists org_invites_open_uniq
  on public.org_invites (organization_id, email) where accepted_at is null;

alter table public.org_invites enable row level security;
revoke all on public.org_invites from anon, authenticated;
grant select, insert, delete on public.org_invites to authenticated;
create policy "Admins see their organization's invitations" on public.org_invites
  for select to authenticated using (public.is_sentinel_admin(organization_id));
create policy "Admins invite" on public.org_invites
  for insert to authenticated with check (
    public.is_sentinel_admin(organization_id) and invited_by = (select auth.uid()) and accepted_at is null);
create policy "Admins withdraw an open invitation" on public.org_invites
  for delete to authenticated using (public.is_sentinel_admin(organization_id) and accepted_at is null);

/* The caller's waiting, unexpired invitations become memberships with the
   role fixed at invite time; how many. The address is the signed-in
   account's (auth.users), so only the mailbox's owner, who completed the
   email code, claims it. An existing membership is kept as it is; the
   invitation is still spent. */
create or replace function public.sentinel_claim_invitations()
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
    insert into public.organization_members (organization_id, user_id, role, invited_by)
    values (v_inv.organization_id, auth.uid(), v_inv.role, v_inv.invited_by)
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

-- The door's read: every organization the caller belongs to.
create or replace function public.sentinel_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'name', o.name,
           'role', m.role,
           'scan_max_tier', o.scan_max_tier,
           'deletion_requested_at', o.deletion_requested_at)
         order by o.name, o.id), '[]'::jsonb)
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
   where m.user_id = auth.uid();
$$;

-- ── The team ────────────────────────────────────────────────────────────────

create or replace function public.sentinel_owner_count(p_org uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.organization_members
   where organization_id = p_org and role = 'owner';
$$;

-- The team, with each member's sign-in email: for the organization's own
-- members only (anyone else gets an empty list).
create or replace function public.sentinel_team(p_org uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', m.user_id, 'email', lower(u.email), 'role', m.role, 'joined_at', m.joined_at)
         order by case m.role when 'owner' then 0 when 'admin' then 1 else 2 end, lower(u.email)), '[]'::jsonb)
    from public.organization_members m
    join auth.users u on u.id = m.user_id
   where m.organization_id = p_org and public.is_sentinel_member(p_org);
$$;

-- {} or {error}: not_allowed, not_found, bad_role, last_owner.
create or replace function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := public.sentinel_role(p_org);
  v_them text;
begin
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if p_role is null or p_role not in ('owner','admin','member') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  select role into v_them from public.organization_members
   where organization_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (v_them = 'owner' or p_role = 'owner') and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and p_role <> 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  update public.organization_members set role = p_role
   where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_allowed, not_found, last_owner.
create or replace function public.sentinel_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := public.sentinel_role(p_org);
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
  if v_them = 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.organization_members where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

-- {} or {error}: not_a_member, last_owner. Their own memories and
-- conversations in it leave with them.
create or replace function public.sentinel_leave_org(p_org uuid)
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
  if v_me = 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.sentinel_memories where organization_id = p_org and user_id = auth.uid();
  delete from public.sentinel_chat_threads where organization_id = p_org and user_id = auth.uid();
  delete from public.sentinel_chat_attachments where organization_id = p_org and user_id = auth.uid();
  delete from public.organization_members where organization_id = p_org and user_id = auth.uid();
  return '{}'::jsonb;
end;
$$;

-- ── Proving ownership ───────────────────────────────────────────────────────

/* Starts a verification (ENGINE.md, Verification and probe policy): mints
   the challenge token here, on the server, and marks the asset `pending`.
   `dns_txt` is for a domain (a TXT record `sentinel-verification=<token>` at
   the apex or at `_sentinel-verify.<domain>`); `file_challenge` is for a
   host, service or deploy (the token served at
   `/.well-known/sentinel-verify.txt`). sentinel-bot's `verify-asset` does
   the lookup; only it writes `verified`. Older open challenges for the asset
   lapse. */
create or replace function public.sentinel_start_verification(p_asset uuid, p_method text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a public.sentinel_assets;
  v_token text := encode(extensions.gen_random_bytes(20), 'hex');
  v_id uuid;
  v_expires timestamptz;
begin
  select * into v_a from public.sentinel_assets where id = p_asset for update;
  if v_a.id is null or not public.is_sentinel_member(v_a.organization_id) then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_a.archived_at is not null then
    return jsonb_build_object('error', 'archived');
  end if;
  if p_method is null
     or (p_method = 'dns_txt' and v_a.kind <> 'domain')
     or (p_method = 'file_challenge' and v_a.kind not in ('host','service','deploy'))
     or p_method not in ('dns_txt','file_challenge') then
    return jsonb_build_object('error', 'bad_method');
  end if;
  -- A host stays re-provable: its address proofs lapse after 30 days.
  if v_a.verification = 'verified' and v_a.kind <> 'host' then
    return jsonb_build_object('error', 'verified');
  end if;
  update public.sentinel_verifications set expires_at = greatest(issued_at + interval '1 second', now())
   where asset_id = v_a.id and verified_at is null and expires_at > now();
  insert into public.sentinel_verifications (organization_id, asset_id, method, token, issued_by)
  values (v_a.organization_id, v_a.id, p_method, v_token, auth.uid())
  returning id, expires_at into v_id, v_expires;
  if v_a.verification = 'unverified' then
    update public.sentinel_assets set verification = 'pending' where id = v_a.id;
  end if;
  return jsonb_build_object(
    'verification_id', v_id,
    'token', v_token,
    'record_name', case when p_method = 'dns_txt' then '_sentinel-verify.' || v_a.identifier end,
    'record_value', case when p_method = 'dns_txt' then 'sentinel-verification=' || v_token end,
    'file_path', case when p_method = 'file_challenge' then '/.well-known/sentinel-verify.txt' end,
    'expires_at', v_expires);
end;
$$;

-- ── Deleting an organization ────────────────────────────────────────────────

/* An owner asks, typing the organization's name; the sweep deletes it 30
   days on (HR's and Press's rule), and any owner can take it back before. */
create or replace function public.sentinel_request_deletion(p_org uuid, p_typed_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if public.sentinel_role(p_org) is distinct from 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select name into v_name from public.organizations where id = p_org for update;
  if btrim(coalesce(p_typed_name, '')) <> v_name then
    return jsonb_build_object('error', 'name_mismatch');
  end if;
  update public.organizations set deletion_requested_at = coalesce(deletion_requested_at, now())
   where id = p_org;
  return '{}'::jsonb;
end;
$$;

create or replace function public.sentinel_cancel_deletion(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.sentinel_role(p_org) is distinct from 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  update public.organizations set deletion_requested_at = null
   where id = p_org and deletion_requested_at is not null;
  if not found then
    return jsonb_build_object('error', 'not_requested');
  end if;
  return '{}'::jsonb;
end;
$$;

revoke all on function public.sentinel_create_org(text), public.sentinel_claim_invitations(),
  public.sentinel_memberships(), public.sentinel_owner_count(uuid), public.sentinel_team(uuid),
  public.sentinel_set_role(uuid, uuid, text), public.sentinel_remove_member(uuid, uuid),
  public.sentinel_leave_org(uuid), public.sentinel_start_verification(uuid, text),
  public.sentinel_request_deletion(uuid, text), public.sentinel_cancel_deletion(uuid)
  from public, anon, authenticated;
grant execute on function public.sentinel_create_org(text), public.sentinel_claim_invitations(),
  public.sentinel_memberships(), public.sentinel_team(uuid), public.sentinel_set_role(uuid, uuid, text),
  public.sentinel_remove_member(uuid, uuid), public.sentinel_leave_org(uuid),
  public.sentinel_start_verification(uuid, text), public.sentinel_request_deletion(uuid, text),
  public.sentinel_cancel_deletion(uuid)
  to authenticated;
