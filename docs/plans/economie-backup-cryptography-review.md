# Économie backup cryptography review

**Status:** active supporting cryptography reference; selection complete, native implementation evidence started, browser benchmark and legacy-import vectors pending
**Next review:** Before claiming backup support; verify native/browser interoperability, benchmark results, legacy import and failure paths.
**Date:** 2026-12-29  
**Applies to:** Dutiva Économie native backup and KindBudget backup compatibility  
**Evidence:** KindBudget source inspection; crates.io metadata checked locally on 2026-12-29; Java PBKDF2 encoding probe recorded below; native Rust golden vectors added with Batch 2 implementation

This is the Batch 1 cryptography crate review required before backup
implementation. It selects algorithms and crates only; it does not implement
backup export, restore or KindBudget import.

## How to read this plan

This review selects how password-protected backup files will be encrypted and how existing KindBudget backups can be read. The selection is not a working backup feature. The [main plan](economie-slice-one.md) owns the migration sequence.

## More technical details

## Compatibility requirements

KindBudget's two encrypted backup formats share
`PassphraseBackupCrypto`:

- PBKDF2-HMAC-SHA256, 600,000 iterations, 256-bit key;
- AES-256-GCM with a 16-byte authentication tag;
- 16-byte random salt and 12-byte random IV;
- file layout `magic ‖ salt ‖ iv ‖ ciphertext ‖ tag`;
- the complete `magic ‖ salt ‖ iv` header is additional authenticated data;
- signed-backup magic `KINDBUDGET-BACKUP-1`, maximum 8 MiB and 5,000 records;
- local-document magic `KINDBUDGET-LOCAL-BACKUP-1`, maximum 16 MiB and
  5,000 documents;
- passphrase length 12 through 256 Kotlin `Char`s, counted in UTF-16 code
  units, with no trimming or Unicode normalization.

A local Java probe on 2026-12-29 confirmed that the SunJCE
`PBKDF2WithHmacSHA256` implementation encodes the passphrase as UTF-8 before
PBKDF2. For passphrase `é pass`, zero salt and 600,000 iterations it produced
`e5f3a0f7ecdcf980d4eda4729157838852043e7e0467f980da32de1ed6173fdb`, matching
UTF-8 rather than UTF-16LE/BE or Latin-1. Rust compatibility must therefore
use `passphrase.encode_utf16().count()` only for the admission-length check,
but `passphrase.as_bytes()` (UTF-8) as PBKDF2 input. This distinction matters
for non-ASCII passphrases and must become a golden vector.

Java's `Cipher.doFinal` output is ciphertext followed by the 16-byte GCM tag,
which matches RustCrypto AES-GCM's default single-message output shape.
Wrong-passphrase and tampering cases must both fail as authentication failure;
the implementation must not reveal which one happened.

## Crate choice

Use these RustCrypto crates when Batch 2 implements backup cryptography:

| Crate | Reviewed version | Role | Why |
|---|---:|---|---|
| `aes-gcm` | 0.11.1 | AES-256-GCM AEAD | Pure Rust with optional hardware acceleration, Apache-2.0/MIT, rust-version 1.85, no OpenSSL, WASM-capable in principle, and output compatible with the Java envelope. |
| `pbkdf2` | 0.13.0 | PBKDF2-HMAC-SHA256 | RustCrypto password-hash crate, Apache-2.0/MIT, rust-version 1.85; its `hmac`/SHA-2 composition matches the compatibility requirement. |
| `sha2` | 0.11.x | SHA-256 for PBKDF2 | Already the Économie feature's digest family; use the same 0.11 line as PBKDF2 rather than introducing another intentional duplicate. |
| `zeroize` | 1.9.2 | Best-effort key/plaintext cleanup | Stable Rust, portable including WASM, Apache-2.0/MIT; used for derived keys and plaintext buffers where ownership allows. |

The repository's Rust toolchain (1.100) satisfies these MSRVs. `cargo-deny`
already forbids OpenSSL; these crates do not introduce it. Duplicate `sha2`
major versions already exist transitively in the workspace and are warnings,
not a reason to choose a less compatible crate.

Do not use the database SQLCipher key, SQLCipher's passphrase KDF or the live
SQLCipher file for backup recovery. Backup encryption is a separate logical
envelope under the member-chosen passphrase.

## Native Économie backup envelope decision

Native Économie backups should use the same interoperable primitive pair,
not Shelf's XChaCha20-Poly1305:

- AES-256-GCM with a fresh random 12-byte nonce and 16-byte tag;
- PBKDF2-HMAC-SHA256 with 600,000 iterations and a fresh random 16-byte salt;
- a distinct native magic/version header, with the full header authenticated
  as associated data;
- exact passphrase semantics (no trim or normalization), initially the same
  12–256 UTF-16-code-unit admission bounds as KindBudget so browser and
  native behavior stay explainable and compatible;
- bounded whole-file plaintext/ciphertext. Streaming is not needed at the
  current KindBudget-scale ceiling, but the implementation must enforce the
  format cap before encryption or decryption allocation.

Why not XChaCha20-Poly1305 for the native format: it is the platform's
preferred file-sealing primitive where Dutiva controls both ends, and its
larger nonce is more misuse-resistant, but WebCrypto does not expose it.
Économie backups must be portable across native and browser clients without
shipping two browser cryptographic implementations. AES-256-GCM is required
for KindBudget compatibility anyway, is hardware-accelerated on common
devices and is directly available in WebCrypto. The nonce-reuse risk is
bounded here because each backup is one AEAD message under a key derived
with a fresh random salt and nonce; implementation must never reuse a salt
or nonce for a second message.

Why not Argon2id for the native format: it would be stronger against offline
passphrase guessing because it is memory-hard, but it is not a WebCrypto
primitive and would split native/browser behavior or require another WASM
crypto path before browser evidence exists. PBKDF2-HMAC-SHA256 at 600,000
iterations is the reviewed compatibility baseline. A future native format
version can revisit a memory-hard KDF only with explicit cross-platform
evidence.

## Implementation requirements for native Batch 2 and later import

1. For the later KindBudget importer, decode exactly the two KindBudget magic
   headers above; unknown magic, truncated header/tag, oversize input, wrong
   passphrase or tag mismatch fails closed with no partial plaintext release.
   Batch 2 applies the same fail-closed shape to the native magic/header.
2. Use one-shot AEAD only after input size is bounded; never stream
   unauthenticated plaintext into the importer.
3. Bind exactly the legacy header bytes as AAD for KindBudget compatibility.
   For native backups, bind the complete native header including magic,
   format/schema compatibility versions, salt and nonce.
4. Generate salt and nonce from operating-system randomness. Zeroize the
   derived key and plaintext buffers where ownership allows; do not log or
   place passphrases/keys in errors, operation receipts or telemetry.
5. Enforce passphrase length by UTF-16 code units but derive from UTF-8
   bytes. Add golden vectors for ASCII, French accented, emoji/supplementary
   plane, leading/trailing-space and visually similar Unicode passphrases.
6. In the Batch 5 importer, add cross-implementation vectors generated from
   KindBudget/Kotlin for both magic formats: correct decrypt, wrong passphrase,
   flipped ciphertext bit, flipped AAD/header bit, truncated tag and oversize
   input.
7. Benchmark 600,000 iterations on the lowest supported browser/mobile
   evidence device before claiming responsive UX; do not lower iterations
   merely to hide a slow implementation.
8. Keep cryptographic identity separate from vault identity: the random
   product-local vault id is plaintext metadata inside the encrypted logical
   backup, never key material, telemetry, authorization proof or a shared
   cross-product identifier.

This review is complete for crate/algorithm selection. Batch 2 native backup
implementation now has local evidence for the approved AES-256-GCM envelope,
UTF-8 PBKDF2 input with UTF-16 admission counting, independent ASCII,
accented, supplementary-plane, exact-space and composed/decomposed Unicode key
vectors, an independent ciphertext/header/AAD vector, wrong-passphrase,
tamper, truncation, magic-shape and oversize refusal, and merge/rollback
behavior. It still does **not** have lowest-device/browser benchmark evidence,
and KindBudget cross-implementation fixture vectors remain Batch 5 importer
work rather than native-backup evidence.
