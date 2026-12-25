# Validation 0143: Sentinel enrollment-renewal scheduler step

Date: 2026-12-20

## Scope

This validation adds the disposable agent's deterministic enrollment-renewal
scheduling step and exact non-deployed edge transport. The step decides whether
one durable server-approved enrollment schedule is unenrolled, not due, due or
expired; prepares at most one same-scope renewal proof; submits that exact proof;
and commits only exact endpoint acceptance. It is a laboratory primitive, not a
daemon, installable service, production timer, backoff/jitter policy, production
transport, deployment or execution authority.

The evidence uses the real copied `sentinel-managed-enrollment-renewal` edge
source against disposable PostgreSQL 18 and PostgREST 14.1. It is not production
Supabase, production network or physical-device evidence.

## Reproduction and root cause

Before implementation, the checkout reproducibly had no scheduler boundary:

```text
scheduler module: MISSING
prepare_scheduled_renewal: MISSING
```

The durable renewal proof and server-approved schedule already existed, but no
agent-side primitive ordered due calculation, pending-proof precedence,
submission and exact acceptance reconciliation. The root cause was an incomplete
agent lifecycle implementation, not a defect in migration 0031's renewal
admission logic. Implementing this slice exposed no product-code defect in that
existing SQL or endpoint logic.

## Implemented correction

`DeviceKey.prepare_scheduled_renewal` now prepares one scheduled renewal under
the existing private lifecycle lock. A same-scope durable pending proof is
returned unchanged even if the caller supplies fresh replacement facts, because
that proof is the only exact reconciliation evidence for a possibly lost
response. Conflicting pending scope and malformed identities or freshness windows
fail closed. When the scheduler supplies the schedule used for its due decision,
the exact schedule is rechecked under the lifecycle lock before a new proof is
created. Implementation review exposed a race in the first version of this
slice: one caller could read a due schedule before a concurrent renewal commit
and then create a second renewal identity from stale state. The whole-step
scheduler lock serializes competing scheduler callers, while the locked schedule
recheck detects an acceptance that advanced the schedule before proof creation;
this matters because a renewal of a long-lived enrollment can leave the expiry
unchanged. A regression proves the stale schedule-advancing decision cannot
create the second identity, and concurrent successful scheduler steps serialize
to one submission. Preparation still creates no timer, service loop or network
submission.

`tool/sentinel_renewal_lab.py` now implements one deterministic scheduler step.
A strict owner-only file lock serializes the complete step in one trusted
laboratory directory, including transport uncertainty and acceptance commit, so
concurrent scheduler callers cannot turn a long-lived enrollment whose expiry
does not advance into competing renewal identities. Within that serialized
step:

- unenrolled and not-due states do not use transport;
- an expired enrollment without a pending proof is reported as expired and no
  proof the server must reject is invented;
- an existing pending same-scope proof is retried before any new proof is
  considered, even if the local schedule is no longer due;
- conflicting pending scope stops as `conflicting_state` before transport;
- transport failure or refusal returns `pending` and never clears durable state;
- malformed or conflicting acceptance returns `invalid_acceptance` and preserves
  the same exact retry proof; and
- only exact acceptance advances the server-approved schedule and clears retry
  state through the existing atomic `commit_renewal` boundary.

The matching disposable transport requires HTTPS except loopback HTTP test
transport, refuses credentials/query/fragment-bearing endpoints, never follows
redirects, bounds responses to 2,048 bytes and accepts only the exact
`{status, renewal_id, renewed_through}` shape for the requested renewal with a
strict RFC 3339 timestamp. `None` means the acceptance outcome is unknown; it is
never treated as proof that the server did not accept the submission.

The canonical live Sentinel harness now starts the real renewal edge function,
uses a rollback enrollment close enough to expiry to be due, submits one valid
proof while deliberately dropping its successful response, verifies that the
same exact proof is retried, confirms one PostgreSQL renewal row and one
consistent `renewed_through`, and verifies that a following scheduler step is
`not_due` without reusing transport.

## Regression evidence

`python3 -W error::ResourceWarning -m unittest sentinel_renewal_lab_test -v`
passed 13/13 tests. The cases cover exact due/not-due/expired boundaries,
no-transport unenrolled and not-due states, expired enrollment behavior, durable
proof preparation before transport failure, lost-response exact retry, invalid
acceptance preservation, conflicting pending scope, pending-proof precedence,
four concurrent first scheduler steps converging on one proof, four concurrent
successful steps serializing to one transport submission, stale-schedule
second-identity refusal, exact response shape/timestamp/identity/oversize
refusal and endpoint URL boundaries.

Canonical `bash tool/sentinel_validate.sh python` passed 177 tests. This includes
the new scheduler tests plus the existing enrollment, rotation, receipt,
dispatch, rollback and rollout suites.

Canonical `bash tool/sentinel_validate.sh native` passed 18/18 isolated Linux
namespace tests, confirming that the enrollment-key custody change did not
regress the signed firewall, interruption or rollback laboratory behavior.

`python3 tool/sentinel_renewal_mutation_test.py` passed its unmutated control
and detected all five mutations:

- disabling the locked stale-schedule recheck;
- clearing pending state after transport failure;
- inventing a proof after enrollment expiry;
- accepting a response for the wrong renewal identity; and
- accepting plaintext HTTP for a non-loopback remote endpoint.

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against real
disposable PostgreSQL/PostgREST/Deno and the isolated Linux namespace
laboratory. The final drill printed:

```text
evidence renewal_scheduler exact_retry=true rows=1 renewed_through=2027-01-19T17:06:08.124052+00:00
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 execution_recheck=ready/refused duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

A second consecutive final canonical live run also passed. In each final run the
deliberately dropped first acceptance and the retried acceptance produced the
same renewal identity and `renewed_through`, PostgreSQL contained exactly one
renewal row, local pending state cleared only after exact acceptance, and the
settled scheduler step returned `not_due` without calling transport.

One earlier uninstrumented live attempt returned no acceptance for the first
renewal submission before the harness preserved response details. Its temporary
edge log was cleaned by the harness, so the exact transient status could not be
established; that run is not counted as acceptance evidence. The final harness
now captures the exact status and body if the first acceptance fails. The two
passing final runs are the evidence used here, and the scheduler's correct
answer to any transport uncertainty remains durable `pending` exact retry.

Canonical `tool/gates.sh` completed with exit 0 and `== all gates passed` for
the implementation tree. Python compilation of the changed harnesses and
`git diff --check` also passed.

## Boundary

This is still not automatic renewal scheduling. There is no daemon, installable
service, supervisor integration, wake/timer strategy, backoff/jitter policy,
server-status polling or production enrollment/renewal transport. The scheduler
step depends on the caller supplying a clock and lead time; production timing
policy remains undecided. Proof signing time can be wrong if the host clock is
wrong, and this laboratory does not solve secure time.

The endpoint and SQL behavior remain non-deployed prerequisites. Production
credential custody, keychain/hardware-backed storage, signer-pin provisioning
and compromise recovery, production dispatcher/execution channels, independent
host verification, physical-device evidence, production migration, deployment,
merge and release authorization remain open. Managed execution flags remain off.
