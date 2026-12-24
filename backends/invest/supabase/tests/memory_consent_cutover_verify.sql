-- Verifies the consent-v2 migration against rows that existed before it:
-- positive legacy consent is preserved, every old row receives a usable
-- monotonic sequence, and the new versioned protocol starts from revision 0.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

set local role authenticated;
set local request.jwt.claims = '{"role":"authenticated","sub":"55555555-5554-4555-8555-555555555554"}';

select pg_temp.ok(
  (select count(*) = 2
     and count(distinct change_seq) = 2
     and min(consent_revision) = 0
     and max(consent_revision) = 0
     and count(*) filter (where assistant_consent_at is not null) = 2
     and count(*) filter (where confirmed_at is not null) = 2
   from public.invest_memory_items
   where user_id = '55555555-5554-4555-8555-555555555554'
     and id in ('33333333-0000-4000-8000-000000000001',
                '33333333-0000-4000-8000-000000000002')),
  'pre-v2 rows keep confirmed positive consent and gain unique sequences');

select pg_temp.ok(
  (select count(*) = 2 from public.invest_memory_context
    where user_id = '55555555-5554-4555-8555-555555555554'
      and id in ('33333333-0000-4000-8000-000000000001',
                 '33333333-0000-4000-8000-000000000002')),
  'pre-v2 consented rows remain retrieval-eligible at cutover');

do $$
declare
  s jsonb;
  r jsonb;
  e bigint;
  rev bigint;
begin
  s := public.invest_memory_v2_state('33333333-0000-4000-8000-000000000001');
  e := (s->>'epoch')::bigint;
  rev := (s#>>'{state,revision}')::bigint;
  if rev <> 0 or (s#>>'{state,consent}')::boolean is not true then
    raise exception 'FAIL: pre-v2 state snapshot was %', s;
  end if;

  r := public.invest_memory_v2_apply(
    'bbbbbbbb-0000-4000-8000-000000000021', 'grant',
    '33333333-0000-4000-8000-000000000001', e, 99, null);
  if r->>'result' <> 'stale' then
    raise exception 'FAIL: wrong pre-v2 revision was not stale: %', r;
  end if;

  r := public.invest_memory_v2_apply(
    'bbbbbbbb-0000-4000-8000-000000000022', 'grant',
    '33333333-0000-4000-8000-000000000001', e, rev, null);
  if r->>'result' <> 'ok' then
    raise exception 'FAIL: observed pre-v2 revision was not accepted: %', r;
  end if;
end $$;

select pg_temp.ok(
  (select consent_revision = 1 and assistant_consent_at is not null
   from public.invest_memory_items
    where id = '33333333-0000-4000-8000-000000000001'),
  'a versioned operation can continue from the migrated revision');

insert into public.invest_memories (id, user_id, kind, source, text) values
  ('33333333-0000-4000-8000-000000000003', '55555555-5554-4555-8555-555555555554',
   'fact', 'manual', 'Written through the old web mirror after cutover');
select pg_temp.ok(
  (select confirmed_at is not null and assistant_consent_at is null
   from public.invest_memory_items
    where id = '33333333-0000-4000-8000-000000000003'),
  'the legacy mirror no longer manufactures positive consent after cutover');

rollback;
do $$ begin raise notice 'memory consent cutover: all assertions passed'; end $$;
