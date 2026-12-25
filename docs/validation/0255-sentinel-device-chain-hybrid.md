# Validation 0255 — Sentinel device-chain hybrid signature migration

Status: implemented; focused, cross-runtime, mutation, live and canonical full-gates evidence passed ADR-0039 decision 3, second slice: the device-side
chains migrate from classical-only Ed25519 to the hybrid Ed25519 + ML-DSA-65
composite, completing the platform signature migration begun in validation
0254. Enrollment, renewal, status, key rotation and command receipts all
require both primitives; classical-only material is refused at every layer,
never downgraded.

## Scope and wire format

- Canonical domains: `DUTIVA-SENTINEL-ENROLLMENT-V2` becomes `-V3` (the V2
  label was already consumed by a never-deployed backend candidate);
  renewal, rotation, status and receipt domains move from `-V1` to `-V2`.
- Composite layout is identical to validation 0254 in every runtime: key
  3968 hex, signature 6746 hex, fingerprints are SHA-256 over the full
  composite public key.
- Nothing is enrolled in production, so classical-only device material is
  refused rather than grandfathered — the same rule ADR-0039 applied to
  transfer v1.

## Layers migrated

- Edge verifiers: `managedEnrollment.ts`, `managedEnrollmentRenewal.ts`,
  `managedEnrollmentRotation.ts`, `managedEnrollmentStatus.ts`,
  `managedReceipt.ts` plus every endpoint shape guard and body cap
  (enrollment/renewal/status bodies 16 KiB, rotation 32 KiB — exact-shape
  abuse bounds for the larger composite proofs, not quotas).
  `hybridSignature.ts` now returns the composite bytes so fingerprints bind
  the full key.
- Database: migration `0073_device_chain_hybrid.sql` tightens enrollment
  public-key, renewal/rotation/receipt signature and rotation key
  constraints to exactly the hybrid lengths and redefines the audited
  consume/renew/rotate/receipt guards. Two migration-engineering findings:
  PostgreSQL auto-generates deduplicated truncated names for the rotation
  table's inline column checks (`sentinel_managed_enrollment_key_rotati_…`),
  so the drop/add uses those exact names; lengths stay `length() = N` plus
  charset because repetition counts cap at 255.
- Device laboratory `tool/sentinel_agent_lab.py`: `DeviceKey` holds one
  Ed25519 seed and one ML-DSA-65 seed, signs composite proofs, stores the
  V2 five-line keyfile and V2 rotation state. ML-DSA signing is hedged
  (non-deterministic per FIPS 204), so exact-retry reconciliation compares
  deterministic proof fields rather than signature bytes, and
  `MAX_ROTATION_STATE_BYTES` resized to 64 KiB for the larger state.
- Protocol references: `tool/sentinel_receipt_contract.test.mjs` verifies
  one fixed cross-runtime receipt vector natively in Node, including
  fail-closed proof that stripping either half refuses; the backend
  candidates (`tool/sentinel_backend_candidate/`) share one hybrid key
  helper and verify enrollment, renewal and rotation vectors generated
  independently in Python.
- SQL fixtures: `managed_protection_test.sql`, `managed_erasure_test.sql`,
  `managed_race.sh` carry valid-shape hybrid material. Fixture fingerprints
  are SQL-derived `digest(decode(key))` pairs so key and fingerprint stay
  consistent by construction; four hardcoded classical fingerprint literals
  were recomputed. A bytes-versus-hex sizing defect in the first fixture
  transformation (signature repeats at half length) was caught by the
  chain itself — the positive renewal reconciliation failed closed exactly
  as designed — and corrected before any evidence claim.
- Live PostgreSQL/PostgREST fixture and Linux firewall laboratory consume
  the migrated laboratory key format end to end.

## Evidence

- Reproduction: pre-migration fixtures fail closed against the tightened
  constraints — the chain run stopped at the first classical-length proof,
  demonstrating refusal rather than downgrade.
- Python laboratory: 204/204 tests plus the new both-halves negative test
  (`test_hybrid_verification_fails_closed_on_either_half`).
- Mutation evidence: removing either the Ed25519 or the ML-DSA verification
  half, or truncating the fingerprint to the classical half, is detected
  (3/3 compile-valid mutants killed). The first mutation run exposed a real
  coverage gap — no test corrupted the ML-DSA half — which the new negative
  test closes; the mutant is now killed.
- Deno edge suite: 81/81 files, 118 steps, including exact fixed-vector
  digest assertions for every device-chain proof kind and valid-shape
  wrong-key mutations (wrong-length material correctly yields 400 rather
  than 422, so wrong-key mutations use valid-shape hybrid keys).
- Node contract references: 64/64, including the hybrid receipt vector and
  strip-either-half refusals.
- SQL chain: full `sentinel_test.sql` protection matrix, the concurrent
  `managed_race.sh` enrollment/renewal/rotation/receipt races, and
  `managed_migration_rollback.sh` all pass against disposable
  PostgreSQL 18.
- Native Linux firewall laboratory: 18/18.
- Deno fmt/lint/check clean.
- CI runtime defect: the `sentinel-node-contracts` image (`node:22.16.0`)
  cannot represent ml-dsa-65 keys; fixed to `node:24.24.0` and verified by
  running the full 64/64 Node suite in that exact container image. See
  validation 0254's evidence for the full defect record.

## Non-goals and boundaries

- TLS, passkeys and audit-export hash chaining are unchanged: SHA-256
  already meets the post-quantum margin for hashing, and transport security
  is vendor-tracked infrastructure per ADR-0039.
- No production enrollment exists to migrate; no deployment, migration or
  agent execution occurred.
