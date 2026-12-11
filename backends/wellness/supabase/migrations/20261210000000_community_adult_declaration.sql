-- ADR-0007/ADR-0011: community participation is for adults. New handles
-- must record the member's explicit declaration; the joining screen keeps
-- the community-rules agreement separate.

alter table public.community_handles
  add column if not exists accepted_adult_declaration boolean not null default false,
  add column if not exists adult_declaration_at timestamptz,
  add column if not exists adult_declaration_version text;

alter table public.community_handles
  drop constraint if exists community_handles_adult_declaration_record;
alter table public.community_handles
  add constraint community_handles_adult_declaration_record check (
    accepted_adult_declaration = false
    or (adult_declaration_at is not null and adult_declaration_version is not null)
  );

comment on column public.community_handles.accepted_adult_declaration is
  'The member declared they are 18 or older before creating this handle (self-declaration, not age assurance).';
comment on column public.community_handles.adult_declaration_at is
  'When the adult declaration was recorded by community-submit.';
comment on column public.community_handles.adult_declaration_version is
  'The adult-declaration text version recorded by community-submit.';

-- Open sign-up is public API surface, so a client-side checkbox is not
-- enforcement. GoTrue stores the OTP `data` object in a newly created
-- account's raw user metadata; require that declaration for every new auth
-- user. This is self-declaration, never age assurance or a birth date.
-- Existing accounts are grandfathered here, but community writes still fail
-- closed until their handle carries the separate community declaration.
create or replace function public.portal_require_adult_declaration()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if coalesce(new.raw_user_meta_data ->> 'adult_declared', '') <> 'true' then
    raise exception 'adult_required' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists portal_require_adult_declaration on auth.users;
create trigger portal_require_adult_declaration
  before insert on auth.users
  for each row execute function public.portal_require_adult_declaration();
