-- Durable recovery for the storage half of personal erasure.
--
-- The auth-delete trigger already made public-schema row erasure atomic.
-- Object bytes cannot join that transaction, so the same trigger now commits
-- only two minimal prefix receipts. The delete endpoint and the daily purge
-- worker remove those prefixes after the account commit and retire the
-- receipts only when storage is empty. The mutable predecessor tables are
-- locked inside the erasure transaction so a concurrent write cannot slip
-- between the purge and the auth-user delete.

create table if not exists public.personal_erasure_cleanups (
  erased_user_id uuid not null,
  bucket text not null,
  storage_prefix text not null,
  attempts integer not null default 0 check (attempts >= 0),
  last_error text,
  sweep_until timestamptz not null default (now() + interval '48 hours'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (erased_user_id, bucket)
);

alter table public.personal_erasure_cleanups enable row level security;
revoke all on public.personal_erasure_cleanups from public, anon, authenticated;
grant select, insert, update, delete on public.personal_erasure_cleanups to service_role;

comment on table public.personal_erasure_cleanups is
  'Minimal operational receipts for finishing personal storage erasure after the atomic HR/Careers account purge; deleted only after no bytes remain and the post-delete access-token sweep window has closed.';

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
  -- One deterministic order. Rows committed before these locks are inside
  -- the purge; rows after them cannot appear while the auth-user delete is
  -- committing. Cascade-keyed personal rows are still covered by the auth
  -- delete itself, but these tables include email keys and historical
  -- references whose constraints are intentionally absent or SET NULL.
  lock table
    public.beta_signups,
    public.candidate_profiles,
    public.documents,
    public.organization_admission_log,
    public.organization_admission_waitlist,
    public.organization_members,
    public.profiles,
    public.support_attachments,
    public.support_tickets
    in exclusive mode;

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

  if exists (select 1 from public.support_attachments where uploaded_by = p_user_id)
    or exists (select 1 from public.candidate_profiles where user_id = p_user_id)
    or exists (select 1 from public.organization_members where user_id = p_user_id)
    or exists (select 1 from public.profiles where id = p_user_id)
    or exists (
      select 1 from public.organization_admission_waitlist
      where user_id = p_user_id or (p_email is not null and email = p_email)
    )
    or exists (select 1 from public.organization_admission_log where user_id = p_user_id)
    or exists (select 1 from public.documents where user_id = p_user_id)
    or (p_email is not null and exists (select 1 from public.beta_signups where email = p_email)) then
    raise exception 'personal_erasure_incomplete';
  end if;
end;
$$;

revoke all on function public.delete_personal_account_rows(uuid, text) from public, anon, authenticated;
grant execute on function public.delete_personal_account_rows(uuid, text) to service_role;

-- The receipts are written only by the auth-delete trigger, never by the
-- service-role row function on its own: a direct operational row purge must
-- not cause the worker to delete storage for an account that still exists.
create or replace function public.delete_personal_account_rows_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
begin
  insert into public.personal_erasure_cleanups (erased_user_id, bucket, storage_prefix)
  values
    (old.id, 'support-attachments', old.id::text),
    (old.id, 'health-journal-images', old.id::text)
  on conflict (erased_user_id, bucket) do update set
    storage_prefix = excluded.storage_prefix,
    attempts = 0,
    last_error = null,
    updated_at = now();

  perform public.delete_personal_account_rows(old.id, old.email);
  return old;
end;
$$;

revoke all on function public.delete_personal_account_rows_trigger()
  from public, anon, authenticated, service_role;
