-- Local-test shims for stock Postgres (CI uses the supabase/postgres
-- image, which provides all of this). Applied before the migrations by
-- scripts/test-rls.mjs only — never part of a deployment.
--
-- Provides: the Supabase roles, auth.users, and auth.uid()/auth.role()
-- reading the same request.jwt.claims GUC GoTrue writes, so RLS tests
-- exercise the real policies, not a rewrite.

create schema if not exists auth;

create table if not exists auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  created_at timestamptz not null default now()
);

-- request.jwt.claims holds the JSON claims for the current request;
-- tests set it with set_config('request.jwt.claims', '{"sub":..., "role":...}', true).
create or replace function auth.jwt_claims() returns jsonb
language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb)
$$;


create or replace function auth.jwt() returns jsonb
language sql stable as $$
  select auth.jwt_claims()
$$;

create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(auth.jwt_claims() ->> 'sub', '')::uuid
$$;

create or replace function auth.role() returns text
language sql stable as $$
  select nullif(auth.jwt_claims() ->> 'role', '')
$$;

create or replace function auth.email() returns text
language sql stable as $$
  select nullif(auth.jwt_claims() ->> 'email', '')
$$;

-- The PostgREST roles the migrations grant to and write policies for.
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

-- Supabase's service role bypasses row-level security; the local role must
-- have the same shape or server-side integration tests exercise a database
-- that production does not have.
alter role service_role bypassrls;

-- Tests switch between callers with set role; the grant must allow it.
grant anon, authenticated, service_role to current_user;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

-- Minimal storage schema: the columns and helpers migrations and
-- policies reference (0005). Object bytes never exist here.
create schema if not exists storage;

create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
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

-- The path split the bucket policies use: 'a/b/c' -> {a,b}.
create or replace function storage.foldername(name text) returns text[]
language sql immutable as $$
  select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1]
$$;

grant usage on schema storage to anon, authenticated, service_role;
grant select on storage.buckets to anon, authenticated;
grant select, insert, update, delete on storage.objects to anon, authenticated;


-- pg_cron's shape where a migration schedules an owner-side job. The
-- shim records nothing and runs nothing; RLS enumeration only needs the
-- migration to apply.
create schema if not exists cron;
create table if not exists cron.job (
  jobid bigserial primary key,
  jobname text unique,
  schedule text,
  command text
);
create or replace function cron.schedule(text, text, text) returns bigint
language sql as $$
  select null::bigint
$$;

-- Supabase's default privileges: a new public table starts wide open to
-- anon and authenticated; the migrations' revokes and RLS shape it.
alter default privileges in schema public
  grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public
  grant all on tables to service_role;
alter default privileges in schema public
  grant usage, select on sequences to anon, authenticated, service_role;
alter default privileges in schema public
  grant execute on functions to anon, authenticated, service_role;

-- Vault and pg_net shapes for scheduler admission tests. The net shim records
-- would-be requests instead of opening network connections; it exists only in
-- this disposable stock-PostgreSQL harness.
create schema if not exists vault;
create table if not exists vault.decrypted_secrets (
  id uuid primary key default gen_random_uuid(),
  name text unique,
  decrypted_secret text
);

create schema if not exists net;
create table if not exists public.compat_net_http_requests (
  id bigint generated always as identity primary key,
  url text,
  body jsonb,
  params jsonb,
  headers jsonb,
  timeout_milliseconds integer
);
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
