-- Portable notification/moderation endpoint admission on the disposable
-- stock-PostgreSQL harness. The harness's net shim records requests instead of
-- opening network connections. On a real Supabase image this test deliberately
-- skips rather than replacing pg_net or emitting network traffic.
create or replace function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;

do $$
declare
  v_count bigint;
  v_row public.compat_net_http_requests%rowtype;
begin
  if to_regclass('public.compat_net_http_requests') is null then
    raise notice 'wellness portable endpoint admission skipped: disposable net shim is absent';
    return;
  end if;

  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in (
    'portal_notify_key', 'portal_notify_url', 'portal_notify_bearer',
    'community_moderate_key', 'community_moderate_url', 'community_moderate_bearer'
  );
  perform set_config('app.settings.edge_function_base', '', false);
  perform set_config('app.settings.allow_internal_edge_http', '', false);

  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 0::bigint, 'portal notify without its shared cron key sends nothing');

  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('portal_notify_key', 'test-notify-key');
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'portal notify legacy hosted fallback remains configured');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'https://oxvlggxlovwcdrzfgmcm.supabase.co/functions/v1/portal-notify', 'legacy notify fallback uses the hosted HTTPS endpoint');
  perform pg_temp.eq(v_row.headers ->> 'x-notify-key', 'test-notify-key', 'notify shared cron key is the dispatch header');
  perform pg_temp.eq(v_row.headers ->> 'Authorization', 'Bearer sb_publishable_QKsu3lAn0COaR8RPwr5rXw_OWm02K__', 'legacy notify fallback keeps the publishable bearer');

  delete from public.compat_net_http_requests;
  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('portal_notify_bearer', 'test-runtime-anon-key');
  perform set_config('app.settings.edge_function_base', 'http://api-gw:8000/functions/v1', false);
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 0::bigint, 'plaintext internal notify endpoint requires the explicit compatibility setting');

  perform set_config('app.settings.allow_internal_edge_http', 'on', false);
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'configured internal notify endpoint sends one recorded request');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'http://api-gw:8000/functions/v1/portal-notify', 'database setting derives the internal notify endpoint');
  perform pg_temp.eq(v_row.headers ->> 'Authorization', 'Bearer test-runtime-anon-key', 'configured notify endpoint requires its runtime bearer');
  perform pg_temp.eq(v_row.timeout_milliseconds, 15000, 'notify transport timeout is bounded');

  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('portal_notify_url', 'http://169.254.169.254/functions/v1/portal-notify');
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'arbitrary plaintext notify endpoint is refused even with the internal setting');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://compat.example/functions/v1/portal-notify'
   where name = 'portal_notify_url';
  perform set_config('app.settings.allow_internal_edge_http', 'off', false);
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 2::bigint, 'explicit HTTPS notify endpoint is admitted without the internal setting');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'https://compat.example/functions/v1/portal-notify', 'explicit HTTPS notify vault endpoint wins over the database setting');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://compat.example/functions/v1/portal-notify?probe=1'
   where name = 'portal_notify_url';
  perform public.trigger_portal_notify();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 2::bigint, 'notify endpoint with a query string is refused');

  delete from public.compat_net_http_requests;
  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('community_moderate_key', 'test-community-key'),
    ('community_moderate_bearer', 'test-runtime-anon-key');
  perform set_config('app.settings.edge_function_base', 'http://api-gw:8000/functions/v1/', false);
  perform set_config('app.settings.allow_internal_edge_http', 'on', false);
  perform public.trigger_community_moderate();
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'configured internal moderation endpoint sends one recorded request');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'http://api-gw:8000/functions/v1/community-moderate', 'database setting trailing slash still derives the moderation endpoint');
  perform pg_temp.eq(v_row.headers ->> 'x-community-key', 'test-community-key', 'moderation shared cron key is the dispatch header');
  perform pg_temp.eq(v_row.headers ->> 'Authorization', 'Bearer test-runtime-anon-key', 'configured moderation endpoint requires its runtime bearer');
  perform pg_temp.eq(v_row.timeout_milliseconds, 20000, 'moderation transport timeout is bounded');

  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in (
    'portal_notify_key', 'portal_notify_url', 'portal_notify_bearer',
    'community_moderate_key', 'community_moderate_url', 'community_moderate_bearer'
  );
  perform set_config('app.settings.edge_function_base', '', false);
  perform set_config('app.settings.allow_internal_edge_http', '', false);
end $$;

select 'WELLNESS PORTABLE CRON ENDPOINTS PASSED' as result;
