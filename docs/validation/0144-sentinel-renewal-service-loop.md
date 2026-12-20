# Validation 0144: Sentinel enrollment-renewal service loop

Date: 2026-12-20

## Scope

This validation adds a disposable service-loop primitive above validation
0143's deterministic enrollment-renewal scheduler step. The loop uses a
caller-supplied timing policy to wake for due renewals, retry transport
uncertainty with bounded exponential backoff and retry jitter, stop for states
that automatic retry cannot repair, and fail closed if its clock regresses.

The evidence uses the real copied `sentinel-managed-enrollment-renewal` edge
source against disposable PostgreSQL 18 and PostgREST 14.1. The loop remains a
laboratory primitive, not an installable daemon, supervisor integration,
production wake/timer or fleet-timing policy, secure-time source, production
transport, deployment or execution authority.

## Reproduction and root cause

Before implementation, the checkout reproducibly had no automatic service
boundary:

```text
service module: MISSING
backoff policy: MISSING
service loop: MISSING
```

Validation 0143 could execute one deterministic step, but every wake and retry
still had to be invoked manually. The root cause was an incomplete agent
lifecycle automation implementation, not a defect in the scheduler step,
renewal SQL or renewal endpoint. Implementing this slice exposed no product-code
defect in those existing boundaries.

## Implemented correction

`tool/sentinel_renewal_service_lab.py` now validates one exact caller-supplied
timing shape: idle maximum, initial retry delay, maximum retry delay and retry
jitter in basis points. Inverted retry bounds, missing/extra fields, booleans
and out-of-range values fail closed.

The pure wake calculation now:

- computes the exact next due wake from the server-approved `renewed_through`
  timestamp and caller-supplied lead time, capped by the caller's idle maximum;
- does not jitter the first due wake, because this laboratory does not invent a
  production fleet-timing policy or spend the caller's lead time;
- uses bounded exponential backoff for `pending` and `invalid_acceptance`;
- applies jitter only to uncertain retry backoff and keeps the total within
  the caller's retry maximum;
- returns no automatic wait for unenrolled, expired or conflicting state; and
- rejects malformed result shapes, timestamps, unknown states, clocks and
  random fractions.

The service loop invokes validation 0143's serialized scheduler step. Terminal
unenrolled, expired and conflicting states stop because automatic retry cannot
repair them. An explicit stop request can halt before transport or sleep. A backward
clock regression raises rather than signing or scheduling from untrusted time.
Injected clock, sleeper and randomness keep the laboratory evidence
deterministic. `iteration_limit` is an explicit test boundary, not a service
failure.

The canonical live harness now uses this loop rather than manually invoking
the first two renewal steps. Its injected clock advances by the recorded sleep.
The first real endpoint acceptance is deliberately reported as lost; the loop
sleeps exactly the configured one-second initial retry delay and automatically
retries the same proof. The second acceptance commits, PostgreSQL retains
exactly one renewal row, and a following scheduler step is `not_due` without
transport.

## Regression evidence

`python3 -W error::ResourceWarning -m unittest sentinel_renewal_service_lab_test -v`
passed 9/9 tests. The cases cover exact timing shape/bounds, exact and capped
settled wakes, exponential/capped/jittered retry backoff, terminal unenrolled
and expired stops without transport or sleep, exact not-due wake to due,
lost-response exact retry backoff, invalid-acceptance bounded retry, stop-request
before transport, and clock-regression failure.

Canonical `bash tool/sentinel_validate.sh python` passed 186 tests. This
includes the service-loop tests plus the scheduler, enrollment, rotation,
receipt, dispatch, rollback and rollout suites.

`python3 tool/sentinel_renewal_service_mutation_test.py` passed its unmutated
control and detected all five mutations:

- disabling the retry backoff cap;
- making retry backoff non-exponential;
- retrying a terminal state;
- disabling the idle wake cap; and
- allowing clock regression.

Canonical `bash tool/backend_checks_local.sh sentinel-live` passed against real
disposable PostgreSQL/PostgREST/Deno and the isolated Linux namespace
laboratory. The drill printed:

```text
evidence renewal_service exact_retry=true rows=1 sleeps=1 renewed_through=2027-01-19T17:23:46.019752+00:00
evidence dispatch_transport rollback_observed=true exact_claim_rows=1 execution_recheck=ready/refused duplicate_execution_refused=true post_claim_cancel_refused=true unknown_to_terminal_receipt=true receipt_exact_retry_rows=1 redispatch_refused=true
SENTINEL LIVE DISPATCH TRANSPORT PASSED
SENTINEL LIVE POSTGREST CORE PASSED
```

In that drill the service loop automatically performed both transport attempts:
the first successful response was deliberately dropped, exactly one one-second
retry sleep was recorded, the same proof was retried, the same renewal identity
and `renewed_through` were reconciled, and exactly one renewal row existed for
the enrollment.

Python compilation of the changed harnesses and `git diff --check` passed.

## Boundary

This is still not production renewal scheduling. The caller chooses the lead
time and timing policy; no production timing, backoff, jitter or fleet-spread
policy has been decided. There is no daemon, installable service, supervisor,
power/wake integration, secure-time source, server-status polling, production
enrollment/renewal transport or deployment evidence. A sleep that returns early
can cause an early recheck, but the scheduler simply recomputes its due state;
this laboratory does not prove operating-system timer behavior.

Production credential custody, keychain/hardware-backed storage, signer-pin
provisioning and compromise recovery, production dispatcher/execution channels,
independent host verification, physical-device evidence, production migration,
deployment, merge and release authorization remain open. Managed execution
flags remain off.
