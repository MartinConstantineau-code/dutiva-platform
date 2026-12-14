-- 0017_chat_attachment_key_guard.sql — Press chat attachment rows can no
-- longer name arbitrary storage objects.
--
-- The current chat path sends checked attachment bytes with the turn and does
-- not persist them. This table is therefore a legacy/server-written surface,
-- not a member-write API. Direct inserts were able to point `storage_key` at
-- another tenant's object; account erasure would then faithfully delete that
-- exact key. Members keep read access to legacy rows, but only the server may
-- write them, and every future row must use the deterministic
-- organization/user/attachment key so an erasure receipt cannot cross a
-- tenancy boundary. Existing legacy rows are deliberately not rewritten or
-- deleted: account erasure already records their exact keys for cleanup.

begin;

create or replace function press_private.press_chat_attachment_key_guard()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if new.storage_key <> format('%s/%s/%s', new.org_id, new.user_id, new.id) then
    raise exception 'press_chat_attachment_key_scope';
  end if;
  return new;
end;
$$;

revoke all on function press_private.press_chat_attachment_key_guard()
  from public, anon, authenticated, service_role;
grant execute on function press_private.press_chat_attachment_key_guard() to service_role;

drop trigger if exists press_chat_attachments_key_guard on public.press_chat_attachments;
create trigger press_chat_attachments_key_guard
  before insert or update of id, org_id, user_id, storage_key
  on public.press_chat_attachments
  for each row execute function press_private.press_chat_attachment_key_guard();

revoke insert, update, delete on public.press_chat_attachments from authenticated;
drop policy if exists "A member keeps their own" on public.press_chat_attachments;
create policy "A member reads their attachments" on public.press_chat_attachments
  for select to authenticated using ((select auth.uid()) = user_id and public.is_press_member(org_id));

comment on table public.press_chat_attachments is
  'Legacy/server-written Press attachment metadata. Members may read their rows but cannot write them; future storage keys are scoped to organization/user/attachment so account-erasure cleanup cannot name another tenant''s object.';

commit;
