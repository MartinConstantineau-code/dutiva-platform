# Validation 0114: Sentinel agent enrollment key custody and proof

Date: 2026-12-20

## Scope

This validation covers the disposable POSIX agent laboratory's first
device-enrollment key-custody primitive: owner-only local custody of one
Ed25519 device identity and generation of the exact canonical V2 enrollment
proof consumed by the non-deployed verifier endpoint.

It is not production keychain custody, hardware-backed key storage, agent
installation, network transport, service supervision, command execution,
device rollback, deployment or release authorization. The laboratory remains
explicitly unable to execute managed work.

## Reproduction and root cause

Before the change, a direct probe failed:

```text
AttributeError: module 'sentinel_agent_lab' has no attribute 'DeviceKey'
```

The laboratory had discovery and a durable run journal, but no reusable
owner-only device-key custody object. Disposable endpoint validation generated
keys inline in its harness, so the agent-side primitive required to keep one
stable device identity across enrollment retries did not exist.

## Implementation

`tool/sentinel_agent_lab.py` now provides `DeviceKey`:

- the parent directory must be POSIX, owned by the caller and inaccessible to
  group/other users;
- `device-ed25519.key` must be a regular, singly linked, owner-only non-symlink
  file;
- the strict versioned file carries the raw Ed25519 seed and its public key;
  loading rejects malformed bytes, trailing or truncated content and a public
  key inconsistent with the seed;
- an owner-only lock serializes key lifecycle operations in the private
  directory; first creation writes a temporary owner-only file, fsyncs it,
  atomically renames it while the lock excludes another creator/reader and
  fsyncs the directory; concurrent creators converge on one device key;
- `enrollment_proof` validates lowercase UUIDs and the exact 64-lowercase-hex
  invitation token, derives the device-key fingerprint and invitation-token
  digest, signs the canonical ASCII LF-delimited V2 message and returns exactly
  the endpoint's six transport fields.

The invitation token remains the enrollment authority. The signature proves
only control of the device key being enrolled; it is not command authority,
network proof, execution authority or evidence that a device changed.

Python's standard library has no Ed25519 signer, so the laboratory uses pinned
`cryptography==51.0.1` for this maintained primitive. The dependency is
recorded in the toolchain table, installed in the Sentinel Python CI job and
fail-closed checked by `tool/sentinel_validate.sh python` before test
discovery.

## Regression evidence

- `python3 -m unittest sentinel_agent_lab_test -v` from `tool/`: 16 tests
  passed. Coverage includes exact reopen, concurrent creation convergence, the
  fixed cross-runtime endpoint vector, malformed scope/token refusal,
  malformed/inconsistent key-file refusal, loose-permission refusal and
  symlink refusal.
- `bash tool/sentinel_validate.sh python`: 105 tests passed with the pinned
  cryptography preflight.
- `bash tool/sentinel_validate.sh native`: all 11 strict native firewall-lab
  tests passed, regressing the shared journal helper refactor without skips.
- A stress loop of 100 independent temporary directories, each racing eight
  first creators, passed with exactly one converged device key per directory;
  20 additional rounds raced four separate processes per directory and also
  converged exactly. The durable regression covers thread and process races.
- `python3 -m py_compile tool/sentinel_agent_lab.py
  tool/sentinel_agent_lab_test.py`: passed.
- `python3 tool/ci_static_contracts_test.py`: 10 tests passed after the CI
  dependency change.
- A Python interpreter without site-packages made `tool/sentinel_validate.sh
  python` exit 1 before discovery with the explicit missing-cryptography
  message, proving the dependency preflight fails closed.
- The exact shared-runner shape (`python:3.13.5`, pinned cryptography install,
  then `bash tool/sentinel_validate.sh python`) passed all 105 tests in a
  disposable Docker container.
- `python3 tool/sentinel_config_test.py`: passed.
- `dart run tool/check_docs.dart`: clean, 279 Markdown files.
- `bash tool/sentinel_validate.sh node` with the pinned Node toolchain: 64
  protocol/service contract tests passed, zero failed or skipped.
- Full canonical `tool/gates.sh`: passed end to end (`== all gates passed`),
  including Rust fmt/clippy/tests, product-feature composition, cargo-deny,
  browser clippy, generated-file/static contracts, Flutter analyze/tests and
  real-Chrome browser speech tests.

## Disposable endpoint integration evidence

A disposable PostgreSQL 18/PostgREST/Deno verifier-endpoint harness used the
implemented `DeviceKey` rather than harness-inline proof construction. It
generated a fresh random device key in an owner-only laboratory directory,
created an administrator invitation and submitted the exact transport object:

- four concurrent initial enrollment requests all returned `200` and the same
  enrollment id;
- a substituted token returned `422`;
- a conflicting second device key returned `422`;
- an exact retry after the invitation expiry still returned the original `200`
  enrollment response;
- PostgreSQL contained exactly one enrollment with the device public key,
  fingerprint and consuming invitation.

Observed enrollment id in that disposable run:
`04df4df7-4951-401a-be66-fe9df91d0f58`. No real tenant, credential or device
was used.

## Mutation sensitivity

A mutation that exchanged the asset and invitation positions in the canonical
message changed the signature and failed the fixed cross-runtime vector test.
After restoring the strict order, the same focused test passed again. This is
mutation sensitivity for canonical ordering only, not independent proof of the
endpoint's database authorization semantics.

## Boundary

This slice does not implement or claim:

- production keychain, hardware-backed or platform-specific key custody,
  encrypted-at-rest key storage or reliable memory zeroization;
- protection against a same-UID attacker, root, endpoint compromise or untrusted
  ancestor paths;
- enrollment renewal or rotation signing;
- command or receipt signing;
- network transport beyond the disposable validation harness;
- an installable or supervised device agent;
- firewall/encryption execution, rollback, uninstall or physical-device proof;
- production deployment, production credentials, TLS/WAF evidence or release
  approval.
