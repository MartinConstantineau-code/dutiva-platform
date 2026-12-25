# Validation 0122: Sentinel enrollment expiry for renewal scheduling

Date: 2026-12-20

## Scope

This validation adds a narrowly granted verifier lookup for enrollment expiry
and returns that timestamp from the non-deployed device enrollment endpoint.
It supplies the server timestamp needed as input to future renewal scheduling.

It is not automatic renewal scheduling, a service loop, production deployment,
network transport, command dispatch, execution or release authorization.

## Reproduction and root cause

Before implementation, the focused endpoint regression failed because the
enrollment response contained only:

```json
{"status":"enrolled","enrollment_id":"00000000-0000-0000-0000-000000000004"}
```

and lacked `enrolled_through`. The device could enroll but had no
server-authoritative expiry from which to schedule renewal. Inferring the
backend's 30-day interval on the device would duplicate a server rule and be
vulnerable to clock and policy drift.

## Implementation

Migration 0066 adds `sentinel_managed_enrollment_expiry` as a stable
security-definer implementation behind a security-invoker public wrapper. It:

- accepts exact organization, asset and enrollment scope;
- returns only the row's `expires_at`;
- returns null for mismatched or absent scope;
- keeps direct table privileges revoked; and
- is executable only by the dedicated `sentinel_enrollment_verifier`, not
  anonymous, authenticated, broad service, command verifier, receipt verifier,
  dispatcher or audit-exporter principals.

The enrollment endpoint performs the expiry lookup only after the existing
proof verification and atomic consumption/reconciliation. A missing,
malformed or failing lookup returns `verifier_unavailable` rather than
inventing a timestamp. Because consumption is exact-retry safe, a caller can
retry the same proof if this subsequent lookup fails. The successful response
is exactly `status`, `enrollment_id` and `enrolled_through`.

The timestamp is scheduling input only. It is not evidence that the device is
healthy, connected, authorized for commands or capable of execution.

## Regression evidence

- Focused Deno endpoint suite: 6/6 steps passed, including exact two-RPC
  ordering/arguments, malformed success refusal, expiry lookup failure/null/
  malformed timestamp refusal, prior proof/schema/refusal behavior and both
  rate-limit boundaries.
- Canonical Sentinel SQL validation passed, including migration rollback. The
  deliberate public API allowlist/count assertions were updated for this
  reviewed RPC; the suite verifies exact privileges, stable volatility, empty
  fixed search paths, no enrollment table privileges and exact/mismatched-scope
  lookup behavior as `sentinel_enrollment_verifier`.
- `python3 tool/sentinel_migration_contract_test.py`: 4/4 passed.
- `python3 tool/sentinel_config_test.py`: 1/1 passed.
- Complete Sentinel Deno suite: 78 tests / 96 steps passed.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness used the real endpoint and
migration. Four concurrent identical enrollment submissions all returned the
same exact three-field response. `enrolled_through` parsed as a timestamp with
an explicit zone and matched PostgreSQL `expires_at` to microsecond precision.
Wrong-token and conflicting-key submissions returned `422`, an exact retry
after invitation expiry still reconciled with `200`, and exactly one enrollment
row existed.

Observed disposable enrollment id:
`596de273-0b29-47d3-9837-64c4e7eb332c`. No real tenant, credential or device
was used.

## Boundary

This slice does not implement or claim:

- agent-side durable enrollment schedule storage or renewal due calculation;
- automatic renewal scheduling, timers, backoff, a daemon or a service loop;
- server status polling or reconciliation when the agent does not know whether
  a response was received;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- command dispatch, execution or independent host verification;
- an installable, supervised or physically tested device agent;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
