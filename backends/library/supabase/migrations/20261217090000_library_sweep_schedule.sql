-- ADR-0028/0029 migration 20261217090000: database scheduling for the local
-- ciphertext lifecycle sweep. The migration only installs the mechanism. It
-- sends no member data, creates no production resource and does not prove a
-- deployed scheduler: the founder still has to store the deployed function URL
-- and shared sweep secret in Vault before any authorized hosted cutover.

create schema if not exists shelf_private;
revoke all on schema shelf_private from public, anon, authenticated;

-- One sweep invocation. pg_net is asynchronous and fire-and-forget; delivery,
-- edge execution, object deletion and erasure completion are proven only by
-- the library-sweep endpoint and database/object evidence, never by a non-null
-- request id. Invalid deployment configuration fails closed without a request.
create or replace function shelf_private.shelf_run_sweep()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  select decrypted_secret into v_url
    from vault.decrypted_secrets
   where name = 'library-sweep-url'
   limit 1;
  select decrypted_secret into v_secret
    from vault.decrypted_secrets
   where name = 'library-sweep-secret'
   limit 1;

  -- The hosted endpoint is a fixed edge-function path. HTTPS is mandatory;
  -- userinfo, query, fragment and whitespace are rejected rather than passed
  -- to a credential-bearing request. A custom host remains possible, but the
  -- function path is not configurable.
  if v_url is null or v_secret is null
     or v_url !~ '^https://[A-Za-z0-9.-]+(?::[0-9]+)?/functions/v1/library-sweep$'
     or pg_catalog.length(v_secret) < 16
     or v_secret ~ '[[:space:]]' then
    return null;
  end if;

  return net.http_post(
    url := v_url,
    body := '{}'::jsonb,
    params := '{}'::jsonb,
    headers := pg_catalog.jsonb_build_object(
      'Content-Type', 'application/json',
      'x-library-sweep', v_secret
    ),
    timeout_milliseconds := 5000
  );
end;
$$;
revoke execute on function shelf_private.shelf_run_sweep() from public, anon, authenticated;

-- Idempotent scheduling. A plain disposable PostgreSQL normally has neither
-- pg_cron nor pg_net; there the migration leaves the private function in place
-- but schedules nothing. When either extension is available but cannot be
-- installed, the migration also leaves nothing scheduled because continuing
-- would falsely imply production scheduling. Once both extensions exist, a
-- scheduling failure is not swallowed: the migration must fail rather than
-- silently deploy without lifecycle cleanup.
do $$
declare
  v_already_scheduled boolean;
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron')
     and not exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      create extension pg_cron;
    exception
      when insufficient_privilege or feature_not_supported or undefined_file then
        raise notice 'library sweep: pg_cron available but not loadable (%)', sqlerrm;
    end;
  end if;

  if exists (select 1 from pg_available_extensions where name = 'pg_net')
     and not exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      -- pg_net registers its extension objects in extensions but deliberately
      -- creates its own net schema for the HTTP API.
      create extension pg_net with schema extensions;
    exception
      when insufficient_privilege or feature_not_supported or undefined_file then
        raise notice 'library sweep: pg_net available but not loadable (%)', sqlerrm;
    end;
  end if;

  if exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (select 1 from pg_extension where extname = 'pg_net') then
    -- cron.job does not exist at all on a plain disposable server. Resolve it
    -- dynamically so the no-extension branch never depends on that relation.
    execute 'select exists (select 1 from cron.job where jobname = ''library-sweep'')'
      into v_already_scheduled;
    if not v_already_scheduled then
      execute pg_catalog.format(
        'select cron.schedule_in_database(%L, %L, %L, %L)',
        'library-sweep',
        '*/5 * * * *',
        'select shelf_private.shelf_run_sweep();',
        pg_catalog.current_database()
      );
    end if;
  end if;
end $$;

comment on schema shelf_private is
  'Library service-internal helpers. No member, anon or authenticated access.';
comment on function shelf_private.shelf_run_sweep() is
  'Vault-configured pg_net invocation of library-sweep. A request id is queue evidence only, never proof of edge execution or object deletion.';
