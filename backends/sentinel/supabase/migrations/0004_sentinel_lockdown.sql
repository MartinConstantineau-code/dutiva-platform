/* 0004_sentinel_lockdown — the anon key reaches nothing in Sentinel
   (DATA_MODEL.md, Access): Sentinel has no public surface, so anon holds no
   privilege on any table, sequence or function in `public`, no policy names
   anon, and objects created later by this role grant it nothing by default
   (Supabase's default privileges do). PUBLIC loses execute on Sentinel's
   functions the same way; each is granted to the role that calls it.
   sentinel_test.sql enumerates what anon and each role can reach. */

revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke all on all functions in schema public from public, anon;

alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on functions from public, anon;

-- What the policies and the guard triggers call, for the API's signed-in
-- callers and the server. (A trigger function needs no grant to fire.)
grant execute on function public.sentinel_role(uuid), public.is_sentinel_member(uuid),
  public.is_sentinel_admin(uuid), public.sentinel_in_any_org(), public.sentinel_trusted(),
  public.sentinel_identifier_ok(text, text), public.sentinel_check_tier(text)
  to authenticated, service_role;
-- The self-serve door, the team and verification (0003), re-granted after
-- the sweep above.
grant execute on function public.sentinel_create_org(text), public.sentinel_claim_invitations(),
  public.sentinel_memberships(), public.sentinel_team(uuid), public.sentinel_set_role(uuid, uuid, text),
  public.sentinel_remove_member(uuid, uuid), public.sentinel_leave_org(uuid),
  public.sentinel_start_verification(uuid, text), public.sentinel_request_deletion(uuid, text),
  public.sentinel_cancel_deletion(uuid)
  to authenticated;
grant execute on function public.sentinel_owner_count(uuid) to service_role;

-- Trigger functions fire without a grant; no API caller executes one.
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prorettype = 'trigger'::regtype
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end
$$;
