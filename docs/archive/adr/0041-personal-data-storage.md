# ADR-0041: Encrypted SQLite as the personal-data store, user-owned sync as a protocol [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0045](../../adr/0045-local-first-storage-backend.md).
**Date:** 2026-12-25
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva's personal products — Invest, Wellness, Library, and
personal budgeting/assistant products when they use this platform — plus the
shared storage and synchronization contract in `dutiva-core`. Enterprise and
organizational products use the same local primitives only where offline access
is appropriate; their authoritative multi-user records remain governed by their
own product decisions.
**Builds on:** [ADR-0001](0001-native-platform.md) (the core is the product),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (product isolation),
[ADR-0005](0005-local-first.md) (offline is whole),
[ADR-0012](0012-wellness-own-model-own-storage.md) (member-controlled storage),
[ADR-0028](0028-library-native-app.md) (Library's key recovery and object
layout), [ADR-0031](0031-per-product-cores.md) (per-product cores), and
[ADR-0040](0040-local-first-bring-your-own-cloud.md) (the proposed
backend-neutral local-first cloud boundary).

## Context

The personal products share one storage shape: one person, a small number of
devices, structured private records, offline use as a core requirement, modest
write volume, and optional synchronization. They also share one hazard: a
local-first product can appear durable while a lost phone, an uncertain network
answer, a database migration or a bad cloud-file copy silently destroys the
records that exist only on that device.

The platform already uses SQLite through SQLCipher for the encrypted vault.
Invest, Wellness and Library already depend on local transactional writes,
outboxes, server revisions, tombstones and exact retries. Library additionally
separates metadata from sealed content chunks and has a member-visible recovery
key. These are proven product constraints, not a new storage experiment.

The founder directed implementation of the personal local-first storage study
on 2026-12-25. The study's central finding was that SQLite fits all five
personal application domains, but only inside strict boundaries: SQLite is the
device's transactional store, not the cloud backend and never the object copied
directly between devices. On 2026-12-26 the founder clarified the server-side
boundary: PostgreSQL remains acceptable where a service database is truly
justified, but the current direction is to migrate away from Supabase and other
managed-database dependencies rather than deepen them. ADR-0040 carries the
broader proposed backend-neutral architecture; this ADR binds the personal
storage/sync contract that must survive that migration.

## Decision

1. **Encrypted SQLite is the canonical local store for structured personal
   records.** Account, transaction, portfolio, journal, habit, memory,
   assistant, catalog, indexing, synchronization and recovery state live in
   SQLite with strict schemas, migrations, foreign keys and indexes. SQLCipher
   or an equivalent reviewed encrypted SQLite layer is required for sensitive
   personal records; app-private plaintext SQLite is not enough for the
   personal privacy posture. Small device preferences may remain in platform
   preference stores when they are not personal records.
2. **Isolation stays per product and per install.** Each product keeps its own
   database, keys, permissions, erasure boundary and recovery story. Shared
   infrastructure never becomes a shared private database, keychain, account
   or data container. ADR-0002 remains binding.
3. **A live SQLite file is never synchronized.** Cloud drives, object stores
   and sync services must not copy or merge the active database file or its
   WAL/SHM/journal sidecars. A portable copy is produced only through a
   consistent backup/snapshot path; multi-device continuity uses encrypted
   operation batches, snapshots and manifests reconciled by the core.
4. **Synchronization is a protocol owned by the core.** Writes are committed
   locally with durable operation identifiers and outbox rows in the same
   transaction as the domain mutation. Retries are exact or idempotent.
   Deletes use tombstones. Financially or personally meaningful conflicts use
   deterministic conflict copies or member review, never silent whole-record
   loss merely because two devices disagree.
5. **Large bytes stay outside the relational store.** Documents, photos,
   audio, video, model files, exports and sealed Library chunks live in
   content-addressed or otherwise explicitly managed files/objects. SQLite
   holds their metadata, hashes/manifests, ownership, indexing and sync state.
   This keeps backup, deduplication, streaming, eviction and resumable transfer
   tractable.
6. **SQLite does not replace PostgreSQL where a service backend is required.**
   PostgreSQL remains appropriate for connected-mode multi-user authorization,
   relational integrity, scheduled ingestion, transactional server operations
   and server-written verdicts. The target backend shape is portable,
   self-hostable PostgreSQL rather than a required Supabase or other
   managed-database service. Existing Supabase/Firebase dependencies are
   transitional implementation surface, not the architectural goal; new personal
   product work must not deepen managed-database lock-in, and provider-specific
   edge/function/RPC behavior must stay isolated behind migration-friendly
   service boundaries. Personal apps minimize required dependence on any server
   database; organizational products may legitimately depend on PostgreSQL more
   heavily.
7. **User-owned cloud storage is a destination, not a database server.**
   Google Drive, OneDrive, Dropbox, WebDAV/Nextcloud, self-hosted storage and
   Dutiva-managed cloud may store encrypted immutable objects, snapshots and
   manifests behind a provider-neutral interface. Apple-native storage may be
   an Apple-specific provider, but it is not assumed to be a universal
   cross-platform backend. Provider integrations must not require multi-object
   atomic transactions: objects become durable before a manifest points at
   them, and interrupted publication remains recoverable.
8. **Backup and recovery come before interactive bring-your-own-cloud sync.**
   The first portable artifact is an encrypted, versioned export/backup with
   restore and integrity evidence. Key recovery or device-pairing is part of
   the product design, not an implementation detail. A key that cannot be
   recovered means the member must be told plainly what device loss means.
9. **Browser storage is a different implementation of the same contract.**
   SQLite-WASM/OPFS or another browser store must preserve the same encrypted
   snapshot, migration, recovery, quota-failure and erasure semantics. Browser
   private modes, storage eviction, cross-origin isolation and OPFS differences
   are product constraints to test, not edge cases to discover after release.
10. **Migration discipline is append-only.** Shipped migrations are immutable,
    upgrade paths are tested, a newer database is refused rather than
    corrupted, and destructive erasure covers relational rows, FTS shadow
    state, outboxes, artifact files, keys, provider manifests and recovery
    state according to the product's erasure promise.

## Consequences

- The current native-platform direction is confirmed rather than reversed:
  SQLCipher/SQLite remains the personal store, with Library as the reference
  for metadata/blob separation and Invest/Wellness as references for
  operation/outbox synchronization.
- Personal products outside this repository, including KindBudget and the
  GenAI/Nova assistants, should align with this contract through their own
  native storage implementations before any deeper rewrite into the shared
  Rust core is considered. Semantic alignment — encryption, outboxes,
  tombstones, exact retry, backup and recovery — has priority over code
  consolidation.
- Plaintext Room or SharedPreferences JSON may remain as legacy migration
  input, but new personal-product work should not expand either as a primary
  store for sensitive records.
- Bring-your-own-cloud work begins with backup/restore and one provider
  prototype. It must not begin by copying vault files into a consumer cloud
  folder.
- Backend migration planning must distinguish PostgreSQL-the-database from
  Supabase-the-managed-platform. Keeping PostgreSQL where justified does not
  preserve Supabase as a requirement; managed-database removal needs an explicit
  inventory and product-by-product migration order rather than a destructive
  rewrite.
- Product documentation and privacy copy must distinguish four properties
  that are often conflated: local, encrypted, backed up and synchronized. One
  does not imply the others.

## Validation expectations

A storage implementation claiming conformance needs evidence for:

1. mutation plus outbox atomicity under crash/failure injection;
2. exact retry after an uncertain network answer;
3. migration from the currently shipped plaintext or legacy representation;
4. wrong-key, lost-key, corrupted-copy and key-store-unavailable behavior;
5. backup export and restore onto a fresh install or second device;
6. erasure of both metadata and external artifacts;
7. browser quota, private-mode and cross-origin-isolation behavior where the
   product ships in a browser;
8. no plaintext SQLite header or sensitive fixture text in the database,
   snapshot, export or sync object at rest.
