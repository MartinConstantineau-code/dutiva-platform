-- Portable cron endpoints: the first community/notification migrations carried
-- the hosted project URL because hosted Supabase was the only runtime. That
-- makes a restored database call the wrong project after a self-hosted cutover.
-- These replacement trigger bodies keep the hosted pair as the legacy fallback,
-- while allowing two deployment-local overrides:
--
--   vault secrets portal_notify_url / portal_notify_bearer
--   vault secrets community_moderate_url / community_moderate_bearer
--
-- or one database setting used by the compatibility runtime:
--
--   alter database postgres set app.settings.edge_function_base =
--     'http://api-gw:8000/functions/v1';
--
-- A full URL secret wins over the database setting. A custom endpoint requires
-- its matching bearer secret; falling back to the old publishable key there
-- would only produce a misleading 401. Without either override the legacy
-- hosted endpoint/key pair is preserved exactly. A missing shared cron key or
-- malformed endpoint remains a warning and a no-op, never a credential-bearing
-- request to an accidental URL. Custom endpoints are HTTPS-only; plaintext HTTP
-- is admitted only for the compatibility runtime's exact private in-compose
-- gateway when its explicit database setting is present.

create or replace function public.trigger_portal_notify() returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_key text;
  v_url text;
  v_bearer text;
  v_base text;
  v_internal_http boolean;
begin
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'portal_notify_key';

  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[portal-notify] vault secret "portal_notify_key" is not set; skipping run';
    return;
  end if;

  select decrypted_secret into v_url
    from vault.decrypted_secrets
   where name = 'portal_notify_url';
  select decrypted_secret into v_bearer
    from vault.decrypted_secrets
   where name = 'portal_notify_bearer';

  if v_url is null or length(btrim(v_url)) = 0 then
    v_base := nullif(btrim(coalesce(current_setting('app.settings.edge_function_base', true), '')), '');
    if v_base is not null then
      v_url := rtrim(v_base, '/') || '/portal-notify';
    end if;
  end if;

  if v_url is null or length(btrim(v_url)) = 0 then
    v_url := 'https://oxvlggxlovwcdrzfgmcm.supabase.co/functions/v1/portal-notify';
    v_bearer := 'sb_publishable_QKsu3lAn0COaR8RPwr5rXw_OWm02K__';
  elsif v_bearer is null or length(btrim(v_bearer)) = 0 then
    raise warning '[portal-notify] portal_notify_bearer is not set for the configured endpoint; skipping run';
    return;
  end if;

  v_internal_http := coalesce(current_setting('app.settings.allow_internal_edge_http', true), '') in ('on', 'true', '1');
  if v_url ~ '[[:space:]]'
     or not (
       v_url ~ '^https://[A-Za-z0-9.-]+(?::[0-9]+)?/[^?#]+$'
       or (v_internal_http and v_url = 'http://api-gw:8000/functions/v1/portal-notify')
     ) then
    raise warning '[portal-notify] configured endpoint is not an HTTPS path or the configured internal gateway; skipping run';
    return;
  end if;

  perform net.http_post(
    url     := v_url,
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || btrim(v_bearer),
      'x-notify-key', v_key
    ),
    body    := '{}'::jsonb,
    timeout_milliseconds := 15000
  );
end;
$$;

revoke all on function public.trigger_portal_notify() from public;
revoke all on function public.trigger_portal_notify() from anon, authenticated;
grant execute on function public.trigger_portal_notify() to service_role;

create or replace function public.trigger_community_moderate() returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_key text;
  v_url text;
  v_bearer text;
  v_base text;
  v_internal_http boolean;
begin
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'community_moderate_key';

  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[community-moderate] vault secret "community_moderate_key" is not set; skipping run';
    return;
  end if;

  select decrypted_secret into v_url
    from vault.decrypted_secrets
   where name = 'community_moderate_url';
  select decrypted_secret into v_bearer
    from vault.decrypted_secrets
   where name = 'community_moderate_bearer';

  if v_url is null or length(btrim(v_url)) = 0 then
    v_base := nullif(btrim(coalesce(current_setting('app.settings.edge_function_base', true), '')), '');
    if v_base is not null then
      v_url := rtrim(v_base, '/') || '/community-moderate';
    end if;
  end if;

  if v_url is null or length(btrim(v_url)) = 0 then
    v_url := 'https://oxvlggxlovwcdrzfgmcm.supabase.co/functions/v1/community-moderate';
    v_bearer := 'sb_publishable_QKsu3lAn0COaR8RPwr5rXw_OWm02K__';
  elsif v_bearer is null or length(btrim(v_bearer)) = 0 then
    raise warning '[community-moderate] community_moderate_bearer is not set for the configured endpoint; skipping run';
    return;
  end if;

  v_internal_http := coalesce(current_setting('app.settings.allow_internal_edge_http', true), '') in ('on', 'true', '1');
  if v_url ~ '[[:space:]]'
     or not (
       v_url ~ '^https://[A-Za-z0-9.-]+(?::[0-9]+)?/[^?#]+$'
       or (v_internal_http and v_url = 'http://api-gw:8000/functions/v1/community-moderate')
     ) then
    raise warning '[community-moderate] configured endpoint is not an HTTPS path or the configured internal gateway; skipping run';
    return;
  end if;

  perform net.http_post(
    url     := v_url,
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer ' || btrim(v_bearer),
      'x-community-key', v_key
    ),
    body    := '{}'::jsonb,
    timeout_milliseconds := 20000
  );
end;
$$;

revoke all on function public.trigger_community_moderate() from public;
revoke all on function public.trigger_community_moderate() from anon, authenticated;
grant execute on function public.trigger_community_moderate() to service_role;
