# Validation 0121: Sentinel agent durable renewal retry

Date: 2026-12-20

## Scope

This validation adds durable exact-retry state for enrollment renewal proofs in
the disposable POSIX agent laboratory and verifies it against the non-deployed
renewal endpoint in disposable infrastructure.

It is not automatic renewal scheduling, a service loop, production key custody,
an installable agent, dispatch, execution, deployment or release authorization.

## Reproduction and root cause

Before implementation, the regression probe failed:

```text
AttributeError: type object 'DeviceKey' has no attribute 'prepare_renewal'
```

Validation 0115 could sign a renewal proof, but that proof existed only in
caller memory. A crash or lost response forced the caller to invent a new
renewal identity without knowing whether the first proof had reached the server.
There was also no verified local state for deciding whether retry state could be
cleared.

During implementation review, tying pending renewal state to the currently
active key was identified as the wrong state model: once signed, the renewal
proof is self-contained and may need exact retry even if key rotation commits
before the renewal response is reconciled. The implementation therefore
validates the proof itself after preparation instead of treating a key change
as corruption.

## Implementation

The laboratory now has an explicit renewal retry lifecycle:

- `prepare_renewal` signs the exact renewal proof with the active key and
  atomically stores it in strict owner-only `device-ed25519.renewal` before any
  network submission.
- The bounded state file is independently parsed and cryptographically verified
  on every use: exact shape, canonical facts, freshness window, key fingerprint,
  public-key binding and Ed25519 signature.
- Identical preparation returns the same pending proof; conflicting renewal
  identity, scope or freshness input fails closed. Once prepared, exact retry is
  self-contained and can survive a concurrent key rotation.
- `pending_renewal_proof` returns verified state for a lost-response retry.
- `commit_renewal` requires the endpoint's exact `renewed` acceptance for the
  pending renewal, including a bounded ISO-8601 timestamp with an explicit
  zone, before clearing retry state. Repeating a well-formed acceptance after
  cleanup reconciles without mutation.
- `abort_renewal` deletes only the matching pending proof after definite refusal
  or operator abandonment.
- `recover_renewal` reports `none`, `pending` or `inconsistent` and cleans
  orphaned owner-only temporary files while holding the lifecycle lock.

The same explicit-zone timestamp validation was applied to rotation acceptance,
closing the reviewed gap where a malformed caller-supplied timestamp could have
cleared retry state. This remains caller-supplied acceptance evidence, not
server polling or independent schedule reconciliation.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 43 tests
  passed. Renewal coverage includes exact retry, process concurrency,
  owner-only state mode, wrong acceptance refusal, malformed timestamp refusal,
  exact commit and repeated post-commit reconciliation, abort identity matching,
  recovery, orphaned temporary cleanup, cryptographic tampering, loose state and
  exact retry/commit across an active-key change.
- `bash tool/sentinel_validate.sh python`: 132 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 43 agent-laboratory tests passed.

## Mutation sensitivity

Two implementation mutations were tested:

- removing independent renewal-proof verification accepted a tampered signature
  as pending; the tamper regression failed as intended;
- removing exact acceptance validation cleared state for the wrong renewal id;
  the commit regression failed as intended.

After restoring both checks, the regressions passed. This is implementation
mutation sensitivity only, not SQL authorization or production scheduling
evidence.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness enrolled a deterministic
synthetic key held in laboratory custody, prepared renewal through
`prepare_renewal`, confirmed that repeated preparation and
`pending_renewal_proof` returned the identical proof, submitted it, committed
the exact endpoint acceptance through `commit_renewal` and confirmed recovery
then reported `none`. Observed results:

- first renewal returned `200` and local retry state committed;
- four concurrent exact renewal retries returned the same response;
- a tampered asset fact, substituted public key and expired proof each returned
  `422`;
- PostgreSQL contained exactly one renewal row and enrollment expiry remained
  extended beyond 29 days;
- after enrollment revocation, the exact original renewal retry reconciled with
  `200` while a new validly signed renewal returned `422`.

Observed disposable enrollment id:
`a45b4897-df7f-4ead-a404-38a0e86eb5dd`; observed renewal id:
`00000000-0000-0000-0000-000000000401`. No real tenant, credential or device
was used.

The stricter acceptance timestamp validation was also revalidated through the
rotation custody disposable harness: rotation remained `200`, custody committed,
the replacement key renewed successfully and all exact-retry/refusal behavior
stayed unchanged.

## Boundary

This slice does not implement or claim:

- automatic renewal scheduling, timers, backoff, a daemon or a service loop;
- durable storage of the enrollment's current `renewed_through` schedule after
  the commit return value leaves caller memory;
- server status polling or reconciliation when the agent does not know whether
  a renewal response was received;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- protection against a same-UID attacker, root, endpoint compromise or
  untrusted ancestor paths;
- command dispatch, execution or independent host verification;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
