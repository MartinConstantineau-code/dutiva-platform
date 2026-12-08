/* 0008_advisor_function_boundary — move intentional privileged logic out of the
   exposed API schema and leave narrow security-invoker entry points behind.

   These functions already authenticate the caller and enforce their object-level
   rules in code; the advisor cannot infer that. PostgreSQL still compiles existing
   policy references by function OID, so policy helpers continue to reach the moved
   private implementation. The public wrappers preserve the intentional RPC API
   while the privileged bodies are no longer directly exposed through PostgREST. */

begin;

alter function public.is_sentinel_admin(p_org uuid) set schema sentinel_private;

create or replace function public.is_sentinel_admin(p_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.is_sentinel_admin(p_org);

end;
$$;

revoke all on function sentinel_private.is_sentinel_admin(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.is_sentinel_admin(p_org uuid) to authenticated, service_role;

revoke all on function public.is_sentinel_admin(p_org uuid) from public;

revoke all on function public.is_sentinel_admin(p_org uuid) from anon;

grant execute on function public.is_sentinel_admin(p_org uuid) to authenticated, service_role;

alter function public.is_sentinel_member(p_org uuid) set schema sentinel_private;

create or replace function public.is_sentinel_member(p_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.is_sentinel_member(p_org);

end;
$$;

revoke all on function sentinel_private.is_sentinel_member(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.is_sentinel_member(p_org uuid) to authenticated, service_role;

revoke all on function public.is_sentinel_member(p_org uuid) from public;

revoke all on function public.is_sentinel_member(p_org uuid) from anon;

grant execute on function public.is_sentinel_member(p_org uuid) to authenticated, service_role;

alter function public.sentinel_cancel_deletion(p_org uuid) set schema sentinel_private;

create or replace function public.sentinel_cancel_deletion(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_cancel_deletion(p_org);

end;
$$;

revoke all on function sentinel_private.sentinel_cancel_deletion(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_cancel_deletion(p_org uuid) to authenticated, service_role;

revoke all on function public.sentinel_cancel_deletion(p_org uuid) from public;

revoke all on function public.sentinel_cancel_deletion(p_org uuid) from anon;

grant execute on function public.sentinel_cancel_deletion(p_org uuid) to authenticated, service_role;

alter function public.sentinel_claim_invitations() set schema sentinel_private;

create or replace function public.sentinel_claim_invitations()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_claim_invitations();

end;
$$;

revoke all on function sentinel_private.sentinel_claim_invitations() from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_claim_invitations() to authenticated, service_role;

revoke all on function public.sentinel_claim_invitations() from public;

revoke all on function public.sentinel_claim_invitations() from anon;

grant execute on function public.sentinel_claim_invitations() to authenticated, service_role;

alter function public.sentinel_create_org(p_name text) set schema sentinel_private;

create or replace function public.sentinel_create_org(p_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_create_org(p_name);

end;
$$;

revoke all on function sentinel_private.sentinel_create_org(p_name text) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_create_org(p_name text) to authenticated, service_role;

revoke all on function public.sentinel_create_org(p_name text) from public;

revoke all on function public.sentinel_create_org(p_name text) from anon;

grant execute on function public.sentinel_create_org(p_name text) to authenticated, service_role;

alter function public.sentinel_in_any_org() set schema sentinel_private;

create or replace function public.sentinel_in_any_org()
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_in_any_org();

end;
$$;

revoke all on function sentinel_private.sentinel_in_any_org() from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_in_any_org() to authenticated, service_role;

revoke all on function public.sentinel_in_any_org() from public;

revoke all on function public.sentinel_in_any_org() from anon;

grant execute on function public.sentinel_in_any_org() to authenticated, service_role;

alter function public.sentinel_leave_org(p_org uuid) set schema sentinel_private;

create or replace function public.sentinel_leave_org(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_leave_org(p_org);

end;
$$;

revoke all on function sentinel_private.sentinel_leave_org(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_leave_org(p_org uuid) to authenticated, service_role;

revoke all on function public.sentinel_leave_org(p_org uuid) from public;

revoke all on function public.sentinel_leave_org(p_org uuid) from anon;

grant execute on function public.sentinel_leave_org(p_org uuid) to authenticated, service_role;

alter function public.sentinel_memberships() set schema sentinel_private;

create or replace function public.sentinel_memberships()
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_memberships();

end;
$$;

revoke all on function sentinel_private.sentinel_memberships() from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_memberships() to authenticated, service_role;

revoke all on function public.sentinel_memberships() from public;

revoke all on function public.sentinel_memberships() from anon;

grant execute on function public.sentinel_memberships() to authenticated, service_role;

alter function public.sentinel_remove_member(p_org uuid, p_user uuid) set schema sentinel_private;

create or replace function public.sentinel_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_remove_member(p_org, p_user);

end;
$$;

revoke all on function sentinel_private.sentinel_remove_member(p_org uuid, p_user uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

revoke all on function public.sentinel_remove_member(p_org uuid, p_user uuid) from public;

revoke all on function public.sentinel_remove_member(p_org uuid, p_user uuid) from anon;

grant execute on function public.sentinel_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

alter function public.sentinel_request_deletion(p_org uuid, p_typed_name text) set schema sentinel_private;

create or replace function public.sentinel_request_deletion(p_org uuid, p_typed_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_request_deletion(p_org, p_typed_name);

end;
$$;

revoke all on function sentinel_private.sentinel_request_deletion(p_org uuid, p_typed_name text) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_request_deletion(p_org uuid, p_typed_name text) to authenticated, service_role;

revoke all on function public.sentinel_request_deletion(p_org uuid, p_typed_name text) from public;

revoke all on function public.sentinel_request_deletion(p_org uuid, p_typed_name text) from anon;

grant execute on function public.sentinel_request_deletion(p_org uuid, p_typed_name text) to authenticated, service_role;

alter function public.sentinel_role(p_org uuid) set schema sentinel_private;

create or replace function public.sentinel_role(p_org uuid)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_role(p_org);

end;
$$;

revoke all on function sentinel_private.sentinel_role(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_role(p_org uuid) to authenticated, service_role;

revoke all on function public.sentinel_role(p_org uuid) from public;

revoke all on function public.sentinel_role(p_org uuid) from anon;

grant execute on function public.sentinel_role(p_org uuid) to authenticated, service_role;

alter function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text) set schema sentinel_private;

create or replace function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_set_role(p_org, p_user, p_role);

end;
$$;

revoke all on function sentinel_private.sentinel_set_role(p_org uuid, p_user uuid, p_role text) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_set_role(p_org uuid, p_user uuid, p_role text) to authenticated, service_role;

revoke all on function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text) from public;

revoke all on function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text) from anon;

grant execute on function public.sentinel_set_role(p_org uuid, p_user uuid, p_role text) to authenticated, service_role;

alter function public.sentinel_start_verification(p_asset uuid, p_method text) set schema sentinel_private;

create or replace function public.sentinel_start_verification(p_asset uuid, p_method text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_start_verification(p_asset, p_method);

end;
$$;

revoke all on function sentinel_private.sentinel_start_verification(p_asset uuid, p_method text) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_start_verification(p_asset uuid, p_method text) to authenticated, service_role;

revoke all on function public.sentinel_start_verification(p_asset uuid, p_method text) from public;

revoke all on function public.sentinel_start_verification(p_asset uuid, p_method text) from anon;

grant execute on function public.sentinel_start_verification(p_asset uuid, p_method text) to authenticated, service_role;

alter function public.sentinel_team(p_org uuid) set schema sentinel_private;

create or replace function public.sentinel_team(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return sentinel_private.sentinel_team(p_org);

end;
$$;

revoke all on function sentinel_private.sentinel_team(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function sentinel_private.sentinel_team(p_org uuid) to authenticated, service_role;

revoke all on function public.sentinel_team(p_org uuid) from public;

revoke all on function public.sentinel_team(p_org uuid) from anon;

grant execute on function public.sentinel_team(p_org uuid) to authenticated, service_role;

grant usage on schema sentinel_private to authenticated, service_role;

commit;
