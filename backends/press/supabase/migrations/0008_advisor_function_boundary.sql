/* 0008_advisor_function_boundary — move intentional privileged logic out of the
   exposed API schema and leave narrow security-invoker entry points behind.

   These functions already authenticate the caller and enforce their object-level
   rules in code; the advisor cannot infer that. PostgreSQL still compiles existing
   policy references by function OID, so policy helpers continue to reach the moved
   private implementation. The public wrappers preserve the intentional RPC API
   while the privileged bodies are no longer directly exposed through PostgREST. */

begin;

alter function public.press_slug(text) set search_path = public;

alter function public.claim_press_invitations() set schema press_private;

create or replace function public.claim_press_invitations()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.claim_press_invitations();

end;
$$;

revoke all on function press_private.claim_press_invitations() from public, anon, authenticated, service_role;

grant execute on function press_private.claim_press_invitations() to authenticated, service_role;

revoke all on function public.claim_press_invitations() from public;

revoke all on function public.claim_press_invitations() from anon;

grant execute on function public.claim_press_invitations() to authenticated, service_role;

alter function public.is_press_admin(check_org uuid) set schema press_private;

create or replace function public.is_press_admin(check_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.is_press_admin(check_org);

end;
$$;

revoke all on function press_private.is_press_admin(check_org uuid) from public, anon, authenticated, service_role;

grant execute on function press_private.is_press_admin(check_org uuid) to authenticated, service_role;

revoke all on function public.is_press_admin(check_org uuid) from public;

revoke all on function public.is_press_admin(check_org uuid) from anon;

grant execute on function public.is_press_admin(check_org uuid) to authenticated, service_role;

alter function public.is_press_member(check_org uuid) set schema press_private;

create or replace function public.is_press_member(check_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.is_press_member(check_org);

end;
$$;

revoke all on function press_private.is_press_member(check_org uuid) from public, anon, authenticated, service_role;

grant execute on function press_private.is_press_member(check_org uuid) to authenticated, service_role;

revoke all on function public.is_press_member(check_org uuid) from public;

revoke all on function public.is_press_member(check_org uuid) from anon;

grant execute on function public.is_press_member(check_org uuid) to authenticated, service_role;

alter function public.press_create_org(p_name text) set schema press_private;

create or replace function public.press_create_org(p_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_create_org(p_name);

end;
$$;

revoke all on function press_private.press_create_org(p_name text) from public, anon, authenticated, service_role;

grant execute on function press_private.press_create_org(p_name text) to authenticated, service_role;

revoke all on function public.press_create_org(p_name text) from public;

revoke all on function public.press_create_org(p_name text) from anon;

grant execute on function public.press_create_org(p_name text) to authenticated, service_role;

alter function public.press_leave_org(p_org uuid) set schema press_private;

create or replace function public.press_leave_org(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_leave_org(p_org);

end;
$$;

revoke all on function press_private.press_leave_org(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function press_private.press_leave_org(p_org uuid) to authenticated, service_role;

revoke all on function public.press_leave_org(p_org uuid) from public;

revoke all on function public.press_leave_org(p_org uuid) from anon;

grant execute on function public.press_leave_org(p_org uuid) to authenticated, service_role;

alter function public.press_newsroom(p_org text) set schema press_private;

create or replace function public.press_newsroom(p_org text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_newsroom(p_org);

end;
$$;

revoke all on function press_private.press_newsroom(p_org text) from public, anon, authenticated, service_role;

grant execute on function press_private.press_newsroom(p_org text) to anon, authenticated, service_role;

revoke all on function public.press_newsroom(p_org text) from public;

grant execute on function public.press_newsroom(p_org text) to anon, authenticated, service_role;

alter function public.press_newsroom_release(p_org text, p_slug text) set schema press_private;

create or replace function public.press_newsroom_release(p_org text, p_slug text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_newsroom_release(p_org, p_slug);

end;
$$;

revoke all on function press_private.press_newsroom_release(p_org text, p_slug text) from public, anon, authenticated, service_role;

grant execute on function press_private.press_newsroom_release(p_org text, p_slug text) to anon, authenticated, service_role;

revoke all on function public.press_newsroom_release(p_org text, p_slug text) from public;

grant execute on function public.press_newsroom_release(p_org text, p_slug text) to anon, authenticated, service_role;

alter function public.press_remove_member(p_org uuid, p_user uuid) set schema press_private;

create or replace function public.press_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_remove_member(p_org, p_user);

end;
$$;

revoke all on function press_private.press_remove_member(p_org uuid, p_user uuid) from public, anon, authenticated, service_role;

grant execute on function press_private.press_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

revoke all on function public.press_remove_member(p_org uuid, p_user uuid) from public;

revoke all on function public.press_remove_member(p_org uuid, p_user uuid) from anon;

grant execute on function public.press_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

alter function public.press_set_newsroom_email(p_org uuid, p_email text) set schema press_private;

create or replace function public.press_set_newsroom_email(p_org uuid, p_email text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_set_newsroom_email(p_org, p_email);

end;
$$;

revoke all on function press_private.press_set_newsroom_email(p_org uuid, p_email text) from public, anon, authenticated, service_role;

grant execute on function press_private.press_set_newsroom_email(p_org uuid, p_email text) to authenticated, service_role;

revoke all on function public.press_set_newsroom_email(p_org uuid, p_email text) from public;

revoke all on function public.press_set_newsroom_email(p_org uuid, p_email text) from anon;

grant execute on function public.press_set_newsroom_email(p_org uuid, p_email text) to authenticated, service_role;

alter function public.press_set_role(p_org uuid, p_user uuid, p_role text) set schema press_private;

create or replace function public.press_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return press_private.press_set_role(p_org, p_user, p_role);

end;
$$;

revoke all on function press_private.press_set_role(p_org uuid, p_user uuid, p_role text) from public, anon, authenticated, service_role;

grant execute on function press_private.press_set_role(p_org uuid, p_user uuid, p_role text) to authenticated, service_role;

revoke all on function public.press_set_role(p_org uuid, p_user uuid, p_role text) from public;

revoke all on function public.press_set_role(p_org uuid, p_user uuid, p_role text) from anon;

grant execute on function public.press_set_role(p_org uuid, p_user uuid, p_role text) to authenticated, service_role;

grant usage on schema press_private to anon, authenticated, service_role;

commit;
