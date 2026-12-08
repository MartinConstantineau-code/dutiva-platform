/* A member leaves an organization (dutiva-platform ADR-0020, decision 9;
   self-serve). Until now only an admin could remove a membership; a member
   who wanted out had to ask one.

   leave_organization deletes the caller's own membership. The last active
   owner may not leave (someone must be able to run, pay for or delete the
   organization): they make another member an owner first, or delete it.
   Answers {} or {error}: not_a_member, last_owner.

   Rollback: drop function if exists public.leave_organization(uuid); */

create or replace function public.leave_organization(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me public.organization_members%rowtype;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  select * into v_me
    from public.organization_members
   where organization_id = p_organization_id and user_id = auth.uid()
   for update;
  if not found then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me.role = 'owner' and v_me.status = 'active' and not exists (
    select 1 from public.organization_members om
     where om.organization_id = p_organization_id
       and om.user_id <> auth.uid()
       and om.role = 'owner'
       and om.status = 'active'
       and (om.access_expires_at is null or om.access_expires_at > now())
  ) then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.organization_members where id = v_me.id;
  return '{}'::jsonb;
end;
$$;

revoke all on function public.leave_organization(uuid) from public, anon;
grant execute on function public.leave_organization(uuid) to authenticated;
