# Validation 0263 — Library DLS1 spec-15 coverage completion

<!-- evidence-metadata
date: 2026-12-29
environment: disposable
result: passed
products: library
-->

Date: 2026-12-29
Status: passed — the conformance corpus now covers every protocol section 15
bullet that is black-box testable, with the two environment-dependent bullets
honestly assigned to their evidence rows. **a conformance pass is a gate for
client integration, not production authorization**
(docs/architecture/backend/library-sync-conformance.md section 8); the report's
`conformanceComplete` remains permanently false by design.

## Scope

Protocol section 15 lists the minimum conformance evidence. Validation 0261
established the harness and 0262 the adversarial meta-evidence, but no
artifact had ever mapped the corpus against section 15 itself. The mapping
found four genuine gaps, closed here:

1. **export paging** — section 8.1 gives export the feed cursor contract,
   but the corpus only ever read one unpaged page;
2. **export metadata minimization** — section 8.1 forbids plaintext titles,
   file names, notes, search text, thumbnails, library keys and recovery
   codes in the answer, but the corpus asserted presence, never absence;
3. **dedupe at a full allowance** — section 9: already-ledgered chunks add
   no reservation, "so dedupe remains available at a full allowance"; the
   corpus exercised only the refusal direction of the quota boundary;
4. **endpoint unavailability** — the one section-15 environmental bullet
   with no probe: truncation/delay/duplication were covered, connection
   refusal was not;
5. **object export paging** — conformance design 4.8 requires object export
   pages to not repeat chunks with signed bytes matching, but no case
   exercised `export_chunks` at all.

A sixth candidate gap — erasure incomplete-object evidence — turned out to
be partially covered by accident and is now covered deliberately (below).

## Corpus changes

`tool/library_sync_conformance.py`, 26 → 27 cases:

- **`sync.export-paging` (new case)**: pagination is a pure segmentation of
  one ordered sequence — chained to completion, limit 1 and limit 7 must
  reconstruct the identical row sequence, each page inside its row limit,
  strictly ascending revisions, truthful completion, account metadata
  present on every page. Placed immediately before erasure so all
  accumulated corpus rows exist; read-only. The first draft asserted the
  unpaged export must be complete within the row cap and **failed honestly**:
  pages are cut by the byte budget before the row cap, so no fixed page
  count is a valid assumption — the segmentation invariant is the correct
  one. Evidence: 21 rows reconstructed across 21 single-row pages,
  identical to the 3-page wide chain. The same case covers object export
  (conformance design 4.8): `export_chunks` keyset pages must not repeat
  chunks, chain in keyset order with truthful completion, carry byte sizes
  inside the declared sealed-bytes domain, and the signed download of the
  quota case's dedupe chunk must return its exact bytes — evidence: 2
  chunks exported, no repeats, signed bytes match.
- **`sync.export-metadata` (deepened)**: key-shape pinning — top-level keys,
  device rows, the recovery row and sync rows must each be subsets of the
  exact minimized section-8.1 key sets — plus a recursive scan refusing any
  key whose name suggests plaintext member content.
- **`storage.quota-reservation-refusal` (deepened)**: after ledgeing a
  self-contained minimal chunk, at the one-byte-remaining boundary a
  re-upload declaring the already-ledgered chunk is **not** quota-refused,
  `sign_upload` answers `alreadyPresent: true`, and `commit_upload` succeeds
  at the full allowance — the positive half of the dedupe invariant.
- **`erasure.drainage-and-exact-retry` (deepened)**: a chunk object fully
  landed but whose upload never commits is placed in the store before
  erasure. Section 13.1 requires the union of ledgered and upload-expected
  objects in the deletion outbox. The run empirically confirmed the
  reference semantics — `complete_chunk` ledgers atomically (section 14
  item 5), so the uncommitted chunk joined the erasure accounting
  (`chunkCount` rose exactly by one) and the finish assertions prove its
  object drained.
- **`tool/library_sync_adversarial.py`** gains
  `lossy.endpoint-unavailable-transport-failure`: a write against a dead
  port surfaces as a transport failure (never success, refusal or hang),
  commits nothing, and the same operation bytes then apply cleanly with an
  exact-retry-identical receipt.

## Section 15 coverage map (final)

| section-15 bullet | evidence |
|---|---|
| canonical base64/padding/UUID/fingerprint vectors | vector test (13 base64, 2 UUID, 5 fingerprint) + `transport.invalid-write-base64-refused` |
| exact retry after timeout/commit uncertainty, every mutation | the exact-retry case family + lossy probes |
| altered operation id/payload conflict | `sync.write-exact-retry-feed`, `upload.open-exact-retry-conflict` |
| stale/correct baseRevision compare-write | `sync.compare-write-conflict-and-advance` |
| cross-kind feed ordering, row limit, byte budget, truthful completion | `sync.mixed-feed-paging`, `sync.feed-byte-budget`, wellformedness assertions |
| device registration/rename/revocation, revoked refusal | `device.*`, `auth.inactive-token-refusals` |
| recovery-envelope insert/replace replay | `sync.recovery-key-exact-retry` |
| upload ordering, interruption, partial object, wrong byte size, duplicate chunk, dedupe | `upload.chunk-object-roundtrip`, `upload.open-exact-retry-conflict`, quota dedupe positive path |
| rewrite smaller-size, cancellation, drainage, exact retry | `storage.recompaction-generations` |
| object deletion, replacement cleanup, tombstone retention, per-item completion | `storage.tombstone-*` cases |
| export paging and metadata minimization | `sync.export-paging`, deepened `sync.export-metadata` |
| erasure begin/finish, uncertain commit, unauthenticated retry, incomplete object evidence | deepened `erasure.drainage-and-exact-retry` |
| rollback, stale feed, withheld rows, forked ordering, tampered object references | adversarial matrix detection (0262) + stated-limit register |
| clock skew | stated limit — DLS1 makes device clocks non-authoritative by design; no black-box conformance surface exists |
| token expiry/renewal | `auth.inactive-token-refusals`, `pairing.rotation-exact-retry` |
| endpoint unavailability | `lossy.endpoint-unavailable-transport-failure` |
| malformed or partial responses | lossy truncation/delay probes |
| browser/native object URL and CORS behavior | **not black-box testable** — behavior belongs to the object-store provider profile; assigned to the provider-evidence row, stated here rather than passed |

## Evidence

`py -3 tool/library_sync_conformance.py --profile portable-local
--fixture-dir … --report …` — exit 0, **27 passed, 0 failed, 0 skipped**,
portable arrangement (the real adapter: `migrate.sh` chain, real
`provision_pairing.py`, real `server.ts`, pairing-issued device credentials).

`py -3 tool/library_sync_conformance.py --profile reference-local …` —
exit 0, **25 passed, 0 failed, 2 skipped**; the two skips are exactly the
`DLP1` pairing cases, correctly requiring the portable binding.

`py -3 tool/library_sync_adversarial.py --fixture-dir … --report …` —
exit 0, clean: four lossy probes recovered (including the new
unavailability probe), four misordering modes detected with matrix anchors
and zero harness errors, three object-tamper probes consistent with the
ciphertext-opacity design, three stated limits recorded.

All arrangements host-only on this Windows machine — no Docker, no hosted
services.

## Honest notes

- This closes corpus coverage of protocol section 15. It is not production
  authorization: provider evidence (real object-store behavior), production
  hardening (durable throttling, TLS deployment, monitoring) and client
  integration remain separate evidence rows, as does everything section 8
  of the conformance design lists as non-goals.
- The export-paging correction is recorded deliberately: the first
  assertion encoded a wrong corpus assumption (row-cap completion), failed
  against correct endpoint behavior, and was replaced by the segmentation
  invariant. The harness catching its own assumption is the same honesty
  mechanism as the corpus vacuity found in 0262.
- The erasure extension surfaced and pinned a subtle reference semantic:
  `complete_chunk` ledgers atomically regardless of later commit. That is
  spec-coherent (section 14 item 5) but was previously implicit; the corpus
  now depends on it explicitly through ciphertext accounting.

## Reproduce

```bash
py -3 tool/library_sync_conformance.py --profile portable-local \
    --fixture-dir temp/conformance-fixture --report temp/conformance-report.json
py -3 tool/library_sync_conformance.py --profile reference-local \
    --fixture-dir temp/conformance-ref-fixture --report temp/conformance-ref-report.json
py -3 tool/library_sync_adversarial.py \
    --fixture-dir temp/adversarial-fixture --report temp/adversarial-report.json
py -3 tool/library_sync_vector_test.py
```
