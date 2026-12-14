-- 0014_asset_files.sql — press-kit files are real files, not a note that
-- one is missing. `press-assets` is private: members upload only through
-- `press-ai`'s checked `upload-asset` action, and the public reads only a
-- currently visible row through `press-file`. A row's key is tied to its
-- organization and asset id so a direct PostgREST write cannot point one
-- organization's public file endpoint at another organization's object.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'press-assets', 'press-assets', false, 5242880,
  array['image/png', 'image/jpeg', 'image/webp', 'application/pdf']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.press_asset_file_key_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.storage_key is not null and pg_catalog.btrim(new.storage_key) <> '' then
    if new.storage_key !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}$'
       or new.storage_key not like new.org_id::text || '/' || new.id::text || '/%' then
      raise exception 'invalid_asset_file' using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

revoke execute on function public.press_asset_file_key_guard() from public, anon, authenticated;

drop trigger if exists press_asset_file_key_guard on public.press_assets;
create trigger press_asset_file_key_guard
  before insert or update on public.press_assets
  for each row execute function public.press_asset_file_key_guard();

-- 0012's invitation-member guard must not fire when claiming the
-- invitation itself: the membership insert necessarily happens before the
-- invitation is marked claimed. Only a change to the organization or the
-- invited address needs the duplicate-member check again.
create or replace function press_private.press_invitation_not_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
     and new.org_id is not distinct from old.org_id
     and lower(btrim(new.email)) = lower(btrim(old.email)) then
    return new;
  end if;
  if exists (
    select 1
      from auth.users u
      join public.press_access a on a.user_id = u.id
     where a.org_id = new.org_id
       and lower(coalesce(u.email, '')) = lower(btrim(new.email))
  ) then
    raise exception 'already_member' using errcode = '23514';
  end if;
  return new;
end;
$$;
