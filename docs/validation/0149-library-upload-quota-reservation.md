# Validation 0149: Library open-upload quota reservation

Date: 2026-12-20

## Scope

This validation covers one ADR-0028 free-allowance defect: a hosted Library
member could open an upload, declare chunks whose new sealed bytes exceeded the
remaining fixed 5 GB synced allowance, and receive a signed object-store PUT
before the database quota trigger could refuse the chunk. The correction is
server-side admission control for first-upload reservations.

This is disposable PostgreSQL/PostgREST/edge/object-store evidence only. It is
not production deployment evidence, real Backblaze behavior, physical-device
evidence, a paid-plan decision, or proof of how encrypted item/collection
metadata bytes should be counted.

## Reproduction and root cause

Validation 0049 already recorded the boundary correctly: the original schema
hard cap covered ledgered chunks, but did not prove quota enforcement for bytes
uploaded before their ledger row existed. The implementation still had that
defect. `shelf_open_upload` accepted manifests with up to 17,223,909,376 total
sealed bytes, `shelf_add_manifest_chunks` admitted their declarations, and
`shelf_mark_chunk_sign`—the final database gate before signed-PUT issuance—had
no allowance check at all.

The regression added to `library_storage_test.sql` sets a disposable member 43
bytes below the fixed cap and attempts to declare two new 43-byte chunks. Before
the correction, canonical `library-sql` stopped with:

```text
ERROR: FAIL declaring new chunks beyond the remaining allowance fails before signing: got FAIL ran, want refused
```

The root cause was a layer boundary missing from the storage design: completion
accounting was ledger-triggered, but object upload is an external effect that
happens before completion. Once a signed URL is issued it cannot be revoked by
the database. Quota admission therefore has to reserve the bytes that can still
become ledgered before the signature boundary, while excluding chunks already
deduplicated in the ledger.

## Implemented correction

Migration `20261219020000_library_upload_quota_reservation.sql` adds two
internal service-only helpers and wires them into the existing admission layer:

- `shelf_open_upload_reserved_bytes` sums unledgered chunks declared in open
  first-upload manifests once per plaintext chunk id. Already-ledgered chunks
  cost no new reservation, so hosted deduplication still works at a full
  allowance. The query takes the maximum length if legacy inconsistent rows ever
  describe one open chunk id with different lengths; concurrent writers already
  prevent that shape for new rows.
- `shelf_assert_open_upload_allowance` uses the same per-member advisory lock
  shape as declaration, signing, completion, deletion and rewrite accounting,
  then fails with `quota_exceeded` when ledgered bytes plus open reservations
  exceed exactly decimal 5,000,000,000 bytes.

`shelf_add_manifest_chunks` checks that total after inserting a new batch. The
batch is transactional, so a quota refusal leaves no partial declaration. Exact
retry of an already admitted batch inserts no rows and is not charged twice.
`shelf_mark_chunk_sign` re-checks the same total immediately before signed-PUT
evidence is recorded; the endpoint therefore returns stable `quota_exceeded`
without issuing a URL.

Expired uploads that still have database state `open` remain part of the
conservative reservation until lifecycle abortion. That was a deliberate
fail-closed choice because a previously signed PUT can still be in flight and
object existence is uncertain until cleanup: the member can be delayed from
reusing allowance until the sweep runs, but expiration cannot silently discard
that uncertainty. Committed chunks move from reservation into ledgered usage;
aborted uploads no longer reserve bytes.

No decision was invented for encrypted item or collection metadata bytes. They
remain outside this chunk-byte reservation exactly as before, and the unresolved
product decision recorded in validation 0049 remains unresolved.

The member-facing failure is no longer a generic server refusal. `LibraryRules`
now maps stable `quota_exceeded` to bilingual copy saying the synced library is
full, that the file can be kept on this device only, or that the person can try
again after synced storage is freed. It deliberately does not promise instant
storage recovery after deletion because reversible-deletion retention is a
separate invariant.

## Regression and mutation evidence

Canonical SQL validation passed on the implemented tree:

```text
bash tool/backend_checks_local.sh library-sql
LIBRARY PASSED
LIBRARY STORAGE PASSED
LIBRARY SYNC PASSED
LIBRARY EXPORT ERASURE PASSED
LIBRARY LIFECYCLE PASSED
LIBRARY RECOVERY KEY PASSED
LIBRARY SWEEP SCHEDULE PASSED
LIBRARY RECOMPACTION PASSED
LIBRARY MIGRATION ROLLBACK PASSED
LIBRARY QUOTA RACE PASSED
LIBRARY SYNC RACE PASSED
```

The storage regression proves the exact boundary rather than only the error
string:

- declaring two new 43-byte chunks with only 43 bytes remaining is refused;
- one new 43-byte chunk exactly filling the allowance can be declared and
  signed;
- a second new chunk cannot be declared past the allowance;
- exact declaration retry remains idempotent at the boundary;
- exact signing retry remains allowed at the boundary;
- the same unledgered chunk declared in a second open upload reserves once, not
  twice, and can sign in either upload;
- completion moves the reservation into exactly 5,000,000,000 ledgered bytes;
- an already-ledgered duplicate can still be completed and committed at a full
  allowance without increasing usage;
- opening a manifest itself remains small and exact-retry safe, while its new
  chunk declaration is refused once the allowance is full;
- an expired row still in `open` state remains a conservative reservation, and
  `shelf_prepare_expired_upload` releases that reservation by aborting it.

`library_quota_race.sh` now loads the complete migration chain and keeps its
original five overlapping ledger-trigger races. It adds an overlapping open
reservation race: two concurrent declarations in distinct manifests compete for
one remaining minimum chunk; exactly one commits, exactly one manifest-chunk row
exists, and the loser surfaces `quota_exceeded`. The drill requires observed
overlap in `pg_stat_activity`, so serialization by coincidence is not evidence.

A mutation drill removed the helper's allowance condition (`if false then`) and
reran canonical `library-sql`. It failed at the new regression with exit 3 and
the same pre-fix message:

```text
ERROR: FAIL declaring new chunks beyond the remaining allowance fails before signing: got FAIL ran, want refused
```

The implementation was restored immediately after the drill.

## Edge and live integration evidence

Focused `library-storage/router.test.ts` passed 41/41. Canonical
`bash tool/backend_checks_local.sh library-deno` passed 79/79. The focused
Library widget copy regression passed, and `packages/dutiva_l10n` passed 49/49.
New endpoint regressions prove both `add_chunks` and `sign_upload` surface stable
`quota_exceeded` with HTTP 409, and the signing path performs no object-store
call after that database refusal.

Disposable live PostgreSQL/PostgREST/Deno/object-store validation passed on the
implemented tree:

```text
bash tool/backend_checks_local.sh library-live
LIVE BACKEND POSTGREST PASSED
LIBRARY LIVE RECOVERY ENVELOPE PASSED
LIBRARY LIVE UPLOAD QUOTA PASSED
LIBRARY LIVE RECOMPACTION PASSED
LIBRARY LIVE REPLACEMENT CLEANUP PASSED
LIBRARY LIVE LIFECYCLE SWEEP PASSED
LIBRARY LIVE POSTGREST PASSED
LIBRARY LIVE EDGE OBJECT PASSED
LIBRARY LIVE SYNC PASSED
LIBRARY LIVE END TO END PASSED
LIBRARY LIVE EXPORT ERASURE PASSED
LIBRARY LIVE LIFECYCLE PASSED
```

The new live quota drill uses only SQL manipulation of the disposable usage
gauge. It proves through the real endpoint and database path that:

- a declaration exactly at the remaining allowance can be admitted;
- if ledgered usage then reaches the cap before signing, `sign_upload` returns
  409 `quota_exceeded`;
- no object lands at the quota-refused chunk key;
- a later over-allowance `add_chunks` call returns the same stable refusal;
- the refused declaration is fully rolled back;
- unrelated recompaction, sync, replacement cleanup, lifecycle, export and
  erasure evidence still passes after the usage gauge is restored from the real
  ledger.

Local Supabase-shaped validation passed on the implemented tree:

```text
bash tool/backend_checks_local.sh library-supabase
SUPABASE LOCAL DB RESET PASSED
SUPABASE LOCAL AUTH PASSED
LIBRARY SUPABASE DEVICE IDENTITIES PASSED
LIBRARY SUPABASE DEVICE RENAME PASSED
LIBRARY SUPABASE DEVICE REVOCATION PASSED
LIBRARY SUPABASE RECOVERY ENVELOPE PASSED
LIBRARY SUPABASE RESUMABLE UPLOAD PASSED
LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED
LIBRARY SUPABASE EXPORT PASSED
LIBRARY SUPABASE ERASURE PASSED
LIBRARY SUPABASE END TO END PASSED
LIBRARY HOSTED OBJECT CLIENT PASSED
```

## Documentation and acceptance state

The final tree passed `dart run tool/check_docs.dart` (`clean (314 Markdown
files)`), `dart run tool/fr_review.dart --check` (6,011 strings),
`python3 tool/check_adr_acceptance.py --matrix-only` (359 unique anchors),
`python3 tool/library_migration_contract_test.py`, and the complete canonical
platform gates (`/home/ubuntu/gates-0149.log`, exit 0, final marker
`== all gates passed`). `git diff --check` passed.

`docs/wiki/Backend.md`, `backends/library/README.md` and
`backends/library/supabase/functions/library-storage/README.md` now document
reservation accounting, exact-retry behavior, deduplication, conservative
expired-open treatment and the commercial decision boundary in the same change.

ADR-0028-L312 is still not fully verified. This validation proves hosted
first-upload admission in disposable infrastructure. It does not prove unlimited
on-device operation at scale, member-facing quota presentation, physical-device
or browser behavior, real production deployment, real provider cost, or the
launch/commercial plan decision. The acceptance matrix therefore records the
clause as a partial operational gap rather than an unverified gap.

No production deployment, production migration, merge, release authorization,
provider credential use or real member data access occurred.
