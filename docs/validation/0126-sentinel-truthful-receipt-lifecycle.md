# Validation 0126: Sentinel truthful outcomes and signed receipt lifecycle

Date: 2026-12-20

## Scope

This validation connects the disposable signed firewall execution chain to a
truthful local outcome taxonomy and a durable signed-receipt transport
lifecycle. The disposable agent now records clean executor truth as
`refused`, `failed` or `partial`; restart uncertainty remains `unknown`;
positive independent observation alone closes work as `observed`; and receipt
outcomes are derived from that journal rather than caller-controlled copy.

A new receipt identity receives a fresh random one-use nonce, is canonically
signed, and is written to owner-only durable retry state before network
submission. Exact transport retry preserves the same receipt, nonce, outcome,
timestamp and signature. Commit requires exact `{status, receipt_id}`
acceptance evidence. Tampered or loose retry state is inconsistent rather than
trusted. Enrollment-key rotation does not invalidate the already signed exact
retry object.

This remains disposable laboratory evidence only. It is not production
execution authority, production transport, an installable agent, production
key custody, rollback/uninstall, independent remote host verification or
release approval.

## Reproduction and root cause

Two concrete defects were reproduced before correction.

First, after a signed receipt was recorded and the enrollment key rotated, the
real disposable PostgreSQL/PostgREST/Deno chain returned:

```text
post_rotation_exact_retry 422 {'error': 'refused'}
```

The endpoint looked only at the current device key before verifying the
signature. SQL likewise compared the presented fingerprint with the current
enrollment key before exact immutable receipt reconciliation. Rotation
therefore erased acknowledgement of evidence already admitted under the prior
key, even though migration 0032 preserves that historical public key.

Second, the first local receipt implementation reused the command digest as
the receipt nonce. A fixture progression reproduced:

```text
terminal_followup_receipt None
AssertionError: terminal outcome cannot be receipted after nonterminal evidence
```

Because the server enforces enrollment-wide nonce uniqueness, treating the
command digest as the one-use receipt nonce meant a truthful `partial` or
`unknown` progress receipt could consume the command's only receipt nonce and
prevent later terminal evidence. Receipt nonce replay protection and command
identity binding are separate requirements.

Third, a thread race in the first executor-outcome implementation intermittently
returned `[True, False]` for two identical terminal outcome recordings. The
method read mutable state in a deferred transaction before updating it. Exact
reconciliation is now serialized with `BEGIN IMMEDIATE`; repeated identical
outcome evidence converges while conflicting terminal states remain unable to
overwrite one another.

## Implementation

### Local truthful outcome and receipt lifecycle

`Journal.record_executor_outcome` records exact executor outcomes under an
immediate SQLite write transaction, so concurrent exact outcome recording
converges without overwriting terminal evidence. `record_independent_observation` is the only
positive path to `observed`. `run_record` exposes the exact durable
digest/state pair used by receipt preparation.

The signed firewall executor now records:

- registered-policy parameter mismatch as `refused`;
- clean pre-mutation baseline/setup failure as `failed`;
- exact firewall mutation with incomplete evidence as `partial`;
- absent post-mutation table evidence as `failed` when that negative fact is
  known; and
- positive exact kernel/service/management evidence as `observed`.

Uncertain interruption remains unresolved/unknown for recovery rather than
fabricating success.

`DeviceKey.prepare_receipt` derives the outcome only from the exact journal
state, generates a fresh random 256-bit lowercase-hex one-use nonce for each
new receipt identity, verifies enrolled tenant/asset/enrollment scope, writes
the signed proof to owner-only state atomically, independently verifies that
state when read, and exact retries that proof. `pending_receipt_proof`,
`recover_receipt`, `commit_receipt` and `abort_receipt` implement the local lifecycle without
network submission or host-verification claims.

### Exact retry after key rotation

Migration 0067 replaces the receipt recording boundary so exact immutable
receipt reconciliation happens before the current-key check. New evidence
still requires the current enrolled key. It also adds the narrow verifier-only
`sentinel_managed_receipt_exact_key` lookup, which returns historical public
key evidence only for one fully exact immutable receipt row.

The receipt endpoint first tries the current key. If that verification fails,
it computes only the canonical digest, asks SQL for the exact immutable
receipt's historical key, verifies the complete signature again with that key,
and passes the retired fingerprint to the authoritative recording RPC. SQL
still decides exact retry versus new-evidence refusal. Altered receipt facts
have no lookup row, and a rotated-out key cannot add new evidence.

## Regression evidence

- `python3 tool/sentinel_agent_lab_test.py`: 62/62 passed, zero skipped.
- `python3 tool/sentinel_linux_firewall_lab.py`: 12/12 passed, zero skipped.
- Focused Deno endpoint tests: 12/12 steps passed, including rotated exact
  retry, no authority without immutable evidence, malformed exact-key evidence
  and the exact verifier-role RPC argument list.
- Canonical `bash tool/backend_checks_local.sh sentinel-live`: passed against
  disposable PostgreSQL/PostgREST, including existing managed product-live
  regressions and audit verification.
- Canonical `bash tool/backend_checks_local.sh sentinel-sql`: passed,
  including migration rollback and authority-race suites. SQL regressions
  prove historical exact-key lookup, altered-fact non-matches, exact receipt
  retry after rotation and refusal of new evidence signed by the rotated-out
  key. The deliberate public API allowlist was updated for the new narrow RPC.

## Mutation sensitivity

Four targeted mutations were applied one at a time and every mutation was
detected (4/4):

1. replacing random receipt nonces with a fixed nonce;
2. misreporting positive observation as `failed` receipt truth;
3. omitting the endpoint's historical exact-key fallback; and
4. removing SQL's current-key restriction for new receipt evidence.

The first two were caught by the agent suite, the third by focused Deno tests,
and the fourth by canonical Sentinel SQL. Original files were restored
byte-for-byte.

## Disposable live evidence

A disposable PostgreSQL 18/PostgREST 14.1/Deno harness used real command
admission, dispatch claiming/recheck/work lookup, isolated-namespace signed
loopback-firewall execution, the real receipt endpoint and owner-only local
receipt state. It proved:

- actual signed execution reached `observed`;
- the prepared receipt outcome was `succeeded` without caller outcome control;
- the first submission and exact retry both returned
  `{"status":"recorded","receipt_id":"dddddddd-0000-0000-0000-000000000940"}`;
- duplicate execution remained refused because exact retry is reconciliation,
  not execution permission;
- journaled `unknown` evidence was submitted through the real signed endpoint,
  exact-retried, committed, and later followed by a new signed `succeeded`
  receipt for the same command with a different random nonce;
- journaled `partial` evidence was submitted through the real signed endpoint
  and stored as `partial`;
- partial/unknown outcome evidence continued to block automatic redispatch;
  and
- audit outcome order, verifier actor roles, hash-chain linkage and export
  verification remained exact.

A second live rotation harness then rotated the enrollment key after the
receipt was recorded. Before the fix the exact retry returned `422`; after the
fix the same real endpoint returned:

```text
post_rotation_exact_retry 200 {'status': 'recorded', 'receipt_id': 'dddddddd-0000-0000-0000-000000000940'}
```

No real tenant, credential, production network, physical device or production
host firewall was touched.

## Boundary

This slice does not implement or claim:

- production transport, production execution enablement or deployment;
- production keychain custody, an installable/supervised agent or physical
  device evidence;
- execution-time server revalidation integrated into a real production
  execution channel;
- independent remote verification that host state changed;
- rollback/uninstall of the applied firewall policy as a managed operation;
- kernel/power interruption drills for the newly connected signed-work path;
- automatic renewal timing policy, timers, backoff or daemon behavior; or
- release authorization.

A signed receipt is device-attributed evidence only. It is never independent
proof that a host state changed.
