# Validation 0165: disposable PostgreSQL durable readiness

Date: 2026-12-21

## Scope

Disposable PostgreSQL readiness for local backend SQL validation, live
PostgreSQL/PostgREST harnesses, and GitLab's disposable PostgreSQL service
jobs. This validation uses synthetic loopback containers and shell/Python
fixtures only. It is not a production database, production migration,
deployment, Supabase project or member-data test.

## Reproduced defect

The `postgres:18` image first starts a temporary initialization server with
`listen_addresses=''` (socket-only inside the container), stops that server,
and then starts the durable TCP server. A direct probe of a fresh disposable
container recorded:

```text
transitions: [(0.155, (False, False)), (1.624, (True, False)), (1.942, (True, True))]
ready log lines: 2
shutdown lines: 1
```

Here `(pg_isready, select 1)` became `(True, False)` before becoming
`(True, True)`: `pg_isready` became positive before a real SQL read in
that probe. Timestamped container logs independently showed the temporary
server ready at `13:06:01.288`, shut down at `13:06:01.426`, initialization
complete at `13:06:01.497`, and the durable server ready at `13:06:01.527`
(`/home/ubuntu/repro-0165-postgres-log-lines.log`). A more detailed probe
showed in-container SQL succeeding while the host-mapped TCP connection still
failed. The official entrypoint source confirms why: the temporary server is
started with `listen_addresses=''` and is not the migration client's TCP
server (`/home/ubuntu/repro-0165-detailed-probe.log`).

The old shell readiness loop used exactly that positive `pg_isready` answer
as permission to start migrations. Repeating the old loop against fresh
synthetic containers reproduced a false-positive readiness result on the
twelfth attempt:

```text
attempt=12 ready_at=1.192 probe_at=1.237 sql_rc=2 out=''
false_positive_attempts= [12]
```

The failure is intermittent because it depends on container startup timing.
That intermittency is the defect: a green run does not prove the next run's
migration is being applied to the durable server.

## Root cause

The local shell fallback probed inside the container with `docker exec
pg_isready` and then migrated through the host-mapped TCP port. That probe did
not test the client path at all. Several Python harnesses had copies of the
same startup logic: an in-container `pg_isready` check combined with a host
SQL read. Their SQL read made the reproduced socket-only failure much less
likely, but the probe still measured the wrong interface and each copy could
diverge. GitLab's disposable service jobs separately trusted one positive
host `pg_isready` answer without requiring a SQL read. Readiness was therefore
a copied infrastructure assumption rather than one enforced contract.

## Implementation defect caught during validation

Centralizing the browser signed-export harness first exposed an implementation
error in this slice itself: that harness had not previously needed a direct
`subprocess` import, so the first refactored run failed before starting its
backend with `NameError: name 'subprocess' is not defined`. The import was
added and the real browser matrix was rerun. This is recorded separately from
the product/infrastructure defect because it is evidence that copied harness
edits require execution, not only syntax compilation.

## Implemented corrections

- Added `tool/wait_postgres.sh`, the shared shell readiness rule. It requires
  both `pg_isready` and a real `select 1` SQL read, and requires that read to
  remain successful for at least two elapsed seconds before returning. Any
  failed probe resets the interval. The timeout remains bounded.
- `tool/backend_checks_local.sh` now uses that helper for the Docker
  PostgreSQL fallback instead of breaking on the first positive
  `pg_isready` answer.
- GitLab's `backend-scratch-sql` and `backend-hr-sql` disposable service jobs
  now use the same helper rather than their own first-positive loops.
- Every Docker-backed Python live PostgreSQL/PostgREST harness — Invest row
  sync, internal tier, export auth, signed browser export, Wellness, Sentinel,
  Library and HR — now invokes the shared helper against the exact host-mapped
  TCP port. None keeps its own `pg_isready` loop or copied interval logic.
- `tool/ci_static_contracts_test.py` now has a dedicated mutation-sensitive
  contract covering every known Python harness copy, the shared shell rule,
  its local entrypoint and both GitLab service-job invocations.
- Backend wiki documentation now records the initialization-server behavior
  and the shared rule.

## Executed evidence

- Probe reproduction: `/home/ubuntu/repro-0165-readiness-race.log` recorded
  the `(True, False)` readiness state, two `database system is ready` log
  lines and one shutdown line in one fresh disposable container.
- Old-loop reproduction:
  `/home/ubuntu/repro-0165-old-readiness-failure.log` recorded SQL rc 2
  immediately after positive `pg_isready` readiness on attempt 12.
- Direct final-helper probe: a fresh disposable `postgres:18` container
  became usable after `helper_rc=0 elapsed_ns=3257775878 sql=1`; the elapsed
  time includes the required stability interval
  (`/home/ubuntu/check-0165-helper-direct-final.log`).
- `bash tool/backend_checks_local.sh invest-sql` on the shared-helper tree:
  rc 0, `rls_enumeration: 275 checks, 0 failed`, and `test:rls passed`
  (`/home/ubuntu/check-0165-invest-sql-final.log`). This VM has only local
  PostgreSQL 14, so the command necessarily exercised the Docker fallback.
- `bash tool/backend_checks_local.sh invest-postgrest`: rc 0; row-sync,
  internal-tier and realized-export disposable PostgreSQL/PostgREST harnesses
  all passed after moving their readiness to the shared helper
  (`/home/ubuntu/check-0165-invest-postgrest-final.log`).
- `bash tool/backend_checks_local.sh wellness-postgrest`: rc 0; member-row
  sync PostgREST concurrency passed, including journal retry/key-conflict,
  device/delete races, legacy direct delete ordering, never-present delete
  ordering and record delete race evidence
  (`/home/ubuntu/check-0165-wellness-final.log`).
- `bash tool/backend_checks_local.sh sentinel-live`: rc 0; the canonical
  live Sentinel suite passed through `SENTINEL LIVE POSTGREST CORE PASSED`,
  including the managed execution pause, dispatcher transport rollback,
  receipt/redispatch evidence, revocation, offboarding, audit export,
  managed-plan review reservation/read and audit-chain verification
  (`/home/ubuntu/check-0165-sentinel-final.log`).
- `bash tool/backend_checks_local.sh library-live`: rc 0; the live Library
  suite passed through recovery-envelope, upload-quota, recompaction,
  metadata-usage, replacement-cleanup, lifecycle-sweep, PostgREST, edge-object,
  sync, end-to-end, export-erasure and lifecycle checks
  (`/home/ubuntu/check-0165-library-final.log`).
- `bash tool/backend_checks_local.sh hr-advisor-live`: rc 0; all three
  external-side-effect recovery drills passed, including accepted-response-
  lost exact retry, expired/revoked reservation behavior and concurrent edge
  claim exclusion (`/home/ubuntu/check-0165-hr-final.log`).
- `DUTIVA_INVEST_BROWSER_PORT=48321 python3
  apps/invest/test/browser_signed_export.py`: rc 0, 1/1 matrix test in
  46.984 seconds. The run reused the just-built release-WASM artifact whose
  compiled loopback port was 48321 and completed all six Chromium/Firefox/
  WebKit zone cases through disposable PostgreSQL/PostgREST after the
  shared-helper readiness change (`/home/ubuntu/check-0165-browser-export-final.log`).
- Static contract: `python3 tool/ci_static_contracts_test.py` passed 19/19
  (`/home/ubuntu/check-0165-static-final3.log`).
- Mutation evidence: changing only the shared shell interval comparison from
  two seconds to zero made the dedicated static contract fail in
  `test_docker_postgres_readiness_requires_durable_sql`; the helper was
  restored byte-for-byte and the contract passed again
  (`/home/ubuntu/mutation-0165-helper-static.log`). Pointing one Python
  harness at a missing helper also made the same contract fail; the harness
  was restored byte-for-byte (`/home/ubuntu/mutation-0165-central-static.log`).
- YAML validation: `.gitlab-ci.yml` parsed successfully as a YAML mapping.
- Bash validation: `bash -n tool/backend_checks_local.sh
  tool/wait_postgres.sh` passed.
- `git diff --check` passed.

## Architectural assessment

This is validation infrastructure hardening, not a product runtime change.
The correct architectural layer is the shared test harness/CI entrypoint:
migrations and fixtures must not start until the database service is genuinely
usable. Product behavior, schemas, bindings, user-facing copy and deployment
configuration are unchanged. Synthetic passwords remain disposable fixture
configuration, not credentials.

## Boundaries

- The two-second interval is evidence-based hardening for these disposable
  PostgreSQL images, not a distributed-systems guarantee for arbitrary
  initialization scripts. Dutiva harnesses do not mount initialization
  scripts; the measured initialization window in the reproduction was far
  shorter than the interval.
- This does not prove Supabase hosted PostgreSQL behavior, production
  migrations, production deployment, physical CI runners or release
  readiness. It removes a demonstrated false-positive readiness mode from
  disposable validation.
- GitLab pipeline evidence is validated only when the controlled pipeline
  for this commit completes; this record does not infer it from local success.
- No production database, production endpoint, member data, deployment or
  merge was used.

## Final tree checks

Canonical full gates completed successfully on the final tree
(`/home/ubuntu/check-0165-gates-final.log`, exit 0). The run included the
Invest browser vault matrix, cross-product browser isolation matrix,
production-shaped Library browser matrix, signed release-WASM Invest browser
export matrix, Rust/Deno/Flutter/static/documentation gates, and ended:

```text
== all gates passed
```

`dart run tool/check_docs.dart` passed before this final section was added;
it is rerun after this edit and recorded in the commit evidence. `git diff
--check` also passed on the final tree.
