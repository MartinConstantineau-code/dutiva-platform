-- ADR-0001/0002: a repeated confirmation must never restore withdrawn consent.
-- Keep the RPC signature and grants; explicit set_consent remains separate.
begin;
create or replace function public.invest_memory_confirm(memory_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
declare
  prior_confirmation timestamptz;
begin
  -- Lock the live owned row so simultaneous confirmations and withdrawals
  -- serialize. A replay of an already-confirmed row is a successful no-op.
  select confirmed_at into prior_confirmation
    from public.invest_memory_items
   where id = memory_id and user_id = auth.uid() and deleted_at is null
   for update;
  if not found then
    raise exception 'memory_not_found' using errcode = 'P0001';
  end if;
  if prior_confirmation is not null then return; end if;

  update public.invest_memory_items
     set confirmed_at = now(),
         assistant_consent_at = coalesce(assistant_consent_at, now()),
         review_at = coalesce(review_at,
           case when kind in ('plan', 'goal') then now() + interval '90 days' end)
   where id = memory_id and user_id = auth.uid() and deleted_at is null;
end $$;
commit;
