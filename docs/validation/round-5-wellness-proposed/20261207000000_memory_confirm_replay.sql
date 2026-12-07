-- Proposed forward migration for dutiva-canada/wellness; not applied.
-- Preserve the RPC signature and existing grants.
begin;
create or replace function public.portal_memory_confirm(memory_id uuid) returns void
language plpgsql security definer set search_path = public
as $$
declare
  prior_confirmation timestamptz;
begin
  select confirmed_at into prior_confirmation
    from public.portal_memory_items
   where id = memory_id and user_id = auth.uid() and deleted_at is null
   for update;
  if not found then
    raise exception 'memory_not_found' using errcode = 'P0001';
  end if;
  if prior_confirmation is not null then return; end if;
  update public.portal_memory_items
     set confirmed_at = now(),
         assistant_consent_at = coalesce(assistant_consent_at, now()),
         review_at = coalesce(review_at,
           case when kind in ('plan', 'goal') then now() + interval '90 days' end)
   where id = memory_id and user_id = auth.uid() and deleted_at is null;
end $$;
commit;
