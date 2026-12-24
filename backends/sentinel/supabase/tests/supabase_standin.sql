-- Supabase stand-ins, with its default grants to the API roles.
do $$ begin create role anon nologin; exception when others then null; end $$;
do $$ begin create role authenticated nologin; exception when others then null; end $$;
do $$ begin create role service_role nologin bypassrls; exception when others then null; end $$;
do $$ begin create role authenticator nologin; exception when others then null; end $$;
alter role service_role bypassrls;
create schema auth;
create schema extensions;
-- Migration 0001 must install or move pgcrypto in this schema; do not mask
-- that prerequisite by installing the extension in the test stand-in.
create table auth.users (id uuid primary key, email text);
create function auth.jwt_claims() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb) $$;
create function auth.uid() returns uuid language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), nullif(auth.jwt_claims() ->> 'sub', ''))::uuid $$;
create function auth.role() returns text language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), nullif(auth.jwt_claims() ->> 'role', ''), 'anon') $$;
create function auth.jwt() returns jsonb language sql stable as $$ select auth.jwt_claims() || jsonb_strip_nulls(jsonb_build_object('sub', current_setting('request.jwt.claim.sub', true), 'role', current_setting('request.jwt.claim.role', true))) $$;
grant usage on schema public, auth, extensions to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;
grant execute on all functions in schema extensions to anon, authenticated, service_role;
grant select on auth.users to service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
