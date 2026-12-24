# Validation 0131: Sentinel signed loopback rollback

Date: 2026-12-20

## Scope

This validation adds and proves the next narrow firewall recovery primitive:
a signed, typed rollback of the disposable laboratory's exact loopback service
drop. It remains confined to the isolated POSIX/nftables laboratory and is not
production rollback, uninstall, agent removal or execution authorization.

## Reproduction and root cause

Before this slice, the only immutable managed firewall policy was version 1,
`loopback_service_drop`. A correctly shaped version-2 rollback payload was not
a registered policy and the device laboratory refused it at input validation:

```text
parse_loopback_firewall_parameters('host_firewall', '2', rollback_payload)
# previously: None
```

The backend regression likewise treated policy version 2 as undefined. The
core's managed-plan reader accepted only the version-1 drop format, and the
review UI had only forward-drop wording. The root cause was not a missing
recommendation: the typed policy registry, device parser, core fail-closed
reader, review copy and native recovery adapter had only the first forward
operation.

One harness defect was also reproduced during implementation: two signed work
fixtures initially shared `command-work.json`, so the rollback fixture overwrote
the forward-drop fixture. Fixture names are now explicit; this was laboratory
harness state, not product key or command state.

Two real recovery defects were then reproduced. First, in both the existing
forward-drop adapter and the new rollback adapter, a durable `partial` outcome
was defined as reconciliable but recovery returned it immediately without
re-checking later host/connectivity evidence. The pre-fix regression run
therefore produced `partial` instead of `observed` for both operations after
the missing evidence became available. The root cause was an overly broad
terminal-state fast path in recovery, not permission to execute again.
Second, after a partial forward drop was rolled back while management evidence
was still degraded, a later positive recovery pass still produced `partial`
instead of `failed`: the failure-closure branch required residual policy state
from the same pass even though the durable partial outcome already proved that
mutation had occurred. Both defects are fixed without reexecuting signed work.

## Implemented correction

Migration 0068 registers immutable host-firewall policy version 2,
`DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1`, whose operation is exactly
`loopback_service_drop_rollback`. The same canonical LF-delimited parameter
bytes, fixed order, decimal spelling, port ranges, trailing newline and distinct
service/management port rules apply. Version 1 still accepts only the forward
drop and version 2 only the rollback.

The disposable agent parser mirrors that exact version/operation binding. The
core managed-plan reader accepts only the exact version/format/operation pairs
and still fails closed on cross-binding, tampering or unknown policy shapes.
The Sentinel review surface now describes a rollback as a rollback in English
and French instead of incorrectly calling it a drop.

The isolated native laboratory now has a signed rollback adapter with these
rules:

- only first-begin signed work may enter the adapter; exact retry is never
  execution permission;
- the laboratory table must contain exactly the approved loopback service-drop
  shape before mutation;
- a table containing extra or unknown laboratory rules is refused rather than
  deleted outside the approved parameters;
- an already absent target with positive connectivity evidence is recorded as
  failed rather than falsely reported as a rollback performed by this command;
- the mutation is the single atomic deletion of the exact laboratory table;
- closure requires absence of that table plus positive service and management
  connectivity evidence;
- interruption recovery never deletes again. Verified absence/connectivity can
  close as observed; verified continued exact drop/connectivity can close as
  failed; unknown or unverifiable state remains in its current nonterminal
  unknown/partial state. A later recovery pass may close durable partial
  evidence only through positive observation, never through reexecution; and
- receipt outcomes continue to derive only from the durable journal.

## Regression evidence

- `python3 tool/sentinel_agent_lab_test.py`: 68/68 passed.
- `python3 tool/sentinel_linux_firewall_lab.py`: 18/18 passed, including:
  - signed forward drop followed by signed rollback in one persistent isolated
    namespace;
  - direct in-process exact retry refusal before any second execution;
  - process-level exact retry refusal after restart;
  - unknown/extra laboratory table state recorded as `refused`;
  - already absent target recorded as `failed`;
  - crash after begin, mutation marker and validation each reconciling to
    `failed` when the exact drop verifiably remains;
  - crash after deletion reconciling to `observed`;
  - correct signed receipt outcomes for those terminal states;
  - durable partial forward-drop and rollback outcomes later closing as
    `observed` through positive evidence without reexecution; and
  - a partial forward drop whose recovery rollback completes under degraded
    evidence later closing as `failed` once connectivity is positive.
- `python3 tool/sentinel_rollback_mutation_test.py`: 5/5 mutations detected
  (`exact_retry_executes`, `unknown_policy_state_deleted`,
  `rollback_delete_skipped`, `partial_recovery_stuck` and
  `partial_rollback_failure_stuck`).
- Canonical `bash tool/backend_checks_local.sh sentinel-sql` passed. Its SQL
  regression now proves version-2 grant, exact typed plan creation, approval,
  review reservation, proof-bound command admission and exact admission retry
  on an isolated organization/asset/enrollment. It also proves the administrator
  read model exposes the rollback policy version, exact parameter format and
  digest, and that a rollback command cannot be rebound to the forward-drop
  policy version.
- Canonical `bash tool/backend_checks_local.sh sentinel-live` passed through
  disposable PostgreSQL/PostgREST/core integration.
- Canonical `bash tool/backend_checks_local.sh sentinel-deno` passed: 78 tests,
  99 steps.
- `cargo test -p dutiva-core --features sentinel`: 137 passed, including exact
  rollback read acceptance and version/format/operation cross-binding refusal.
- Sentinel Flutter tests: 72/72 passed, including bilingual rollback review
  wording.
- `python3 -m py_compile` passed for the changed Python harnesses.
- `python3 tool/sentinel_migration_contract_test.py`,
  `python3 tool/migration_contract_scanner_test.py` and
  `python3 tool/sentinel_config_test.py` passed.
- `dart run tool/gen_strings.dart --check` passed.
- `dart run tool/fr_review.dart --check` passed after cataloguing the new
  self-authored French string.
- Full `tool/gates.sh` passed, including formatting, clippy, cargo tests,
  cargo-deny, WASM clippy, product-feature composition, Flutter analysis/tests,
  browser speech evidence, generated catalogue/docs checks and static backend
  contracts.

## Boundary

This is disposable laboratory evidence only. It does not establish production
rollback, production uninstall, agent removal, production package provenance,
production transport, production credential custody, installable or supervised
agent behavior, physical-device evidence, independent remote host verification,
a production execution channel, deployment, migration application, merge or
release authorization. The laboratory inspects and deletes only its own exact
`sentinel_lab` table; it does not claim to classify or repair a production
host's complete firewall state. Automatic retry of partial or unknown outcomes
remains prohibited. Signer initial-pin provisioning, authenticated revocation
artifact distribution, rotation distribution and compromise recovery remain
separate unresolved prerequisites.
