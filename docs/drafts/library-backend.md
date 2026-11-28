# Library backend proposal

**Status:** proposal only, 2026-11-28. No project, repo, migration,
bucket, key or client change is made here. Martin decides whether Library
gets this backend.

## Decision sought

Create a dedicated Supabase project for Dutiva Library in `ca-central-1`,
or keep Library device-only for launch. The recommendation is to launch
device-only first and create this project only when sync, backup and a
second device are funded and legally reviewed.

## What the project would hold

The server is storage and accounting metadata only. It must never hold a
file's plaintext, file key, file name, title, tags, notes, extracted
words, thumbnails or search index. Those stay encrypted under `shelf@1`
on the device, exactly as ADR-0028 decision 2 requires.

| Object | Contents | Why it exists |
|---|---|---|
| `shelf_accounts` | `user_id`, plan/state, storage allowance bytes, created/updated/deleted timestamps | account entitlement and erasure anchor |
| `shelf_items` | item id, owner, encrypted-record version, ciphertext byte size, chunk count, created/updated/deleted/synced timestamps | integrity, quota, sync cursors and deletion; no descriptive plaintext |
| `shelf_chunks` | chunk id/item id, owner, ciphertext byte size, storage object key, uploaded/deleted timestamps | storage accounting and lifecycle |
| `shelf_devices` | device id, owner, public device key fingerprint, label ciphertext, registered/last-seen/revoked timestamps | pairing and revocation, never the library key |
| `shelf_pairing_offers` | offer id, owner, expiry, one-time wrapped-key ciphertext, claimed device id | second-device setup; plaintext keys never pass through |
| `shelf_usage_days` | owner, UTC day, stored bytes, uploaded/downloaded bytes | cost telemetry and allowance enforcement |
| storage bucket `shelf-objects` | sealed chunks and encrypted item records only | ciphertext at rest |

No public sharing table, public link, catalog, content scan, transcription
index or server-side filename exists.

## Row-level security

- Every table is owner-scoped: `auth.uid() = user_id` for select, insert
  and update; no cross-member read exists.
- No anonymous access. New account creation happens through one
  authenticated self-serve RPC which validates the caller is creating
  only their own row.
- Item/chunk deletes are not client table deletes: the client marks the
  encrypted record deleted; service-role lifecycle workers purge expired
  ciphertext.
- Storage objects are private only. Signed upload/download URLs are
  issued by an edge function after validating ownership, key shape, size
  and remaining allowance.
- Service role is never shipped in the app. Clients receive only the
  publishable key.
- No cross-project foreign key, replication, analytics identifier or
  shared service key (ADR-0002).

## Functions and server work

1. `shelf-sync`: returns encrypted item-record changes after a cursor,
   accepts encrypted records last-writer-wins by server clock, and stores
   only sizes/timestamps/checksums of ciphertext.
2. `shelf-storage`: mints short-lived signed upload/download URLs after
   quota and ownership checks.
3. `shelf-pair`: creates/claims second-device pairing offers, expiring
   in minutes; stores wrapped-key ciphertext but never an unwrap secret.
4. `shelf-lifecycle`: purges tombstoned items after 30 days, removes
   orphaned chunks, and executes account erasure.
5. `shelf-usage`: rolls storage usage into `shelf_usage_days`; hard cap
   or refusal behavior is decided with the paid-plan design.

The backend does not run an AI assistant or content pipeline at launch.
If one is added later it gets its own ADR-0034 ceiling and privacy review.

## Deletion and erasure

Recently deleted lasts 30 days, then ciphertext chunks and encrypted
records are purged. Account erasure immediately revokes pairing and
signed access, deletes every object and row for that account, and leaves
only legally required billing records if billing is later added. Because
the server cannot decrypt content, recovery after purge is impossible;
the client must say so before upload.

## Changes required in ADR-0028

ADR-0028 already assumes a new Supabase project, but decision 1 says
builds are testing builds until it exists. If Martin approves this
backend, amend or supersede ADR-0028 to record:

- the concrete project boundary and launch plan;
- free/paid storage allowance and who pays (ADR-0006);
- whether a hard storage cap is enforced or uploads fail at allowance;
- retention periods for ciphertext tombstones and usage rows;
- legal/privacy approval for storing usage records and device records;
- deployment ownership for the new schema repository.

## Cost and launch impact

A dedicated paid Micro project would add roughly US$10/month in the
existing Pro organization before tax/usage, plus object storage and
bandwidth. The cheap path remains device-only launch: no new monthly
project cost, but no account, sync, backup or second-device restore.

## Open questions for Martin

1. Should Library launch device-only, or wait for this backend?
2. What free storage allowance and paid tiers, if any?
3. Are 30-day tombstones and per-day usage rows acceptable after legal
   review?
4. Who owns the new backend repository and operational runbook?
5. Should second-device pairing be in the first backend version or a
   later one?
