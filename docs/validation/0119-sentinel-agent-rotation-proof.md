# Validation 0119: Sentinel agent enrollment-rotation proof

Date: 2026-12-20

## Scope

This validation extends the disposable POSIX agent laboratory's device key
with canonical enrollment-rotation proof generation and verifies that proof
against the non-deployed rotation verifier endpoint in disposable
infrastructure.

It is not safe local custody replacement, production key custody, compromise
recovery by itself, renewal scheduling, dispatch, execution, network transport,
an installable agent, deployment or release authorization.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: type object 'DeviceKey' has no attribute 'enrollment_rotation_proof'
```

The backend already had a proof-bound rotation endpoint, but the disposable
agent-side primitive could not produce the required pair of signatures. Rotation
proof construction still existed only in endpoint fixtures and disposable
harness code.

## Implementation

`DeviceKey.enrollment_rotation_proof` now:

- validates lowercase rotation, tenant, asset, enrollment and invitation
  UUIDs;
- validates the lowercase 64-hex-character administrator rotation token;
- accepts only canonical positive whole-second integer strings and a freshness
  lifetime from 1 through 300 seconds;
- requires a distinct replacement `DeviceKey`;
- binds current and replacement key fingerprints plus the SHA-256 token digest
  into the exact ten-field envelope;
- signs the same ASCII LF-delimited
  `DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1` canonical bytes with both keys: the
  current key authorizes replacement and the replacement proves possession; and
- returns exactly the endpoint's `envelope`, `token`, public-key and
  dual-signature transport fields.

Rotation is identity maintenance only. The method does not replace local key
custody and does not authorize the caller to do so; safe replacement remains a
separate post-acceptance state transition.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 28 tests
  passed. Rotation coverage includes the fixed cross-runtime endpoint vector,
  exact canonical digest, malformed UUID/token/timestamp refusal, non-string
  timestamp and token refusal, leading-zero refusal, zero/negative/over-300
  second window refusal, valid 1/300-second boundaries, non-key replacement
  refusal and same-key replacement refusal.
- `bash tool/sentinel_validate.sh python`: 117 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 28 agent-laboratory tests passed.

## Mutation sensitivity

A mutation that exchanged the old and new key-fingerprint positions in the
canonical rotation field order changed both signatures and failed the fixed
cross-runtime vector test. After restoring the strict order, the same focused
test passed. This is canonical-ordering mutation sensitivity only, not SQL
authorization or safe-custody evidence.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness used the implemented agent
object for initial enrollment, rotation and post-rotation renewal proof
construction. Observed results:

- initial enrollment and first rotation each returned `200`;
- four concurrent exact rotation retries returned the same response;
- a tampered asset fact, wrong token and substituted new public key each
  returned `422`;
- PostgreSQL contained exactly one rotation row and the enrollment's current
  key fingerprint became the replacement fingerprint;
- a renewal signed by the replacement key returned `200` and stored exactly
  one replacement-key renewal row;
- attempting to rotate back to the already used old key returned `422`;
- after enrollment revocation, the exact original rotation retry reconciled
  with `200` while a new validly signed rotation returned `422`.

Observed disposable enrollment id:
`b71dcdd2-e29e-483b-8794-2853fe0655c1`; observed rotation id:
`00000000-0000-0000-0000-000000000601`. No real tenant, credential or device
was used.

## Boundary

This slice does not implement or claim:

- safe local replacement/destruction of key custody after server acceptance;
- recovery from a lost rotation response or interrupted local replacement;
- renewal scheduling, renewal persistence or recovery from a missed renewal;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- protection against a same-UID attacker, root, endpoint compromise or
  untrusted ancestor paths;
- command dispatch, execution or independent host verification;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
