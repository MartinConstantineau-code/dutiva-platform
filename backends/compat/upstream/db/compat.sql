-- Dutiva compatibility additions to the upstream self-hosted Postgres image.
-- The Supabase Postgres image preloads pg_cron, but a fresh cluster still has
-- no cron extension until someone creates it. Invest's pre-existing memory
-- housekeeping migration assumes hosted Supabase has already done so. pgvector
-- is present in the image and is the only product extension not enabled by the
-- image's own bootstrap.
create extension if not exists pg_cron;
create extension if not exists vector with schema extensions;

-- Product migrations assume the Supabase realtime publication exists before
-- they alter it. Current Supabase Postgres bootstrap creates it; older tags did
-- not, and CREATE PUBLICATION has no IF NOT EXISTS form.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    execute 'create publication supabase_realtime';
  end if;
end $$;

-- graphql_public is part of the ordinary PostgREST schema list even when a
-- product does not use GraphQL. Creating the empty schema keeps the API shape
-- boring and makes its absence never look like a product failure.
create schema if not exists graphql_public;

-- The database-internal scheduler can reach the gateway inside the Compose
-- network. Product migrations that are made portable should prefer this
-- setting over a hosted project URL; the public URL remains a client concern.
alter database postgres set "app.settings.edge_function_base" to 'http://api-gw:8000/functions/v1';
alter database postgres set "app.settings.allow_internal_edge_http" to 'on';
