# Validation 0129: Sentinel local signer revocation

Date: 2026-12-20

## Scope

This validation adds the disposable agent's local signer-revocation primitive
on top of validation 0128's signer pins. It proves that a revoked signer
cannot begin new signed command work while exact evidence reconciliation for
work already journaled before revocation remains possible without creating
execution authority.

This is still only a POSIX-laboratory state primitive. The evidence and
distribution channel that should trigger revocation, the authority that signs
or approves that withdrawal, production key custody, production transport and
signer compromise recovery as an operational procedure remain unresolved.

## Reproduction and root cause

Before correction there was no revocation primitive at all:

```text
signer_revocation_method None
revocation_reproduction AttributeError type object 'DeviceKey' has no attribute 'record_signer_revocation'
```

During implementation, a second defect was reproduced: treating revocation as
a simple pre-verification refusal erased even exact reconciliation for a
command already accepted and journaled before revocation:

```text
post_revocation_exact_retry None
```

That behavior confused withdrawal of new authority with destruction of local
evidence about already admitted work. Server-side Sentinel authority already
uses the opposite boundary: revocation stops new admission without erasing
existing outcome evidence.

## Implementation

Signer-pin state is now explicit revocation-aware version 2 state. Every pin
still binds tenant scope, key identity, Ed25519 public key and SHA-256
fingerprint, and additionally carries a strict boolean `revoked` marker.
Valid pre-revocation version 1 pins are normalized in memory with
`revoked: false`; recording a revocation writes the upgraded owner-only
atomic version 2 state.

`record_signer_revocation` requires the exact existing tenant/key/public-key/
fingerprint chain. Unknown pins create nothing, conflicting key material
fails closed, exact repeated revocation converges, and re-recording the same
pin cannot clear its revocation marker. There is intentionally no unrevoke
operation.

Command-work acceptance separates reconciliation from new authority. An exact
revoked pin can still verify the cryptographic identity of already journaled
work so the journal can report `exact_retry`; the replay layer receives
`allow_new=False`, so that path cannot insert a first begin or become
execution permission. A new command signed by the same revoked signer refuses
before journal mutation. Missing, cross-tenant, substituted or conflicting
signer trust remains fail-closed.

## Regression evidence

- `python3 tool/sentinel_agent_lab_test.py`: 68/68 passed, zero skipped.
- `python3 tool/sentinel_linux_firewall_lab.py`: 13/13 passed, zero skipped.
- The corrected post-revocation exact-retry probe returns
  `post_revocation_exact_retry exact_retry applying`; a distinct new command
  from the same revoked signer returns `None` and has no journal row.
- Regression coverage includes exact revocation retry, monotonic refusal to
  clear revocation by re-recording the pin, unknown-pin refusal, conflicting
  key-material refusal, new-work refusal, post-revocation exact
  reconciliation, version 1 pin upgrade, version 2 persistence and
  substituted/unpinned signer behavior inherited from validation 0128.

## Mutation sensitivity

Five targeted mutations were applied one at a time and every mutation was
detected (5/5):

1. allowing a revoked signer to begin new work;
2. omitting the durable revocation marker;
3. accepting conflicting key material as a revocation;
4. removing the version 1 pin upgrade; and
5. erasing post-revocation exact evidence reconciliation.

Each mutation was caught by the agent laboratory suite. Original files were
restored byte-for-byte.

## Boundary

This slice does not implement or claim:

- proof that a signer was actually compromised;
- a signed/authenticated revocation artifact or its distribution channel;
- the founder/operator policy deciding who may authorize revocation or pin
  replacement;
- protection against a hostile local user deleting or replacing the whole
  laboratory trust file;
- production keychain custody, an installable/supervised agent or physical
  device evidence;
- production transport, execution enablement, rollback/uninstall or
  independent remote host verification;
- signer rotation distribution or complete compromise recovery; or
- deployment, merge or release authorization.

The implemented primitive gives the disposable agent one enforceable local
truth: once recorded, the exact signer pin remains revoked and cannot create
new local execution intent. The missing operational decision is how a
truthful, authenticated revocation reaches that primitive in production.
