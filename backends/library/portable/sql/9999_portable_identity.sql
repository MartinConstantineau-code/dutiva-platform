-- Portable endpoint bearer-token binding. Tokens are high-entropy operator
-- provisions; only their SHA-256 hashes are stored. This table is deployment
-- authentication state, not DLS1 ciphertext synchronization state.

create table if not exists public.library_portable_tokens (
  token_hash text primary key
    check (token_hash ~ '^[0-9a-f]{64}$'),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  revoked_at timestamptz
);

create index if not exists library_portable_tokens_user_idx
  on public.library_portable_tokens (user_id);

revoke all on public.library_portable_tokens from public, anon, authenticated;
grant select, insert, update, delete on public.library_portable_tokens to service_role;

create or replace function public.library_portable_provision_member(
  p_user_id uuid,
  p_token_hash text,
  p_expires_at timestamptz default null
) returns void
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  if p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_token_hash';
  end if;
  insert into auth.users(id) values (p_user_id)
  on conflict (id) do nothing;
  insert into public.shelf_accounts(user_id) values (p_user_id)
  on conflict (user_id) do nothing;
  insert into public.library_portable_tokens(token_hash, user_id, expires_at)
  values (lower(p_token_hash), p_user_id, p_expires_at)
  on conflict (token_hash) do nothing;
end $$;

revoke execute on function public.library_portable_provision_member(uuid, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.library_portable_provision_member(uuid, text, timestamptz)
  to service_role;
