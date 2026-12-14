-- External AI route guard regression: a route edit may never make external
-- inference serve without holder consent, however the provider is labelled.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, match text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like 'FAIL%' then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;
set constraints all immediate;

select pg_temp.ok(
  (select count(*) = 0
     from public.ai_model_routes r
     join public.ai_model_providers p on p.id = r.provider_id
    where r.enabled
      and p.kind in ('cloud', 'bedrock')
      and (not r.requires_consent or r.route not in ('invest_ai', 'invest_ai_vision'))),
  'migration leaves no enabled unconsented or non-member-facing external route');

insert into public.ai_model_providers (id, kind, endpoint, model, enabled)
values ('guard_test_cloud', 'cloud', 'https://example.invalid', 'x', false);

select pg_temp.raises(
  $$insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
    values ('invest_ai', 90, 'guard_test_cloud', false)$$,
  'consent-gated', 'cloud cannot serve chat without consent');

insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
values ('invest_ai', 90, 'guard_test_cloud', true);
select pg_temp.ok(true, 'cloud may sit consent-gated on member-initiated chat');
delete from public.ai_model_routes where route = 'invest_ai' and rung = 90;

select pg_temp.raises(
  $$insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
    values ('invest_ai_ambient', 90, 'guard_test_cloud', true)$$,
  'member-facing', 'cloud is kept off ambient prose even when the row is marked consent-gated');

select pg_temp.raises(
  $$insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
    values ('future_system_route', 90, 'guard_test_cloud', true)$$,
  'member-facing', 'cloud is kept off an unknown future route');

-- A violating inactive row is inert rollout state, but enabling it is the
-- serving-path change and must fail.
insert into public.ai_model_routes (route, rung, provider_id, requires_consent, enabled)
values ('invest_ai_ambient', 91, 'guard_test_cloud', false, false);
select pg_temp.raises(
  $$update public.ai_model_routes set enabled = true
     where route = 'invest_ai_ambient' and rung = 91$$,
  'consent-gated', 'enabling an unconsented ambient cloud route is refused');

-- A provider-kind change cannot launder an existing first-party route into
-- external inference without the consent shape.
insert into public.ai_model_providers (id, kind, endpoint, model, enabled)
values ('guard_test_laundered', 'self_hosted', 'https://example.invalid', 'x', false);
insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
values ('invest_ai', 92, 'guard_test_laundered', false);
select pg_temp.raises(
  $$update public.ai_model_providers set kind = 'bedrock' where id = 'guard_test_laundered'$$,
  'consent-gated', 'changing a provider on an unconsented route to Bedrock is refused');

-- The first-party control remains available without external-inference consent.
insert into public.ai_model_providers (id, kind, endpoint, model, enabled)
values ('guard_test_self_hosted', 'self_hosted', 'https://example.invalid', 'x', false);
insert into public.ai_model_routes (route, rung, provider_id, requires_consent)
values ('invest_ai_ambient', 93, 'guard_test_self_hosted', false);
select pg_temp.ok(true, 'first-party self-hosted ambient inference remains available without external consent');

rollback;
