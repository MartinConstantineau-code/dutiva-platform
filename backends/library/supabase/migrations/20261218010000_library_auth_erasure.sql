-- Finish Library account erasure by deleting the Supabase Auth identity in
-- the same database transaction that marks the minimal receipt finished. The
-- external object-store effects still cannot join that transaction, so this
-- final step runs only after the durable object deletion outbox and rewrite
-- cleanup evidence are empty. A lost response after commit is reconciled by
-- the exact operation receipt; a failure inside this transaction leaves both
-- the auth identity and the unfinished receipt intact for retry.

alter table public.shelf_erasure_operations
  drop constraint if exists shelf_erasure_operations_operation_id_key;
alter table public.shelf_erasure_operations
  add constraint shelf_erasure_operations_operation_id_key unique (operation_id);

create or replace function public.shelf_finish_account_erasure(
  p_user_id uuid,
  p_operation_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public as $$
declare
  receipt public.shelf_erasure_operations%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into receipt from public.shelf_erasure_operations
  where user_id = p_user_id for update;
  if not found then raise exception 'erasure_not_found' using errcode = 'P0001'; end if;
  if receipt.operation_id <> p_operation_id then
    raise exception 'operation_conflict' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_accounts where user_id = p_user_id) then
    raise exception 'erasure_incomplete' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.shelf_object_deletions where user_id = p_user_id)
     or exists (
       select 1 from public.shelf_chunk_rewrites
       where user_id = p_user_id and state in ('signing', 'cancelled')
     ) then
    if receipt.stage = 'finished' then
      raise exception 'deletion_incomplete' using errcode = 'P0001';
    end if;
    return public.shelf_erasure_result(receipt);
  end if;
  if receipt.stage <> 'finished' then
    -- The receipt deliberately has no auth foreign key, so it survives this
    -- delete as the minimal operational evidence needed for exact retry.
    -- Treat an already absent auth identity as the desired end state: the
    -- account row existed when erasure began, and the receipt still proves
    -- which operation is being finished.
    delete from auth.users where id = p_user_id;
    update public.shelf_erasure_operations
    set stage = 'finished', updated_at = now()
    where user_id = p_user_id
    returning * into receipt;
  end if;
  return public.shelf_erasure_result(receipt);
end $$;
revoke execute on function public.shelf_finish_account_erasure(uuid, uuid) from public, anon, authenticated;
grant execute on function public.shelf_finish_account_erasure(uuid, uuid) to service_role;

comment on function public.shelf_finish_account_erasure(uuid, uuid) is
  'Finishes exact Library erasure after object cleanup by deleting the auth identity and marking the minimal receipt finished in one transaction.';
