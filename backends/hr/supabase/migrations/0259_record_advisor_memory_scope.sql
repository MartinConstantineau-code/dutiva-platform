-- 0259: record_advisor_memory writes only inside the caller's own scope.
--
-- The check used to pass when ANY one condition held: the caller is a
-- platform admin, OR target_user_id is the caller, OR the caller belongs to
-- target_organization_id. A signed-in user could therefore name themselves as
-- target_user_id and any other organization as target_organization_id, and
-- file a memory into that organization. Now every target the call names must
-- be the caller's own: the user must be the caller, the organization must be
-- one the caller belongs to, and at least one of the two must be given.
-- Platform admins keep their override. Signature, return type and grants
-- are unchanged.

create or replace function public.record_advisor_memory(
  target_organization_id uuid,
  target_user_id uuid,
  memory_kind text,
  memory_title text,
  memory_content text,
  memory_importance integer default 3
)
returns public.advisor_memories
language plpgsql
security definer
set search_path to 'public', 'auth'
as $function$
declare
  memory public.advisor_memories;
  caller uuid := (select auth.uid());
begin
  if caller is null then
    raise exception 'not authorized';
  end if;

  if not (
    public.is_admin(caller)
    or (
      (target_user_id is not null or target_organization_id is not null)
      and (target_user_id is null or target_user_id = caller)
      and (target_organization_id is null or public.is_org_member(target_organization_id, caller))
    )
  ) then
    raise exception 'not authorized';
  end if;

  insert into public.advisor_memories(organization_id, user_id, memory_type, title, content, importance)
  values (target_organization_id, target_user_id, memory_kind, memory_title, memory_content, least(greatest(memory_importance, 1), 5))
  returning * into memory;

  return memory;
end;
$function$;
