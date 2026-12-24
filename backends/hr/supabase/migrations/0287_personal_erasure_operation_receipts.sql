-- Durable operation receipts for HR/Careers erasure retries. The endpoint
-- marks its client-generated operation started before the irreversible auth
-- delete; the auth-delete trigger moves it to account_deleted in the same
-- transaction, so a lost response can be reconciled without a valid session.

create table if not exists public.personal_erasure_operations (
  operation_id uuid primary key,
  erased_user_id uuid not null,
  status text not null check (status in ('started', 'account_deleted', 'complete')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.personal_erasure_operations enable row level security;
revoke all on public.personal_erasure_operations from public, anon, authenticated;
grant select, insert, update, delete on public.personal_erasure_operations to service_role;

comment on table public.personal_erasure_operations is
  'Bearer-operation receipts for reconciling HR/Careers account-erasure retries after lost responses; service-role only.';

create or replace function public.delete_personal_account_rows_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
begin
  update public.personal_erasure_operations
     set status = 'account_deleted',
         updated_at = now()
   where erased_user_id = old.id
     and status = 'started';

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
