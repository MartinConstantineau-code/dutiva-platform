# Validation 0057: Library lifecycle-sweep database scheduler

Date: 2026-12-17. This record covers the missing production-scheduler
implementation for Library's ciphertext lifecycle worker. It does not create a
Supabase project, create a B2 bucket, apply a production migration, deploy
functions, configure real Vault secrets or authorize launch.

## Release gap and reproduced migration defect

`library-sweep` previously existed only as a secret-authenticated worker
primitive. The founder-action runbook still had to say that production scheduler
implementation remained open, so even a correct future deployment could have
lacked repeated object cleanup unless an operator built a separate mechanism.

While implementing the scheduler migration, the first draft failed in the
required plain-PostgreSQL migration drill:

```text
ERROR: relation "cron.job" does not exist
```

The cause was static resolution of `cron.job` inside a branch that must not
require pg_cron on a plain disposable server. The correction resolves the job
catalog and scheduling call dynamically only after both pg_cron and pg_net are
present. This is exactly the kind of migration defect the rollback drill exists
to expose.

## Implemented correction

Migration `20261217090000_library_sweep_schedule.sql` now:

- creates the private `shelf_private` schema with no member-facing surface;
- creates security-definer `shelf_private.shelf_run_sweep()` with an empty
  search path;
- reads only Vault secrets named `library-sweep-url` and
  `library-sweep-secret`;
- fails closed without an HTTP request when either value is missing, the URL is
  not canonical HTTPS with the fixed `/functions/v1/library-sweep` path, or the
  secret is too short or whitespace-bearing;
- posts an empty JSON sweep request with `x-library-sweep` through pg_net;
- schedules that call every five minutes through pg_cron when pg_cron and
  pg_net are available, idempotently by job name;
- leaves scheduling failures visible once both extensions exist rather than
  silently deploying without lifecycle cleanup.

The migration itself is only mechanism installation. A pg_net request id is
queue evidence, not proof of edge execution; production proof still requires the
smoke evidence listed in [`backends/library/README.md`](../../backends/library/README.md).
The runbook now names the exact Vault entries and warns not to copy secret-bearing
request queues into evidence.

## Regression evidence

Commands run locally on 2026-12-17:

- `bash tool/backend_checks_local.sh library-sql`: passed. The focused
  scheduler suite proved the private function exists, is security-definer, has
  an empty search path, cannot be invoked by anon/authenticated/service roles,
  creates no public helper, reapplies idempotently and does not require
  pg_cron/pg_net in plain PostgreSQL. Final markers included
  `LIBRARY SWEEP SCHEDULE PASSED`, `LIBRARY MIGRATION ROLLBACK PASSED`,
  `LIBRARY RECOVERY KEY PASSED` and `LIBRARY SYNC RACE PASSED`.
- The migration rollback drill now explicitly proves both rollback absence and
  post-rollback reapplication of `shelf_private.shelf_run_sweep()`.
- `bash tool/backend_checks_local.sh library-supabase`: passed through
  `SUPABASE LOCAL DB RESET PASSED` and `LIBRARY SUPABASE END TO END PASSED`.
- In the resulting local Supabase database, non-secret inspection showed
  `pg_cron`, `pg_net` and `supabase_vault` installed; `cron.job` contained
  active job `library-sweep` with schedule `*/5 * * * *`; direct execution with
  no Vault values returned null; `net.http_request_queue` stayed empty; and the
  first `cron.job_run_details` row for the job had status `succeeded`. This is
  evidence that the migration installs and the local scheduler invokes the
  database caller, not evidence of edge execution because no Vault endpoint or
  secret was configured.
- Full `tool/gates.sh`: `== all gates passed`.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- No production resource was created or modified, and no real secret was written.
- The five-minute local job does not prove production pg_cron execution, deployed
  edge-function reachability, B2 deletion, cost or latency.
- The founder still must store the exact Vault values after an authorized
  deployment; until then the caller deliberately does nothing.
- Hosted client sign-in/sync integration, interactive hosted device transfer,
  hosted client recompaction orchestration, Auth-user deletion, erasure-receipt
  retention/purge and production smoke evidence remain open.
