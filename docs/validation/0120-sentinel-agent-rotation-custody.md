# Validation 0120: Sentinel agent rotation custody replacement

Date: 2026-12-20

## Scope

This validation adds crash-aware enrollment-key rotation custody state to the
disposable POSIX agent laboratory and verifies it against the non-deployed
rotation endpoint in disposable infrastructure.

It is not production keychain custody, an installable agent, automatic network
transport, renewal scheduling, dispatch, execution, deployment or release
authorization.

## Reproduction and root cause

Before implementation, the regression probe failed:

```text
AttributeError: type object 'DeviceKey' has no attribute 'prepare_rotation'
```

Validation 0119 could sign a rotation proof, but the replacement key existed
only in caller memory. A crash or lost response could strand the device without
the replacement seed, and a caller had no verified local state machine for
deciding when the active key file could safely be replaced.

## Implementation

The laboratory now has an explicit rotation custody lifecycle:

- `prepare_rotation` generates one distinct replacement key, signs the exact
  rotation proof and atomically stores the replacement seed plus proof in
  `device-ed25519.rotation` before any network submission.
- The state file is a bounded strict owner-only regular file in the trusted
  private directory. It is independently parsed and cryptographically verified
  on every use: exact shape, canonical facts, token digest, key fingerprints,
  both Ed25519 signatures and seed/replacement consistency.
- Identical preparation after interruption reconstructs and compares the exact
  deterministic proof, so the same replacement is retried rather than a second
  replacement being invented. Conflicting input, a different active key,
  malformed state, a loose file or a committed state fails closed.
- Preparation is serialized by the same private directory lock; concurrent
  processes converge on one proof and replacement.
- `pending_rotation_proof` returns the verified proof for exact retry after a
  lost response.
- `commit_rotation` first requires the endpoint's exact `rotated` acceptance
  for the pending rotation and replacement fingerprint. Only then does it
  atomically replace the active owner-only key file and remove pending state.
  Interrupted committed state can be reconciled without rotating again.
- `abort_rotation` deletes only the matching uncommitted pending replacement.
  It is for definite server refusal, withdrawal or operator abandonment; the
  primitive itself does not decide that question.
- `recover_rotation` reports `none`, `pending`, `committed` or `inconsistent`.
  A committed state left by a crash after key replacement is cleaned up;
  malformed or contradictory state is retained and never silently overwritten.
- Orphaned owner-only rotation temporary files are removed while the lifecycle
  lock is held.

The active key is never overwritten merely because a proof was signed. Server
acceptance evidence is required first.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 37 tests
  passed. Rotation custody coverage includes exact retry, process concurrency,
  owner-only state/key modes, wrong acceptance refusal, exact commit, repeated
  post-commit reconciliation, abort identity matching, pending/committed/
  inconsistent recovery, malformed JSON, cryptographic tampering, loose state,
  mismatched active key and orphaned temporary-file cleanup.
- `bash tool/sentinel_validate.sh python`: 126 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 37 agent-laboratory tests passed.

## Mutation sensitivity

Two implementation mutations were tested:

- removing the active-key/old-key check before commit allowed a pending
  replacement to overwrite unrelated active custody; the mismatched-active-key
  regression failed as intended;
- removing independent rotation-proof verification accepted a tampered
  replacement signature as pending; the cryptographic-tamper regression failed
  as intended.

After restoring both checks, the regressions passed. This is implementation
mutation sensitivity only, not SQL authorization or production-custody evidence.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness enrolled a deterministic
synthetic key held in laboratory custody, prepared rotation through
`prepare_rotation`, confirmed that a repeated preparation and
`pending_rotation_proof` returned the identical proof, submitted it, committed
the exact endpoint acceptance through `commit_rotation`, reloaded custody as
the replacement key and used that reloaded key for renewal. Observed results:

- first rotation returned `200`; local custody committed the replacement and
  recovery then reported `none`;
- four concurrent exact rotation retries returned the same response;
- a tampered asset fact, wrong token and substituted new public key each
  returned `422`;
- PostgreSQL contained exactly one rotation row and the enrollment's current
  key fingerprint became the replacement fingerprint;
- renewal signed by the reloaded replacement key returned `200` and stored
  exactly one replacement-key renewal row;
- rotate-back to the already used old key returned `422`;
- after enrollment revocation, the exact original rotation retry reconciled
  with `200` while a new validly signed rotation returned `422`.

Observed disposable enrollment id:
`ff59f82c-c0b0-4bf1-9955-438bd6cc8942`; observed rotation id:
`00000000-0000-0000-0000-000000000601`. No real tenant, credential or device
was used.

## Boundary

This slice does not implement or claim:

- production keychain, hardware-backed or encrypted-at-rest key custody;
- protection against a same-UID attacker, root, endpoint compromise or
  untrusted ancestor paths;
- automatic network transport, retry scheduling or a production service loop;
- renewal scheduling, renewal persistence or recovery from a missed renewal;
- server acceptance polling/reconciliation beyond caller-supplied exact
  acceptance evidence;
- operator policy for when abort is appropriate after uncertain network state;
- command dispatch, execution or independent host verification;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
