-- Candidate-triggered agent scans fetch many external boards and can spend
-- model tokens on every fresh posting. The nightly sweep is server work;
-- a person's extra "run now" is useful, but not unbounded. One manual scan
-- per ten minutes per account, claimed atomically before any fetch.
begin;

create table public.candidate_agent_scan_usage (
  user_id uuid primary key references auth.users(id) on delete cascade,
  scanned_at timestamptz not null default clock_timestamp()
);
alter table public.candidate_agent_scan_usage enable row level security;
revoke all on public.candidate_agent_scan_usage from public, anon, authenticated;

create function public.claim_candidate_agent_scan(p_user_id uuid) returns boolean
language plpgsql security definer set search_path = pg_catalog, public as $$
begin
  insert into public.candidate_agent_scan_usage(user_id, scanned_at)
    values (p_user_id, clock_timestamp())
  on conflict (user_id) do update
    set scanned_at = excluded.scanned_at
    where candidate_agent_scan_usage.scanned_at < clock_timestamp() - interval '10 minutes';
  return found;
end $$;

revoke all on function public.claim_candidate_agent_scan(uuid) from public, anon, authenticated;
grant execute on function public.claim_candidate_agent_scan(uuid) to service_role;
commit;
