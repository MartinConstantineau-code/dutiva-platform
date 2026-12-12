-- memory_items — portal_memory_items and the versioned consent protocol.
-- Run against a disposable local Postgres, never a live project.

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
  if sqlerrm like ('FAIL%') then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

-- ── fixtures ─────────────────────────────────────────────────────────
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000b1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000b2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

-- ── as member b1 ─────────────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
set local request.jwt.claim.role = 'authenticated';

-- Direct insertion is retired: creation is the versioned RPC.
select pg_temp.raises(
  $$insert into public.portal_memory_items (id, kind, text, source)
    values ('00000000-0000-4000-8000-00000000c000', 'fact', 'x', 'member_entered')$$,
  'permission denied',
  'direct memory table insertion is retired');

-- Versioned creation derives owner, product, scope and authorization
-- timestamps server-side.
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000101',
     '00000000-0000-4000-8000-00000000c001', 0, true,
     '{"kind":"fact","text":"Walks help in the morning","source":"member_entered","provenance":[]}'::jsonb
   ) ->> 'result') = 'ok',
  'versioned positive creation is accepted');
select pg_temp.ok(
  (select confirmed_at is not null and assistant_consent_at is not null
          and user_id = '00000000-0000-4000-8000-0000000000b1'
          and consent_revision = 0
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c001'),
  'a typed memory lands confirmed, consented and owned by the caller');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_memory_context),
  'a confirmed, consented memory is in Mira''s context');

-- Exact replay returns the historical receipt without another mutation;
-- changing the intent under the same operation id is a conflict.
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000101',
     '00000000-0000-4000-8000-00000000c001', 0, true,
     '{"kind":"fact","text":"Walks help in the morning","source":"member_entered","provenance":[]}'::jsonb
   ) ->> 'result') = 'ok',
  'exact creation replay returns the receipt');
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000101',
     '00000000-0000-4000-8000-00000000c001', 0, false,
     '{"kind":"fact","text":"Walks help in the morning","source":"member_entered","provenance":[]}'::jsonb
   ) ->> 'result') = 'key_conflict',
  'an altered creation operation identity is a key conflict');

-- Legacy positive paths fail closed; legacy withdrawal still reduces access.
select pg_temp.raises(
  $$select public.portal_memory_set_consent('00000000-0000-4000-8000-00000000c001', true)$$,
  'memory_consent_version_required',
  'legacy positive consent requires the versioned RPC');
select pg_temp.raises(
  $$select public.portal_memory_confirm('00000000-0000-4000-8000-00000000c001')$$,
  'memory_consent_version_required',
  'legacy confirmation requires the versioned RPC');

select public.portal_memory_set_consent('00000000-0000-4000-8000-00000000c001', false);
select pg_temp.ok(
  (select assistant_consent_at is null and consent_revision = 1
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c001'),
  'legacy withdrawal clears consent and advances the revision');

-- Replaying the exact create now must not resurrect consent, even though
-- its historical receipt remains ok.
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000101',
     '00000000-0000-4000-8000-00000000c001', 0, true,
     '{"kind":"fact","text":"Walks help in the morning","source":"member_entered","provenance":[]}'::jsonb
   ) ->> 'result') = 'ok'
   and (select assistant_consent_at is null from public.portal_memory_items
        where id = '00000000-0000-4000-8000-00000000c001'),
  'creation replay after withdrawal cannot restore access');

-- A new positive grant must carry the epoch and revision actually observed.
select pg_temp.ok(
  (with s as (select public.portal_memory_v2_state('00000000-0000-4000-8000-00000000c001') as state)
   select public.portal_memory_v2_apply(
     '00000000-0000-4000-8000-000000000102', 'grant',
     '00000000-0000-4000-8000-00000000c001',
     ((select state->>'epoch' from s))::bigint,
     ((select state#>>'{state,revision}' from s))::bigint,
     null) ->> 'result' from s) = 'ok',
  'versioned grant is accepted');
select pg_temp.ok(
  (select public.portal_memory_v2_apply(
     '00000000-0000-4000-8000-000000000103', 'grant',
     '00000000-0000-4000-8000-00000000c001', 0, 0, null) ->> 'result') = 'stale'
   and (select assistant_consent_at is not null from public.portal_memory_items
        where id = '00000000-0000-4000-8000-00000000c001'),
  'a stale positive grant is rejected without touching the current grant');

-- Withdraw again, then replay the exact grant: the receipt is historical,
-- not permission to mutate authorization a second time.
select pg_temp.ok(
  (select public.portal_memory_v2_apply(
     '00000000-0000-4000-8000-000000000104', 'withdraw',
     '00000000-0000-4000-8000-00000000c001', null, null, null) ->> 'result') = 'ok',
  'versioned withdrawal is accepted');
select pg_temp.ok(
  (select public.portal_memory_v2_apply(
     '00000000-0000-4000-8000-000000000102', 'grant',
     '00000000-0000-4000-8000-00000000c001', 0, 1, null) ->> 'result') = 'ok'
   and (select assistant_consent_at is null from public.portal_memory_items
        where id = '00000000-0000-4000-8000-00000000c001'),
  'grant replay after withdrawal cannot restore access');

-- Imported positive consent and model-proposed patterns are denied.
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000105',
     '00000000-0000-4000-8000-00000000c002', 0, true,
     '{"kind":"fact","text":"carried","source":"imported"}'::jsonb
   ) ->> 'result') = 'denied',
  'imported positive creation is denied');
select pg_temp.ok(
  (select public.portal_memory_v2_create(
     '00000000-0000-4000-8000-000000000106',
     '00000000-0000-4000-8000-00000000c004', 0, true,
     '{"kind":"pattern","text":"model pattern","source":"model_proposed"}'::jsonb
   ) ->> 'result') = 'denied',
  'a model-proposed pattern is denied');

-- The pull feeds return the caller's changes; v2 is sequence ordered.
select pg_temp.ok(
  (select count(*) >= 1 from public.portal_memory_changes(page => 500))
   and (select count(*) >= 1 from public.portal_memory_v2_changes(0, 500)),
  'both pull feeds return the caller''s changes');
select pg_temp.ok(
  not exists (
    select 1 from (
      select change_seq, lag(change_seq) over (order by change_seq) as prior
        from public.portal_memory_v2_changes(0, 500)
    ) q where prior is not null and change_seq <= prior),
  'the versioned pull is sequence ordered');

-- Versioned deletion is a tombstone; content goes at once and it is final.
select pg_temp.ok(
  (select public.portal_memory_v2_apply(
     '00000000-0000-4000-8000-000000000107', 'delete',
     '00000000-0000-4000-8000-00000000c001', null, null, null) ->> 'result') = 'ok',
  'versioned deletion is accepted');
select pg_temp.ok(
  (select text is null and kind is null and assistant_consent_at is null
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c001'),
  'a tombstone carries no content');
select pg_temp.raises(
  $$update public.portal_memory_items set text = 'back'
     where id = '00000000-0000-4000-8000-00000000c001'$$,
  'memory_deleted',
  'a tombstone is final');

-- ── as member b2: nothing of b1's ────────────────────────────────────
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.portal_memory_items)
   and (select count(*) = 0 from public.portal_memory_changes(page => 500))
   and (select count(*) = 0 from public.portal_memory_v2_changes(0, 500)),
  'another member sees none of it');

-- The web app still writes the old table. The mirror confirms the row the
-- member kept, but no longer manufactures assistant consent.
insert into public.portal_mira_memories (id, kind, content, source)
values ('00000000-0000-4000-8000-00000000c003', 'note', 'Prefers short replies', 'member');
select pg_temp.ok(
  (select kind = 'fact' and source = 'member_entered' and confirmed_at is not null
          and assistant_consent_at is null
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c003'),
  'a memory the web app keeps is mirrored confirmed but not consented');
update public.portal_mira_memories set forgotten_at = now()
 where id = '00000000-0000-4000-8000-00000000c003';
select pg_temp.ok(
  (select deleted_at is not null and text is null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000c003'),
  '"forget this" on the web becomes a tombstone');

reset role;
reset request.jwt.claim.sub;
reset request.jwt.claim.role;

-- ── erasure ──────────────────────────────────────────────────────────
select public.erase_member('00000000-0000-4000-8000-0000000000b1');
select public.erase_member('00000000-0000-4000-8000-0000000000b2');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_memory_items
    where user_id in ('00000000-0000-4000-8000-0000000000b1',
                      '00000000-0000-4000-8000-0000000000b2'))
   and (select count(*) = 0 from public.portal_memory_consent_receipts
    where user_id in ('00000000-0000-4000-8000-0000000000b1',
                      '00000000-0000-4000-8000-0000000000b2'))
   and (select count(*) = 0 from public.portal_memory_consent_epoch
    where user_id in ('00000000-0000-4000-8000-0000000000b1',
                      '00000000-0000-4000-8000-0000000000b2')),
  'erase_member takes the vault, receipts and epoch');

rollback;
do $$ begin raise notice 'memory_items: all assertions passed'; end $$;
