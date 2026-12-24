# Validation 0117: Sentinel agent signed-command verification

Date: 2026-12-20

## Scope

This validation adds agent-side cryptographic verification for the canonical
Sentinel command transport in the disposable POSIX laboratory and checks the
same facts against the non-deployed command endpoint in disposable
infrastructure.

It is not dispatch, execution, signer-registry lookup, tenant authority,
replay consumption, independent host verification, network transport, an
installable agent, deployment or release authorization.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: module 'sentinel_agent_lab' has no attribute 'verified_command_digest'
```

The new regression test then failed at import time with the same missing
primitive. The backend already verified signed commands during admission, and
the disposable agent could sign receipts, but the agent laboratory had no
fail-closed primitive for authenticating the command envelope and parameter
bytes before any future dispatch or execution integration.

## Implementation

`verified_command_digest` now returns the canonical command digest only when
all of these exact facts verify:

- exact thirteen-field envelope shape, with no missing or extra field;
- lowercase UUID text for command, tenant, asset, enrollment, actor, grant and
  approval identities;
- strict key identity, capability, policy-version, timestamp and parameter
  digest carriers;
- a positive freshness lifetime no longer than 300 seconds;
- a lowercase even-length hexadecimal parameter carrier no larger than the
  endpoint's 32 KiB parameter boundary;
- exact parameter bytes matching the signed SHA-256 digest;
- a fresh `issued_at <= now < expires_at` window using a safe integer clock
  value;
- lowercase exact-size Ed25519 public-key and signature carriers; and
- a valid Ed25519 signature over the ASCII LF-delimited
  `DUTIVA-SENTINEL-COMMAND-V1` canonical form in fixed field order.

Invalid or refused input returns `None`, never partial evidence. The function
does not look up signer authority, consume replay state, authorize execution
or verify host state.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 23 tests
  passed. Command coverage includes the fixed cross-runtime endpoint vector,
  exact canonical digest, malformed/extra/missing envelope refusal, UUID and
  capability refusal, bad integer/lifetime refusal, altered payload refusal,
  malformed/oversized carrier refusal, wrong signature/key refusal and
  freshness boundaries, plus validly signed empty/exactly-32 KiB acceptance
  and validly signed over-32 KiB refusal.
- `bash tool/sentinel_validate.sh python`: 112 tests passed.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed without skips.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Exact `python:3.13.5` shared-runner container shape with pinned
  `cryptography==51.0.1`: all 23 agent-laboratory tests passed.

## Mutation sensitivity

A mutation that exchanged the grant and approval positions in the canonical
command field order made verification return `None` and failed the fixed
cross-runtime vector test. After restoring the strict order, the same focused
test passed. This is canonical-ordering mutation sensitivity only, not signer
authority, replay protection, SQL authorization or execution evidence.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno harness constructed a real signed
command for the existing non-deployed command endpoint. Before submission,
the implemented agent-side verifier accepted exactly that transport and
returned the same independently computed command digest. The same harness
confirmed that the verifier refused a tampered capability, altered parameter
bytes and an expired-time evaluation. The endpoint then admitted the command.
Observed results:

- first admission returned `200`;
- four concurrent exact retries returned the same response;
- PostgreSQL stored exactly one command with command digest
  `a04d806df0827ae3f9a6441cec4df38ea4555eb038f2bda8a7b6861b73cfc982`;
- a tampered parameter submission to the endpoint returned `422`;
- a wrong internal caller secret returned `403`;
- typed plan parameter bytes were stored exactly for both the RPC-created and
  fixture-created plans; and
- the digest-matched but untyped RPC plan fixture was refused.

No real tenant, credential, dispatch service, execution or device was used.

## Boundary

This slice does not implement or claim:

- command polling, dispatch, execution or independent verification;
- signer-registry lookup, tenant authority or approval revalidation by the
  agent;
- local replay consumption integrated with command verification;
- truthful outcome production by a real executor;
- renewal scheduling, renewal persistence or recovery from a missed renewal;
- production keychain, hardware-backed or encrypted-at-rest key custody;
- enrollment-key rotation signing or custody replacement;
- an installable, supervised or physically tested device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
