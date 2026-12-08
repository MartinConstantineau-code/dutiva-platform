-- 0003_internal_access — the internal tier self-grants: every @dutiva.ca
-- signup lands an invest_access row (client), and the owner address keeps a
-- permanent admin grant re-asserted on any future signup under it.
-- External holders still need a manually inserted grant.

begin;

drop trigger if exists invest_grant_owner_access on auth.users;
drop function if exists public.invest_grant_owner_access();

create or replace function public.invest_grant_internal_access()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if lower(new.email) like '%@dutiva.ca' then
    insert into public.invest_access (user_id, role, granted_by, note)
    values (
      new.id,
      case when lower(new.email) = 'martin.constantineau@dutiva.ca'
        then 'admin' else 'client' end,
      'system',
      case when lower(new.email) = 'martin.constantineau@dutiva.ca'
        then 'owner' else 'internal @dutiva.ca' end
    )
    on conflict (user_id) do update
      set role = excluded.role, note = excluded.note;
  end if;
  return new;
end;
$$;

create trigger invest_grant_internal_access
  after insert on auth.users
  for each row execute function public.invest_grant_internal_access();

commit;
