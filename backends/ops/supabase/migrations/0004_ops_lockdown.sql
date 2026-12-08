/* 0004_ops_lockdown — the anon key reaches nothing in Ops (DATA_MODEL.md,
   Access): no public surface exists yet, so anon holds no privilege on any
   table, sequence or function in `public`, no policy names anon, and objects
   created later by this role don't grant it anything by default (Supabase's
   default privileges do). PUBLIC loses execute on Ops's functions the same
   way; each one is granted to the role that calls it. ops_test.sql
   enumerates what anon and authenticated can reach.

   Amended in place on 2026-11-23, before any deploy: the re-grants name
   the shape checks, ops_move_plan_step, ops_invite, ops_start_workflow,
   ops_team, ops_update_org and ops_record_export. */

revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
revoke all on all functions in schema public from public, anon;

alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on functions from public, anon;

-- What the API's signed-in callers execute: the policies' predicates and the
-- shape checks (0002), the plan-step move (0002) and the self-serve door
-- (0003), re-granted after the sweep above.
grant execute on function public.ops_role(uuid), public.ops_member_id(uuid),
  public.is_ops_member(uuid), public.is_ops_admin(uuid), public.can_reach_module(uuid, text),
  public.can_write_module(uuid, text), public.can_delete_module(uuid, text),
  public.ops_role_rank(text), public.ops_is_day(jsonb), public.ops_recurrence_ok(jsonb),
  public.ops_position_ok(jsonb), public.ops_steps_ok(jsonb)
  to authenticated, service_role;
grant execute on function public.ops_create_org(text), public.ops_claim_invitations(),
  public.ops_invite(uuid, text, text, text[], timestamptz),
  public.ops_memberships(), public.ops_set_role(uuid, uuid, text, text[], timestamptz),
  public.ops_remove_member(uuid, uuid), public.ops_leave_org(uuid),
  public.ops_move_plan_step(uuid, integer), public.ops_start_workflow(uuid, text, uuid),
  public.ops_team(uuid), public.ops_update_org(uuid, text, text, text, text),
  public.ops_record_export(uuid)
  to authenticated;
