# Validation 0133: Sentinel transported signed receipt

Date: 2026-12-20

## Scope

This validation closes the reproducible evidence chain for the disposable
dispatcher-transported rollback execution in validation 0132. The canonical
live harness now transports the exact signed work package, executes it in the
isolated Linux namespace, derives the truthful terminal outcome from the
agent's durable journal, signs that outcome as a device receipt, submits the
receipt through the real non-deployed Deno endpoint to real migrated
PostgreSQL/PostgREST, and proves that terminal evidence blocks automatic
redispatch.

This is validation-harness implementation. It does not create production
transport, production key custody, an installable agent or independent host
verification.

## Reproduction and root cause

Before this slice, the canonical live drill ended after duplicate-execution
refusal and post-expiry journal reconciliation. It never exercised the real
receipt endpoint for the transported work, never committed the agent's durable
signed retry state after server acceptance, and never proved that receipt
evidence prevented further dispatch. Validation 0126 had already established
the receipt endpoint and agent primitive separately, but that evidence was not
part of the repeatable end-to-end dispatcher-transport drill.

The root cause was incomplete validation integration, not a newly reproduced
backend defect. Extending the canonical drill and running it against the real
copied endpoint exposed no product-code defect in the receipt lifecycle.

## Implemented correction

`backends/sentinel/supabase/tests/sentinel_live_postgrest.py` now copies,
configures and starts both real non-deployed edge handlers used by the drill:

- `sentinel-managed-dispatch`, with the narrow `sentinel_dispatcher` verifier
  role and internal dispatch secret; and
- `sentinel-managed-receipt`, with the narrow `sentinel_receipt_verifier` role.

After the signed rollback reaches `observed`, the POSIX agent laboratory:

1. prepares one exact canonical signed receipt for outcome `succeeded` using a
   distinct synthetic receipt id and fresh random one-use receipt nonce;
2. reproduces the same durable signed bytes on exact local retry before any
   server acceptance is committed;
3. submits that exact proof through two concurrent-thread endpoint calls;
4. requires both calls to return the same recorded receipt acceptance while
   PostgreSQL contains exactly one terminal receipt row with the enrolled
   device key fingerprint;
5. commits local receipt retry state only after exact server acceptance and
   verifies that no pending retry remains; and
6. repeats the dispatcher request and requires `422 {"error":"refused"}` while
   the original single dispatch claim remains unchanged.

The harness's HTTP helper is bounded, never follows redirects, and preserves
refusal status instead of treating transport refusal as success.

## Regression evidence

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against
disposable PostgreSQL/PostgREST/Deno and printed:

```text
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 duplicate_execution_refused=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
```

That drill included the previously established transport facts: exactly one
claim across correct transport retry, rollback journal closure to `observed`,
duplicate execution refusal, and post-expiry exact evidence reconciliation.
The new receipt facts were:

- exact local receipt preparation reproduced byte-identical proof state before
  server acceptance;
- two endpoint submissions of that exact proof both returned
  `200 {"status":"recorded","receipt_id":"00000000-0000-0000-0000-0000000000e3"}`;
- PostgreSQL contained exactly one receipt row for the command/receipt,
  outcome `succeeded`, and the enrolled device key fingerprint;
- local receipt retry state committed only after exact acceptance and no
  pending retry remained;
- a later dispatcher request returned `422 {"error":"refused"}`; and
- the dispatch-claim count remained exactly one.

Related regression suites also passed:

- canonical `bash tool/backend_checks_local.sh sentinel-deno`: 78 tests,
  99 steps;
- canonical `bash tool/backend_checks_local.sh sentinel-sql`, including
  `MANAGED AUTHORITY RACE PASSED` and `MANAGED MIGRATION ROLLBACK PASSED`; and
- `PYTHONPATH=tool python3 tool/sentinel_agent_lab_test.py`: 68/68.
- `python3 -m py_compile` passed for the changed live harness, `git diff --check`
  passed, and full `tool/gates.sh` passed.

## Boundary

A signed receipt remains device-attributed evidence only. It is not independent
proof that host state changed, and endpoint acceptance does not verify the
firewall. The drill proves database receipt exactness and redispatch refusal in
disposable infrastructure; it does not prove production dispatcher service
identity, credential custody, execution-channel routing, verified TLS or
deployment, installable/supervised agent behavior, physical-device recovery,
production rollback/uninstall, signer-pin provisioning or revocation
distribution, independent remote host verification, production migration,
deployment, merge or release authorization.
