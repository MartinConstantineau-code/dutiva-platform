# Validation 0128: Sentinel local signer-trust pinning

Date: 2026-12-20

## Scope

This validation adds the disposable agent's local signer trust-anchor pinning
primitive and binds signed command-work acceptance to it. A work package must
now carry the exact pinned tenant/key-id/public-key/fingerprint chain before
canonical command verification can create durable replay intent.

This is a local POSIX-laboratory security primitive. It does not decide or
prove how the first pin is provisioned, how pins rotate, how a compromised
signer is withdrawn, or how recovery is authorized. Those remain separate
operational and founder-level decisions.

## Reproduction and root cause

Before correction, a correctly fingerprinted substituted signer package was
accepted. The reproduction generated a different Ed25519 signer, re-signed the
same canonical command, supplied that signer's public key and matching
fingerprint, and received:

```text
substituted_signer_acceptance {'status': 'begun', 'state': 'applying', 'command_id': '00000000-0000-0000-0000-000000000104', 'command_digest': '9bba1912066f75fe841a2d12c9992b3bde45a761ca8da1ec1b53254d4b111ac2'}
```

The agent checked only that the supplied signer public key matched its
supplied fingerprint and validly signed the command. It had no trust anchor
independent of the work package, so the package was self-authorizing. The
server registry still validated its own signer chain, but a substituted or
compromised dispatch path could choose an arbitrary self-consistent signer.

## Implementation

`sentinel-managed-signer-trust` is a strict owner-only atomic local state file
containing one tenant scope and up to sixteen exact public signer pins. Every
pin binds `key_id`, Ed25519 public key and SHA-256 fingerprint; malformed or
loose state fails closed. Exact repeated recording converges. The same key
identity cannot be overwritten with different key material, a fingerprint
cannot be rebound to another key identity, cross-tenant state conflicts, and
the sixteen-anchor bound is enforced.

`DeviceKey.accept_command_work` now requires local signer trust state in the
same tenant as the enrolled schedule. The signed envelope's `key_id` must
select a pin exactly equal to the work package's signer public key and
fingerprint. Only after device, enrollment-scope and signer-pin binding does
canonical signature verification create replay intent. Missing, malformed,
cross-tenant, unknown or substituted signer trust refuses before journal
mutation.

This primitive intentionally has no pin-removal or rotation-authorization
behavior. Pin provisioning, signer rotation and compromise recovery are not
invented here.

## Regression evidence

- `python3 tool/sentinel_agent_lab_test.py`: 66/66 passed, zero skipped.
- `python3 tool/sentinel_linux_firewall_lab.py`: 13/13 passed, zero skipped.
- The substituted-signer reproduction now returns
  `substituted_signer_acceptance None`, while the pinned signer still returns
  `pinned_signer_acceptance begun`.
- Regression coverage includes missing trust state, cross-tenant trust state,
  substituted signer with a valid self-consistent signature/fingerprint,
  exact trust-state retry, conflicting key overwrite, fingerprint rebinding,
  malformed fingerprint/public key input, loose or tampered state and correct
  acceptance after restoration.
- Disposable PostgreSQL/PostgREST/Deno live evidence reran the real signed
  command chain with the signer pin recorded before agent acceptance. The
  real dispatcher work package was accepted once, executed in the isolated
  firewall namespace as `observed`, exact-retried without duplicate execution,
  and its signed receipt progression remained exact.

## Mutation sensitivity

Four targeted mutations were applied one at a time and every mutation was
detected (4/4):

1. omitting signer-pin enforcement in command-work acceptance;
2. allowing a pinned key identity to be overwritten;
3. accepting a fingerprint that did not hash the pinned public key; and
4. omitting the tenant binding between signer trust and enrollment schedule.

Each mutation was caught by the agent laboratory suite. Original files were
restored byte-for-byte.

## Boundary

This slice does not implement or claim:

- a provisioned first signer pin or proof of its out-of-band source;
- signer rotation scheduling, revocation distribution or compromise recovery;
- production transport, production execution enablement or deployment;
- production keychain custody, an installable/supervised agent or physical
  device evidence;
- execution-time server revalidation integrated into a real production
  execution channel;
- independent remote verification that host state changed;
- managed rollback/uninstall as a production operation; or
- release authorization.

The server-side signer registry remains necessary but is not sufficient for
device-side trust. This local pin reduces self-authorizing package acceptance;
it does not solve signer compromise or prove who authorized the pin.
