/* 0006_ops_sweep_schedule — the sweep's schedule (ARCHITECTURE.md, Data
   flow; DATA_MODEL.md, Scheduling; ADR-0023 decision 2, as Press's 0006):
   pg_cron in Ops's own project calls ops-sweep `run-all`

     hourly (`17 * * * *`)   {"action":"run-all"}

   through pg_net, with `x-ops-sweep-secret`. Every pass is idempotent, so
   one hourly job carries them all (recurrence, filings, reminders, dedupe,
   closures). The function URL and the secret live in Supabase Vault
   (`ops_sweep_url`, `ops_sweep_secret`; optionally `ops_sweep_anon_key`,
   sent as the Authorization bearer for the gateway's JWT check), read on
   every run, never in this file. A missing or empty one makes the run a
   no-op: no call with an empty secret.

   Idempotent: the job is unscheduled by name, then scheduled again. Where
   pg_cron or pg_net is not installed (a plain local Postgres), the
   migration still applies, schedules nothing and says so in a NOTICE;
   re-run `select ops_private.ops_schedule_sweep();` once they are. */

create schema if not exists ops_private;
revoke all on schema ops_private from public, anon, authenticated, service_role;

/* One sweep call: read the vault, post to ops-sweep, return pg_net's
   request id (null when nothing was sent). pg_net is fire-and-forget; the
   answer lands in net._http_response, the evidence in ops_sweep_runs. */
create or replace function ops_private.ops_sweep()
returns bigint
language plpgsql
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
  v_key text;
  v_headers jsonb;
begin
  begin
    select btrim(s.decrypted_secret) into v_url
      from vault.decrypted_secrets s where s.name = 'ops_sweep_url' limit 1;
    select s.decrypted_secret into v_secret
      from vault.decrypted_secrets s where s.name = 'ops_sweep_secret' limit 1;
    select btrim(s.decrypted_secret) into v_key
      from vault.decrypted_secrets s where s.name = 'ops_sweep_anon_key' limit 1;
  exception when undefined_table or invalid_schema_name then
    raise notice 'ops sweep: no vault here, nothing sent';
    return null;
  end;
  if coalesce(v_url, '') = '' or coalesce(v_secret, '') = '' then
    raise notice 'ops sweep: vault secret ops_sweep_url or ops_sweep_secret missing, nothing sent';
    return null;
  end if;
  if v_url !~ '^https?://' then
    raise notice 'ops sweep: ops_sweep_url is not an http(s) URL, nothing sent';
    return null;
  end if;
  v_headers := jsonb_build_object('Content-Type', 'application/json', 'x-ops-sweep-secret', v_secret);
  if coalesce(v_key, '') <> '' then
    v_headers := v_headers || jsonb_build_object('Authorization', 'Bearer ' || v_key);
  end if;
  return net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'run-all'),
    headers := v_headers,
    -- The sweep's lease is 5 minutes; wait that long for its answer.
    timeout_milliseconds := 300000
  );
end $$;

-- The job, by name: unschedule what is there, schedule again.
create or replace function ops_private.ops_schedule_sweep()
returns void
language plpgsql
set search_path = ''
as $$
begin
  if exists (select 1 from cron.job where jobname = 'ops-sweep') then
    perform cron.unschedule('ops-sweep');
  end if;
  perform cron.schedule('ops-sweep', '17 * * * *', 'select ops_private.ops_sweep()');
end $$;

revoke all on function ops_private.ops_sweep(), ops_private.ops_schedule_sweep()
  from public, anon, authenticated, service_role;

-- Enable the extensions where this Postgres offers them (Supabase does); a
-- server that lists one but cannot load it (pg_cron outside
-- shared_preload_libraries) leaves it off with a NOTICE.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron')
     and not exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      create extension pg_cron;
    exception when others then
      raise notice 'ops sweep: pg_cron available but not loadable (%)', sqlerrm;
    end;
  end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_net')
     and not exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      create extension pg_net with schema extensions;
    exception when others then
      raise notice 'ops sweep: pg_net available but not loadable (%)', sqlerrm;
    end;
  end if;

  if exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (select 1 from pg_extension where extname = 'pg_net') then
    perform ops_private.ops_schedule_sweep();
    raise notice 'ops sweep: scheduled ops-sweep (17 * * * *)';
  else
    raise notice 'ops sweep: pg_cron or pg_net is not installed, nothing scheduled';
  end if;
end $$;
