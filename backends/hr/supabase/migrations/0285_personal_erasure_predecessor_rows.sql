/* 0285_personal_erasure_predecessor_rows.sql
   Most personal rows cascade with auth.users or lose their user key through
   the production foreign keys. Three predecessor tables do not: the admission
   waitlist is an account-request row keyed by the person (and usually their
   email), the admission log keeps the same direct user key, and legacy
   documents keep their creator in user_id without a constraint. Erase or
   anonymize those references explicitly inside the auth-delete transaction.
   Organization-owned operational free text remains governed by the separate
   legal-retention decision recorded in the wiki. */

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

  delete from public.organization_admission_waitlist
   where user_id = p_user_id
      or (p_email is not null and email = p_email);
  update public.organization_admission_log
     set user_id = null
   where user_id = p_user_id;
  update public.documents
     set user_id = null
   where user_id = p_user_id;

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
