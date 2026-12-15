-- A business-check answer is committed before invest-bot evaluates the
-- check-up and answers the client. When that response is lost, the member's
-- retry is not a new reading. Fold an exact repeat of the latest answer inside
-- the existing 24-hour correction window, while keeping a changed answer (a
-- correction) and a later reading as history.
--
-- The advisory lock serializes answers for one question. The stamp is taken
-- after that lock, not at transaction start, so concurrent answers order in
-- the order they were admitted.

begin;

create or replace function public.invest_check_answer_retry_dedup()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_latest_answer text;
  v_latest_at timestamptz;
begin
  perform pg_advisory_xact_lock(
    hashtext(new.user_id::text),
    hashtext(new.thesis_id::text || ':' || new.check_id)
  );

  new.created_at := clock_timestamp();

  select answer, created_at
    into v_latest_answer, v_latest_at
    from public.invest_check_answers
   where user_id = new.user_id
     and thesis_id = new.thesis_id
     and check_id = new.check_id
   order by created_at desc, id desc
   limit 1;

  if v_latest_answer = new.answer
     and v_latest_at >= clock_timestamp() - interval '24 hours' then
    return null;
  end if;

  return new;
end $$;

drop trigger if exists invest_check_answers_retry_dedup on public.invest_check_answers;
create trigger invest_check_answers_retry_dedup
  before insert on public.invest_check_answers
  for each row execute function public.invest_check_answer_retry_dedup();

comment on function public.invest_check_answer_retry_dedup() is
  'Folds exact repeated business-check answers inside the correction window so a retry after a lost response does not duplicate history; changed or later readings remain.';

commit;
