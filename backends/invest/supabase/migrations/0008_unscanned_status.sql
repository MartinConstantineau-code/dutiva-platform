-- 0008_unscanned_status.sql
--
-- A fresh thesis or goal carried a verdict it never earned: the column
-- default wrote 'healthy' / 'on_track' before the sweep's first eval,
-- so a never-evaluated row claimed a computed posture. 'unscanned' is
-- the honest placeholder — the engine resolves it on the first eval
-- that observes real evidence, and "silence is not a verdict" stays
-- true in both directions: no data, no status change.
--
-- Backfill uses last_evaluated_at, not status: a row that already
-- transitioned was evaluated and keeps its verdict.

alter table public.invest_theses drop constraint invest_theses_status_check;
alter table public.invest_theses add constraint invest_theses_status_check
  check (status in ('healthy', 'drifting', 'broken', 'unscanned'));
alter table public.invest_theses alter column status set default 'unscanned';
update public.invest_theses set status = 'unscanned' where last_evaluated_at is null;

alter table public.invest_goals drop constraint invest_goals_status_check;
alter table public.invest_goals add constraint invest_goals_status_check
  check (status in ('on_track', 'behind', 'achieved', 'missed', 'unscanned'));
alter table public.invest_goals alter column status set default 'unscanned';
update public.invest_goals set status = 'unscanned' where last_evaluated_at is null;
