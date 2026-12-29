# Invest sweep cron retirement preparation

**Status:** draft preparation analysis with live evidence (2026-12-28); no
production action taken. Retirement executes at invest's deletion time under
the [decommission runbook](supabase-decommission-runbook.md), or earlier if
the founder chooses.

This document records exactly what the invest sweep dependency is in
production today, what happens to it when invest's hosted Supabase project is
deleted, and the precise retirement steps. Evidence was gathered read-only
through the Vercel API on 2026-12-28; no secret values were read or are
recorded here.

## 1. What is live today

There is exactly **one** active invest sweep cron in production, and it does
not live in the invest Vercel project:

- **Active:** `/api/cron/invest-sweep` in the `dutiva-website` Vercel project
  (the dutiva.ca deployment), declared in `deploy/vercel.dart`
  (`{'path': '/api/cron/invest-sweep', 'schedule': '45 7 * * *'}`) and
  included whenever invest is in the deploy's `--apps` list
  (`deploy/vercel.dart:552`). Its source is
  `deploy/api/cron/invest-sweep.js` in this repository. The project's
  production environment holds `CRON_SECRET`, `INVEST_SWEEP_SECRET`,
  `INVEST_SUPABASE_URL` and `INVEST_SUPABASE_ANON_KEY` (verified present in
  the Vercel API on 2026-12-28), so the cron is **live and dispatching
  `run-all` to invest's hosted `invest-bot` edge function every day at
  07:45 UTC right now**. The dispatch uses only the anon key plus the sweep
  secret; no service key exists in the website project.
- **Inert leftover:** the `invest` Vercel project
  (`invest-swart-sigma.vercel.app`, CLI-deployed from the pre-cutover invest
  repository) still serves `/api/cron/sweep` — probed 2026-12-28: the route
  exists and correctly answers 401 to missing/wrong auth. That project does
  **not** have `CRON_SECRET`, `INVEST_SWEEP_SECRET` or
  `SUPABASE_SERVICE_ROLE_KEY` in its production environment (Vercel API env
  listing), so its cron — if still scheduled in its frozen deployment —
  cannot dispatch anything. It is noise, not behavior. Since 2026-11-28 the
  canonical cron is the website-project one (archived ADR-0027 amendment; current successor ADR-0043).
- **In-database schedulers:** invest's hosted project also runs its own
  pg_cron jobs (`invest-market-sweep`, `invest-memory-housekeeping` per the
  matrix). These live inside the project and disappear with it; they are not
  an external dependency.

## 2. What happens on hosted-project deletion if nothing is retired

- The website cron keeps firing daily. Its dispatch to
  `https://<ref>.supabase.co/functions/v1/invest-bot` fails (DNS/refusal) and
  it answers 502 — a **visible cron failure every day**. Harmless to the
  marketing site, but noisy and dishonest-looking in monitoring, and exactly
  the kind of loose end the deletion is meant to remove.
- The inert invest-project cron (if scheduled) keeps 401/500ing. Equally
  useless noise.
- The in-database pg_cron jobs cease to exist with the project. Clean.
- Nothing writes anywhere; no cost accrues beyond noise. There is no data
  loss consequence because invest is pre-launch with no valuable data
  (founder, 2026-12-28).

## 3. Double-fire hazard in any transition window

If invest's sweep is ever re-pointed (a compat runtime, a replacement
scheduler) **before** the website cron is retired or reconfigured, two
schedulers dispatch `run-all`. The sweep has a 5-minute lease, so overlap is
bounded but real. Retirement or reconfiguration of the website cron must
happen **before** any replacement scheduler is enabled — or simply stay
retired, since the local-first direction means the hosted sweep has no
successor at all.

## 4. Retirement steps (when invest's deletion time comes)

1. In `deploy/vercel.dart`, remove the `investSweep` entry or deploy with
   `--apps` excluding invest (line 552 already gates inclusion); delete
   `deploy/api/cron/invest-sweep.js` and `deploy/test/invest-sweep.test.mjs`
   in the same change.
2. Deploy the website through the normal surgical process
   (`tool/deploy_web.sh`); verify production no longer schedules the cron
   (Vercel project crons list empty) and dutiva.ca serves normally.
3. Remove the now-unused `INVEST_SUPABASE_URL`, `INVEST_SUPABASE_ANON_KEY`
   and `INVEST_SWEEP_SECRET` env vars from the `dutiva-website` project.
   (`CRON_SECRET` stays only if another cron uses it — currently none does;
   remove it too if nothing else references it.)
4. The frozen `invest` Vercel project itself is a separate retirement: the
   whole project is obsolete once invest is local-first — deleting it
   retires its inert cron with it. That is a founder decision because the
   project also serves the old invest web app.
5. Record the retirement in `docs/validation/` with the deploy evidence.

## 5. Adjacent observations (not invest, noted while auditing)

- `dutiva-website` holds `POSTGRES_URL`, `POSTGRES_PRISMA_URL`,
  `POSTGRES_URL_NON_POOLING` and `POSTGRES_PASSWORD` env vars, but nothing in
  `deploy/` or `site/` references them — likely leftovers from an earlier
  experiment. Worth a founder review since they may attach to a paid Vercel
  Postgres resource; if unused, deleting the resource (if one exists) is
  pure cost/simplicity win. Not verified either way in this audit.
- The Vercel team is on the **pro** plan. Whether that is load-bearing for
  the marketing site (or merely historical) is out of scope here, but it is
  the platform's only known recurring infrastructure cost and belongs in the
  zero-cost conversation.

## 6. What this does not cover

- No runtime logs were read; whether individual past dispatches succeeded is
  not asserted here. It does not change the retirement mechanics.
- The invest Vercel project's deletion is only noted, not prepared; it is a
  product-surface decision, not a cron dependency.
