-- Local-test shims for stock Postgres. Applied before the migrations by
-- scripts/test-db.mjs only — never part of a deployment. On the real
-- supabase/postgres image (supabase start, or the project's hosted
-- flavour) everything here already exists and the runner skips this
-- file.
--
-- Provides, close to the hosted shape:
--   * the PostgREST roles (anon / authenticated / service_role)
--   * auth.users and auth.uid()/auth.role()/auth.jwt(), reading the same
--     request.jwt.claim.* / request.jwt.claims settings the tests use
--   * the storage schema (buckets, objects, foldername)
--   * vault.decrypted_secrets (empty — the trigger functions tolerate
--     a missing secret row)
--   * pg_cron's cron.job + cron.schedule (the schedule itself is the
--     deliverable; nothing fires)
--   * pg_net's net.http_post (records requests; never opens network connections)
--   * realtime.messages + realtime.topic() for the broadcast policies
--   * the supabase_realtime publication the migrations add tables to
--   * Supabase's default privileges on new public objects

create schema if not exists auth;

create table if not exists auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- The hosted auth.uid() checks the per-claim setting first, then the
-- JSON bag; the suite's `set local request.jwt.claim.sub` relies on it.
create or replace function auth.jwt_claims() returns jsonb
language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb)
$$;

create or replace function auth.uid() returns uuid
language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    nullif(auth.jwt_claims() ->> 'sub', ''))::uuid
$$;

create or replace function auth.role() returns text
language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    auth.jwt_claims() ->> 'role')
$$;

create or replace function auth.jwt() returns jsonb
language sql stable as $$
  select auth.jwt_claims()
    || jsonb_strip_nulls(jsonb_build_object(
         'sub', current_setting('request.jwt.claim.sub', true),
         'role', current_setting('request.jwt.claim.role', true),
         'email', current_setting('request.jwt.claim.email', true)))
$$;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin;
  end if;
end $$;

grant anon, authenticated, service_role to current_user;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

-- storage ------------------------------------------------------------------

create schema if not exists storage;

create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz not null default now()
);

create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets (id),
  name text,
  owner uuid,
  created_at timestamptz not null default now()
);

alter table storage.objects enable row level security;

create or replace function storage.foldername(name text) returns text[]
language sql immutable as $$
  select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1]
$$;

grant usage on schema storage to anon, authenticated, service_role;
grant select, insert, update, delete on storage.buckets, storage.objects
  to anon, authenticated;

-- vault ---------------------------------------------------------------------

create schema if not exists vault;

create table if not exists vault.decrypted_secrets (
  id uuid primary key default gen_random_uuid(),
  name text unique,
  decrypted_secret text
);

-- pg_cron --------------------------------------------------------------------

create schema if not exists cron;

create table if not exists cron.job (
  jobid bigint generated always as identity primary key,
  schedule text not null,
  command text not null,
  nodename text not null default 'localhost',
  nodeport int not null default 5432,
  database text not null default current_database(),
  username text not null default current_user,
  active boolean not null default true,
  jobname text unique
);

create or replace function cron.schedule(job_name text, schedule text, command text)
returns bigint language plpgsql security definer set search_path = cron as $$
declare
  v_id bigint;
begin
  insert into cron.job (jobname, schedule, command)
  values (job_name, schedule, command)
  on conflict (jobname) do update set schedule = excluded.schedule,
    command = excluded.command
  returning jobid into v_id;
  return v_id;
end $$;

-- pg_net ---------------------------------------------------------------------

create schema if not exists net;

create table if not exists public.compat_net_http_requests (
  id bigint generated always as identity primary key,
  url text,
  body jsonb,
  params jsonb,
  headers jsonb,
  timeout_milliseconds integer
);

-- The shim records would-be requests instead of opening network connections.
create or replace function net.http_post(
  url text,
  body jsonb default '{}'::jsonb,
  params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb,
  timeout_milliseconds int default 1000
) returns bigint language sql as $$
  insert into public.compat_net_http_requests(url, body, params, headers, timeout_milliseconds)
  values (url, body, params, headers, timeout_milliseconds)
  returning id
$$;

-- vector stand-in --------------------------------------------------------------
-- The runner rewrites `vector(N)` columns to float8[]; the suites never
-- exercise distance math, but the match functions still reference the
-- operator, so it exists and answers 0. Embeddings are written and read
-- as JSON ('[1,2,…]'); this cast lets text literals and ->> fields feed
-- the float8[] columns the rewrite leaves behind.
create or replace function public.stub_vector(t text) returns float8[]
language sql immutable strict as $$
  select coalesce(
    (select array_agg(v::float8)
       from unnest(string_to_array(btrim(t, '[]'), ',')) v),
    array[]::float8[])
$$;

drop cast if exists (text as float8[]);
create cast (text as float8[]) with function public.stub_vector(text);

create or replace function public.stub_vector_distance(float8[], float8[])
returns float8 language sql immutable as $$ select 0::float8 $$;

drop operator if exists public.<=> (float8[], float8[]);
create operator public.<=> (
  procedure = public.stub_vector_distance,
  leftarg = float8[], rightarg = float8[]
);

-- realtime --------------------------------------------------------------------

create schema if not exists realtime;

create table if not exists realtime.messages (
  id uuid primary key default gen_random_uuid(),
  topic text,
  extension text,
  payload jsonb,
  event text,
  private boolean not null default false,
  inserted_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table realtime.messages enable row level security;

-- The channel a broadcast subscription is on; tests set it with
-- set_config('realtime.topic', 'space:<id>', true).
create or replace function realtime.topic() returns text
language sql stable as $$
  select nullif(current_setting('realtime.topic', true), '')
$$;

create publication supabase_realtime;

grant usage on schema realtime to anon, authenticated;
grant select on realtime.messages to authenticated;

-- Supabase's default privileges: a new public object starts wide open to
-- anon and authenticated; the migrations' revokes and RLS shape it.
alter default privileges in schema public
  grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public
  grant all on tables to service_role;
alter default privileges in schema public
  grant usage, select on sequences to anon, authenticated, service_role;
alter default privileges in schema public
  grant execute on functions to anon, authenticated, service_role;
