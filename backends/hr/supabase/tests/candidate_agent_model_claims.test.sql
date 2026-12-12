-- Candidate agent model claims are atomic, capped and service-role only.
begin;

insert into auth.users (id, email)
values ('bbbbbbbb-0000-4000-8000-000000000301', 'agent-claim@example.test');

do $$
declare
  uid uuid := 'bbbbbbbb-0000-4000-8000-000000000301';
begin
  assert (select public.claim_candidate_ai_calls(uid, 74, 75)),
    'first in-cap batch was refused';
  assert (select public.claim_candidate_ai_calls(uid, 1, 75)),
    'batch reaching the cap was refused';
  assert not (select public.claim_candidate_ai_calls(uid, 1, 75)),
    'batch beyond the cap was allowed';
  assert (select calls from public.candidate_ai_usage where user_id = uid)
    = 76,
    'over-cap claim was free';
end $$;

do $$
begin
  assert not (select public.claim_candidate_ai_calls(null, 1, 75)),
    'null user was allowed';
end $$;

rollback;
