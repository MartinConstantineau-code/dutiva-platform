/* Organization self-deletion (dutiva-platform ADR-0020; the retention rules in
   docs/consumer/data/retention-and-deletion.md, RET-REQ-001 to 004, 014).

   Self-serve: an owner deletes their organization without asking Dutiva.

   1. An active owner asks, typing the organization's name. The organization
      closes at once to every member (is_org_member, is_org_admin and
      org_member_has_module answer false for it), and is purged 30 days
      later unless an owner cancels first.
   2. Refused while a paid subscription is live (cancel it in Billing first,
      so nobody is charged for a closed organization) and while any record
      is under legal hold (a hold is placed by designated people and must
      outlast the organization).
   3. The purge (daily, purge-organizations): the worker removes the
      organization's stored files (every bucket, keys under `<org id>/`), then
      purge_organization deletes every row keyed to it and the organization
      itself, and keeps a tombstone (its id and the two dates, nothing else).
      Payment records stay with Stripe, as the law requires; people's own
      accounts stay theirs.

   Rollback:
     select cron.unschedule('purge-organizations');
     drop function if exists public.trigger_organization_purge();
     drop function if exists public.purge_organization(uuid);
     drop function if exists public.organizations_due_for_purge();
     drop function if exists public.my_organization_deletions();
     drop function if exists public.cancel_organization_deletion(uuid);
     drop function if exists public.request_organization_deletion(uuid, text);
     drop trigger if exists organizations_pin_deletion_columns on public.organizations;
     drop function if exists public.pin_organization_deletion_columns();
     drop table if exists public.organization_deletions;
     alter table public.organizations drop column if exists deletion_requested_at,
       drop column if exists deletion_requested_by, drop column if exists purge_after;
     -- and restore the three predicates from 0244. */

-- ── 1. The request, on the organization ─────────────────────────────────────

alter table public.organizations
  add column if not exists deletion_requested_at timestamptz,
  add column if not exists deletion_requested_by uuid references auth.users (id) on delete set null,
  add column if not exists purge_after timestamptz;

create index if not exists organizations_purge_after_idx
  on public.organizations (purge_after)
  where purge_after is not null;

-- Only the functions below set these; a client's update keeps them. The
-- check is the database role, not the token's: the functions below run as
-- their owner on an owner's token, and must get through.
create or replace function public.pin_organization_deletion_columns()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  new.deletion_requested_at := old.deletion_requested_at;
  new.deletion_requested_by := old.deletion_requested_by;
  new.purge_after := old.purge_after;
  return new;
end;
$$;

revoke execute on function public.pin_organization_deletion_columns()
  from public, anon, authenticated;

drop trigger if exists organizations_pin_deletion_columns on public.organizations;
create trigger organizations_pin_deletion_columns
  before update on public.organizations
  for each row execute function public.pin_organization_deletion_columns();

-- The tombstone: that an organization was purged, and when. Nothing else.
create table if not exists public.organization_deletions (
  organization_id uuid primary key,
  requested_at timestamptz not null,
  purged_at timestamptz not null default now()
);

alter table public.organization_deletions enable row level security;
revoke all on table public.organization_deletions from anon, authenticated;
grant all on table public.organization_deletions to service_role;

-- ── 2. A closing organization opens to no member ────────────────────────────
-- 0244's predicates, each with one more clause. Dutiva staff (is_admin) still
-- see it, as they see every organization.

create or replace function public.organization_is_closing(check_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.organizations o
    where o.id = check_org_id and o.deletion_requested_at is not null
  );
$$;

revoke all on function public.organization_is_closing(uuid) from public, anon;
grant execute on function public.organization_is_closing(uuid) to authenticated;

create or replace function public.is_org_member(check_org_id uuid, check_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or (
    not public.organization_is_closing(check_org_id)
    and exists (
      select 1 from public.organization_members om
      where om.organization_id = check_org_id
        and om.user_id = check_user_id
        and om.status = 'active'
        and (om.access_expires_at is null or om.access_expires_at > now())
    )
  );
$$;

create or replace function public.is_org_admin(check_org_id uuid, check_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or (
    not public.organization_is_closing(check_org_id)
    and exists (
      select 1 from public.organization_members om
      where om.organization_id = check_org_id
        and om.user_id = check_user_id
        and om.status = 'active'
        and om.role in ('owner','admin')
        and (om.access_expires_at is null or om.access_expires_at > now())
    )
  );
$$;

create or replace function public.org_member_has_module(
  check_org_id uuid,
  check_user_id uuid,
  check_module text
)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select public.is_admin(check_user_id) or (
    not public.organization_is_closing(check_org_id)
    and exists (
      select 1 from public.organization_members om
      where om.organization_id = check_org_id
        and om.user_id = check_user_id
        and om.status = 'active'
        and (om.access_expires_at is null or om.access_expires_at > now())
        and (
          om.role not in ('consultant', 'viewer')
          or om.granted_modules is null
          or cardinality(om.granted_modules) = 0
          or check_module = any (om.granted_modules)
        )
    )
  );
$$;

-- The organization row itself, whatever its other policies say: a closing
-- organization is out of every member's list (the apps' door reads it).
drop policy if exists "Closing organizations are hidden" on public.organizations;
create policy "Closing organizations are hidden"
  on public.organizations
  as restrictive
  for select
  to authenticated
  using (deletion_requested_at is null or public.is_admin((select auth.uid())));

-- ── 3. Asking, cancelling, and what an owner sees meanwhile ─────────────────

create or replace function public.is_org_owner_now(check_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.organization_members om
    where om.organization_id = check_org_id
      and om.user_id = auth.uid()
      and om.status = 'active'
      and om.role = 'owner'
      and (om.access_expires_at is null or om.access_expires_at > now())
  );
$$;

revoke all on function public.is_org_owner_now(uuid) from public, anon, authenticated;

-- {purge_after} when asked; {error} otherwise: not_allowed, wrong_name,
-- already_requested, billing_active, legal_hold.
create or replace function public.request_organization_deletion(
  p_organization_id uuid,
  p_confirm_name text
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_org public.organizations%rowtype;
  v_after timestamptz := now() + interval '30 days';
begin
  if auth.uid() is null or not public.is_org_owner_now(p_organization_id) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select * into v_org from public.organizations where id = p_organization_id for update;
  if not found then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.deletion_requested_at is not null then
    return jsonb_build_object('error', 'already_requested');
  end if;
  if lower(btrim(coalesce(p_confirm_name, ''))) <> lower(btrim(v_org.name)) then
    return jsonb_build_object('error', 'wrong_name');
  end if;
  if coalesce(v_org.subscription_status, '') in ('active', 'trialing', 'past_due') then
    return jsonb_build_object('error', 'billing_active');
  end if;
  if exists (
    select 1 from public.hr_advisor_memory_facts f
    where f.organization_id = p_organization_id and f.legal_hold_placed_at is not null
  ) then
    return jsonb_build_object('error', 'legal_hold');
  end if;

  update public.organizations
     set deletion_requested_at = now(),
         deletion_requested_by = auth.uid(),
         purge_after = v_after
   where id = p_organization_id;
  return jsonb_build_object('purge_after', v_after);
end;
$$;

-- {} when cancelled; {error}: not_allowed, not_requested, too_late.
create or replace function public.cancel_organization_deletion(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_org public.organizations%rowtype;
begin
  if auth.uid() is null or not public.is_org_owner_now(p_organization_id) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select * into v_org from public.organizations where id = p_organization_id for update;
  if not found then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.deletion_requested_at is null then
    return jsonb_build_object('error', 'not_requested');
  end if;
  if v_org.purge_after <= now() then
    return jsonb_build_object('error', 'too_late');
  end if;
  update public.organizations
     set deletion_requested_at = null, deletion_requested_by = null, purge_after = null
   where id = p_organization_id;
  return '{}'::jsonb;
end;
$$;

-- The closing organizations the signed-in person owns: theirs to cancel.
create or replace function public.my_organization_deletions()
returns table (
  organization_id uuid,
  name text,
  requested_at timestamptz,
  purge_after timestamptz
)
language sql
stable
security definer
set search_path = public, auth
as $$
  select o.id, o.name, o.deletion_requested_at, o.purge_after
    from public.organizations o
   where o.deletion_requested_at is not null
     and public.is_org_owner_now(o.id)
   order by o.purge_after;
$$;

revoke all on function public.request_organization_deletion(uuid, text) from public, anon;
revoke all on function public.cancel_organization_deletion(uuid) from public, anon;
revoke all on function public.my_organization_deletions() from public, anon;
grant execute on function public.request_organization_deletion(uuid, text) to authenticated;
grant execute on function public.cancel_organization_deletion(uuid) to authenticated;
grant execute on function public.my_organization_deletions() to authenticated;

-- ── 4. The purge (service role only) ────────────────────────────────────────

-- Due, and under no hold (a hold placed during the 30 days stops the purge).
create or replace function public.organizations_due_for_purge()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select o.id from public.organizations o
   where o.deletion_requested_at is not null
     and o.purge_after <= now()
     and not exists (
       select 1 from public.hr_advisor_memory_facts f
       where f.organization_id = o.id and f.legal_hold_placed_at is not null
     )
   order by o.purge_after
   limit 20;
$$;

-- Deletes every row keyed to the organization, then the organization. The
-- tables are found, not listed, so a table added later is never left
-- behind: every column referencing organizations (except those set to null
-- on delete, such as a person's last-used organization), and every
-- `organization_id` uuid column with no reference at all. Rows that another
-- row still points at are retried once that row is gone.
create or replace function public.purge_organization(p_organization_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_requested timestamptz;
  v_left text[];
  v_next text[];
  v_target text;
  v_progress boolean;
begin
  if not exists (select 1 from public.organizations_due_for_purge() d where d = p_organization_id) then
    raise exception 'not_due';
  end if;
  select deletion_requested_at into v_requested
    from public.organizations where id = p_organization_id;

  select coalesce(array_agg(distinct t), '{}') into v_left from (
    select format('%I.%I', n.nspname, c.relname) || '|' || a.attname as t
      from pg_constraint con
      join pg_class c on c.oid = con.conrelid
      join pg_namespace n on n.oid = c.relnamespace
      join pg_attribute a on a.attrelid = con.conrelid and a.attnum = con.conkey[1]
     where con.contype = 'f'
       and con.confrelid = 'public.organizations'::regclass
       and cardinality(con.conkey) = 1
       and con.confdeltype in ('a', 'r', 'c')
       and c.oid <> 'public.organizations'::regclass
    union
    select format('%I.%I', n.nspname, c.relname) || '|' || a.attname
      from pg_attribute a
      join pg_class c on c.oid = a.attrelid
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and a.attname = 'organization_id'
       and a.atttypid = 'uuid'::regtype
       and not a.attisdropped
       and c.relname not in ('organizations', 'organization_deletions')
       and not exists (
         select 1 from pg_constraint con
          where con.conrelid = c.oid and con.contype = 'f'
            and con.conkey = array[a.attnum]
       )
  ) found;

  loop
    v_next := '{}';
    v_progress := false;
    foreach v_target in array v_left loop
      begin
        execute format(
          'delete from %s where %I = $1',
          split_part(v_target, '|', 1),
          split_part(v_target, '|', 2)
        ) using p_organization_id;
        v_progress := true;
      exception when foreign_key_violation then
        v_next := v_next || v_target;
      end;
    end loop;
    exit when cardinality(v_next) = 0;
    if not v_progress then
      raise exception 'purge_blocked: %', v_next;
    end if;
    v_left := v_next;
  end loop;

  delete from public.organizations where id = p_organization_id;
  insert into public.organization_deletions (organization_id, requested_at)
  values (p_organization_id, v_requested)
  on conflict (organization_id) do nothing;
end;
$$;

revoke all on function public.organizations_due_for_purge() from public, anon, authenticated;
revoke all on function public.purge_organization(uuid) from public, anon, authenticated;
grant execute on function public.organizations_due_for_purge() to service_role;
grant execute on function public.purge_organization(uuid) to service_role;

-- ── 5. The schedule: daily, the worker first (files), then the rows ─────────

create extension if not exists pg_cron;
create extension if not exists pg_net;

create or replace function public.trigger_organization_purge() returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_key text;
begin
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'organization_purge_service_key';

  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[organization-purge] vault secret "organization_purge_service_key" is not set; skipping run';
    return;
  end if;

  perform net.http_post(
    url     := 'https://khtwpxnvziiyplaflwru.supabase.co/functions/v1/purge-organizations',
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body                 := '{}'::jsonb,
    timeout_milliseconds := 120000
  );
end;
$$;

revoke execute on function public.trigger_organization_purge() from public, anon, authenticated;
grant  execute on function public.trigger_organization_purge() to service_role;

do $$
begin
  perform cron.unschedule('purge-organizations');
exception
  when others then null;  -- not scheduled yet; nothing to remove
end;
$$;

-- Once daily at 05:41 UTC, clear of the other nightly jobs.
select cron.schedule(
  'purge-organizations',
  '41 5 * * *',
  'select public.trigger_organization_purge()'
);
