-- check_answer_dedupe_test.sql — a retry after a lost answer-check response
-- is not a new reading inside the correction window. Changed answers and
-- later readings remain history.

insert into auth.users (id, email, email_confirmed_at) values
  ('61616161-6161-4616-8616-616161616161', 'answer-dedupe@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('61616161-6161-4616-8616-616161616161', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_theses (id, user_id, asset_class, symbol, thesis, checks)
values (
  '61616161-0000-4000-8000-000000000061',
  '61616161-6161-4616-8616-616161616161',
  'equity',
  'ANSW',
  'dedupe probe',
  '[
    {"id":"c1","bucket":"break","question":"Is the moat intact?","addedAt":"2026-01-01T00:00:00.000Z"},
    {"id":"c2","bucket":"drift","question":"Are margins holding?","addedAt":"2026-01-01T00:00:00.000Z"}
  ]'::jsonb
)
on conflict (id) do nothing;

-- The original write and an exact retry inside the correction window leave
-- one answer and one audit event.
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c1', 'yes');
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c1', 'yes');

do $$
declare answers int; events int;
begin
  select count(*) into answers from public.invest_check_answers
   where thesis_id = '61616161-0000-4000-8000-000000000061' and check_id = 'c1';
  select count(*) into events from public.invest_thesis_events
   where thesis_id = '61616161-0000-4000-8000-000000000061' and kind = 'answered'
     and detail ->> 'checkId' = 'c1';
  perform rlstest.expect('check answer exact retry leaves one answer', answers = 1, answers::text);
  perform rlstest.expect('check answer exact retry leaves one audit event', events = 1, events::text);
end $$;

-- A different answer inside the correction window is a correction and is
-- kept; returning to the first answer is likewise a new correction.
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c1', 'no');
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c1', 'yes');

do $$
declare answers int; events int;
begin
  select count(*) into answers from public.invest_check_answers
   where thesis_id = '61616161-0000-4000-8000-000000000061' and check_id = 'c1';
  select count(*) into events from public.invest_thesis_events
   where thesis_id = '61616161-0000-4000-8000-000000000061' and kind = 'answered'
     and detail ->> 'checkId' = 'c1';
  perform rlstest.expect('check answer corrections remain history', answers = 3, answers::text);
  perform rlstest.expect('check answer corrections remain audited', events = 3, events::text);
end $$;

-- Once the newest correction is yes, another immediate yes is still only a
-- retry, not a new reading.
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c1', 'yes');

do $$
declare answers int;
begin
  select count(*) into answers from public.invest_check_answers
   where thesis_id = '61616161-0000-4000-8000-000000000061' and check_id = 'c1';
  perform rlstest.expect('check answer latest correction retry folds', answers = 3, answers::text);
end $$;

-- A same answer after the correction window is a real later reading: two
-- quarters in a row still need two readings, so it is kept.
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c2', 'yes');
update public.invest_check_answers
   set created_at = clock_timestamp() - interval '25 hours'
 where thesis_id = '61616161-0000-4000-8000-000000000061' and check_id = 'c2';
insert into public.invest_check_answers (user_id, thesis_id, check_id, answer)
values ('61616161-6161-4616-8616-616161616161',
        '61616161-0000-4000-8000-000000000061', 'c2', 'yes');

do $$
declare answers int; events int;
begin
  select count(*) into answers from public.invest_check_answers
   where thesis_id = '61616161-0000-4000-8000-000000000061' and check_id = 'c2';
  select count(*) into events from public.invest_thesis_events
   where thesis_id = '61616161-0000-4000-8000-000000000061' and kind = 'answered'
     and detail ->> 'checkId' = 'c2';
  perform rlstest.expect('check answer later same reading is kept', answers = 2, answers::text);
  perform rlstest.expect('check answer later same reading is audited', events = 2, events::text);
end $$;

do $$
declare failed int;
begin
  select count(*) into failed from rlstest.results
   where label like 'check answer%' and not pass;
  if failed > 0 then
    raise exception 'check answer dedupe tests failed: %', failed;
  end if;
end $$;
