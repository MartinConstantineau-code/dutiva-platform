# Validation 0115: Sentinel agent enrollment-renewal proof

Date: 2026-12-20

## Scope

This validation extends the disposable POSIX agent laboratory's device key
with canonical enrollment-renewal proof generation and verifies that proof
against the non-deployed renewal verifier endpoint in disposable
infrastructure.

It is not renewal scheduling, production key custody, network transport, an
installable agent, command authority, execution, deployment or release
authorization.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: 'DeviceKey' object has no attribute 'enrollment_renewal_proof'
```

Validation 0114 could enroll one stable device identity, but the agent-side
primitive could not sign the canonical proof needed to maintain that enrolled
identity. Renewal proof construction still existed only in endpoint fixtures
and disposable harness code.

## Implementation

`DeviceKey.enrollment_renewal_proof` now:

- validates lowercase renewal, tenant, asset and enrollment UUIDs;
- accepts only canonical positive whole-second integer strings, with no leading
  zero or non-string substitution;
- requires a freshness lifetime from 1 through 300 seconds;
- binds the current device-key fingerprint into the exact seven-field envelope;
- signs the ASCII LF-delimited `DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1`
  canonical form in the protocol's fixed field order; and
- returns exactly the endpoint's `envelope`, `public_key_hex` and
  `signature_hex` transport fields.

The caller remains responsible for choosing a fresh renewal identity and
window. The proof is identity maintenance only; it is not current authority,
dispatch, execution or proof of device health.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 18 tests
  passed. Renewal coverage includes the fixed cross-runtime endpoint vector,
  exact canonical digest, malformed UUID/timestamp refusal, non-string
  timestamp refusal, leading-zero refusal, zero/negative/over-300-second
  window refusal and valid 1/300-second boundaries.
- `bash tool/sentinel_validate.sh python`: 107 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.

## Mutation sensitivity

A mutation that exchanged the asset and enrollment positions in the canonical
renewal field order changed the signature and failed the fixed cross-runtime
vector test. After restoring the strict order, the same focused test passed.
This is canonical-ordering mutation sensitivity only, not independent proof of
SQL authorization.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness first enrolled a fresh random
`DeviceKey` through the real enrollment endpoint, then switched to the real
renewal endpoint and submitted the implemented object's exact transport body.
Observed results:

- four concurrent initial enrollment requests returned the same enrollment
  (`1929a1c2-23fb-4b77-beab-62e13085e7ea`);
- four concurrent renewal requests all returned `200`, the same renewal id and
  the same `renewed_through` response;
- a tampered tenant fact returned `422` before database admission;
- a never-admitted stale renewal returned `422`;
- the exact renewal retry after signature expiry returned the original `200`
  response, proving reconciliation rather than a second lifetime extension;
- PostgreSQL contained exactly one renewal row with the renewal id, device-key
  fingerprint and signature.

Observed disposable renewal id: `fe6f9611-92b8-4a41-b4d1-dec8109eb0ea`. No
real tenant, credential or device was used.

## Boundary

This slice does not implement or claim:

- renewal scheduling, renewal persistence or recovery from a missed renewal;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- protection against a same-UID attacker, root, endpoint compromise or
  untrusted ancestor paths;
- enrollment-key rotation signing or custody replacement;
- command or receipt signing;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
