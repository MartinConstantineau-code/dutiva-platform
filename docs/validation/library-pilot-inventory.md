# Library pilot hosted-capability inventory

**Status:** draft reviewed pilot inventory (2026-12-27)
**Package:** [Backend documentation index](../archive/backend/README.md)
**Decision record:** [ADR-0040](../archive/adr/0040-local-first-bring-your-own-cloud.md)
**Migration plan:** [Supabase migration plan](../plans/supabase-migration.md)
**Pilot preparation:** [Library pilot preparation](../plans/library-pilot.md)
**Source of truth for current implementation:** [Library backend](../../backends/library/README.md)

## 1. Scope and evidence

This is the precise Library inventory required before the ADR-0040 Phase 3
pilot. It reviews the Library-only backend source at platform main revision
`4ecce96819b587eae168bca56f4f54b64d3c3579`, before this planning branch. It is
derived from:

- `backends/library/README.md`;
- `backends/library/supabase/migrations/*.sql`;
- `backends/library/supabase/functions/library-sync/README.md` and router/backend source;
- `backends/library/supabase/functions/library-storage/README.md` and router/backend source;
- `backends/library/supabase/functions/library-sweep/README.md` and router/backend source;
- [the platform Phase 0 inventory](phase0-managed-backend-inventory.md) and its JSON ledger.

This is a source and design inventory, not production evidence. It does not
authorize creating a Supabase project, object bucket, deployed function,
scheduler, member account or client release.

## 2. Deployment status

Library is a greenfield pilot rather than a live migration:

- no hosted Library Supabase project exists;
- no production Backblaze B2 or other object bucket exists;
- no deployed edge function exists;
- no production scheduler exists;
- no production member data exists;
- existing evidence is disposable local validation only.

The backend source is nevertheless highly developed. The migration problem is
therefore not “move live Library data off Supabase”. It is **choose the correct
first hosted/member-controlled architecture before any production dependency is
created**.

Separately from that hosted backend source, the current Library core and app
already implement ADR-0028 decision 14's `own` S3-compatible route. That route
stores member-managed object credentials in the encrypted vault, writes sealed
chunks plus sealed item/collection records and tombs under the member's prefix,
and involves no Dutiva account. It is important evidence for the object-storage
adapter, but it is neither the approved backup milestone nor the full sync
target:

- it is a mutable mirror, not a point-in-time backup: replaced record
  generations, expired tombs and unreferenced chunks are swept, so a later
  deletion or replacement can remove the very state recovery would need;
- it uses last-writer-wins on sealed `updated_at` values over object listing,
  not transactional compare-write admission or server/member-endpoint ordering;
- device clocks and object-store listing behavior therefore remain correctness
  boundaries for multi-device writes;
- device-only items are not complete in the mirror unless their chunks and
  records have been moved or uploaded there.

The first backup/export implementation must therefore add immutable
point-in-time recovery evidence rather than recreate or merely rename this
existing mirror.

## 3. Inventory totals and provider coupling

| Surface | Count / state |
|---|---:|
| Edge functions | 3: `library-sync`, `library-storage`, `library-sweep` |
| Migration-derived tables | 18 |
| Migration-derived database functions | 48 |
| Observed RPC names | 30 |
| Supabase Storage buckets | 0 |
| Net-active cron declarations in the Phase 0 static scan | 0 |
| RLS-enabled tables | 18 |
| Policy statements | 15 |
| Direct PostgREST table candidates | 6 |
| TypeScript files referencing the service role | 4 |
| `auth.uid()` references | 27 |
| `auth.users` references | 18 |
| Auth admin/user API references | 2 |

The zero net-active cron count needs care: migration
`20261217090000_library_sweep_schedule.sql` does install an idempotent
pg_cron/pg_net caller when those extensions exist, but it is inert without
deployed Vault configuration and no hosted project exists. It is therefore a
prepared scheduler mechanism, not evidence of a running job.

## 4. Capability inventory

| Capability | Current Library implementation | Migration interpretation |
|---|---|---|
| Identity/session | Supabase Auth user id, copied-code magic-link template, member JWT at edge boundary, `shelf_accounts` self-provisioning | Pilot must separate accountless local use from optional hosted/member-endpoint sync identity. Portable PostgreSQL still needs an identity adapter. |
| Device registration/revocation | `shelf_devices`, `shelf_device_operations`, exact-retry register/rename/revoke RPCs, ciphertext labels | Device inventory is sync-endpoint metadata. Revocation is registration access control only, not key-compromise remediation. |
| Recovery metadata | `shelf_keys`, `shelf_key_operations`, exact-retry wrapped recovery envelope | The server stores only the wrapped envelope. Recovery-code format/rotation remains a separate product decision. |
| Ciphertext sync transport | `shelf_items`, `shelf_collections`, `shelf_sync_operations`, shared `shelf_change_seq`, conditional `baseRevision`, exact-retry payload fingerprints | This is the ordering-critical surface. It requires a transactional ordering service; object storage alone is insufficient for multi-device writes. |
| Encrypted object/blob storage | External S3-compatible object store; signed PUT/GET/DELETE brokered by `library-storage` | Already close to Profile A. The broker/signing policy and credential ownership are the adapter boundary. |
| Upload/session metadata | `shelf_manifests`, `shelf_manifest_chunks`, `shelf_chunks`, `shelf_item_chunks`, quota reservations | Requires transactional metadata even though bytes live in object storage. |
| Recompaction metadata | `shelf_chunk_rewrites`, rewrite-specific object generations, cleanup drain | Requires exact-once ledger state and delayed object deletion; it cannot be represented safely as raw object overwrites. |
| Quota/rate limiting | `shelf_usage`, `shelf_accounts.allowance_bytes`, `shelf_rate_windows`, upload reservations | Small control-plane metadata. Hosted quota is product policy only when Dutiva hosts; member-owned storage needs member-visible provider limits instead. |
| Object lifecycle/erasure | `shelf_object_deletions`, `shelf_item_object_cleanup`, `shelf_erasure_operations`, `library-sweep` | Requires durable deletion receipts and honest incomplete states. It is control-plane work but not a legal/financial verdict surface. |
| Public distribution/community/AI/push/billing | None present in Library source | These are not pilot dependencies. Do not add them to the pilot. |

## 5. Table-level reviewed classification

The Phase 0 heuristic classified most Library tables as portable PostgreSQL or
member-endpoint metadata. After review, this is the more precise pilot split:

| Reviewed group | Tables | Plaintext exposure and authority |
|---|---|---|
| Account, device and recovery metadata | `shelf_accounts`, `shelf_devices`, `shelf_keys`, `shelf_device_operations`, `shelf_key_operations` | Member UUID/device ids, ciphertext labels/envelopes, registration/revocation times and exact-retry receipts. No plaintext label, library key or recovery code. |
| Ordered ciphertext sync metadata | `shelf_items`, `shelf_collections`, `shelf_sync_operations` | Item/collection ids, ciphertext bytes, operation ids/fingerprints, tombstone state, server revisions and timestamps. The database is the current ordering authority. |
| Object/upload/recompaction metadata | `shelf_chunks`, `shelf_item_chunks`, `shelf_manifests`, `shelf_manifest_chunks`, `shelf_usage`, `shelf_chunk_rewrites`, `shelf_item_object_cleanup` | Opaque object keys, chunk ids, byte sizes, upload state, rewrite state, reference sets, usage and cleanup state. No object plaintext. |
| Abuse/lifecycle/erasure control metadata | `shelf_rate_windows`, `shelf_object_deletions`, `shelf_erasure_operations` | Per-member action counts/windows, object deletion claims, erasure state/receipts. Minimal but centralized operational metadata. |

This grouping is the pilot baseline. It corrects one oversimplification in the
heuristic output: `shelf_accounts` is not merely sync metadata; it is the
product-local hosted account/quota anchor. `shelf_object_deletions` is not only
erasure audit; it is also ordinary lifecycle garbage-collection state.

## 6. Action/RPC inventory by responsibility

### `library-sync`: member-facing ciphertext sync

| Action | Database responsibility |
|---|---|
| `register_device` | exactly-once device inventory registration, conflict on altered device id |
| `put_recovery_key` | exact-retry wrapped recovery-envelope write and replacement receipt |
| `rename_device` | exact-retry ciphertext device-label replacement |
| `revoke_device` | exact-retry registration revocation and subsequent active-device refusal |
| `inspect_devices` | narrow ciphertext device-label inventory for registration key-compatibility preflight, including before activation |
| `write` | serialized compare-write admission for sealed item/collection records, exact retry, conflict receipt, item-to-committed-manifest reference replacement |
| `feed` | server-revision ordered ciphertext feed with row and byte paging bounds |
| `export` | ciphertext export pages plus quota/usage/device/recovery metadata |

Important implementation invariants already present in the source:

- per-member writer RPCs serialize admission through commit before feed
  visibility can rely on the shared sequence;
- device clocks are not ordering authority;
- item upserts require a committed upload manifest;
- deletes retain the latest ciphertext and references long enough for lifecycle
  deletion and possible restore;
- operation ids are durable before network use and altered payloads under the
  same id fail closed;
- request bodies are bounded before parsing.

### `library-storage`: member-facing object-session broker

| Action group | Database/object responsibility |
|---|---|
| `open_upload`, `add_chunks`, `sign_upload`, `complete_chunk`, `commit_upload` | resumable exact-once upload sessions, byte-size verification, quota reservation, dedupe handling and signed PUT/HEAD flow |
| `sign_rewrite`, `complete_rewrite` | exact-once recompaction generations, smaller-size enforcement, atomic ledger switch and superseded-object cleanup |
| `sign_download` | signed GET for ledgered ciphertext chunks |
| `cleanup_status` | exact per-item cleanup counts without mutation |
| `delete_item_chunks` | durable object-deletion outbox, bounded signed DELETE batch, honest remaining counts |
| `erase_account` | erasure object union, deletion outbox, incomplete/retry states, Auth-user deletion only after object evidence is clean |

The member never receives object-store credentials. In the current hosted
compatibility shape the edge function holds them. In a member-owned profile,
credential custody and signing responsibility must be redesigned rather than
assumed.

### `library-sweep`: internal lifecycle worker

The sweep aborts expired uploads, prepares bounded tombstoned-item deletion,
claims due object-deletion rows, verifies canonical/rewrite object-key shape,
issues signed DELETEs, drains cancelled rewrite generations and finishes
erasure receipts only when object evidence is empty. It uses an internal shared
secret rather than a member JWT.

## 7. Plaintext and correlation review

The schema's central privacy claim is strong: no plaintext title, filename,
note, tag, search text, thumbnail, library key, file key, recovery code or
public/share-link data is stored. The remaining hosted-visible metadata is not
zero:

- the product-local Supabase Auth `user_id` is a direct member identifier;
- item, collection, device, manifest, operation and rewrite ids are visible;
- chunk ids are plaintext-content-derived hashes used for within-library
  dedupe; they are opaque in ordinary use but can confirm a known candidate
  chunk to someone who can read the ledger;
- ciphertext sizes, object counts, revision order, timestamps, rate windows,
  quota use and lifecycle state are visible;
- the current `shelf_change_seq` is shared across members. Feed rows are
  filtered per member, but revision gaps can still reveal something about
  overall hosted activity timing/volume;
- tombstoned-item object deletion is prepared on a bounded 30-day retention
  path, so deletion is not immediate physical erasure;
- Backblaze versioned-bucket semantics can leave hidden ciphertext versions
  provider-side until the lifecycle rule processes them.

None of these facts invalidates the pilot. They are exactly the metadata and
retention decisions the pilot must disclose, minimize or redesign before
production activation.

## 8. Authority analysis

| Authority | Current holder | Pilot implication |
|---|---|---|
| Content authority | Member device/core only | Correct. Do not move plaintext interpretation into the endpoint. |
| Ordering authority | PostgreSQL sequence plus transactional RPC admission | Must be replaced by a protocol-correct member-controlled endpoint or a constrained managed ordering service. Object storage cannot assume this role. |
| Upload/object integrity authority | PostgreSQL ledger plus signed object HEAD/DELETE evidence | Can remain a capability adapter, but ownership of signing keys and endpoint policy must be explicit. |
| Quota/rate authority | Hosted database | Dutiva-hosted quota is managed-control-plane state. Member-owned deployments need local/endpoint policy instead of Dutiva entitlement metering. |
| Lifecycle/erasure completion authority | Hosted database plus sweep worker | Needs portable durable deletion receipts and an operator-visible incomplete state. |
| Legal/financial verdict authority | None found | Library does not need a verdict control plane for the pilot scope. |

## 9. Object-storage-only answer

Plain object storage is sufficient for immutable ciphertext artifacts:
content-addressed chunks, sealed backups and export packages. It is not
sufficient for the Library multi-device metadata protocol because the protocol
requires compare-write admission, exact retry, monotonic revision assignment,
per-member serialization, conflict receipts, tombstones, quota reservations and
transactional reference replacement.

A single-writer or manually serialized object-only mode could be designed, but
it would be a narrower product with explicit fork/lost-update behavior. It is
not a safe substitute for the Library pilot's multi-device sync. The first
full bring-your-own-cloud profile therefore needs encrypted object storage
**plus** a small protocol-correct sync endpoint, or an explicitly constrained
managed ordering service.

## 10. Pilot implications

1. Library is the correct first pilot and is greenfield: no live production
   data or deployed managed dependency must be unwound.
2. The pilot should extract the existing PostgreSQL/edge semantics into a
   backend-neutral protocol before creating any production Supabase project.
3. The first full own-cloud profile should be object storage plus a small sync
   endpoint; object-only operation must either be excluded or explicitly
   scoped to immutable artifacts/local backup.
4. Portable PostgreSQL remains a reasonable implementation substrate for the
   endpoint where a service database is justified. Supabase-specific Auth,
   PostgREST, service-role edge functions, pg_cron/pg_net and project refs are
   adapter details, not the target contract.
5. The most important unresolved decisions are endpoint ownership/deployment
   shape, identity/pairing, metadata retention/correlation, credential custody
   for object signing, and whether any Dutiva-hosted convenience pilot is
   needed at all before member-controlled evidence exists.
