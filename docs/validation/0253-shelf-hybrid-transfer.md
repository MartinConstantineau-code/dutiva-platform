# Validation 0253 — hybrid X25519 + ML-KEM-768 Library device transfer (ADR-0039)

## Defect class

Library's device transfer wrapped the library key — the root of everything
sealed in the shelf — to a classical-only X25519 key agreement. The codes
are designed to be copied through untrusted channels; a recorded invitation
and reply could be opened later by a quantum adversary (harvest now,
decrypt later). The founder directed post-quantum encryption on 2026-12-24;
[ADR-0039](../archive/adr/0039-post-quantum-cryptography.md) records the
platform-wide posture this implements for key agreement.

## Root cause and correction

X25519 alone is elliptic-curve cryptography: Shor's algorithm breaks it
outright on a cryptographically relevant quantum computer. The correction
is the hybrid, never solo substitution (ADR-0039 decision 1): the
invitation carries both the recipient's X25519 public key and its
ML-KEM-768 (FIPS 203) encapsulation key; the sender encapsulates to both;
the transfer key commits to both shared secrets, both X25519 public keys
and the recipient's encapsulation key. An attacker must break both
primitives. Version 2 of the transfer codes; version-1-length codes never
parse and a hybrid-length code with a lied version byte is refused — no
silent downgrade path exists. Nothing shipped before the hybrid, so no
backward-compatible downgrade surface was ever warranted.

Implementation notes:

- RustCrypto `ml-kem` 0.3.8 (`alloc`, `zeroize`; no second RNG ecosystem —
  key generation and encapsulation use the FIPS 204/203 deterministic
  entry points fed by the core's single `getrandom` source).
- ML-KEM decapsulation's implicit rejection means a substituted ciphertext
  yields the wrong shared secret; the Poly1305 tag refuses the reply.
  Fail-closed by construction, verified exact below.
- The public facade API (opaque strings in/out) is unchanged, so the
  binding surfaces carry no semantic change; the size growth (1184-byte
  encapsulation keys) is absorbed by the QR-first presentation, and paste
  remains the universal fallback.
- `shelf.rs`'s waiting transfer state now holds both secrets; adoption and
  expiry semantics are unchanged (a failed reply still does not consume
  the invitation).

## Regression evidence

`cargo test -p dutiva-core --features shelf`: 229/229 library tests pass,
including the ten focused `shelf_key` tests:

1. round trip; neither code contains the library key;
2. another invitation does not open the transfer;
3. **the correct X25519 secret with the wrong ML-KEM key does not open** —
   and vice versa (the hybrid property, exact);
4. a bit-flipped ML-KEM ciphertext fails closed at the tag;
5. a zeroed (non-contributory) X25519 invitation is refused;
6. a version-1 classical-shaped invitation is refused;
7. a hybrid-length code with a lied version byte is refused;
8. white-box: each of the x25519 shared secret, ML-KEM shared secret and
   recipient encapsulation key changes the derived transfer key with all
   public material held constant.

Clippy strict (`--features shelf --all-targets`): zero warnings. The wasm
target composes (`--target wasm32-unknown-unknown --features shelf`), so
the browser Library keeps building.

## Mutation evidence

Scripted compile-valid mutations of `shelf_key.rs`, each restored after
measurement:

| Mutation | Result |
|---|---|
| ML-KEM shared secret omitted from the transfer key | KILLED (the cross-half test opens when it must not) |
| X25519 shared secret omitted from the transfer key | KILLED |
| non-contributory X25519 accepted in the offer | KILLED (zeroed-invitation test) |
| recipient encapsulation key omitted from the transfer key | KILLED (white-box derivation test) |
| version check removed | KILLED (lied-version test) |

Mutation score: **5/5 compile-valid mutations detected**, each restored
after measurement. The white-box derivation test exists because public-key
commitment alone cannot prove both shared secrets are mixed: it asserts
exactly that each of the three secret inputs changes the derived key with
all public material held constant.

## Documentation synchronization (same commit)

`docs/specs/shelf-format.md` records the v2 wire format and derivation;
`docs/wiki/Core.md` and `docs/wiki/Library-App.md` describe the hybrid
ceremony; ADR-0039 is added and indexed.

## What this does not claim

Sentinel's managed signing migration to hybrid Ed25519 + ML-DSA-65 is
separate staged work under ADR-0039 decision 3; TLS/passkey/JWT postures
are vendor-operated infrastructure. Symmetric vault encryption needed no
change (256-bit keys are already post-quantum-resistant). No member data
was re-encrypted, no vault format changed.
