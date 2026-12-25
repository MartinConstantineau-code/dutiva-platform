# Validation 0118: Sentinel agent verified-command replay state

Date: 2026-12-20

## Scope

This validation integrates agent-side signed-command verification with the
disposable POSIX laboratory's durable run journal. It proves that one verified
command identity and exact canonical digest converge safely across restart,
threads and processes, and that altered reuse is refused before any future
execution integration.

It is not dispatch, execution, tenant authority, signer-registry lookup,
independent host verification, network transport, an installable agent,
deployment or release authorization.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: 'Journal' object has no attribute 'begin_verified_command'
```

Validation 0117 could verify a signed command transport, and the pre-existing
journal could persist synthetic fixture digests, but no implementation bound a
cryptographically verified command digest to durable local replay state. A
future caller could have verified one fact and accidentally persisted or
retried another.

## Implementation

`Journal.begin_verified_command` now:

- first calls `verified_command_digest` and refuses every verification failure;
- uses the verified command id and canonical command digest, not a separate
  caller-selected digest;
- starts an immediate SQLite write transaction in the owner-only journal;
- refuses while terminal local offboarding state exists;
- returns `begun` only after newly persisting the exact command as `applying`;
- returns `exact_retry` with the already persisted state only when both the
  command identity and canonical digest match exactly;
- refuses altered digest reuse of the same command identity;
- preserves the laboratory's one-unresolved-command serialization rule; and
- never treats exact retry as permission to execute a duplicate.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 26 tests
  passed. Verified-command replay coverage includes restart exact retry,
  altered validly signed reuse refusal, four-thread convergence to one `begun`
  plus three exact retries, three-process convergence to one `begun` plus two
  exact retries, unresolved-work serialization, exact retry after observation,
  invalid-signature refusal, expired-command refusal and offboarding refusal.
- `bash tool/sentinel_validate.sh python`: 115 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 26 agent-laboratory tests passed.

## Mutation sensitivity

A mutation that stopped comparing the persisted digest before treating an
existing command as an exact retry falsely returned `exact_retry` for a
validly signed altered command. The regression test failed with that false
success. After restoring the digest comparison, the same test passed. This is
replay-comparison mutation sensitivity only, not execution or server-authority
evidence.

## Disposable integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness again constructed and
admitted a real signed command. Before endpoint admission, the implemented
journal integration:

- accepted the exact verified command once as `begun` with command digest
  `4676bbd0938e8f0326aa993c00df0b0dd3a24f5cdd3313973fb2bef30e71e5b0`;
- reconciled a reopened journal retry as `exact_retry` in `applying` state;
- refused a validly signed altered command reusing the same command identity;
- then saw the real command endpoint return `200` on first admission, reconcile
  four concurrent exact retries, store exactly one command, return `422` for a
  tampered parameter submission and return `403` for a wrong internal caller
  secret.

No real tenant, credential, dispatch service, execution or device was used.

## Boundary

This slice does not implement or claim:

- command polling, dispatch, execution or independent host verification;
- signer-registry lookup, tenant authority or approval revalidation by the
  agent;
- truthful outcome production by a real executor;
- recovery of an interrupted real command effect;
- renewal scheduling, renewal persistence or recovery from a missed renewal;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- enrollment-key rotation signing or custody replacement;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
