/* 0008_advisor_function_boundary — move intentional privileged logic out of the
   exposed API schema and leave narrow security-invoker entry points behind.

   These functions already authenticate the caller and enforce their object-level
   rules in code; the advisor cannot infer that. PostgreSQL still compiles existing
   policy references by function OID, so policy helpers continue to reach the moved
   private implementation. The public wrappers preserve the intentional RPC API
   while the privileged bodies are no longer directly exposed through PostgREST. */

begin;

alter function public.can_delete_module(p_org uuid, p_module text) set schema ops_private;

create or replace function public.can_delete_module(p_org uuid, p_module text)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.can_delete_module(p_org, p_module);

end;
$$;

revoke all on function ops_private.can_delete_module(p_org uuid, p_module text) from public, anon, authenticated, service_role;

grant execute on function ops_private.can_delete_module(p_org uuid, p_module text) to authenticated, service_role;

revoke all on function public.can_delete_module(p_org uuid, p_module text) from public;

revoke all on function public.can_delete_module(p_org uuid, p_module text) from anon;

grant execute on function public.can_delete_module(p_org uuid, p_module text) to authenticated, service_role;

alter function public.can_reach_module(p_org uuid, p_module text) set schema ops_private;

create or replace function public.can_reach_module(p_org uuid, p_module text)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.can_reach_module(p_org, p_module);

end;
$$;

revoke all on function ops_private.can_reach_module(p_org uuid, p_module text) from public, anon, authenticated, service_role;

grant execute on function ops_private.can_reach_module(p_org uuid, p_module text) to authenticated, service_role;

revoke all on function public.can_reach_module(p_org uuid, p_module text) from public;

revoke all on function public.can_reach_module(p_org uuid, p_module text) from anon;

grant execute on function public.can_reach_module(p_org uuid, p_module text) to authenticated, service_role;

alter function public.can_write_module(p_org uuid, p_module text) set schema ops_private;

create or replace function public.can_write_module(p_org uuid, p_module text)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.can_write_module(p_org, p_module);

end;
$$;

revoke all on function ops_private.can_write_module(p_org uuid, p_module text) from public, anon, authenticated, service_role;

grant execute on function ops_private.can_write_module(p_org uuid, p_module text) to authenticated, service_role;

revoke all on function public.can_write_module(p_org uuid, p_module text) from public;

revoke all on function public.can_write_module(p_org uuid, p_module text) from anon;

grant execute on function public.can_write_module(p_org uuid, p_module text) to authenticated, service_role;

alter function public.is_ops_admin(p_org uuid) set schema ops_private;

create or replace function public.is_ops_admin(p_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.is_ops_admin(p_org);

end;
$$;

revoke all on function ops_private.is_ops_admin(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.is_ops_admin(p_org uuid) to authenticated, service_role;

revoke all on function public.is_ops_admin(p_org uuid) from public;

revoke all on function public.is_ops_admin(p_org uuid) from anon;

grant execute on function public.is_ops_admin(p_org uuid) to authenticated, service_role;

alter function public.is_ops_member(p_org uuid) set schema ops_private;

create or replace function public.is_ops_member(p_org uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.is_ops_member(p_org);

end;
$$;

revoke all on function ops_private.is_ops_member(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.is_ops_member(p_org uuid) to authenticated, service_role;

revoke all on function public.is_ops_member(p_org uuid) from public;

revoke all on function public.is_ops_member(p_org uuid) from anon;

grant execute on function public.is_ops_member(p_org uuid) to authenticated, service_role;

alter function public.ops_cancel_close(p_org uuid) set schema ops_private;

create or replace function public.ops_cancel_close(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_cancel_close(p_org);

end;
$$;

revoke all on function ops_private.ops_cancel_close(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_cancel_close(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_cancel_close(p_org uuid) from public;

revoke all on function public.ops_cancel_close(p_org uuid) from anon;

grant execute on function public.ops_cancel_close(p_org uuid) to authenticated, service_role;

alter function public.ops_claim_invitations() set schema ops_private;

create or replace function public.ops_claim_invitations()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_claim_invitations();

end;
$$;

revoke all on function ops_private.ops_claim_invitations() from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_claim_invitations() to authenticated, service_role;

revoke all on function public.ops_claim_invitations() from public;

revoke all on function public.ops_claim_invitations() from anon;

grant execute on function public.ops_claim_invitations() to authenticated, service_role;

alter function public.ops_close_org(p_org uuid, p_confirm_name text) set schema ops_private;

create or replace function public.ops_close_org(p_org uuid, p_confirm_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_close_org(p_org, p_confirm_name);

end;
$$;

revoke all on function ops_private.ops_close_org(p_org uuid, p_confirm_name text) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_close_org(p_org uuid, p_confirm_name text) to authenticated, service_role;

revoke all on function public.ops_close_org(p_org uuid, p_confirm_name text) from public;

revoke all on function public.ops_close_org(p_org uuid, p_confirm_name text) from anon;

grant execute on function public.ops_close_org(p_org uuid, p_confirm_name text) to authenticated, service_role;

alter function public.ops_create_org(p_name text) set schema ops_private;

create or replace function public.ops_create_org(p_name text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_create_org(p_name);

end;
$$;

revoke all on function ops_private.ops_create_org(p_name text) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_create_org(p_name text) to authenticated, service_role;

revoke all on function public.ops_create_org(p_name text) from public;

revoke all on function public.ops_create_org(p_name text) from anon;

grant execute on function public.ops_create_org(p_name text) to authenticated, service_role;

alter function public.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) set schema ops_private;

create or replace function public.ops_invite(p_org uuid, p_email text, p_role text DEFAULT 'member'::text, p_modules text[] DEFAULT '{}'::text[], p_access_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_invite(p_org, p_email, p_role, p_modules, p_access_expires_at);

end;
$$;

revoke all on function ops_private.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) to authenticated, service_role;

revoke all on function public.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from public;

revoke all on function public.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from anon;

grant execute on function public.ops_invite(p_org uuid, p_email text, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) to authenticated, service_role;

alter function public.ops_leave_org(p_org uuid) set schema ops_private;

create or replace function public.ops_leave_org(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_leave_org(p_org);

end;
$$;

revoke all on function ops_private.ops_leave_org(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_leave_org(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_leave_org(p_org uuid) from public;

revoke all on function public.ops_leave_org(p_org uuid) from anon;

grant execute on function public.ops_leave_org(p_org uuid) to authenticated, service_role;

alter function public.ops_member_id(p_org uuid) set schema ops_private;

create or replace function public.ops_member_id(p_org uuid)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_member_id(p_org);

end;
$$;

revoke all on function ops_private.ops_member_id(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_member_id(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_member_id(p_org uuid) from public;

revoke all on function public.ops_member_id(p_org uuid) from anon;

grant execute on function public.ops_member_id(p_org uuid) to authenticated, service_role;

alter function public.ops_memberships() set schema ops_private;

create or replace function public.ops_memberships()
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_memberships();

end;
$$;

revoke all on function ops_private.ops_memberships() from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_memberships() to authenticated, service_role;

revoke all on function public.ops_memberships() from public;

revoke all on function public.ops_memberships() from anon;

grant execute on function public.ops_memberships() to authenticated, service_role;

alter function public.ops_record_export(p_org uuid) set schema ops_private;

create or replace function public.ops_record_export(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_record_export(p_org);

end;
$$;

revoke all on function ops_private.ops_record_export(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_record_export(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_record_export(p_org uuid) from public;

revoke all on function public.ops_record_export(p_org uuid) from anon;

grant execute on function public.ops_record_export(p_org uuid) to authenticated, service_role;

alter function public.ops_remove_member(p_org uuid, p_user uuid) set schema ops_private;

create or replace function public.ops_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_remove_member(p_org, p_user);

end;
$$;

revoke all on function ops_private.ops_remove_member(p_org uuid, p_user uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

revoke all on function public.ops_remove_member(p_org uuid, p_user uuid) from public;

revoke all on function public.ops_remove_member(p_org uuid, p_user uuid) from anon;

grant execute on function public.ops_remove_member(p_org uuid, p_user uuid) to authenticated, service_role;

alter function public.ops_role(p_org uuid) set schema ops_private;

create or replace function public.ops_role(p_org uuid)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_role(p_org);

end;
$$;

revoke all on function ops_private.ops_role(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_role(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_role(p_org uuid) from public;

revoke all on function public.ops_role(p_org uuid) from anon;

grant execute on function public.ops_role(p_org uuid) to authenticated, service_role;

alter function public.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) set schema ops_private;

create or replace function public.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[] DEFAULT '{}'::text[], p_access_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_set_role(p_org, p_user, p_role, p_modules, p_access_expires_at);

end;
$$;

revoke all on function ops_private.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) to authenticated, service_role;

revoke all on function public.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from public;

revoke all on function public.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) from anon;

grant execute on function public.ops_set_role(p_org uuid, p_user uuid, p_role text, p_modules text[], p_access_expires_at timestamp with time zone) to authenticated, service_role;

alter function public.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) set schema ops_private;

create or replace function public.ops_start_workflow(p_workflow uuid, p_subject_type text DEFAULT NULL::text, p_subject_id uuid DEFAULT NULL::uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_start_workflow(p_workflow, p_subject_type, p_subject_id);

end;
$$;

revoke all on function ops_private.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) to authenticated, service_role;

revoke all on function public.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) from public;

revoke all on function public.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) from anon;

grant execute on function public.ops_start_workflow(p_workflow uuid, p_subject_type text, p_subject_id uuid) to authenticated, service_role;

alter function public.ops_team(p_org uuid) set schema ops_private;

create or replace function public.ops_team(p_org uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_team(p_org);

end;
$$;

revoke all on function ops_private.ops_team(p_org uuid) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_team(p_org uuid) to authenticated, service_role;

revoke all on function public.ops_team(p_org uuid) from public;

revoke all on function public.ops_team(p_org uuid) from anon;

grant execute on function public.ops_team(p_org uuid) to authenticated, service_role;

alter function public.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) set schema ops_private;

create or replace function public.ops_update_org(p_org uuid, p_name text DEFAULT NULL::text, p_legal_name text DEFAULT NULL::text, p_country text DEFAULT NULL::text, p_default_locale text DEFAULT NULL::text)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin

  return ops_private.ops_update_org(p_org, p_name, p_legal_name, p_country, p_default_locale);

end;
$$;

revoke all on function ops_private.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) from public, anon, authenticated, service_role;

grant execute on function ops_private.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) to authenticated, service_role;

revoke all on function public.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) from public;

revoke all on function public.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) from anon;

grant execute on function public.ops_update_org(p_org uuid, p_name text, p_legal_name text, p_country text, p_default_locale text) to authenticated, service_role;

grant usage on schema ops_private to authenticated, service_role;

commit;
