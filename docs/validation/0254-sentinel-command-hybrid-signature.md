# Validation 0254 — Sentinel command-chain hybrid signature migration

Status: implemented; focused, cross-runtime, mutation, live and canonical full-gates evidence passed ADR-0039 decision 3, first slice: the release-signer
command chain migrates from classical-only Ed25519 to the hybrid
Ed25519 + ML-DSA-65 composite. Device-side chains (enrollment, rotation,
renewal, receipts) remain classical in this slice by design and migrate in
their own validations.

## Scope and wire format

- Canonical domain `DUTIVA-SENTINEL-COMMAND-V1` becomes
  `DUTIVA-SENTINEL-COMMAND-V2`. V1 material is refused, not downgraded.
- Composite layout, identical in every runtime: public key bytes 0..32 are
  Ed25519, bytes 32..1984 are ML-DSA-65 (1952 bytes); signature bytes 0..64
  are Ed25519, bytes 64..3373 are ML-DSA-65 (3309 bytes). Hex lengths: key
  3968, signature 6746.
- Verification requires both halves over the exact canonical bytes; either
  half failing, missing or malformed fails closed.

## Layers migrated

- Edge verifier `_shared/hybridSignature.ts` (new), `managedCommand.ts`,
  `managedCommandEndpoint.ts`, `managedDispatchEndpoint.ts` — verification
  and all length/fingerprint guards, `@noble/post-quantum` pinned in
  `deno.lock`.
- Database: migration `0072_command_signer_hybrid.sql` tightens signer-key
  and command-signature constraints to exactly the hybrid lengths and
  redefines the audited admission guard. PostgreSQL repetition counts cap at
  255, so lengths are enforced as `length() = N` plus a charset pattern.
  Device-side receipt constraints deliberately keep classical lengths.
- Device laboratory `tool/sentinel_agent_lab.py`: hybrid verification,
  signer trust pins hold composite keys (pre-migration classical pins fail
  closed until re-pinned), `MAX_SIGNER_TRUST_BYTES` resized for the larger
  composite material. No new dependency: `cryptography==51.0.1` already
  ships ML-DSA-65 — verified against the pinned version, so the pinned
  supply chain is unchanged.
- Protocol reference `tool/sentinel_command_contract.test.mjs` and
  integration fixture `tool/sentinel_integration_contract.test.mjs` using
  Node's native OpenSSL ML-DSA-65 — a fourth independent implementation.
- Live PostgreSQL/PostgREST/edge fixture
  `backends/sentinel/supabase/tests/sentinel_live_postgrest.py` signs with a
  composite release signer end to end.
- Linux firewall laboratory `tool/sentinel_linux_firewall_lab.py` signs and
  verifies hybrid work packages.

## Cross-runtime interoperability

One fixed vector generated independently in Python (`cryptography`) is
verified by:

- the Deno edge verifier through `@noble/post-quantum` (9/9 verifier steps),
- the Python device laboratory `verified_command_digest`,
- Node's OpenSSL implementation in the protocol reference.

`pqcrypto` output was additionally verified by `cryptography` during
development, confirming FIPS 204 byte-level compatibility across all four
implementations.

## Evidence

- Deno edge suite: 81 files / 118 steps green, including fail-closed hybrid
  stripping/swapping/corruption cases in `managedCommand.test.ts`.
- Python laboratory: 70/70 agent tests green, including adversarial
  well-formed hybrid re-signing by a non-pinned signer (refused at the trust
  pin) and by the pinned signer over tampered scope (refused at the binding).
- Node contracts: 64/64 green including composite-key integration admission.
- Python discover suite (`sentinel_validate.sh python`): 204/204 green.
- Disposable PostgreSQL chain (`sentinel-sql`): final run green, including
  the intermediate evidence that the new constraints correctly refuse
  classical fixture material before fixtures were migrated.
- Runtime-environment defect found by CI and fixed: the pinned
  `node:22.16.0` image cannot represent ml-dsa-65 keys (`ERR_INVALID_ARG_VALUE`
  — OpenSSL before 3.5), so 16/38 contract tests failed in CI while passing
  locally on Node 24. Reproduced in the CI job trace, root-caused to the
  runtime's native crypto support, fixed by pinning `node:24.24.0` for
  `sentinel-node-contracts`, and verified by running the full 64/64 suite in
  the exact `node:24.24.0` container image. The production edge verifier is
  unaffected: it uses `@noble/post-quantum` (runtime-independent); the
  native-crypto reference implementation intentionally requires Node 24+.
- Migration/static contracts: `sentinel_migration_contract_test` 5/5,
  `ci_static_contracts_test` 93/93.

## Negative evidence preserved

- Classical-length signer keys are refused by the database check constraint
  (observed exactly before fixture migration), by the edge endpoint length
  guards, and by the device laboratory trust-pin validation.
- PostgreSQL cannot express `{6746}` repetition; the migration uses
  `length()` plus charset and the rehearsal proves both directions.

## Deliberately unchanged in this slice

- Device enrollment/rotation/renewal/receipt proofs remain classical
  Ed25519: separate validation slices per ADR-0039 decision 3 staging.
- TLS, passkeys and vendor JWTs remain vendor-tracked infrastructure.
