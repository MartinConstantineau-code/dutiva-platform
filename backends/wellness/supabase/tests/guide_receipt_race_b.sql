set role authenticated;
set request.jwt.claim.role = 'authenticated';
set request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';

insert into public.test_guide_race_barrier (session) values ('b')
on conflict (session) do nothing;

-- Both fresh sessions must arrive before either admission starts. The barrier
-- rows are test-only synchronization; the receipt pause then widens the write
-- window without changing facts.
do $$
begin
  while (select count(*) from public.test_guide_race_barrier) < 2 loop
    perform pg_sleep(0.01);
  end loop;
end $$;

-- Two sessions retry exactly the same guide-section operation in flight.
select public.portal_guide_section_write(
  '10000000-0000-4000-8000-0000000003c1',
  's1',
  '2026-01-01T00:00:00Z'
);
