# Validation 0124: Sentinel agent command-work binding

Date: 2026-12-20

## Scope

This validation binds a complete dispatcher work package to the disposable
agent's enrolled scope, active device key and durable replay journal before any
future execution integration.

It is not network dispatch, server revalidation at execution time, command
execution, independent host verification, an installable agent or production
transport.

## Reproduction and root cause

Before implementation, the focused regression failed with:

```text
AttributeError: type object 'DeviceKey' has no attribute 'accept_command_work'
```

Validation 0117 verified the cryptographic command envelope and validation
0118 consumed replay state, but the caller still supplied loose pieces. A
complete dispatcher package could therefore be accidentally or maliciously
reassembled with the wrong device key, a mismatched enrollment scope, swapped
signer/device key material or inconsistent public-key fingerprints. The
cryptographic signature alone does not prove that the command belongs to this
device and enrolled asset scope.

## Implementation

`DeviceKey.accept_command_work` now requires the exact seven-field dispatcher
work shape:

- canonical command envelope;
- command signature;
- approved parameter bytes;
- device public key and fingerprint; and
- signer public key and fingerprint.

It fails closed unless both public-key fingerprints match their keys, the
device key and fingerprint exactly match the active owner-only enrollment key,
and the envelope's tenant, asset and enrollment exactly match the validated
local enrollment schedule. These checks are serialized with rotation and
schedule custody by the private directory lock. Only then is the canonical
signature, payload digest and freshness verified and passed to the durable
replay journal.

A new exact command is recorded once as `begun`; exact retries converge as
`exact_retry`; altered reuse, malformed work, wrong scope, wrong device,
mismatched fingerprints, bad payload/signature, expired freshness or missing
schedule evidence returns no execution intent. Terminal offboarding continues
to block new intent through the existing journal rule.

This binding is still only local intent. It does not revalidate server-side
tenant authority at a later execution instant, transmit anything, execute the
parameters or independently observe host state.

## Regression evidence

- `python3 sentinel_agent_lab_test.py`: 53/53 passed, zero skipped.
- New coverage includes exact begin/retry behavior, durable journal state,
  wrong-device refusal with correctly matching replacement fingerprints,
  correctly re-signed tenant/asset/enrollment scope substitutions, malformed
  or extra work fields, mismatched signer/device fingerprints, bad payload,
  bad signature, missing envelope fields, expired freshness, missing schedule
  state and four-thread exact-retry convergence.
- Existing enrollment, renewal, rotation, receipt, command, replay, journal
  and offboarding regressions remain green in the same run.

## Mutation sensitivity

Three targeted mutations were applied one at a time and the complete 53-test
suite was run after each:

1. removing active-device binding;
2. removing enrolled tenant/asset/enrollment scope binding; and
3. removing signer public-key fingerprint verification.

Every mutation was detected by a failing suite (3/3). The original file was
restored byte-for-byte after the probe. In particular, the scope regression
re-signs the altered envelope, so the test isolates scope binding rather than
passing only because the old signature becomes invalid.

## Disposable command-chain integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness used the real command
admission, dispatch-claim, authority-recheck and work-package SQL/edge path.
The preflight endpoint returned `verified_at_recheck` without exposing command
parameters; the dispatcher RPC then returned the exact signed work package.
The disposable agent loaded the matching owner-only device key, recorded the
enrollment schedule from the database expiry, accepted that real work package
once as `begun`, reconciled exact retry as `exact_retry`, left the journal in
`applying`, and refused a correctly fingerprinted wrong-device substitution.

The same harness preserved the broader negative/control evidence: member
dispatch/recheck was forbidden, unclaimed work was null, wrong dispatch secret
was forbidden, cancellation made recheck/work refuse, unknown/partial receipt
states prevented new work, audit events and hash chain verified, and exact
retry remained `already_claimed`.

No real tenant, credential, device, network target or command execution was
used.

## Boundary

This slice does not implement or claim:

- authenticated production network transport, TLS, service credentials or a
  dispatcher/agent protocol;
- server revalidation immediately before execution beyond the already existing
  preflight/database evidence;
- signer authority independent of the server registry/package, key pinning or
  compromise recovery;
- command execution, truthful outcomes, rollback or independent host
  verification;
- receipt generation for this work package;
- production keychain, hardware-backed or encrypted-at-rest custody;
- an installable, supervised or physically tested device agent;
- production deployment or release approval.
