-- Account-data erasure must not race with, or be silently reversed by,
-- self-provisioning a replacement row for the same auth identity. Auth-user
-- deletion is a separate remaining release prerequisite; until that lifecycle
-- is represented, the durable erasure receipt is the fail-closed boundary.

create or replace function public.shelf_accounts_block_pending_erasure()
returns trigger
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if exists (
    select 1
    from public.shelf_erasure_operations
    where user_id = new.user_id
      and stage <> 'finished'
  ) then
    raise exception 'erasure_in_progress' using errcode = 'P0001';
  end if;
  if exists (
    select 1
    from public.shelf_erasure_operations
    where user_id = new.user_id
  ) then
    raise exception 'account_erased' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function public.shelf_accounts_block_pending_erasure()
  from public, anon, authenticated;

drop trigger if exists shelf_accounts_block_pending_erasure on public.shelf_accounts;
create trigger shelf_accounts_block_pending_erasure
before insert on public.shelf_accounts
for each row execute function public.shelf_accounts_block_pending_erasure();

comment on function public.shelf_accounts_block_pending_erasure() is
  'Prevents the same auth identity from re-provisioning over a Library erasure receipt.';
