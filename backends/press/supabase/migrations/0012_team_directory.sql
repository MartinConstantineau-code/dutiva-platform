/* 0012_team_directory — the team's own directory, without exposing auth
   users through PostgREST.

   Members may already see every membership row, but not the sign-in address
   behind another member's user id. This narrow RPC returns the organization
   team — and only for a caller who belongs to it — so team management is
   self-serve without broadening `auth.users`. Invitation writes also refuse
   an address already on the team: the client checks first, but only the
   database can close the race. */

create or replace function press_private.press_team(p_org uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', a.user_id,
           'email', lower(coalesce(u.email, '')),
           'role', a.role,
           'joined_at', a.granted_at)
         order by case a.role when 'owner' then 0 when 'admin' then 1 else 2 end,
                  lower(coalesce(u.email, ''))),
         '[]'::jsonb)
    from public.press_access a
    join auth.users u on u.id = a.user_id
   where a.org_id = p_org and public.is_press_member(p_org);
$$;

create or replace function public.press_team(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return press_private.press_team(p_org);
end;
$$;

revoke all on function press_private.press_team(uuid) from public, anon, authenticated, service_role;
grant execute on function press_private.press_team(uuid) to authenticated, service_role;
revoke all on function public.press_team(uuid) from public, anon;
grant execute on function public.press_team(uuid) to authenticated, service_role;

create or replace function press_private.press_invitation_not_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1
      from auth.users u
      join public.press_access a on a.user_id = u.id
     where a.org_id = new.org_id
       and lower(coalesce(u.email, '')) = lower(btrim(new.email))
  ) then
    raise exception 'already_member' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function press_private.press_invitation_not_member()
  from public, anon, authenticated, service_role;

drop trigger if exists press_invitation_not_member on public.press_invitations;
create trigger press_invitation_not_member
  before insert or update on public.press_invitations
  for each row execute function press_private.press_invitation_not_member();
