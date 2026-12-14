-- 0014_helm_attachment_path_guard.sql — Helm chat attachment rows can no
-- longer name arbitrary storage objects.
--
-- The current chat path sends checked attachment bytes with the turn and does
-- not persist them. This table is therefore a legacy/service-written surface,
-- not a member-write API. Direct inserts were able to point `storage_path` at
-- another tenant's object; account erasure would then faithfully delete that
-- exact key. Members keep read access to legacy rows, but only the server may
-- write them, and every future row must use the deterministic
-- organization/member/attachment path so an erasure receipt cannot cross a
-- tenancy boundary. Existing legacy rows are deliberately not rewritten or
-- deleted: account erasure already records their exact keys for cleanup.

begin;

create or replace function ops_private.ops_helm_attachment_path_guard()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if new.storage_path <> format('%s/%s/%s', new.organization_id, new.member_id, new.id) then
    raise exception 'helm_attachment_path_scope';
  end if;
  return new;
end;
$$;

revoke all on function ops_private.ops_helm_attachment_path_guard()
  from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_attachment_path_guard() to service_role;

drop trigger if exists helm_chat_attachments_path_guard on public.helm_chat_attachments;
create trigger helm_chat_attachments_path_guard
  before insert or update of id, organization_id, member_id, storage_path
  on public.helm_chat_attachments
  for each row execute function ops_private.ops_helm_attachment_path_guard();

revoke insert, delete on public.helm_chat_attachments from authenticated;
drop policy if exists "A member keeps their attachments" on public.helm_chat_attachments;
create policy "A member reads their attachments" on public.helm_chat_attachments
  for select to authenticated using (member_id = public.ops_member_id(organization_id));

comment on table public.helm_chat_attachments is
  'Legacy/server-written Helm attachment metadata. Members may read their rows but cannot write them; future storage paths are scoped to organization/member/attachment so account-erasure cleanup cannot name another tenant''s object.';

commit;
