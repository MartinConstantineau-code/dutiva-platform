-- Transactional public-schema rows for personal account erasure.
--
-- The edge function still has two inherently external steps: deleting bytes
-- from object storage and deleting the GoTrue user through Supabase Auth.
-- The rows it controls in Postgres do not need the same partial-failure
-- mode. PostgREST executes this RPC as one database transaction, so either
-- every public-row change below is present or the account deletion stops
-- before the auth user is removed.
--
-- Organization-owned operational records remain with their organizations.
-- Migration 0266 made their actor attribution nullable; candidate profiles
-- and applications remain personal and cascade with the profile/user.

create or replace function public.delete_personal_account_rows(
  p_user_id uuid,
  p_email text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  delete from public.support_attachments
   where uploaded_by = p_user_id;

  if p_email is not null then
    delete from public.beta_signups
     where email = p_email;
  end if;

  update public.support_tickets
     set requester_email = null
   where requester_user_id = p_user_id;

  delete from public.candidate_profiles
   where user_id = p_user_id;

  delete from public.organization_members
   where user_id = p_user_id;

  delete from public.profiles
   where id = p_user_id;
end;
$$;

revoke all on function public.delete_personal_account_rows(uuid, text) from public, anon, authenticated;
grant execute on function public.delete_personal_account_rows(uuid, text) to service_role;
