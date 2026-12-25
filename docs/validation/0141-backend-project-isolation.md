# Validation 0141: backend project and HR legacy execution isolation

Date: 2026-12-20

## Scope

ADR-0002 forbids server-side links between products by default: no
cross-project query, foreign data wrapper, replication or shared service-key
path. It also records the narrow HR/Careers shared-backend exception without
authorizing expansion. This validation makes two parts of that boundary
executable:

1. production backend inputs must not hard-code another product's concrete
   Supabase project URL and must not introduce foreign-data-wrapper, `dblink`
   or custom replication mechanisms; and
2. HR's retired Invest/Wellness/Press portal residue must not regain tables,
   auth triggers, active scheduled execution or edge-function source while its
   inventory/archive/erasure decision remains unresolved.

No live cross-project URL, foreign-data-wrapper, replication mechanism, new
legacy table, active legacy job or retired edge-function directory was found
in the current source-controlled production inputs. This slice corrects
verification/boundary defects and one wrong migration-reference comment; it
does not claim correction of an active production data leak.

## Reproduced verification defects

Before the boundary was extended, a disposable fixture containing both a
post-0263 migration that reactivated `invest-market-sync-quarter-hour` and a
returned `functions/invest-bot` directory still passed the existing HR legacy
boundary check:

```text
rc=0
legacy boundary: 44 known residue tables, no new cross-product tables
```

The existing final-database test also inspected legacy table privileges and
auth triggers but did not inspect `cron.job`, so removal of one job name from
migration 0263's retirement list was not covered by that test. Separately,
the test comment named migration 0275 although the boundary migration is
0278; that wrong fact was corrected.

## Implemented regression boundary

`tool/check_backend_project_isolation.py` scans migrations, schema snapshots
and edge-function source for all seven backend source trees. It allows a
backend to reference only its own reviewed Supabase project ref. Because
Library has no approved project, any concrete Supabase project URL in Library
production inputs is a violation until separate provisioning authorization
exists. The scanner also rejects `postgres_fdw`, `dblink`, foreign tables or
servers, and custom replication publications/subscriptions. This replication
rule is intentionally strict for new production input even though a local or
platform-managed realtime publication is not itself a cross-project copy.

`tool/backend_project_isolation_test.py` mutation-proves foreign and unknown
project refs, foreign-data wrappers, `dblink`, replication publications and a
clean same-project reference.

`backends/hr/scripts/check_legacy_boundary.py` now also rejects post-0263
migration references to the retired portals' exact job names, trigger helpers
and edge endpoints, plus any return of those retired edge-function
directories. `check_legacy_boundary_test.py` mutation-proves table, job,
trigger-helper and endpoint detection while allowing migration 0263 itself as
historical retirement evidence.

`backends/hr/supabase/tests/retired_portal_boundary.test.sql` now asserts no
active final-database cron job either has one of the retired job names or
invokes one of the retired trigger helpers/endpoints. This catches renamed
jobs as well as exact-name regressions.

The static guards are required in `tool/gates.sh` and shared-runner CI. The
HR SQL assertion runs in the disposable full migration replay.

## Regression evidence

Focused validation passed:

```text
python3 tool/check_backend_project_isolation.py
backend project isolation passed for 7 product backends

python3 tool/backend_project_isolation_test.py
Ran 8 tests ... OK

bash tool/backend_checks_local.sh hr-legacy-boundary
legacy boundary: 44 known residue tables, no new tables, jobs, trigger helpers or edge endpoints
Ran 6 tests ... OK

python3 tool/ci_static_contracts_test.py
Ran 11 tests ... OK
```

A focused disposable PostgreSQL drill seeded active legacy cron rows, applied
the unaltered 0263 retirement migration, and the new final-state assertion
passed. Repeating the drill with a mutated 0263 that omitted
`invest-market-sync-quarter-hour` failed as required with
`retired portal scheduled execution remains active`.

Canonical disposable HR validation passed:

```text
bash tool/backend_checks_local.sh hr-full-sql
 retired portal boundary passed
hr full migration replay passed
```

The final platform-wide `tool/gates.sh` run in this worktree ended
`== all gates passed`, including the new static/mutation boundary contracts in
the required gate sequence.

## Boundary

This validation proves source-controlled backend inputs and disposable final
migration state. It does not inspect the live Supabase projects, production
`cron.job`, manually created foreign data wrappers, deployed edge-function
revisions, service-key custody or provider/network configuration. It does not
inventory or erase HR legacy rows; that remains a separately approved data
decision. It does not create a Library project or approve any project ref.
No production migration, deployment, merge or release authorization occurred.
