/* 0281_hr_signing_ip_header_trust.sql
   Only cf-connecting-ip is evidence of the client address on hosted Supabase:
   x-forwarded-for preserves caller-supplied leading entries and x-real-ip is
   caller-influenced too. Treating either as authoritative let a signer mint a
   fresh IP bucket on every request. Other public intake functions already use
   this rule; signing now matches it. Local replay, where Cloudflare is absent,
   shares the deliberately limited "unknown" bucket. Token-scoped limits remain
   in force either way. */

create or replace function public._hr_signing_request_ip_hash()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_headers jsonb;
  v_ip text;
begin
  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := null;
  end;

  v_ip := nullif(btrim(coalesce(v_headers->>'cf-connecting-ip', '')), '');
  if v_ip is null then
    return 'unknown';
  end if;

  return encode(extensions.digest(v_ip, 'sha256'), 'hex');
exception when others then
  return 'unknown';
end;
$$;

revoke execute on function public._hr_signing_request_ip_hash() from public, anon, authenticated;
grant execute on function public._hr_signing_request_ip_hash() to service_role;
