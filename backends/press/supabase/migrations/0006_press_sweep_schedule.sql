-- 0006 — the sweep's schedule (ARCHITECTURE.md, Data flow; DATA_MODEL.md,
-- Scheduling): pg_cron in Press's own project calls press-desk `run-all`
--   hourly  (`7 * * * *`)   {"action":"run-all","kind":"feeds"}
--   daily   (`12 10 * * *`) {"action":"run-all","kind":"daily"}
-- through pg_net, with `x-press-sweep-secret`. The function URL and the
-- secret live in Supabase Vault (`press_desk_url`, `press_sweep_secret`;
-- optionally `press_desk_anon_key`, sent as the Authorization bearer for
-- the gateway's JWT check), read on every run, never in this file. A
-- missing or empty one makes the run a no-op: no call with an empty secret.
--
-- Idempotent: each job is unscheduled by name, then scheduled again. Where
-- pg_cron or pg_net is not installed (a plain local Postgres), the
-- migration still applies, schedules nothing and says so in a NOTICE;
-- re-run `select press_private.press_schedule_sweep();` once they are.

create schema if not exists press_private;
revoke all on schema press_private from public, anon, authenticated, service_role;

/* One sweep call: read the vault, post to press-desk, return pg_net's
   request id (null when nothing was sent). pg_net is fire-and-forget; the
   answer lands in net._http_response, the evidence in press_desk_runs. */
create or replace function press_private.press_sweep(p_kind text)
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
  if p_kind is null or p_kind not in ('feeds', 'daily') then
    raise exception 'press_sweep: kind must be feeds or daily, got %', p_kind;
  end if;
  begin
    select btrim(s.decrypted_secret) into v_url
      from vault.decrypted_secrets s where s.name = 'press_desk_url' limit 1;
    select s.decrypted_secret into v_secret
      from vault.decrypted_secrets s where s.name = 'press_sweep_secret' limit 1;
    select btrim(s.decrypted_secret) into v_key
      from vault.decrypted_secrets s where s.name = 'press_desk_anon_key' limit 1;
  exception when undefined_table or invalid_schema_name then
    raise notice 'press sweep (%): no vault here, nothing sent', p_kind;
    return null;
  end;
  if coalesce(v_url, '') = '' or coalesce(v_secret, '') = '' then
    raise notice 'press sweep (%): vault secret press_desk_url or press_sweep_secret missing, nothing sent', p_kind;
    return null;
  end if;
  if v_url !~ '^https?://' then
    raise notice 'press sweep (%): press_desk_url is not an http(s) URL, nothing sent', p_kind;
    return null;
  end if;
  v_headers := jsonb_build_object('Content-Type', 'application/json', 'x-press-sweep-secret', v_secret);
  if coalesce(v_key, '') <> '' then
    v_headers := v_headers || jsonb_build_object('Authorization', 'Bearer ' || v_key);
  end if;
  return net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'run-all', 'kind', p_kind),
    headers := v_headers,
    -- The sweep's lease is 5 minutes; wait that long for its answer.
    timeout_milliseconds := 300000
  );
end $$;

/* The two jobs, by name: unschedule what is there, schedule again. */
create or replace function press_private.press_schedule_sweep()
returns void
language plpgsql
set search_path = ''
as $$
declare
  j record;
begin
  for j in
    select * from (values
      ('press-desk-feeds', '7 * * * *', 'select press_private.press_sweep(''feeds'')'),
      ('press-desk-daily', '12 10 * * *', 'select press_private.press_sweep(''daily'')')
    ) as t(name, schedule, command)
  loop
    if exists (select 1 from cron.job where jobname = j.name) then
      perform cron.unschedule(j.name);
    end if;
    perform cron.schedule(j.name, j.schedule, j.command);
  end loop;
end $$;

revoke all on function press_private.press_sweep(text), press_private.press_schedule_sweep()
  from public, anon, authenticated, service_role;

-- Enable the extensions where this Postgres offers them (Supabase does);
-- a server that lists one but cannot load it (pg_cron outside
-- shared_preload_libraries) leaves it off with a NOTICE.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron')
     and not exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      create extension pg_cron;
    exception when others then
      raise notice 'press sweep: pg_cron available but not loadable (%)', sqlerrm;
    end;
  end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_net')
     and not exists (select 1 from pg_extension where extname = 'pg_net') then
    begin
      create extension pg_net with schema extensions;
    exception when others then
      raise notice 'press sweep: pg_net available but not loadable (%)', sqlerrm;
    end;
  end if;

  if exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (select 1 from pg_extension where extname = 'pg_net') then
    perform press_private.press_schedule_sweep();
    raise notice 'press sweep: scheduled press-desk-feeds (7 * * * *) and press-desk-daily (12 10 * * *)';
  else
    raise notice 'press sweep: pg_cron or pg_net is not installed, nothing scheduled';
  end if;
end $$;
