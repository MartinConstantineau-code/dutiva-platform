# ADR-0039: Post-quantum cryptography as hybrid migration, never solo substitution [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0046](../../adr/0046-identity-privacy-security.md).
**Date:** 2026-12-24
**Deciders:** Martin Constantineau (founder)
**Applies to:** the shared Rust core, both binding surfaces, every product
backend's cryptographic enrollment/signing/agreement surface, and the wiki's
cryptography pages.
**Builds on:** [ADR-0028](0028-library-native-app.md) decision 3 (Library
recovery and device transfer), [ADR-0037](0037-sentinel-managed-protection.md)
(Sentinel's signed managed execution).

## Context

The founder directed post-quantum encryption for the platform on 2026-12-24.
The inventory of what cryptography the platform actually runs:

1. **Symmetric encryption is already post-quantum-resistant.** The vaults
   and Library's sealed chunks are XChaCha20-Poly1305 with 256-bit keys;
   Grover's algorithm leaves 128-bit effective security, which remains the
   industry-accepted post-quantum margin. No change is needed or useful
   there.
2. **X25519 key agreement in Library's device transfer** (`shelf_key.rs`)
   is classically secure only. A recorded transfer invitation and reply —
   they are designed to be copied through untrusted channels — could be
   opened later by a quantum adversary (harvest now, decrypt later). The
   transfer carries the library key itself, the root of everything sealed
   in the shelf.
3. **Ed25519 signatures in Sentinel's managed protection** — enrollment,
   commands, receipts, rotation, renewal, audit export — are classically
   secure only. Forgery requires a live quantum adversary rather than
   harvested traffic, so the urgency is lower than key agreement, but the
   trust-pinning model (ADR-0037, validations 0128–0129) means a signature
   scheme migration must be designed, not patched.
4. **TLS, passkeys/WebAuthn and Supabase JWTs** are infrastructure
   cryptography: their post-quantum migration is operated by the platform
   vendors (TLS termination, authenticator vendors, the hosted auth
   service), not by this repository. The platform tracks and adopts vendor
   migrations; it does not implement its own for these.

## Decision

1. **Hybrid, never solo substitution.** Where a classical primitive is
   replaced, the construction requires breaking *both* the classical and
   the post-quantum primitive. ML-KEM and ML-DSA are newer mathematics than
   elliptic curves; neither stands alone while a hybrid is practical.
2. **Library device transfer is hybrid X25519 + ML-KEM-768 (FIPS 203), now.**
   The invitation carries both public keys; the transfer key commits to both
   shared secrets, both X25519 public keys and the recipient's encapsulation
   key; stripping either primitive or substituting the encapsulation key
   fails closed at the Poly1305 tag. Version 2 of the transfer codes.
   Version 1 codes are refused, not silently downgraded: nothing shipped
   before the hybrid, so a v1 code can only be a pre-release relic or a
   downgrade attempt.
3. **Sentinel's managed signing migrates to hybrid Ed25519 + ML-DSA-65
   (FIPS 204).** Enrollment, command, receipt, rotation, renewal and audit
   signatures carry both signatures; verification requires both. Managed
   execution remains unverified and disabled until that migration is itself
   validated end-to-end — the migration does not widen what Sentinel may
   execute.
4. **Randomness stays single-source.** Key generation and encapsulation use
   the FIPS deterministic entry points fed by the core's one randomness
   source (`getrandom`); no second RNG ecosystem enters the dependency
   tree.
5. **Implementations are the maintained reference crates:** RustCrypto's
   `ml-kem` and `ml-dsa` in Rust, and the corresponding reviewed
   implementation on any TypeScript edge surface, with exact-version pinning
   and the dependency-security gate (`cargo deny`) applied as everywhere.
6. **Symmetric encryption, vault formats and erasure do not change.** No
   re-encryption of member data is needed; nothing about this ADR weakens
   or rewrites an existing vault.

## Consequences

Transfer codes grow substantially (an ML-KEM-768 encapsulation key is 1184
bytes, its ciphertext 1088): they remain practical as QR codes in binary
encoding, and the apps already present them as QR first. Test fixtures and
documentation that carried v1 shapes are updated in the same commit as the
implementation. The Sentinel migration is staged work with its own
validation sequence; this ADR records the direction, not its completion.

## Validation evidence

[Hybrid Library device transfer](../../validation/0253-shelf-hybrid-transfer.md)
records the implementation, exact boundary regressions (X25519-only,
ML-KEM-only, substituted-ciphertext and downgrade refusal), mutation
evidence and the dependency-audit posture.
