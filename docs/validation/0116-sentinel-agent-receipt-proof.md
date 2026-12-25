# Validation 0116: Sentinel agent signed-receipt proof

Date: 2026-12-20

## Scope

This validation extends the disposable POSIX agent laboratory's device key
with canonical signed-receipt generation and verifies those receipts against
the non-deployed receipt verifier endpoint in disposable infrastructure.

It is not command dispatch, command execution, independent host verification,
network transport, an installable agent, deployment or release authorization.
A signed receipt is device-attributed evidence only; it is never independent
proof that protection is active or that a host state changed.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: 'DeviceKey' object has no attribute 'receipt_proof'
```

The backend already had a canonical receipt verifier and live endpoint
evidence, but the disposable agent-side primitive could not sign the receipt
transport object. Receipt construction still existed only in endpoint fixtures
and disposable harness code.

## Implementation

`DeviceKey.receipt_proof` now:

- validates lowercase receipt, tenant, command, asset and enrollment UUIDs;
- validates the lowercase 64-hex-character nonce;
- accepts only the protocol outcomes `refused`, `succeeded`, `failed`,
  `partial` and `unknown`;
- accepts only canonical positive whole-second receipt timestamps, with no
  leading zero, non-string substitution or out-of-range integer text;
- signs the ASCII LF-delimited `DUTIVA-SENTINEL-RECEIPT-V1` canonical form in
  exact field order; and
- returns exactly the endpoint's `envelope` and `signature_hex` transport
  fields.

The caller remains responsible for supplying the server-issued command
identity, nonce and honest terminal outcome. Signing does not execute the
command, consume the nonce, verify the host independently or prove current
enrollment authority; SQL remains responsible for those stateful decisions.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 20 tests
  passed. Receipt coverage includes the fixed cross-runtime endpoint vector,
  exact canonical digest, malformed UUID/nonce/timestamp refusal, non-string
  timestamp and outcome refusal, leading-zero and oversized integer refusal,
  rejection of non-protocol outcomes, acceptance of every protocol outcome and
  valid timestamp boundaries.
- `bash tool/sentinel_validate.sh python`: 109 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 20 agent-laboratory tests passed.

## Mutation sensitivity

A mutation that exchanged the command and asset positions in the canonical
receipt field order changed the signature and failed the fixed cross-runtime
vector test. After restoring the strict order, the same focused test passed.
This is canonical-ordering mutation sensitivity only, not independent proof of
SQL authorization or host state.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness first admitted a real signed
command through the actual command endpoint. It then loaded a fresh random
device identity through the laboratory's owner-only key custody, used the
implemented `DeviceKey.receipt_proof` object for positive receipt submissions,
and ran the actual receipt endpoint. Observed results:

- the first signed `partial` receipt returned `200` with receipt id
  `aaaaaaaa-0000-0000-0000-000000000201`;
- four concurrent exact retries returned the same `200` response;
- tampering with the signed outcome returned `422`;
- the same facts signed by a wrong device key returned `422`;
- a validly signed receipt for an unknown command returned `422`;
- PostgreSQL contained exactly one receipt row with the signed nonce, outcome
  and canonical digest
  `ceae3d4fcb568853fcdeb60f7cb907675a21fa982bd7a74fd78c3f5ac8a111b3`;
- after enrollment revocation, the exact retry still reconciled with `200`,
  while a new validly signed terminal receipt was refused with `422`; and
- the post-revocation database still contained exactly one receipt row.

No real tenant, credential, command execution or device was used.

## Boundary

This slice does not implement or claim:

- command signing, dispatch, polling, execution or independent verification;
- truthful outcome production by a real executor;
- renewal scheduling, renewal persistence or recovery from a missed renewal;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- protection against a same-UID attacker, root, endpoint compromise or
  untrusted ancestor paths;
- enrollment-key rotation signing or custody replacement;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
