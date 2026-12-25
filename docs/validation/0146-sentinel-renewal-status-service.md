# Validation 0146: Sentinel renewal service status integration

Date: 2026-12-20

## Scope

This validation integrates validation 0145's proof-bound enrollment-status
polling into validation 0144's disposable renewal service loop. The caller
supplies an exact polling cadence. The service uses fresh status proofs,
serializes status and renewal reconciliation through the same scheduler lock,
and acts truthfully on current control facts without inventing deletion,
recovery, remediation or production service policy.

The evidence remains disposable-laboratory evidence only. It is not a daemon,
installable service, supervisor, secure-time source, production polling or
fleet-spread policy, production transport/custody, deployment, execution
authority or independent host verification.

## Reproduction and root cause

Before implementation, the checkout reproducibly had no service integration:

```text
service status integration: MISSING
status service timing: MISSING
```

Validation 0145 could poll once only when a caller remembered to do so, while
validation 0144's service loop automated renewal without using current control
facts. The root cause was missing service composition, not a defect in the
canonical proof, endpoint, scheduler or backoff implementation.

Design review exposed one important ordering requirement before finalizing the
slice: a terminal status must not cause the service to skip a durable pending
renewal exact retry. Exact retry is evidence reconciliation, never permission
to execute a second renewal. The implementation therefore reconciles a pending
renewal first, then evaluates status. If no renewal mutation is pending, status
is evaluated before new renewal work so a non-active control fact can stop
useless automatic renewal.

## Implemented correction

`run_enrollment_status_poll` is now serialized with renewal scheduler state in
the trusted private laboratory directory. The lock remains the renewal/status
reconciliation lock; it does not claim to serialize every possible device
lifecycle operation such as rotation custody replacement.

`run_renewal_service` accepts exactly paired optional `status_submit` and
`status_timing` inputs. The timing shape is exact and caller supplied:
`initial_seconds` may be zero and `interval_seconds` must be positive. No
production cadence is invented. When configured:

- the first poll occurs after the caller's exact initial delay and later polls
  at the exact interval;
- every poll signs a fresh status identity;
- status and renewal reconciliation hold the same scheduler lock;
- fully active status facts reconcile server-approved expiry before new renewal
  work;
- expired/revoked enrollment, deletion-requested organization, or
  archived/unsupported asset stops automatic renewal with exact evidence in
  `last_enrollment_status` and without changing local enrollment state;
- status transport failure or invalid returned status does not block renewal,
  because neither proves a server control state;
- status cadence can shorten an idle renewal wake, so polling is not delayed
  merely because renewal is not due;
- a durable pending renewal exact retry is reconciled before terminal status
  is allowed to stop the loop; and
- the service reports `status_polls` and the last exact status outcome when
  polling is configured. Service behavior and result shape are unchanged when
  it is not configured.

## Regression evidence

Focused `sentinel_renewal_service_lab_test` validation passed 16/16 tests. In
addition to the prior timing/backoff/terminal/clock evidence, the new coverage
proves exact cadence validation, required transport/timing pairing, the active
versus terminal classifier, active-status expiry reconciliation before renewal,
revoked-status stop without local remediation, status transport failure not
blocking renewal, cadence-capped idle wakes, fresh proof identities, shared
scheduler-lock serialization, and pending exact-retry reconciliation before a
terminal status stop.

`python3 tool/sentinel_renewal_service_mutation_test.py` passed its unmutated
control and detected all nine mutations:

- retry backoff cap disabled;
- non-exponential retry backoff;
- terminal renewal state retried;
- idle cap disabled;
- clock regression allowed;
- pending exact retry skipped before terminal status;
- terminal status still renewing;
- status cadence not capping wake; and
- scheduler lock removed.

The existing enrollment-status mutation harness also still passed its control
and all six mutations after the polling primitive became serialized.

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against real
disposable PostgreSQL/PostgREST/Deno. The service itself submitted one fresh
status proof through the live endpoint, received fully active status, completed
the dropped-response exact renewal retry, then the drill independently proved
manual replay refusal and a fresh high-level poll. PostgreSQL held exactly
three accepted status replay-cache rows: service, manual and high-level. The
drill printed:

```text
evidence renewal_service exact_retry=true rows=1 sleeps=1 status_poll=service_integrated replay_refused=true rows=3 renewed_through=2027-01-19T18:36:56.208016+00:00
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 execution_recheck=ready/refused duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

Canonical `bash tool/sentinel_validate.sh python` passed 204/204 tests, and
canonical `bash tool/sentinel_validate.sh native` passed 18/18 isolated Linux
laboratory tests. Python compilation of the changed harnesses passed.
Canonical `bash tool/gates.sh` completed with `== all gates passed` (exit 0).

## Boundary

This is disposable service composition with caller-supplied timing. It is not
production periodic policy, daemon/installable service supervision, secure-time
evidence, power/wake integration, production transport or custody, deployment,
or release approval. A terminal status stop does not delete local enrollment
state, uninstall an agent, roll back commands, recover compromised keys or
prove independent host state. If exact renewal evidence remains transport
uncertain after a terminal stop, that uncertainty remains explicit in durable
state; this slice does not invent a negative receipt or compromise-recovery
policy. Production dispatcher/execution channels, physical-device evidence,
production migration, deployment, merge and release authorization remain open.
Managed execution flags remain off.
