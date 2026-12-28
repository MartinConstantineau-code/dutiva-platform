-- Portable market-sweep endpoint admission on the disposable stock-PostgreSQL
-- harness. The harness's net shim records requests instead of opening network
-- connections. On a real Supabase/PostgreSQL image this test deliberately
-- skips rather than replacing pg_net or emitting network traffic.
create or replace function pg_temp.eq(got anyelement, want anyelement, what text) returns void language plpgsql as $$
begin
  if got is distinct from want then raise exception 'FAIL %: got %, want %', what, got, want; end if;
  raise notice 'ok %', what;
end $$;

do $$
declare
  v_result bigint;
  v_count bigint;
  v_row public.compat_net_http_requests%rowtype;
begin
  if to_regclass('public.compat_net_http_requests') is null then
    raise notice 'invest portable sweep admission skipped: disposable net shim is absent';
    return;
  end if;

  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in ('invest_sweep_url', 'invest_sweep_secret');
  perform set_config('app.settings.edge_function_base', '', false);
  perform set_config('app.settings.allow_internal_edge_http', '', false);

  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'sweep without vault secret sends nothing');

  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('invest_sweep_secret', 'test-sweep-secret');
  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'sweep without endpoint sends nothing');

  perform set_config('app.settings.edge_function_base', 'http://api-gw:8000/functions/v1', false);
  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'plaintext internal endpoint requires explicit compatibility setting');

  perform set_config('app.settings.allow_internal_edge_http', 'on', false);
  select invest_private.invest_sweep() into v_result;
  if v_result is null then
    raise exception 'FAIL configured internal sweep did not produce a recorded request';
  end if;
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'exactly one internal sweep request was recorded');
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'http://api-gw:8000/functions/v1/invest-bot', 'database setting derives the invest-bot endpoint');
  perform pg_temp.eq(v_row.body ->> 'action', 'run-all', 'sweep body dispatches run-all');
  perform pg_temp.eq(v_row.headers ->> 'x-invest-sweep', 'test-sweep-secret', 'sweep secret is the dispatch header');
  perform pg_temp.eq(v_row.timeout_milliseconds, 30000, 'sweep transport timeout is bounded');

  insert into vault.decrypted_secrets(name, decrypted_secret) values
    ('invest_sweep_url', 'http://api-gw:8000/functions/v1/invest-bot')
  on conflict (name) do nothing;
  perform set_config('app.settings.allow_internal_edge_http', 'off', false);
  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'explicit internal plaintext endpoint is refused without the setting');
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'refused plaintext endpoint records no request');

  update vault.decrypted_secrets
     set decrypted_secret = 'http://169.254.169.254/functions/v1/invest-bot'
   where name = 'invest_sweep_url';
  perform set_config('app.settings.allow_internal_edge_http', 'on', false);
  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'arbitrary plaintext HTTP endpoint is refused even with the internal setting');
  select count(*) into v_count from public.compat_net_http_requests;
  perform pg_temp.eq(v_count, 1::bigint, 'arbitrary plaintext endpoint records no request');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://compat.example/functions/v1/invest-bot'
   where name = 'invest_sweep_url';
  perform set_config('app.settings.allow_internal_edge_http', 'off', false);
  select invest_private.invest_sweep() into v_result;
  if v_result is null then
    raise exception 'FAIL HTTPS custom sweep endpoint did not produce a recorded request';
  end if;
  select * into v_row from public.compat_net_http_requests order by id desc limit 1;
  perform pg_temp.eq(v_row.url, 'https://compat.example/functions/v1/invest-bot', 'explicit HTTPS vault endpoint wins over the database setting');

  update vault.decrypted_secrets
     set decrypted_secret = 'https://compat.example/functions/v1/invest-bot?probe=1'
   where name = 'invest_sweep_url';
  select invest_private.invest_sweep() into v_result;
  perform pg_temp.eq(v_result, null::bigint, 'endpoint with a query string is refused');

  delete from public.compat_net_http_requests;
  delete from vault.decrypted_secrets where name in ('invest_sweep_url', 'invest_sweep_secret');
  perform set_config('app.settings.edge_function_base', '', false);
  perform set_config('app.settings.allow_internal_edge_http', '', false);
end $$;

select 'INVEST PORTABLE SWEEP PASSED' as result;
