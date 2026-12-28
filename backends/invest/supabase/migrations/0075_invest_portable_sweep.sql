-- 0075 — a portable market-sweep dispatcher for the compatibility runtime.
-- Hosted Invest's market sweep is deliberately not a database job today: the
-- external Vercel cron calls /api/cron/sweep at 07:45 UTC, which dispatches
-- invest-bot run-all. A self-hosted replacement cannot depend on that hosted
-- route, so this migration adds the narrow database dispatcher while refusing
-- to schedule it merely because the migration reached the hosted project.
-- The compatibility runtime seeds invest_sweep_url and invest_sweep_secret in
-- Vault, sets app.settings.edge_function_base, then calls
-- invest_private.invest_schedule_sweep(). Until then the function is inert.

create schema if not exists invest_private;
revoke all on schema invest_private from public, anon, authenticated, service_role;

create or replace function invest_private.invest_sweep()
returns bigint
language plpgsql
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
  v_base text;
  v_internal_http boolean;
begin
  begin
    select btrim(s.decrypted_secret) into v_url
      from vault.decrypted_secrets s where s.name = 'invest_sweep_url' limit 1;
    select s.decrypted_secret into v_secret
      from vault.decrypted_secrets s where s.name = 'invest_sweep_secret' limit 1;
  exception when undefined_table or invalid_schema_name then
    raise notice 'invest sweep: no vault here, nothing sent';
    return null;
  end;

  if coalesce(v_secret, '') = '' then
    raise notice 'invest sweep: vault secret invest_sweep_secret missing, nothing sent';
    return null;
  end if;

  if coalesce(v_url, '') = '' then
    v_base := nullif(btrim(coalesce(current_setting('app.settings.edge_function_base', true), '')), '');
    if v_base is not null then
      v_url := rtrim(v_base, '/') || '/invest-bot';
    end if;
  end if;

  if coalesce(v_url, '') = '' then
    raise notice 'invest sweep: no invest_sweep_url or compatibility edge-function base, nothing sent';
    return null;
  end if;

  -- Plain HTTP is not a general custom-endpoint feature: the sweep secret must
  -- never cross an operator's plaintext network path. The only admitted
  -- plaintext endpoint is the compatibility runtime's private in-compose
  -- gateway, and only when that runtime installed its explicit database
  -- setting. Public/custom endpoints remain HTTPS-only.
  v_internal_http := coalesce(current_setting('app.settings.allow_internal_edge_http', true), '') in ('on', 'true', '1');
  if v_url ~ '[[:space:]]'
     or not (
       v_url ~ '^https://[A-Za-z0-9.-]+(?::[0-9]+)?/[^?#]+$'
       or (v_internal_http and v_url = 'http://api-gw:8000/functions/v1/invest-bot')
     ) then
    raise notice 'invest sweep: endpoint is not an HTTPS path or the configured internal gateway, nothing sent';
    return null;
  end if;

  return net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'run-all'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-invest-sweep', v_secret
    ),
    -- invest-bot acknowledges an authorized dispatch before running the sweep;
    -- this is a transport ceiling for acceptance, not sweep execution policy.
    timeout_milliseconds := 30000
  );
end $$;

create or replace function invest_private.invest_schedule_sweep()
returns void
language plpgsql
set search_path = ''
as $$
begin
  if exists (select 1 from cron.job where jobname = 'invest-market-sweep') then
    perform cron.unschedule('invest-market-sweep');
  end if;
  perform cron.schedule(
    'invest-market-sweep',
    '45 7 * * *',
    'select invest_private.invest_sweep()'
  );
end $$;

revoke all on function invest_private.invest_sweep(), invest_private.invest_schedule_sweep()
  from public, anon, authenticated, service_role;

-- Do not schedule on hosted merely because this migration exists. Automatic
-- scheduling is only for an explicitly configured compatibility database; the
-- normal runtime path still reaches scheduling through configure-runtime.sh.
do $$
declare
  v_configured boolean;
begin
  select coalesce(current_setting('app.settings.edge_function_base', true), '') <> ''
      or exists (
        select 1 from vault.decrypted_secrets s
        where s.name = 'invest_sweep_url' and coalesce(btrim(s.decrypted_secret), '') <> ''
      )
    into v_configured;

  if v_configured
     and exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (select 1 from pg_extension where extname = 'pg_net') then
    perform invest_private.invest_schedule_sweep();
    raise notice 'invest sweep: scheduled invest-market-sweep (45 7 * * * *)';
  else
    raise notice 'invest sweep: compatibility endpoint or pg_cron/pg_net not configured, nothing scheduled';
  end if;
exception when undefined_table or invalid_schema_name then
  raise notice 'invest sweep: vault is unavailable, nothing scheduled';
end $$;
