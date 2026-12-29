# ADR-0055 — Library product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0028, ADR-0029.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Archive is a separate encrypted personal file vault. Sharing is deliberate. Losing devices and recovery material may mean losing files; the service must not gain hidden access to readable file contents.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Library is a separate personal encrypted file vault

Library is an independent personal product for a person's own files. It is end-to-end encrypted: servers store ciphertext or nothing and must not require plaintext file contents for ordinary operation. Library remains isolated from other Dutiva products.

### 2. Explicit crossing only

Files or content cross into or out of Library only through explicit user-controlled mechanisms such as OS share-sheet flows. Products do not silently exchange files through server-side links, shared containers or cross-product credentials.

### 3. Device transfer and recovery are owner responsibilities with product support

Library supports device-to-device key transfer and recovery-code/recovery-material flows. Losing all devices and recovery material may mean data loss; wording must be honest. Recovery behavior requires evidence and must not weaken encryption by creating hidden server-side plaintext access.

### 4. Unified encrypted object/chunk model

Large files use the unified encrypted object/chunk architecture from ADR-0045. Chunking, encryption/sealing, integrity verification, deduplication, compression and restore behavior are subordinate to that model. Live synchronization remains exact-operation-based and separate from backup/object replication.

### 5. Compression/chunking direction is conditional

The `shelf@2` direction — transformation, content-defined chunking, deduplication inside one library, compression and encryption — is carried forward only conditionally. It must justify its complexity through measured savings, recovery behavior, memory/performance, migration evidence and interoperability with the unified object/chunk model. Read support for older formats may be retained as migration compatibility, not necessarily as a permanent write format.

### 6. Permanent deletion is a strict action

Library deletion, especially permanent deletion or multi-object destructive cleanup, is not a blanket assistant-automation exception. It requires explicit consent, exact scope, confirmation/undo or recovery-window design where possible, deterministic enforcement and audit evidence.

### 7. Implementation status must be explicit

Capabilities described in old ADRs or specifications are not implementation truth until validated. Library documentation must distinguish encrypted-vault product direction, designed format behavior, implemented behavior and evidence-pending behavior.

### 8. First portable backend pilot

The founder approved immutable encrypted backup/export and restore as the first milestone, then encrypted object storage plus a small portable self-hosted PostgreSQL sync endpoint for interactive multi-device use. Object storage alone is not the interactive multi-writer database. Endpoint authentication uses the pairing-issued, product/member/device-bound credential profile [DLP1](../specs/library-portable-pairing.md); Library-key transfer remains a separate recovery or device-transfer ceremony. The accountless local baseline does not depend on this endpoint. Local-only operation during transition is acceptable.

The [pilot plan](../plans/library-pilot.md) owns sequencing, still-open implementation decisions and evidence; [DLS1](../specs/library-sync-protocol.md) owns the wire contract. This does not select an object provider, authorize a managed deployment, or claim that production interactive sync is implemented.

## Boundaries and non-goals

- No server plaintext access by default.
- No live database-file synchronization.
- No shared private containers with other Dutiva apps.
- No hidden backup key or plaintext recovery mechanism.
- No autonomous permanent deletion without explicit gates.
- No unconditional commitment to compression/chunking complexity without evidence.

## Evidence and activation gates

- Chunk/dedup/compression format requires measured storage savings, memory/CPU/device performance, corruption/integrity behavior, interruption/disk-full behavior, migration and restore evidence.
- Device transfer/recovery requires loss, coercion, wrong-device, revocation and restore drills.
- Sync requires exact-operation adversarial evidence under ADR-0045.
- Deletion automation requires deterministic enforcement and audit/undo evidence.

## Deferred or unresolved items

- Exact final object/chunk format and migration path.
- Whether compression/dedup complexity remains justified after measurements.
- Recovery-material UX and loss consequence wording.
- Exact deletion/undo/recovery-window behavior.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0028 | Library product/ciphertext/device-transfer/share-sheet direction carried forward with unified storage amendments. |
| ADR-0029 | Compression/chunking/deduplication carried forward conditionally with evidence gates and unified-model alignment. |
| Founder-approved Library pilot (2026-12-27 and subsequent decisions recorded in the pilot plan) | First backup milestone, portable PostgreSQL endpoint, and DLP1 pairing profile preserved without reopening selection. |
