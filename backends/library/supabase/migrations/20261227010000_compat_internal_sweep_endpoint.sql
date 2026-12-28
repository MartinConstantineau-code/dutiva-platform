-- Compatibility cutover: the original sweep admission correctly requires HTTPS
-- for a hosted endpoint. Inside the self-hosted compatibility runtime the
-- database reaches the edge gateway over its private Docker network as
-- http://api-gw:8000, so the public-HTTPS rule would make the restored
-- scheduler a permanent no-op. This migration does not broaden hosted/custom
-- endpoint admission: plaintext HTTP is accepted only for that exact internal
-- gateway URL and only when the database explicitly carries the compatibility
-- setting installed by the runtime. A missing secret, malformed endpoint or
-- ordinary custom HTTP endpoint remains a no-op.

create or replace function shelf_private.shelf_run_sweep()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
  v_internal_http boolean;
begin
  select decrypted_secret into v_url
    from vault.decrypted_secrets
   where name = 'library-sweep-url'
   limit 1;
  select decrypted_secret into v_secret
    from vault.decrypted_secrets
   where name = 'library-sweep-secret'
   limit 1;

  v_internal_http := coalesce(current_setting('app.settings.allow_internal_edge_http', true), '') in ('on', 'true', '1');

  if v_url is null or v_secret is null
     or not (
       v_url ~ '^https://[A-Za-z0-9.-]+(?::[0-9]+)?/functions/v1/library-sweep$'
       or (v_internal_http and v_url = 'http://api-gw:8000/functions/v1/library-sweep')
     )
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
