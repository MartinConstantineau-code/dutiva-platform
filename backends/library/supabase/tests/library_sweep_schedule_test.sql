-- Library lifecycle-sweep scheduler migration validation against plain
-- PostgreSQL. The disposable server normally lacks pg_cron/pg_net/Vault, so
-- this proves migration safety and privilege boundaries, not production
-- scheduling. Production scheduling still requires hosted smoke evidence.
\set ON_ERROR_STOP on
\ir supabase_standin.sql
\ir ../migrations/20261217000000_library_schema.sql
\ir ../migrations/20261217010000_library_storage.sql
\ir ../migrations/20261217020000_library_sync.sql
\ir ../migrations/20261217030000_library_sync_base64.sql
\ir ../migrations/20261217040000_library_devices.sql
\ir ../migrations/20261217050000_library_export_erasure.sql
\ir ../migrations/20261217060000_library_erasure_reprovision.sql
\ir ../migrations/20261217070000_library_lifecycle.sql
\ir ../migrations/20261217080000_library_recovery_key.sql
\ir ../migrations/20261217090000_library_sweep_schedule.sql
\ir ../migrations/20261217100000_library_recompaction.sql
\ir ../migrations/20261217110000_library_item_chunk_generations.sql
\ir ../migrations/20261217120000_library_committed_upload_lifecycle.sql
\ir ../migrations/20261217130000_library_item_object_cleanup.sql
\ir ../migrations/20261217140000_library_replacement_object_cleanup.sql
\ir ../migrations/20261218000000_library_device_rename.sql
\ir ../migrations/20261218010000_library_auth_erasure.sql
\ir ../migrations/20261219000000_library_device_revocation.sql
\ir ../migrations/20261219010000_library_generation_deletion.sql
\ir ../migrations/20261219020000_library_upload_quota_reservation.sql
\ir ../migrations/20261221000000_library_metadata_usage.sql
-- Reapplication is part of the migration-runner rollback contract.
\ir ../migrations/20261217090000_library_sweep_schedule.sql
-- The final chain state includes the compatibility cutover endpoint admission.
\ir ../migrations/20261227010000_compat_internal_sweep_endpoint.sql

create function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;
create function pg_temp.refused(q text, state text) returns text language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlstate = state then return 'refused'; end if;
    return 'other ' || sqlstate || ': ' || sqlerrm;
  end;
  return 'FAIL ran';
end $$;

select pg_temp.eq(to_regprocedure('shelf_private.shelf_run_sweep()') is not null, true, 'scheduler function exists');
select pg_temp.eq((
  select prosecdef from pg_proc where oid = 'shelf_private.shelf_run_sweep()'::regprocedure
), true, 'scheduler function is security definer');
select pg_temp.eq((
  select array_agg(config order by config)
  from pg_proc, unnest(proconfig) as config
  where oid = 'shelf_private.shelf_run_sweep()'::regprocedure
), array['search_path=""']::text[], 'scheduler function search path is empty');

set role anon;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'anon cannot invoke sweep scheduler');
reset role;
set role authenticated;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'member cannot invoke sweep scheduler');
reset role;
set role service_role;
select pg_temp.eq(pg_temp.refused('select shelf_private.shelf_run_sweep()', '42501'), 'refused', 'service role cannot invoke sweep scheduler directly');
reset role;

-- Plain disposable PostgreSQL has no pg_cron/pg_net. The migration must still
-- install its private mechanism and must not create public helper surfaces.
select pg_temp.eq(exists(select 1 from pg_extension where extname in ('pg_cron', 'pg_net')), false,
  'disposable validation did not require scheduler extensions');
select pg_temp.eq(exists(
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname like '%sweep%'
), false, 'no public sweep scheduler helper exists');


-- Endpoint admission uses recording Vault/pg_net stand-ins. No network
-- connection is opened; this proves exactly which endpoint shapes may carry
-- the sweep secret in the final migration-chain state.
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

do $$
declare
  v_result bigint;
  v_count bigint;
  v_row public.compat_net_http_requests%rowtype;
begin
  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in ('library-sweep-url', 'library-sweep-secret');
  perform set_config('app.settings.allow_internal_edge_http', '', false);

  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'sweep without vault configuration sends nothing');

  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('library-sweep-url', 'http://api-gw:8000/functions/v1/library-sweep'),
    ('library-sweep-secret', 'short');
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'sweep secret shorter than 16 characters sends nothing');

  update vault.decrypted_secrets
     set decrypted_secret = '0123456789abcdef0123456789abcdef'
   where name = 'library-sweep-secret';
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'plaintext internal endpoint requires the explicit compatibility setting');
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 0::bigint, 'refused plaintext endpoint records no request');

  perform set_config('app.settings.allow_internal_edge_http', 'on', false);
  select shelf_private.shelf_run_sweep() into v_result;
  if v_result is null then
    raise exception 'FAIL configured internal sweep did not produce a recorded request';
  end if;
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'exactly one internal sweep request was recorded');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'http://api-gw:8000/functions/v1/library-sweep', 'exact internal library-sweep endpoint is admitted');
  perform pg_temp.eq(v_row.headers ->> 'x-library-sweep', '0123456789abcdef0123456789abcdef', 'sweep secret is the dispatch header');
  perform pg_temp.eq(v_row.timeout_milliseconds, 5000, 'sweep transport timeout is bounded');

  update vault.decrypted_secrets
     set decrypted_secret = 'http://169.254.169.254/functions/v1/library-sweep'
   where name = 'library-sweep-url';
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'arbitrary plaintext HTTP endpoint is refused even with the internal setting');
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'arbitrary plaintext endpoint records no request');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://shelf.example/functions/v1/library-sweep'
   where name = 'library-sweep-url';
  perform set_config('app.settings.allow_internal_edge_http', 'off', false);
  select shelf_private.shelf_run_sweep() into v_result;
  if v_result is null then
    raise exception 'FAIL HTTPS library sweep endpoint did not produce a recorded request';
  end if;
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'https://shelf.example/functions/v1/library-sweep', 'HTTPS custom library-sweep endpoint remains admitted');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://shelf.example/functions/v1/not-library-sweep'
   where name = 'library-sweep-url';
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'HTTPS endpoint with the wrong function path is refused');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://shelf.example/functions/v1/library-sweep?probe=1'
   where name = 'library-sweep-url';
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'endpoint with a query string is refused');

  update vault.decrypted_secrets
     set decrypted_secret = 'whitespace invalid 0123456789abcdef'
   where name = 'library-sweep-secret';
  select shelf_private.shelf_run_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'sweep secret containing whitespace is refused');

  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in ('library-sweep-url', 'library-sweep-secret');
  perform set_config('app.settings.allow_internal_edge_http', '', false);
end $$;

select 'LIBRARY SWEEP SCHEDULE PASSED' as result;
