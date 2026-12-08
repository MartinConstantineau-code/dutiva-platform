-- 0015_recurring_anchor — a monthly contribution remembers the day it was
-- set for. Re-reading the day from next_run_on made a schedule on the
-- 28th–31st drift once a short month clamped it (Jan 31 → Feb 28 →
-- Mar 28). The engine now advances from anchor_day; existing rows take
-- their current next_run_on day, the best record left of the original.

begin;

alter table public.invest_recurring_contributions
  add column if not exists anchor_day smallint check (anchor_day between 1 and 31);

update public.invest_recurring_contributions
  set anchor_day = extract(day from next_run_on)::smallint
  where anchor_day is null;

commit;
