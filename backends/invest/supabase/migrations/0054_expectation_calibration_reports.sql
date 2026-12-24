-- 0054_expectation_calibration_reports — derived research-only calibration
-- reports aggregated from frozen expectation snapshots and outcomes. Reports
-- contain shared market measurements only: no holder thesis, position, note,
-- account, sizing, activation, or gate decision. Internal holders read; the
-- service role writes.

begin;

create table if not exists public.invest_expectation_calibration_reports (
  as_of date not null,
  report_version text not null,
  report jsonb not null,
  generated_at timestamptz not null default now(),
  primary key (as_of, report_version),
  check (jsonb_typeof(report) = 'object'),
  check (report->>'activation' = 'research_only')
);

create index if not exists invest_expectation_calibration_reports_date_idx
  on public.invest_expectation_calibration_reports (as_of desc);

alter table public.invest_expectation_calibration_reports enable row level security;

create policy invest_expectation_calibration_reports_internal_read
  on public.invest_expectation_calibration_reports
  for select to authenticated
  using (
    (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

revoke all on public.invest_expectation_calibration_reports from anon;
revoke insert, update, delete on public.invest_expectation_calibration_reports from authenticated;

commit;
