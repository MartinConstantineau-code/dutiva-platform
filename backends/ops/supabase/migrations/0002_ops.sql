/* 0002_ops — the organization, its members, and the four modules' tables
   (DATA_MODEL.md and MODULES.md, as dutiva-platform ADR-0023 amends them).
   Semantics from Dutiva Web's org/member model (0125, 0244) and finance
   lineage (0160, 0171–0173), with the spec's deltas.

   - The organization is the tenant. Every business row keys
     `organization_id`; a child row's parent is in the same organization
     (composite foreign keys on `(organization_id, id)`), so no row can point
     into another organization even by a guessed id.
   - Seven roles. Reach is decided by the role, the consultant's
     `granted_modules` and `access_expires_at`, in SECURITY DEFINER helpers
     with an empty search_path: an expired grant reaches nothing at all.
   - Money is numeric(20,2) beside an ISO 4217 code; an account's movements
     and a commitment's calls are in its currency (foreign key on it).
   - Simple lifecycles are CHECKs; terminal stages never re-open (trigger);
     a commitment's `called` moves only with its received calls (trigger).
   - Every write to a business table lands in `audit_events` (trigger),
     actor = auth.uid(); the trail is append-only.
   - Every trigger's refusal is `raise exception '<code>'` with SQLSTATE
     P0001 and the message exactly the code, so a PostgREST client reads
     `message` as the code (DATA_MODEL.md, Refusals).
   - The client's write path: a held row is PATCHed, a new one upserted on
     `id`. A guard that refuses on INSERT what an UPDATE allows lets an
     upsert of a row that already exists through to its UPDATE.

   Amended in place on 2026-11-23, before any deploy (nothing had been
   applied anywhere): named refusals, the upsert path, final tasks, cancelled calls
   and records that never return to draft, filings moved by the sweep, the
   JSON shapes checked, a version's text, a draft's recipient,
   `ops_move_plan_step`, `created_by` cleared when its account goes, and a
   workflow started by hand (`ops_start_workflow`, a run's subject). */

-- ── Organizations and membership ────────────────────────────────────────────

create table if not exists public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200),
  legal_name text not null default '' check (length(legal_name) <= 300),
  country text not null default 'CA' check (country ~ '^[A-Z]{2}$'),
  default_locale text not null default 'en' check (default_locale in ('en','fr')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member'
    check (role in ('owner','admin','manager','professional','member','consultant','viewer')),
  -- A consultant's scope; empty for every other role.
  granted_modules text[] not null default '{}'
    check (granted_modules <@ array['relationships','work','records','finance','governance']::text[]),
  -- Time-limited access, any role but owner; past it, the member reaches nothing.
  access_expires_at timestamptz,
  invited_by uuid references auth.users(id) on delete set null,
  joined_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, user_id),
  unique (organization_id, id),
  check (role = 'consultant' or cardinality(granted_modules) = 0),
  check (role <> 'owner' or access_expires_at is null)
);

create index if not exists organization_members_user_idx on public.organization_members (user_id);

create trigger organizations_updated_at before update on public.organizations
  for each row execute function public.set_updated_at();
create trigger organization_members_updated_at before update on public.organization_members
  for each row execute function public.set_updated_at();

-- ── Reach: who may read, write and delete what ──────────────────────────────

create or replace function public.ops_role_rank(p_role text)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case p_role
    when 'owner' then 70 when 'admin' then 60 when 'manager' then 50
    when 'professional' then 40 when 'member' then 30
    when 'consultant' then 20 when 'viewer' then 10 end;
$$;

-- The lowest role that writes (insert, update) and deletes in a module.
create or replace function public.ops_module_floor(p_module text, p_action text)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case
    when p_module in ('relationships','work','records') and p_action = 'write' then 30   -- member
    when p_module in ('relationships','work','records') and p_action = 'delete' then 50  -- manager
    when p_module in ('finance','governance') and p_action = 'write' then 40             -- professional
    when p_module in ('finance','governance') and p_action = 'delete' then 60            -- admin
  end;
$$;

-- The caller's role in the organization; null when not a member or expired.
create or replace function public.ops_role(p_org uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.role from public.organization_members m
   where m.organization_id = p_org and m.user_id = auth.uid()
     and (m.access_expires_at is null or m.access_expires_at > now());
$$;

create or replace function public.ops_member_id(p_org uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id from public.organization_members m
   where m.organization_id = p_org and m.user_id = auth.uid()
     and (m.access_expires_at is null or m.access_expires_at > now());
$$;

create or replace function public.is_ops_member(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.ops_role(p_org) is not null;
$$;

create or replace function public.is_ops_admin(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.ops_role(p_org) in ('owner','admin'), false);
$$;

-- Reads: every role reaches every module, but a consultant only the granted ones.
create or replace function public.can_reach_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and (m.role <> 'consultant' or p_module = any (m.granted_modules)));
$$;

-- Writes: the module's floor; a consultant writes (drafts) in a granted
-- module whatever its floor; a viewer never writes.
create or replace function public.can_write_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and case m.role
                when 'viewer' then false
                when 'consultant' then p_module = any (m.granted_modules)
                else public.ops_role_rank(m.role) >= public.ops_module_floor(p_module, 'write')
              end);
$$;

-- Deletes: the module's delete floor; never a consultant or a viewer.
create or replace function public.can_delete_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and m.role not in ('consultant','viewer')
          and public.ops_role_rank(m.role) >= public.ops_module_floor(p_module, 'delete'));
$$;

alter table public.organizations enable row level security;
revoke all on public.organizations from anon, authenticated;
grant select on public.organizations to authenticated;
grant update (name, legal_name, country, default_locale) on public.organizations to authenticated;
create policy "Members read their organization" on public.organizations
  for select to authenticated using (public.is_ops_member(id));
create policy "Admins edit their organization" on public.organizations
  for update to authenticated using (public.is_ops_admin(id)) with check (public.is_ops_admin(id));
-- Created through ops_create_org (0003); deleted by nobody yet.

alter table public.organization_members enable row level security;
revoke all on public.organization_members from anon, authenticated;
grant select on public.organization_members to authenticated;
create policy "Members see their organization's members" on public.organization_members
  for select to authenticated using (public.is_ops_member(organization_id));
-- Joined, changed and left through 0003's functions only.

-- ── Cross-cutting ───────────────────────────────────────────────────────────

-- The sweep's own record (one row per run). Not an organization's row: the
-- server's alone (ops_sweep_status, step 5, reads it).
create table if not exists public.ops_sweep_runs (
  id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  passes jsonb not null default '{}'::jsonb check (jsonb_typeof(passes) = 'object'),
  status text not null default 'running' check (status in ('running','ok','partial','failed')),
  check (finished_at is null or finished_at >= started_at),
  check (status = 'running' or finished_at is not null)
);

-- Append-only: written by the audit trigger, read by owners and admins.
create table if not exists public.audit_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null check (action in ('insert','update','delete','export')),
  entity_type text not null,
  entity_id uuid,
  detail jsonb not null default '{}'::jsonb check (jsonb_typeof(detail) = 'object'),
  created_at timestamptz not null default now()
);

create index if not exists audit_events_org_idx on public.audit_events (organization_id, created_at desc);
create index if not exists audit_events_entity_idx on public.audit_events (entity_type, entity_id);

-- In-app only; the server writes both languages, the member marks read.
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  member_id uuid not null,
  kind text not null check (length(btrim(kind)) between 1 and 60),
  title_en text not null check (length(btrim(title_en)) >= 1),
  title_fr text not null check (length(btrim(title_fr)) >= 1),
  body_en text not null default '',
  body_fr text not null default '',
  route_link text not null default '',
  read_at timestamptz,
  dedupe_key text,
  created_at timestamptz not null default now(),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade
);

create index if not exists notifications_member_idx on public.notifications (member_id, created_at desc);
create index if not exists notifications_dedupe_idx on public.notifications (member_id, kind, dedupe_key, created_at desc)
  where dedupe_key is not null;

-- ── Triggers every business table carries ───────────────────────────────────

/* created_by is the caller, never typed; the organization never changes.
   Inside a referential action (the account deleted: `on delete set null`),
   created_by goes null; a client never clears it. */
create or replace function public.ops_stamp()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.created_by := auth.uid();
    end if;
    new.created_at := now();
    new.updated_at := now();
  else
    if new.organization_id is distinct from old.organization_id then
      raise exception 'organization_fixed' using errcode = 'P0001';
    end if;
    new.created_by := case when new.created_by is null and pg_trigger_depth() > 1 then null
                           else old.created_by end;
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

/* One audit row per insert, update (the columns changed, and a lifecycle
   column's from and to; no other values) and delete. An organization being
   deleted takes its trail with it. */
create or replace function public.ops_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_old jsonb;
  v_org uuid;
  v_changed text[];
  v_detail jsonb := '{}'::jsonb;
  v_k text;
begin
  v_org := case when tg_table_name = 'organizations' then (v_row ->> 'id')::uuid
                else (v_row ->> 'organization_id')::uuid end;
  if tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    select coalesce(array_agg(k order by k), '{}') into v_changed
      from jsonb_object_keys(v_row) k
     where k <> 'updated_at' and (v_row -> k) is distinct from (v_old -> k);
    if cardinality(v_changed) = 0 then
      return null;
    end if;
    v_detail := jsonb_build_object('changed', to_jsonb(v_changed));
    foreach v_k in array array['status','stage','role'] loop
      if v_k = any (v_changed) then
        v_detail := v_detail || jsonb_build_object(v_k,
          jsonb_build_object('from', v_old -> v_k, 'to', v_row -> v_k));
      end if;
    end loop;
  end if;
  if not exists (select 1 from public.organizations where id = v_org) then
    return null;
  end if;
  insert into public.audit_events (organization_id, actor_user_id, action, entity_type, entity_id, detail)
  values (v_org, auth.uid(), lower(tg_op), tg_table_name, (v_row ->> 'id')::uuid, v_detail);
  return null;
end;
$$;

-- A row in a terminal stage keeps it (TG_ARGV: the column, then the terminal values).
create or replace function public.ops_terminal_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_col text := tg_argv[0];
  v_old text := to_jsonb(old) ->> v_col;
begin
  if v_old = any (tg_argv[1:tg_nargs - 1]) and (to_jsonb(new) ->> v_col) is distinct from v_old then
    raise exception 'terminal_stage' using errcode = 'P0001',
      detail = format('%s.%s stays %s; re-entry is a new row', tg_table_name, v_col, v_old);
  end if;
  return new;
end;
$$;

-- Out of draft, never back (TG_ARGV: the column, the draft value, then the
-- values that never return to it).
create or replace function public.ops_no_draft_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_col text := tg_argv[0];
  v_draft text := tg_argv[1];
  v_old text := to_jsonb(old) ->> v_col;
begin
  if v_old = any (tg_argv[2:tg_nargs - 1]) and (to_jsonb(new) ->> v_col) = v_draft then
    raise exception 'back_to_draft' using errcode = 'P0001',
      detail = format('%s.%s was %s; a draft is a new row', tg_table_name, v_col, v_old);
  end if;
  return new;
end;
$$;

-- ── The JSON shapes (DATA_MODEL.md, JSON shapes) ────────────────────────────
-- CHECK constraints call these, so the API's roles execute them.

-- A day as the core writes it: `YYYY-MM-DD`, a real date.
create or replace function public.ops_is_day(p jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
begin
  if jsonb_typeof(p) is distinct from 'string' or (p #>> '{}') !~ '^\d{4}-\d{2}-\d{2}$' then
    return false;
  end if;
  perform (p #>> '{}')::date;
  return true;
exception when others then
  return false;
end;
$$;

-- `{every, unit, until}`: every 1–366, unit day/week/month/year, until a day or null.
create or replace function public.ops_recurrence_ok(r jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
begin
  if r is null then
    return true;
  end if;
  if jsonb_typeof(r) <> 'object' or jsonb_typeof(r -> 'every') is distinct from 'number'
     or (r ->> 'every') !~ '^[0-9]{1,3}$' then
    return false;
  end if;
  return (r - array['every','unit','until']) = '{}'::jsonb
     and (r ->> 'every')::integer between 1 and 366
     and coalesce(r ->> 'unit', '') in ('day','week','month','year')
     and (coalesce(jsonb_typeof(r -> 'until'), 'null') = 'null' or public.ops_is_day(r -> 'until'));
end;
$$;

/* A holding's `{quantity, cost, value, currency, as_of}`, every key optional:
   quantity a decimal string (≥ 0, four places at most), cost and value
   money strings (≥ 0, two places), currency an ISO code (required beside an
   amount), as_of a day. Never a JSON number: no float holds an amount. */
create or replace function public.ops_position_ok(p jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  k text;
  v_ok boolean;
begin
  if jsonb_typeof(p) is distinct from 'object'
     or (p - array['quantity','cost','value','currency','as_of']) <> '{}'::jsonb then
    return false;
  end if;
  foreach k in array array['quantity','cost','value','currency','as_of'] loop
    if coalesce(jsonb_typeof(p -> k), 'null') = 'null' then
      continue;
    end if;
    v_ok := case k
      when 'quantity' then jsonb_typeof(p -> k) = 'string' and (p ->> k) ~ '^\d{1,16}(\.\d{1,4})?$'
      when 'currency' then jsonb_typeof(p -> k) = 'string' and (p ->> k) ~ '^[A-Z]{3}$'
      when 'as_of' then public.ops_is_day(p -> k)
      else jsonb_typeof(p -> k) = 'string' and (p ->> k) ~ '^\d{1,18}(\.\d{1,2})?$'
    end;
    if not v_ok then
      return false;
    end if;
  end loop;
  return coalesce(jsonb_typeof(p -> 'currency'), 'null') <> 'null'
      or (coalesce(jsonb_typeof(p -> 'cost'), 'null') = 'null'
          and coalesce(jsonb_typeof(p -> 'value'), 'null') = 'null');
end;
$$;

-- A workflow's `[{title}]`: each step an object with only its title (1–300).
create or replace function public.ops_steps_ok(s jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select jsonb_typeof(s) = 'array'
     and not exists (
       select 1 from jsonb_array_elements(s) e
        where jsonb_typeof(e) <> 'object'
           or (e - 'title') <> '{}'::jsonb
           or coalesce(jsonb_typeof(e -> 'title'), '') <> 'string'
           or length(btrim(e ->> 'title')) not between 1 and 300);
$$;

-- ── Relationships ───────────────────────────────────────────────────────────

create table if not exists public.crm_companies (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  name text not null check (length(btrim(name)) between 1 and 200),
  domain text not null default '' check (length(domain) <= 253),
  kind text not null default 'prospect' check (kind in ('prospect','customer','partner','vendor')),
  notes_en text not null default '',
  notes_fr text not null default ''
);

create table if not exists public.crm_contacts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  company_id uuid,
  name text not null check (length(btrim(name)) between 1 and 200),
  email text not null default '' check (length(email) <= 254),
  phone text not null default '' check (length(phone) <= 40),
  title text not null default '' check (length(title) <= 200),
  -- The core's normalized identity: lower-cased email, else name + company.
  dedupe_key text not null check (length(dedupe_key) between 1 and 500 and dedupe_key = lower(dedupe_key)),
  merged_into_id uuid check (merged_into_id is null or merged_into_id <> id),
  foreign key (organization_id, company_id)
    references public.crm_companies(organization_id, id) on delete set null (company_id),
  foreign key (organization_id, merged_into_id)
    references public.crm_contacts(organization_id, id) on delete set null (merged_into_id)
);

create unique index if not exists crm_contacts_dedupe_uniq
  on public.crm_contacts (organization_id, dedupe_key) where merged_into_id is null;

create table if not exists public.crm_opportunities (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  company_id uuid not null,
  title text not null check (length(btrim(title)) between 1 and 200),
  stage text not null default 'lead' check (stage in ('lead','qualified','proposal','won','lost')),
  value numeric(20,2) check (value is null or value >= 0),
  currency text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  expected_close date,
  owner_member_id uuid,
  closed_at timestamptz,
  lost_reason text,
  check ((stage in ('won','lost')) = (closed_at is not null)),
  check (stage = 'lost' or lost_reason is null),
  foreign key (organization_id, company_id)
    references public.crm_companies(organization_id, id) on delete cascade,
  foreign key (organization_id, owner_member_id)
    references public.organization_members(organization_id, id) on delete set null (owner_member_id)
);

create table if not exists public.crm_activities (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  contact_id uuid,
  company_id uuid,
  opportunity_id uuid,
  kind text not null check (kind in ('note','call','meeting','email')),
  body_en text not null default '',
  body_fr text not null default '',
  occurred_at timestamptz not null default now(),
  author_member_id uuid,
  foreign key (organization_id, contact_id)
    references public.crm_contacts(organization_id, id) on delete set null (contact_id),
  foreign key (organization_id, company_id)
    references public.crm_companies(organization_id, id) on delete set null (company_id),
  foreign key (organization_id, opportunity_id)
    references public.crm_opportunities(organization_id, id) on delete set null (opportunity_id),
  foreign key (organization_id, author_member_id)
    references public.organization_members(organization_id, id) on delete set null (author_member_id)
);

-- Drafted and recorded, never transmitted: `sent_recorded` is a member's attestation.
create table if not exists public.comms_drafts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  channel text not null default 'email' check (channel in ('email','letter','message','call','other')),
  subject text not null default '' check (length(subject) <= 300),
  body_en text not null default '',
  body_fr text not null default '',
  -- Who the mailto: handoff addresses: one email, or empty (typed in the mail app).
  to_address text not null default '' check (
    to_address = '' or (length(to_address) <= 254 and to_address ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  related_links jsonb not null default '[]'::jsonb check (jsonb_typeof(related_links) = 'array'),
  status text not null default 'draft' check (status in ('draft','approved','sent_recorded','dismissed')),
  recorded_at timestamptz,
  author_member_id uuid,
  origin text not null default 'manual' check (origin in ('manual','helm')),
  check ((status = 'sent_recorded') = (recorded_at is not null)),
  foreign key (organization_id, author_member_id)
    references public.organization_members(organization_id, id) on delete set null (author_member_id)
);

create table if not exists public.comms_log (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  channel text not null default 'email' check (channel in ('email','letter','message','call','other')),
  direction text not null check (direction in ('inbound','outbound')),
  counterparty text not null default '' check (length(counterparty) <= 300),
  occurred_at timestamptz not null default now(),
  summary_en text not null default '',
  summary_fr text not null default '',
  logged_by_member_id uuid,
  foreign key (organization_id, logged_by_member_id)
    references public.organization_members(organization_id, id) on delete set null (logged_by_member_id)
);

-- ── Work ────────────────────────────────────────────────────────────────────

create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  title text not null check (length(btrim(title)) between 1 and 300),
  assignee_member_id uuid,
  due_at timestamptz,
  -- Overdue is derived (due_at < now(), not done or cancelled), never stored.
  status text not null default 'open' check (status in ('open','in_progress','blocked','done','cancelled')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  source_type text check (source_type in ('plan_step','workflow_run','filing')),
  source_id uuid,
  recurrence jsonb check (public.ops_recurrence_ok(recurrence)),
  links jsonb not null default '[]'::jsonb check (jsonb_typeof(links) = 'array'),
  check ((source_type is null) = (source_id is null)),
  foreign key (organization_id, assignee_member_id)
    references public.organization_members(organization_id, id) on delete set null (assignee_member_id)
);

create index if not exists tasks_assignee_idx on public.tasks (assignee_member_id, status);
create index if not exists tasks_source_idx on public.tasks (source_type, source_id) where source_id is not null;

create table if not exists public.plans (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  title text not null check (length(btrim(title)) between 1 and 300),
  status text not null default 'draft' check (status in ('draft','proposed','active','completed','archived')),
  origin text not null default 'manual' check (origin in ('manual','helm')),
  activated_at timestamptz,
  check (status not in ('active','completed') or activated_at is not null)
);

create table if not exists public.plan_steps (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  plan_id uuid not null,
  position integer not null check (position >= 1),
  title text not null check (length(btrim(title)) between 1 and 300),
  offset_days integer not null default 0 check (offset_days between 0 and 3650),
  default_assignee_member_id uuid,
  constraint plan_steps_position_uniq unique (plan_id, position) deferrable initially immediate,
  foreign key (organization_id, plan_id)
    references public.plans(organization_id, id) on delete cascade,
  foreign key (organization_id, default_assignee_member_id)
    references public.organization_members(organization_id, id) on delete set null (default_assignee_member_id)
);

/* Moves a step to `p_position` (1 … the plan's step count) in one
   transaction: the others close up around it and the plan's positions come
   out 1…n. Runs as the caller, under row security. {} or {error}:
   not_found (no such step the caller reads), not_allowed (the caller
   doesn't write Work), bad_position. */
create or replace function public.ops_move_plan_step(p_step uuid, p_position integer)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_org uuid;
  v_plan uuid;
  v_n integer;
begin
  select organization_id, plan_id into v_org, v_plan from public.plan_steps where id = p_step;
  if v_plan is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if not public.can_write_module(v_org, 'work') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  perform 1 from public.plan_steps where plan_id = v_plan order by id for update;
  select count(*)::integer into v_n from public.plan_steps where plan_id = v_plan;
  if p_position is null or p_position < 1 or p_position > v_n then
    return jsonb_build_object('error', 'bad_position');
  end if;
  set constraints public.plan_steps_position_uniq deferred;
  with others as (
    select id, row_number() over (order by position, id)::integer as rn
      from public.plan_steps where plan_id = v_plan and id <> p_step
  ), target as (
    select id, case when rn < p_position then rn else rn + 1 end as pos from others
    union all
    select p_step, p_position
  )
  update public.plan_steps s set position = t.pos
    from target t where s.id = t.id and s.position <> t.pos;
  set constraints public.plan_steps_position_uniq immediate;
  return '{}'::jsonb;
end;
$$;

create table if not exists public.workflows (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  title text not null check (length(btrim(title)) between 1 and 300),
  steps jsonb not null default '[]'::jsonb check (public.ops_steps_ok(steps)),
  recurrence jsonb check (public.ops_recurrence_ok(recurrence)),
  active boolean not null default true
);

-- One row per firing, written by the server (the sweep, or ops-ai on a
-- member's hand): members read runs, never write them.
create table if not exists public.workflow_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  workflow_id uuid not null,
  fired_at timestamptz not null default now(),
  status text not null default 'running' check (status in ('running','done','failed')),
  ops_sweep_run_id uuid references public.ops_sweep_runs(id) on delete set null,
  error text,
  -- What a run started by hand is about (one linkable record), or neither.
  subject_type text check (subject_type in (
    'crm_companies','crm_contacts','crm_opportunities','comms_log','tasks','plans','workflows',
    'approvals','knowledge_entries','finance_entities','finance_parties','finance_accounts',
    'finance_deals','finance_commitments','finance_capital_calls','finance_holdings',
    'finance_decisions','gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings')),
  subject_id uuid,
  check ((subject_type is null) = (subject_id is null)),
  check (status <> 'failed' or length(btrim(coalesce(error, ''))) > 0),
  foreign key (organization_id, workflow_id)
    references public.workflows(organization_id, id) on delete cascade
);

/* A member fires a workflow by hand (MODULES.md, Workflows): the server
   writes the run, each step becomes an open task sourced to it (linked to
   the subject when there is one), and the run is done, in one transaction.
   {id} (the run) or {error}: not_found (no workflow the caller reaches),
   not_allowed (Work's write), workflow_paused (not active), no_steps,
   bad_subject (a type and an id together, a linkable table, a row of the
   organization that the caller reaches). */
create or replace function public.ops_start_workflow(
  p_workflow uuid, p_subject_type text default null, p_subject_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_wf record;
  v_run uuid;
  v_step jsonb;
  v_exists boolean;
  v_reach boolean;
  v_links jsonb := '[]'::jsonb;
begin
  select id, organization_id, steps, active into v_wf from public.workflows where id = p_workflow;
  if v_wf.id is null or not public.can_reach_module(v_wf.organization_id, 'work') then
    return jsonb_build_object('error', 'not_found');
  end if;
  if not public.can_write_module(v_wf.organization_id, 'work') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if not v_wf.active then
    return jsonb_build_object('error', 'workflow_paused');
  end if;
  if jsonb_array_length(v_wf.steps) = 0 then
    return jsonb_build_object('error', 'no_steps');
  end if;
  if (p_subject_type is null) <> (p_subject_id is null) then
    return jsonb_build_object('error', 'bad_subject');
  end if;
  if p_subject_type is not null then
    if p_subject_type not in (
      'crm_companies','crm_contacts','crm_opportunities','comms_log','tasks','plans','workflows',
      'approvals','knowledge_entries','finance_entities','finance_parties','finance_accounts',
      'finance_deals','finance_commitments','finance_capital_calls','finance_holdings',
      'finance_decisions','gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings') then
      return jsonb_build_object('error', 'bad_subject');
    end if;
    v_reach := case
      when p_subject_type in ('finance_entities','finance_parties') then
        public.can_reach_module(v_wf.organization_id, 'finance')
        or public.can_reach_module(v_wf.organization_id, 'governance')
      when p_subject_type like 'crm\_%' or p_subject_type = 'comms_log' then
        public.can_reach_module(v_wf.organization_id, 'relationships')
      when p_subject_type = 'knowledge_entries' then public.can_reach_module(v_wf.organization_id, 'records')
      when p_subject_type like 'finance\_%' then public.can_reach_module(v_wf.organization_id, 'finance')
      when p_subject_type like 'gov\_%' then public.can_reach_module(v_wf.organization_id, 'governance')
      else public.can_reach_module(v_wf.organization_id, 'work')
    end;
    -- The table name is one of the list above, never the caller's text.
    execute format('select exists (select 1 from public.%I where organization_id = $1 and id = $2)',
                   p_subject_type)
      into v_exists using v_wf.organization_id, p_subject_id;
    if not v_reach or not v_exists then
      return jsonb_build_object('error', 'bad_subject');
    end if;
    v_links := jsonb_build_array(jsonb_build_object('entity_type', p_subject_type, 'entity_id', p_subject_id));
  end if;
  insert into public.workflow_runs (organization_id, workflow_id, status, subject_type, subject_id)
  values (v_wf.organization_id, v_wf.id, 'running', p_subject_type, p_subject_id)
  returning id into v_run;
  for v_step in select * from jsonb_array_elements(v_wf.steps) loop
    insert into public.tasks (organization_id, title, source_type, source_id, links)
    values (v_wf.organization_id, v_step ->> 'title', 'workflow_run', v_run, v_links);
  end loop;
  update public.workflow_runs set status = 'done' where id = v_run;
  return jsonb_build_object('id', v_run);
end;
$$;

-- One approval path for the whole app.
create table if not exists public.approvals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  subject_type text not null check (subject_type in (
    'crm_opportunities','comms_drafts','tasks','plans','workflows','documents','knowledge_entries',
    'finance_movements','finance_deals','finance_commitments','finance_capital_calls',
    'finance_decisions','gov_records','gov_decisions','gov_filings')),
  subject_id uuid not null,
  requested_by_member_id uuid,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by_member_id uuid,
  decided_at timestamptz,
  note text not null default '',
  check ((status = 'pending') = (decided_at is null)),
  foreign key (organization_id, requested_by_member_id)
    references public.organization_members(organization_id, id) on delete set null (requested_by_member_id),
  foreign key (organization_id, decided_by_member_id)
    references public.organization_members(organization_id, id) on delete set null (decided_by_member_id)
);

create index if not exists approvals_pending_idx on public.approvals (organization_id, status) where status = 'pending';

/* The requester is the caller; a decision is a manager's or above, never
   the requester's own, stamped with who and when, and final. An upsert of
   an approval that exists already is its UPDATE's to judge: the proposed
   row takes the stored stamps, so a re-sent row passes, and a decided one
   re-sent unchanged is no change. */
create or replace function public.ops_approvals_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_me uuid := public.ops_member_id(new.organization_id);
  v_held public.approvals;
  v_refs text[] := array['requested_by_member_id','decided_by_member_id','created_by','updated_at'];
begin
  -- A referential action (the member or the account gone) clears a reference; nothing else moves.
  if tg_op = 'UPDATE' and pg_trigger_depth() > 1
     and (to_jsonb(new) - v_refs) = (to_jsonb(old) - v_refs)
     and (new.requested_by_member_id is null or new.requested_by_member_id = old.requested_by_member_id)
     and (new.decided_by_member_id is null or new.decided_by_member_id = old.decided_by_member_id) then
    return new;
  end if;
  if tg_op = 'INSERT' then
    select * into v_held from public.approvals where id = new.id;
    if found then
      new.requested_by_member_id := v_held.requested_by_member_id;
      new.decided_by_member_id := v_held.decided_by_member_id;
      new.decided_at := case when new.status = 'pending' then null
                             else coalesce(v_held.decided_at, now()) end;
      return new;
    end if;
    if auth.uid() is not null then
      new.requested_by_member_id := v_me;
    end if;
    if new.status <> 'pending' then
      raise exception 'approval_starts_pending' using errcode = 'P0001';
    end if;
    new.decided_by_member_id := null;
    return new;
  end if;
  if old.status <> 'pending' then
    -- Unchanged but for the stamps the server keeps: nothing to refuse.
    if new.status = old.status and (new.subject_type, new.subject_id) = (old.subject_type, old.subject_id)
       and new.note = old.note then
      new.requested_by_member_id := old.requested_by_member_id;
      new.decided_by_member_id := old.decided_by_member_id;
      new.decided_at := old.decided_at;
      return new;
    end if;
    raise exception 'approval_decided' using errcode = 'P0001';
  end if;
  if (new.subject_type, new.subject_id) is distinct from (old.subject_type, old.subject_id)
     or new.requested_by_member_id is distinct from old.requested_by_member_id then
    raise exception 'approval_subject_fixed' using errcode = 'P0001';
  end if;
  if new.status = 'pending' then
    new.decided_by_member_id := null;
    new.decided_at := null;
    return new;
  end if;
  if auth.uid() is not null then
    if coalesce(public.ops_role_rank(public.ops_role(new.organization_id)), 0) < 50 then
      raise exception 'approval_needs_manager' using errcode = 'P0001';
    end if;
    if v_me is not distinct from old.requested_by_member_id then
      raise exception 'approval_not_own' using errcode = 'P0001';
    end if;
    new.decided_by_member_id := v_me;
  end if;
  new.decided_at := now();
  return new;
end;
$$;

-- ── Records ─────────────────────────────────────────────────────────────────

create table if not exists public.documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  title text not null check (length(btrim(title)) between 1 and 300),
  folder_path text not null default '/' check (folder_path ~ '^/' and length(folder_path) <= 500),
  tags text[] not null default '{}',
  kind text not null default 'other' check (length(btrim(kind)) between 1 and 60),
  status text not null default 'draft' check (status in ('draft','active','archived')),
  current_version_id uuid,
  content_hash text check (content_hash is null or content_hash ~ '^[0-9a-f]{64}$'),
  check (status <> 'active' or current_version_id is not null)
);

create index if not exists documents_hash_idx on public.documents (organization_id, content_hash)
  where content_hash is not null;

-- Immutable: edits mint versions, never overwrite.
create table if not exists public.document_versions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  document_id uuid not null,
  version_no integer not null check (version_no >= 1),
  storage_path text not null check (length(btrim(storage_path)) between 1 and 1000),
  content_hash text check (content_hash is null or content_hash ~ '^[0-9a-f]{64}$'),
  -- The version's text, when it has one (1 MiB at most); its hash is the
  -- SHA-256 of its UTF-8 bytes, kept with it. A file's version has none.
  content text check (content is null or octet_length(content) <= 1048576),
  author_member_id uuid,
  check (coalesce(content, '') = ''
         or content_hash is not distinct from encode(sha256(convert_to(content, 'UTF8')), 'hex')),
  unique (document_id, version_no),
  unique (document_id, id),
  foreign key (organization_id, document_id)
    references public.documents(organization_id, id) on delete cascade,
  foreign key (organization_id, author_member_id)
    references public.organization_members(organization_id, id) on delete set null (author_member_id)
);

/* No member updates a version (no grant). Nor does anyone else: the one
   change is a referential action clearing `author_member_id` or
   `created_by` when that member or account goes. */
create or replace function public.ops_version_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_skip text[] := array['author_member_id','created_by','updated_at'];
begin
  if (to_jsonb(new) - v_skip) is distinct from (to_jsonb(old) - v_skip)
     or (new.author_member_id is not null and new.author_member_id is distinct from old.author_member_id)
     or (new.created_by is not null and new.created_by is distinct from old.created_by) then
    raise exception 'immutable' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- A document's current version is one of its own.
alter table public.documents
  add constraint documents_current_version_fk foreign key (id, current_version_id)
  references public.document_versions(document_id, id);

create table if not exists public.document_links (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  document_id uuid not null,
  entity_type text not null check (entity_type in (
    'crm_companies','crm_contacts','crm_opportunities','comms_log','tasks','plans','workflows',
    'approvals','knowledge_entries','finance_entities','finance_parties','finance_accounts',
    'finance_deals','finance_commitments','finance_capital_calls','finance_holdings',
    'finance_decisions','gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings')),
  entity_id uuid not null,
  unique (document_id, entity_type, entity_id),
  foreign key (organization_id, document_id)
    references public.documents(organization_id, id) on delete cascade
);

create index if not exists document_links_entity_idx on public.document_links (entity_type, entity_id);

create table if not exists public.knowledge_entries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  title text not null check (length(btrim(title)) between 1 and 300),
  kind text not null default 'note' check (kind in ('sop','reference','note')),
  body_en text not null default '',
  body_fr text not null default '',
  tags text[] not null default '{}',
  reviewed_at timestamptz,
  status text not null default 'draft' check (status in ('draft','active','archived'))
);

-- ── Finance ─────────────────────────────────────────────────────────────────

-- Shared with governance: both are keyed on the entity (the Entities destination).
create table if not exists public.finance_entities (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  legal_name text not null check (length(btrim(legal_name)) between 1 and 300),
  legal_form text not null default 'corp' check (legal_form in ('corp','trust','partnership','other')),
  jurisdiction text not null default '' check (length(jurisdiction) <= 100),
  parent_entity_id uuid check (parent_entity_id is null or parent_entity_id <> id),
  ownership_pct numeric(5,2) check (ownership_pct is null or (ownership_pct >= 0 and ownership_pct <= 100)),
  foreign key (organization_id, parent_entity_id)
    references public.finance_entities(organization_id, id) on delete set null (parent_entity_id)
);

-- The holdings tree has no cycle.
create or replace function public.ops_entity_cycle_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.parent_entity_id is not null and exists (
    with recursive up(id, depth) as (
      select new.parent_entity_id, 1
      union all
      select e.parent_entity_id, up.depth + 1
        from public.finance_entities e join up on e.id = up.id
       where e.parent_entity_id is not null and up.depth < 1000
    )
    select 1 from up where id = new.id
  ) then
    raise exception 'entity_cycle' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create table if not exists public.finance_parties (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  name text not null check (length(btrim(name)) between 1 and 300),
  type text not null default 'company' check (type in ('contact','company','investor','lender','vendor')),
  contact_name text not null default '' check (length(contact_name) <= 200),
  contact_email text not null default '' check (length(contact_email) <= 254),
  contact_phone text not null default '' check (length(contact_phone) <= 40),
  -- A soft link: a CRM row never silently becomes a finance row.
  crm_company_id uuid,
  foreign key (organization_id, crm_company_id)
    references public.crm_companies(organization_id, id) on delete set null (crm_company_id)
);

create table if not exists public.finance_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  name text not null check (length(btrim(name)) between 1 and 200),
  kind text not null default 'bank' check (kind in ('bank','credit','investment','cash')),
  currency text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  institution text not null default '' check (length(institution) <= 200),
  unique (organization_id, id, currency),
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade
);

-- Signed; in its account's currency (the foreign key carries it).
create table if not exists public.finance_movements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  account_id uuid not null,
  amount numeric(20,2) not null check (amount <> 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  kind text not null default 'other'
    check (kind in ('deposit','withdrawal','transfer','fee','interest','contribution','distribution','other')),
  booked_at date not null default current_date,
  memo text not null default '' check (length(memo) <= 1000),
  links jsonb not null default '[]'::jsonb check (jsonb_typeof(links) = 'array'),
  foreign key (organization_id, account_id, currency)
    references public.finance_accounts(organization_id, id, currency) on delete cascade
);

create index if not exists finance_movements_account_idx on public.finance_movements (account_id, booked_at desc);

create table if not exists public.finance_holdings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  party_id uuid,
  kind text not null default 'equity' check (kind in ('equity','debt','fund','property','other')),
  -- {quantity, cost, value, currency, as_of}: amounts are decimal strings, never numbers.
  position jsonb not null default '{}'::jsonb check (public.ops_position_ok(position)),
  source_deal_id uuid,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, party_id)
    references public.finance_parties(organization_id, id) on delete set null (party_id)
);

create table if not exists public.finance_deals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  title text not null check (length(btrim(title)) between 1 and 300),
  kind text not null default 'investment'
    check (kind in ('acquisition','investment','divestiture','financing','other')),
  stage text not null default 'sourcing'
    check (stage in ('sourcing','diligence','negotiation','agreement','closed','passed')),
  counterparty_party_id uuid,
  value numeric(20,2) check (value is null or value >= 0),
  currency text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  target_date date,
  owner_member_id uuid,
  notes_en text not null default '',
  notes_fr text not null default '',
  holding_id uuid,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, counterparty_party_id)
    references public.finance_parties(organization_id, id) on delete set null (counterparty_party_id),
  foreign key (organization_id, owner_member_id)
    references public.organization_members(organization_id, id) on delete set null (owner_member_id),
  foreign key (organization_id, holding_id)
    references public.finance_holdings(organization_id, id) on delete set null (holding_id)
);

alter table public.finance_holdings
  add constraint finance_holdings_source_deal_fk foreign key (organization_id, source_deal_id)
  references public.finance_deals(organization_id, id) on delete set null (source_deal_id);

create table if not exists public.finance_commitments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  party_id uuid not null,
  entity_id uuid not null,
  committed numeric(20,2) not null check (committed >= 0),
  -- The sum of its received calls, kept by ops_capital_call_ledger.
  called numeric(20,2) not null default 0,
  currency text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  next_call_date date,
  check (called >= 0 and called <= committed),
  unique (organization_id, id, currency),
  foreign key (organization_id, party_id)
    references public.finance_parties(organization_id, id) on delete cascade,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade
);

create table if not exists public.finance_capital_calls (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  commitment_id uuid not null,
  status text not null default 'scheduled' check (status in ('scheduled','notified','received','cancelled')),
  amount numeric(20,2) not null check (amount > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  due_date date not null,
  reference text not null default '' check (length(reference) <= 200),
  received_at date,
  check ((status = 'received') = (received_at is not null)),
  foreign key (organization_id, commitment_id, currency)
    references public.finance_commitments(organization_id, id, currency) on delete cascade
);

/* `called` moves only with its calls: set by hand, it is refused
   (`called_follows_calls`); past `committed`, by a call or by lowering
   `committed`, `over_committed`. An upsert of a commitment that exists
   already takes the stored `called`, so a re-sent row passes. */
create or replace function public.ops_commitment_called_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_called numeric(20,2);
begin
  if tg_op = 'INSERT' then
    select called into v_called from public.finance_commitments where id = new.id;
    if found then
      new.called := v_called;
    end if;
  end if;
  if pg_trigger_depth() < 2 and v_called is null and (
       (tg_op = 'INSERT' and new.called <> 0)
       or (tg_op = 'UPDATE' and new.called is distinct from old.called)) then
    raise exception 'called_follows_calls' using errcode = 'P0001';
  end if;
  if new.called > new.committed then
    raise exception 'over_committed' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- A call received adds to its commitment's `called`; un-received, cancelled
-- or deleted, it comes off. Past `committed`, the commitment's guard refuses.
create or replace function public.ops_capital_call_ledger()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op in ('UPDATE','DELETE') and old.status = 'received' then
    update public.finance_commitments set called = called - old.amount where id = old.commitment_id;
  end if;
  if tg_op in ('INSERT','UPDATE') and new.status = 'received' then
    update public.finance_commitments set called = called + new.amount where id = new.commitment_id;
  end if;
  return null;
end;
$$;

/* A movement is in its account's currency, a call in its commitment's (the
   composite foreign keys hold it; this names the refusal): a different one
   is `wrong_currency`, none takes the parent's. A parent's currency, once
   it has movements or calls, is `currency_in_use`. */
create or replace function public.ops_currency_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_cur text;
begin
  if tg_table_name in ('finance_accounts','finance_commitments') then
    if new.currency is distinct from old.currency and (
         (tg_table_name = 'finance_accounts'
          and exists (select 1 from public.finance_movements where account_id = old.id))
         or (tg_table_name = 'finance_commitments'
          and exists (select 1 from public.finance_capital_calls where commitment_id = old.id))) then
      raise exception 'currency_in_use' using errcode = 'P0001';
    end if;
    return new;
  end if;
  if tg_table_name = 'finance_movements' then
    select currency into v_cur from public.finance_accounts
     where organization_id = new.organization_id and id = new.account_id;
  else
    select currency into v_cur from public.finance_commitments
     where organization_id = new.organization_id and id = new.commitment_id;
  end if;
  if v_cur is not null then
    if new.currency is null then
      new.currency := v_cur;
    elsif new.currency <> v_cur then
      raise exception 'wrong_currency' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

create table if not exists public.finance_decisions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid,
  deal_id uuid,
  title text not null check (length(btrim(title)) between 1 and 300),
  body_en text not null default '',
  body_fr text not null default '',
  decided_at date not null default current_date,
  author_member_id uuid,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete set null (entity_id),
  foreign key (organization_id, deal_id)
    references public.finance_deals(organization_id, id) on delete set null (deal_id),
  foreign key (organization_id, author_member_id)
    references public.organization_members(organization_id, id) on delete set null (author_member_id)
);

-- ── Governance ──────────────────────────────────────────────────────────────

create table if not exists public.gov_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  kind text not null check (kind in ('minutes','resolution','register','filing')),
  title text not null check (length(btrim(title)) between 1 and 300),
  record_date date not null default current_date,
  document_id uuid,
  status text not null default 'draft' check (status in ('draft','final','archived')),
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, document_id)
    references public.documents(organization_id, id) on delete set null (document_id)
);

create table if not exists public.gov_decisions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  title text not null check (length(btrim(title)) between 1 and 300),
  decided_at date not null default current_date,
  resolution_en text not null default '',
  resolution_fr text not null default '',
  record_id uuid,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, record_id)
    references public.gov_records(organization_id, id) on delete set null (record_id)
);

create table if not exists public.gov_officers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  party_id uuid not null,
  role text not null check (role in ('director','officer')),
  title text not null default '' check (length(title) <= 200),
  appointed_at date,
  resigned_at date,
  check (resigned_at is null or appointed_at is null or resigned_at >= appointed_at),
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, party_id)
    references public.finance_parties(organization_id, id) on delete cascade
);

create table if not exists public.gov_shareholders (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  party_id uuid not null,
  share_class text not null default 'common' check (length(btrim(share_class)) between 1 and 100),
  share_count numeric(20,4) not null check (share_count >= 0),
  ownership_pct numeric(5,2) check (ownership_pct is null or (ownership_pct >= 0 and ownership_pct <= 100)),
  as_of date not null default current_date,
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade,
  foreign key (organization_id, party_id)
    references public.finance_parties(organization_id, id) on delete cascade
);

create table if not exists public.gov_filings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  created_by uuid default auth.uid() references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  entity_id uuid not null,
  kind text not null check (length(btrim(kind)) between 1 and 100),
  jurisdiction text not null default '' check (length(jurisdiction) <= 100),
  due_at date not null,
  -- `filed` is a member's record that it was filed, not Ops's certification.
  filed_at date,
  status text not null default 'upcoming' check (status in ('upcoming','due','filed','overdue')),
  check ((status = 'filed') = (filed_at is not null)),
  foreign key (organization_id, entity_id)
    references public.finance_entities(organization_id, id) on delete cascade
);

create index if not exists gov_filings_due_idx on public.gov_filings (organization_id, due_at) where status <> 'filed';

/* Who moves a filing: the sweep (the server, no auth.uid()) moves it
   between `upcoming`, `due` and `overdue` by its date; a member records it
   `filed` (from any of them) or takes that back to `upcoming`, which the
   sweep re-dates on its next pass. A member files a new filing `upcoming`
   or `filed`. Anything else by a member is `filing_status_by_sweep`. An
   upsert of a filing that exists already is its UPDATE's to judge. */
create or replace function public.ops_filing_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.status not in ('upcoming','filed')
       and not exists (select 1 from public.gov_filings where id = new.id) then
      raise exception 'filing_status_by_sweep' using errcode = 'P0001';
    end if;
    return new;
  end if;
  if new.status is distinct from old.status
     and not (new.status = 'filed' or (old.status = 'filed' and new.status = 'upcoming')) then
    raise exception 'filing_status_by_sweep' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- ── Helm ────────────────────────────────────────────────────────────────────
-- Threads, messages and attachments are the member's own (conversations on
-- `dutiva` only: `device` and `own` turns stay on the device, ADR-0018).

create table if not exists public.helm_threads (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  member_id uuid not null,
  title text not null default '' check (length(title) <= 200),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade
);

create table if not exists public.helm_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  member_id uuid not null,
  thread_id uuid not null,
  role text not null check (role in ('user','assistant')),
  content text not null,
  chat_sources jsonb not null default '[]'::jsonb check (jsonb_typeof(chat_sources) = 'array'),
  proposals jsonb not null default '[]'::jsonb check (jsonb_typeof(proposals) = 'array'),
  created_at timestamptz not null default now(),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade,
  foreign key (organization_id, thread_id)
    references public.helm_threads(organization_id, id) on delete cascade
);

create index if not exists helm_messages_thread_idx on public.helm_messages (thread_id, created_at);

-- Filed by the server (a chat turn or the sweep); a person confirms or dismisses.
create table if not exists public.helm_proposals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  -- null: an org-wide proposal from the sweep.
  member_id uuid,
  tool_id text not null check (length(btrim(tool_id)) between 1 and 100),
  summary_en text not null check (length(btrim(summary_en)) >= 1),
  summary_fr text not null check (length(btrim(summary_fr)) >= 1),
  params jsonb not null default '{}'::jsonb check (jsonb_typeof(params) = 'object'),
  status text not null default 'proposed'
    check (status in ('proposed','confirmed','dismissed','executed','failed')),
  decided_at timestamptz,
  origin text not null default 'chat' check (origin in ('chat','sweep')),
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  check ((status = 'proposed') = (decided_at is null)),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade
);

create index if not exists helm_proposals_open_idx on public.helm_proposals (organization_id, status)
  where status = 'proposed';

-- proposed → confirmed | dismissed; confirmed → executed | failed; nothing else.
create or replace function public.ops_proposal_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status then
    if not ((old.status = 'proposed' and new.status in ('confirmed','dismissed'))
            or (old.status = 'confirmed' and new.status in ('executed','failed'))) then
      raise exception 'proposal_transition' using errcode = 'P0001';
    end if;
    if old.status = 'proposed' then
      new.decided_at := now();
    else
      new.decided_at := old.decided_at;
    end if;
  else
    new.decided_at := old.decided_at;
  end if;
  return new;
end;
$$;

-- Append-only: every tool call's outcome, written by the executor.
create table if not exists public.agent_audit (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  proposal_id uuid,
  actor_user_id uuid references auth.users(id) on delete set null,
  tool_id text not null,
  params jsonb not null default '{}'::jsonb check (jsonb_typeof(params) = 'object'),
  outcome text not null check (outcome in ('executed','refused','failed','dismissed')),
  refusal_reason text,
  created_at timestamptz not null default now(),
  check (outcome <> 'refused' or refusal_reason is not null),
  foreign key (organization_id, proposal_id)
    references public.helm_proposals(organization_id, id) on delete set null (proposal_id)
);

create index if not exists agent_audit_org_idx on public.agent_audit (organization_id, created_at desc);

/* Durable facts. A member's own (member_id set) or org-wide (null). Typed by
   a person (`manual`): confirmed as written. Proposed by Helm (`helm`): filed
   by the server, a draft until a person confirms it. */
create table if not exists public.helm_memories (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  member_id uuid,
  kind text not null check (kind in ('preference','fact','process','party')),
  key text not null check (length(btrim(key)) between 1 and 200),
  value text not null check (length(btrim(value)) between 1 and 4000),
  source text not null default 'manual' check (source in ('manual','helm')),
  confirmed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (source <> 'manual' or confirmed_at is not null),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade
);

create table if not exists public.helm_chat_attachments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  member_id uuid not null,
  storage_path text not null check (length(btrim(storage_path)) between 1 and 1000),
  mime text not null check (length(btrim(mime)) between 1 and 200),
  size_bytes bigint not null check (size_bytes >= 0),
  status text not null default 'pending'
    check (status in ('pending','done','failed','attachment_unsupported')),
  created_at timestamptz not null default now(),
  foreign key (organization_id, member_id)
    references public.organization_members(organization_id, id) on delete cascade
);

-- ── Triggers, row security and grants ───────────────────────────────────────

do $$
declare
  r record;
  v_reach text;
  v_write text;
  v_delete text;
begin
  for r in
    select * from (values
      ('crm_companies','relationships'), ('crm_contacts','relationships'),
      ('crm_opportunities','relationships'), ('crm_activities','relationships'),
      ('comms_drafts','relationships'), ('comms_log','relationships'),
      ('tasks','work'), ('plans','work'), ('plan_steps','work'), ('workflows','work'),
      ('workflow_runs','work'), ('approvals','work'),
      ('documents','records'), ('document_versions','records'), ('document_links','records'),
      ('knowledge_entries','records'),
      ('finance_entities','finance|governance'), ('finance_parties','finance|governance'),
      ('finance_accounts','finance'), ('finance_movements','finance'), ('finance_deals','finance'),
      ('finance_commitments','finance'), ('finance_capital_calls','finance'),
      ('finance_holdings','finance'), ('finance_decisions','finance'),
      ('gov_records','governance'), ('gov_decisions','governance'), ('gov_officers','governance'),
      ('gov_shareholders','governance'), ('gov_filings','governance')
    ) as t(tbl, module)
  loop
    -- An entity or party belongs to both finance and governance: either reaches it.
    select string_agg(format('public.can_reach_module(organization_id, %L)', m), ' or '),
           string_agg(format('public.can_write_module(organization_id, %L)', m), ' or '),
           string_agg(format('public.can_delete_module(organization_id, %L)', m), ' or ')
      into v_reach, v_write, v_delete
      from unnest(string_to_array(r.module, '|')) m;

    execute format('create trigger %I before insert or update on public.%I for each row execute function public.ops_stamp()',
      r.tbl || '_stamp', r.tbl);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.ops_audit()',
      r.tbl || '_audit', r.tbl);
    execute format('create index if not exists %I on public.%I (organization_id, created_at desc)', r.tbl || '_org_idx', r.tbl);
    execute format('alter table public.%I enable row level security', r.tbl);
    execute format('revoke all on public.%I from anon, authenticated', r.tbl);
    execute format('grant select on public.%I to authenticated', r.tbl);
    execute format('create policy "Members read" on public.%I for select to authenticated using (%s)', r.tbl, v_reach);

    if r.tbl = 'workflow_runs' then
      continue;  -- the server writes runs
    end if;
    execute format('grant insert on public.%I to authenticated', r.tbl);
    execute format('create policy "Members write" on public.%I for insert to authenticated with check (%s)', r.tbl, v_write);
    if r.tbl = 'document_versions' then
      continue;  -- immutable: no update, no delete but its document's
    end if;
    execute format('grant update, delete on public.%I to authenticated', r.tbl);
    execute format('create policy "Members edit" on public.%I for update to authenticated using (%s) with check (%s)', r.tbl, v_write, v_write);
    execute format('create policy "Managers delete" on public.%I for delete to authenticated using (%s)', r.tbl, v_delete);
  end loop;
end
$$;

create trigger organizations_audit after insert or update or delete on public.organizations
  for each row execute function public.ops_audit();
create trigger organization_members_audit after insert or update or delete on public.organization_members
  for each row execute function public.ops_audit();

create trigger approvals_guard before insert or update on public.approvals
  for each row execute function public.ops_approvals_guard();
create trigger crm_opportunities_terminal before update on public.crm_opportunities
  for each row execute function public.ops_terminal_guard('stage', 'won', 'lost');
create trigger finance_deals_terminal before update on public.finance_deals
  for each row execute function public.ops_terminal_guard('stage', 'closed', 'passed');
create trigger comms_drafts_terminal before update on public.comms_drafts
  for each row execute function public.ops_terminal_guard('status', 'sent_recorded', 'dismissed');
create trigger tasks_terminal before update on public.tasks
  for each row execute function public.ops_terminal_guard('status', 'done', 'cancelled');
-- A received call can be taken back (the ledger follows); a cancelled one is final.
create trigger finance_capital_calls_terminal before update on public.finance_capital_calls
  for each row execute function public.ops_terminal_guard('status', 'cancelled');
create trigger documents_no_draft before update on public.documents
  for each row execute function public.ops_no_draft_guard('status', 'draft', 'active', 'archived');
create trigger knowledge_entries_no_draft before update on public.knowledge_entries
  for each row execute function public.ops_no_draft_guard('status', 'draft', 'active', 'archived');
create trigger gov_records_no_draft before update on public.gov_records
  for each row execute function public.ops_no_draft_guard('status', 'draft', 'final', 'archived');
create trigger document_versions_immutable before update on public.document_versions
  for each row execute function public.ops_version_immutable();
create trigger gov_filings_status before insert or update on public.gov_filings
  for each row execute function public.ops_filing_guard();
create trigger finance_movements_currency before insert or update of account_id, currency on public.finance_movements
  for each row execute function public.ops_currency_guard();
create trigger finance_capital_calls_currency before insert or update of commitment_id, currency on public.finance_capital_calls
  for each row execute function public.ops_currency_guard();
create trigger finance_accounts_currency before update of currency on public.finance_accounts
  for each row execute function public.ops_currency_guard();
create trigger finance_commitments_currency before update of currency on public.finance_commitments
  for each row execute function public.ops_currency_guard();
create trigger finance_entities_cycle before insert or update of parent_entity_id on public.finance_entities
  for each row execute function public.ops_entity_cycle_guard();
create trigger finance_commitments_called before insert or update on public.finance_commitments
  for each row execute function public.ops_commitment_called_guard();
create trigger finance_capital_calls_ledger after insert or update or delete on public.finance_capital_calls
  for each row execute function public.ops_capital_call_ledger();

-- The trail and the sweep's record: no member writes them.
alter table public.audit_events enable row level security;
alter table public.ops_sweep_runs enable row level security;
revoke all on public.audit_events, public.ops_sweep_runs from anon, authenticated;
grant select on public.audit_events to authenticated;
create policy "Admins read the trail" on public.audit_events
  for select to authenticated using (public.is_ops_admin(organization_id));

alter table public.notifications enable row level security;
revoke all on public.notifications from anon, authenticated;
grant select, delete on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;
create policy "A member reads their notifications" on public.notifications
  for select to authenticated using (member_id = public.ops_member_id(organization_id));
create policy "A member marks their notifications read" on public.notifications
  for update to authenticated using (member_id = public.ops_member_id(organization_id))
  with check (member_id = public.ops_member_id(organization_id));
create policy "A member clears their notifications" on public.notifications
  for delete to authenticated using (member_id = public.ops_member_id(organization_id));

-- Helm: the member's own conversation; the server writes the messages.
alter table public.helm_threads enable row level security;
alter table public.helm_messages enable row level security;
alter table public.helm_chat_attachments enable row level security;
alter table public.helm_proposals enable row level security;
alter table public.agent_audit enable row level security;
alter table public.helm_memories enable row level security;
revoke all on public.helm_threads, public.helm_messages, public.helm_chat_attachments,
  public.helm_proposals, public.agent_audit, public.helm_memories from anon, authenticated;

create trigger helm_threads_updated_at before update on public.helm_threads
  for each row execute function public.set_updated_at();
grant select, insert, delete on public.helm_threads to authenticated;
grant update (title) on public.helm_threads to authenticated;
create policy "A member keeps their threads" on public.helm_threads
  for all to authenticated using (member_id = public.ops_member_id(organization_id))
  with check (member_id = public.ops_member_id(organization_id));

grant select, delete on public.helm_messages to authenticated;
create policy "A member reads their messages" on public.helm_messages
  for select to authenticated using (member_id = public.ops_member_id(organization_id));
create policy "A member deletes their messages" on public.helm_messages
  for delete to authenticated using (member_id = public.ops_member_id(organization_id));

grant select, insert, delete on public.helm_chat_attachments to authenticated;
create policy "A member keeps their attachments" on public.helm_chat_attachments
  for all to authenticated using (member_id = public.ops_member_id(organization_id))
  with check (member_id = public.ops_member_id(organization_id) and status = 'pending');

create trigger helm_proposals_guard before update on public.helm_proposals
  for each row execute function public.ops_proposal_guard();
create trigger helm_proposals_audit after insert or update or delete on public.helm_proposals
  for each row execute function public.ops_audit();
grant select on public.helm_proposals to authenticated;
grant update (status) on public.helm_proposals to authenticated;
create policy "A member reads their proposals" on public.helm_proposals
  for select to authenticated using (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and public.is_ops_member(organization_id)));
-- A viewer is told of no commit tool; nor does a viewer settle a sweep proposal.
create policy "A member settles their proposals" on public.helm_proposals
  for update to authenticated using (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and coalesce(public.ops_role(organization_id) not in ('viewer','consultant'), false)))
  with check (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and coalesce(public.ops_role(organization_id) not in ('viewer','consultant'), false)));

grant select on public.agent_audit to authenticated;
create policy "Admins read the agent's trail" on public.agent_audit
  for select to authenticated using (public.is_ops_admin(organization_id));

create trigger helm_memories_updated_at before update on public.helm_memories
  for each row execute function public.set_updated_at();
create trigger helm_memories_audit after insert or update or delete on public.helm_memories
  for each row execute function public.ops_audit();
grant select, insert, delete on public.helm_memories to authenticated;
grant update (value, confirmed_at) on public.helm_memories to authenticated;
-- Org-wide memories: every member reads the confirmed ones; managers and up keep them.
create policy "Members read memories" on public.helm_memories
  for select to authenticated using (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and public.is_ops_member(organization_id)
        and (confirmed_at is not null
             or coalesce(public.ops_role_rank(public.ops_role(organization_id)) >= 50, false))));
create policy "Members type memories" on public.helm_memories
  for insert to authenticated with check (
    source = 'manual'
    and (member_id = public.ops_member_id(organization_id)
         or (member_id is null and coalesce(public.ops_role_rank(public.ops_role(organization_id)) >= 50, false))));
create policy "Members confirm and edit memories" on public.helm_memories
  for update to authenticated using (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and coalesce(public.ops_role_rank(public.ops_role(organization_id)) >= 50, false)))
  with check (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and coalesce(public.ops_role_rank(public.ops_role(organization_id)) >= 50, false)));
create policy "Members forget memories" on public.helm_memories
  for delete to authenticated using (
    member_id = public.ops_member_id(organization_id)
    or (member_id is null and coalesce(public.ops_role_rank(public.ops_role(organization_id)) >= 50, false)));

-- ── Function grants ─────────────────────────────────────────────────────────

revoke all on function public.ops_role_rank(text), public.ops_module_floor(text, text),
  public.ops_role(uuid), public.ops_member_id(uuid), public.is_ops_member(uuid),
  public.is_ops_admin(uuid), public.can_reach_module(uuid, text),
  public.can_write_module(uuid, text), public.can_delete_module(uuid, text),
  public.ops_stamp(), public.ops_audit(), public.ops_terminal_guard(),
  public.ops_approvals_guard(), public.ops_entity_cycle_guard(),
  public.ops_commitment_called_guard(), public.ops_capital_call_ledger(),
  public.ops_proposal_guard(), public.set_updated_at(), public.ops_no_draft_guard(),
  public.ops_version_immutable(), public.ops_filing_guard(), public.ops_currency_guard(),
  public.ops_is_day(jsonb), public.ops_recurrence_ok(jsonb), public.ops_position_ok(jsonb),
  public.ops_steps_ok(jsonb), public.ops_move_plan_step(uuid, integer)
  from public, anon, authenticated;
-- The shape checks the CHECK constraints call, under the writer's own privileges.
grant execute on function public.ops_is_day(jsonb), public.ops_recurrence_ok(jsonb),
  public.ops_position_ok(jsonb), public.ops_steps_ok(jsonb)
  to authenticated, service_role;
grant execute on function public.ops_move_plan_step(uuid, integer) to authenticated;
-- The predicates the policies call, under the caller's own privileges.
grant execute on function public.ops_role(uuid), public.ops_member_id(uuid),
  public.is_ops_member(uuid), public.is_ops_admin(uuid), public.can_reach_module(uuid, text),
  public.can_write_module(uuid, text), public.can_delete_module(uuid, text),
  public.ops_role_rank(text)
  to authenticated, service_role;
