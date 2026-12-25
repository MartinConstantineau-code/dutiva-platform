# Validation 0027 — SQL harness version and realized-export boundaries

## Defect

`tool/backend_checks_local.sh` treated any installed PostgreSQL cluster tools
as sufficient for disposable backend validation. On this machine the local
tools are PostgreSQL 14. Replaying the current Invest migrations with them
failed before validation at `0030_invest_memory_vault.sql` with
`unrecognized parameter "security_invoker"`. The canonical `invest-sql` mode
therefore could not validate the branch even though a disposable PostgreSQL 18
environment was available.

## Correction

The SQL harness now uses a local PostgreSQL 18-or-newer private cluster when
one is installed. Older local PostgreSQL installations fall back to a
loopback-only disposable `postgres:18` Docker container, removed at exit. Both
paths still use a fresh synthetic database and never touch a real project.

The realized-export regression was also strengthened beyond the prior 1,201-row
page-size check: the fixture now writes 2,001 in-year sale rows plus one sale
exactly at the inclusive lower year bound and one exactly at the exclusive
upper year bound. The export must return 2,002 rows, include the lower
boundary exactly once, exclude the upper boundary, preserve exact decimal and
RFC 3339 UTC text, remain ordered by `filled_at,id`, and stay member-scoped.

## Evidence

- Pre-fix reproduction with the canonical harness: migration replay stopped
  with `unrecognized parameter "security_invoker"` before the test suites.
- Post-fix `bash tool/backend_checks_local.sh invest-sql` started disposable
  PostgreSQL 18, replayed all migrations, and passed with
  `rls_enumeration: 263 checks, 0 failed`, all charter/erasure/memory-consent
  concurrency checks, `realized export regression passed`, and
  `test:rls passed`.
- Post-fix `bash tool/backend_checks_local.sh ops-sql` exercised the harness's
  direct `createdb`/`psql` path against disposable PostgreSQL 18 and passed
  with `OPS PASSED`.
- `git diff --check` passed.

## Boundary

This slice validates disposable SQL infrastructure and the export regression
fixture only. It does not use production data, deploy production, run a
production migration, prove GitLab runner execution, or authorize a merge.
