-- memory_items — portal_memory_items (20261120000000), the vault the
-- native app syncs. Run against the local Supabase (supabase db start /
-- podman), never a live project:
--
--   psql $DB_URL -v ON_ERROR_STOP=1 -f supabase/tests/memory_items.test.sql
--
-- Same assertion style as mira_allowance.test.sql; one transaction that
-- rolls back.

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
insert into auth.users (id) values
  ('00000000-0000-4000-8000-0000000000b1'),
  ('00000000-0000-4000-8000-0000000000b2');

-- ── as member b1 ─────────────────────────────────────────────────────
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
set local request.jwt.claim.role = 'authenticated';

-- What the core sends for a typed memory: confirmed by writing it.
insert into public.portal_memory_items (id, kind, text, source, created_at)
values ('00000000-0000-4000-8000-00000000c001', 'fact', 'Walks help in the morning',
        'member_entered', now());
select pg_temp.ok(
  (select confirmed_at is not null and user_id = '00000000-0000-4000-8000-0000000000b1'
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c001'),
  'a typed memory lands confirmed, owned by the caller');

-- A resend (lost response) is a duplicate the server ignores.
insert into public.portal_memory_items (id, kind, text, source, created_at)
values ('00000000-0000-4000-8000-00000000c001', 'fact', 'Walks help in the morning',
        'member_entered', now())
on conflict (id) do nothing;
select pg_temp.ok(
  (select count(*) = 1 from public.portal_memory_items),
  'a resent create leaves one row');

select pg_temp.raises(
  $$insert into public.portal_memory_items (id, kind, text, source)
    values ('00000000-0000-4000-8000-00000000c002', 'fact', 'x', 'model_proposed')$$,
  'memory_draft_server_only',
  'a client cannot create a draft');

select pg_temp.raises(
  $$update public.portal_memory_items set assistant_consent_at = now()
     where id = '00000000-0000-4000-8000-00000000c001'$$,
  'permission denied',
  'consent never changes through a plain update');

select public.portal_memory_set_consent('00000000-0000-4000-8000-00000000c001', true);
select pg_temp.ok(
  (select assistant_consent_at is not null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000c001'),
  'consent goes through portal_memory_set_consent');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_memory_context),
  'a confirmed, consented memory is in Mira''s context');

select pg_temp.ok(
  (select count(*) = 1 from public.portal_memory_changes(page => 500)),
  'the pull returns the caller''s changes');

-- A confirmation retry must not undo a subsequent withdrawal.
select public.portal_memory_set_consent('00000000-0000-4000-8000-00000000c001', false);
select public.portal_memory_confirm('00000000-0000-4000-8000-00000000c001');
select pg_temp.ok(
  (select confirmed_at is not null and assistant_consent_at is null
    from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c001')
  and not exists (select 1 from public.portal_memory_context
    where id = '00000000-0000-4000-8000-00000000c001'),
  'replayed confirmation cannot restore consent');
select public.portal_memory_set_consent('00000000-0000-4000-8000-00000000c001', true);
select pg_temp.ok(
  exists (select 1 from public.portal_memory_context
    where id = '00000000-0000-4000-8000-00000000c001'),
  'explicit grant still works');
select public.portal_memory_revoke_all();
select public.portal_memory_confirm('00000000-0000-4000-8000-00000000c001');
select pg_temp.ok(
  not exists (select 1 from public.portal_memory_context
    where id = '00000000-0000-4000-8000-00000000c001'),
  'replay after revoke-all stays revoked');

-- A forget: an update that sets deleted_at; the content goes at once.
update public.portal_memory_items set deleted_at = now()
 where id = '00000000-0000-4000-8000-00000000c001';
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
   and (select count(*) = 0 from public.portal_memory_changes(page => 500)),
  'another member sees none of it');

-- The web app still writes the old table: the mirror carries it over.
insert into public.portal_mira_memories (id, kind, content, source)
values ('00000000-0000-4000-8000-00000000c003', 'note', 'Prefers short replies', 'member');
select pg_temp.ok(
  (select kind = 'fact' and source = 'member_entered' and confirmed_at is not null
          and assistant_consent_at is not null
     from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000c003'),
  'a memory the web app keeps is mirrored, confirmed and consented');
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
                      '00000000-0000-4000-8000-0000000000b2')),
  'erase_member takes the vault, tombstones included');

rollback;
do $$ begin raise notice 'memory_items: all assertions passed'; end $$;
