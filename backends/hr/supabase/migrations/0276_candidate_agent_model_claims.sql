/* 0276_candidate_agent_model_claims.sql
   Give the job-search agent an atomic daily model-call rail. The interactive
   candidate assistant already uses claim_candidate_ai_call; the agent can
   make up to three upstream completions per discovered job, so it needs a
   batched form of the same counter rather than one claim per scan. */

create or replace function public.claim_candidate_ai_calls(
  p_user_id uuid,
  p_calls integer,
  p_limit integer default 75
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_calls integer;
  v_limit integer;
  v_count integer;
begin
  if p_user_id is null then
    return false;
  end if;
  v_calls := greatest(1, least(coalesce(p_calls, 1), 100));
  v_limit := greatest(1, least(coalesce(p_limit, 75), 1000));

  insert into public.candidate_ai_usage as u (user_id, day, calls)
  values (p_user_id, current_date, v_calls)
  on conflict (user_id, day) do update set calls = u.calls + v_calls
  returning calls into v_count;

  return v_count <= v_limit;
end;
$$;

revoke execute on function public.claim_candidate_ai_calls(uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.claim_candidate_ai_calls(uuid, integer, integer)
  to service_role;
