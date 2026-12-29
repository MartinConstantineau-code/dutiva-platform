# Store and encryption

## Overview

Dutiva uses an encrypted database on the device to protect stored information. Encryption makes the stored data unreadable without the appropriate key. This protects the stored copy; it does not mean all information sent to a server is end-to-end encrypted. For server-readable assistant memories, see [Memory and AI](Memory-and-AI.md#the-encryption-boundary). Archive has a distinct [file encryption and recovery design](Library-App.md#the-keys-and-where-the-bytes-are).

If the key cannot be read, the app must not treat that as proof the database is corrupt or silently replace the key. Starting again can lose information that has not synchronized, including device-only information. An account is not a recovery key. See [key handling](#the-key) and [recovery safeguards](#snapshot-and-recovery-safeguards) for platform-specific behavior.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [The cipher: SQLCipher with libtomcrypt](#the-cipher-sqlcipher-with-libtomcrypt)
- [The key](#the-key)
- [Schema](#schema)
- [Migrations](#migrations)
- [Wipe](#wipe)
- [What is on disk](#what-is-on-disk)
  - [Native unreadable-copy recovery](#native-unreadable-copy-recovery)
  - [Snapshot and recovery safeguards](#snapshot-and-recovery-safeguards)

Back to [Home](Home.md). The on-device database: `store.rs` in
`dutiva-core`, built on `core/dutiva-sqlcipher`.

## The cipher: SQLCipher with libtomcrypt

`dutiva-sqlcipher` is a build-only crate with no Rust API. Its build
script compiles one static archive, `libsqlcipher.a`, from the
`sqlcipher-src` crate (pinned at `=420.0.0`, the version
`sqlite-wasm-rs` builds for the browser, so a device and a browser run
the same SQLCipher): the SQLCipher 4.20 amalgamation (SQLite 3.54.1) plus libtomcrypt 1.18.2, which provides
AES-256, HMAC, PBKDF2 and the Fortuna random generator. rusqlite (feature
`sqlcipher`, not bundled) asks the linker for `sqlcipher`; depending on
this crate is what puts the library on the link path.

Why this shape:

- **No OpenSSL anywhere.** The same C builds for Android, iOS, Linux and
  macOS, cross-compiled from any host, with only the NDK or Xcode. There
  is no Perl or OpenSSL build step, so Android builds run from any shell
  or Android Studio.
- **One file format everywhere.** It is the format SQLCipher's
  WebAssembly build (`sqlite-wasm-rs`) reads and writes, which keeps the
  later web app open.
- **Randomness fails closed.** Fortuna is seeded from the operating
  system (`/dev/urandom`, or `CryptGenRandom` on Windows). The
  clock-jitter fallback is compiled out, so if the system source fails,
  opening a database fails rather than using weak randomness. On the
  Windows GNU toolchain (host tests only), `libsqlcipher.a` is a one-line
  linker script naming `libsqlcipher_objs.a` and then advapi32, because
  GNU ld resolves left to right and rustc would otherwise put advapi32
  ahead of the archive.
- **Temp files stay off plaintext disk.** `SQLITE_TEMP_STORE` is 2
  (memory unless asked) everywhere and 3 (always memory) on Android.

The SQLite options match rusqlite's own bundled-SQLCipher build (FTS5,
JSON1, R-tree, STAT4 and so on; extension loading is compiled out).
`.cargo/config.toml` sets `SQLCIPHER_NO_PKG_CONFIG=1` so rusqlite can
never pick up a system `libsqlcipher` instead.

The store test `the_cipher_is_sqlcipher_with_libtomcrypt` checks
`PRAGMA cipher_provider` is `libtomcrypt` and the cipher version is 4.x.

## The key

- **32 random bytes per install, held by the platform's secure store:**
  Keychain on iOS and macOS, Android Keystore, libsecret on Linux. The
  core receives the key on `open` and never writes it anywhere. Native apps
  use the shared key helper in `packages/dutiva_vault`: the stored value is
  exactly 32 bytes as 64 hexadecimal characters, malformed existing material
  is never overwritten or silently regenerated, and a read/write failure is
  a key-store failure rather than evidence that the encrypted copy is
  corrupt. On Linux the helper first checks the session bus for
  `org.freedesktop.secrets`, because calling the libsecret plugin with no
  Secret Service can terminate the process before Dart can classify the
  failure; explicit `SECRET_BACKEND=file` and the Flatpak/Snap portal-file
  cases are left to the plugin's own backend rules. Library is the deliberate
  exception after its key-recovery implementation: its database key is
  `BLAKE3.derive_key("dutiva library store v1", library key)`, so the
  library recovery code opens both metadata and items; a platform-held
  random Library store key is read only to migrate a vault written before
  that change, then `Store::rekey` moves the file to the derived key.
  Malformed legacy migration material is left untouched because a migrated
  vault does not need it, while a genuine key-store failure still fails
  closed. Library's foreground and background open paths share
  `apps/library/lib/device_keys.dart` for that migration-key rule; neither may
  require an absent legacy key after migration. Losing that migration key
  before it has migrated still cannot be repaired.
- **Raw key, no passphrase step.** The store sets `PRAGMA key =
  "x'…'"`, which skips SQLCipher's passphrase key derivation because the
  key is already 256 random bits.
- **A wrong key fails fast.** The first query against `sqlite_master`
  proves the key; a wrong one returns `StoreLocked`.
- **Losing the key** (an app reinstall, a wiped keystore) can require a fresh
  sign-in and sync for products with an available server copy; losing a local key does not itself delete that server copy. Device-only entries and changes that had not
  synced may be unrecoverable from the old file. Library instead derives its store key
  as above precisely because there is no server-side recovery for a
  private library.

In the Invest app, `flutter_secure_storage` holds the key as 64 hex
characters under `dutiva.invest.db_key.v1`. On Android it stores the
value wrapped by a key from the Android Keystore; the on-device check
of 2026-11-10 confirmed the database has no readable SQLite header and
the key is never stored raw ([Roadmap](Roadmap.md)).

## Schema

Two kinds of rows live here and never mix:

- **Server rows** are a copy of what the server holds. A sync replaces
  them wholesale in one transaction; the client never edits them.
- **The outbox** is what the member did on this device that the server
  has not confirmed yet.

| Table | Columns | Notes |
|---|---|---|
| `accounts` | `id`, `name`, `kind`, `base_currency`, `cash_balance`, `status` | Server rows. Balances stored as decimal text. |
| `cash_events` | `id`, `account_id`, `kind`, `amount`, `currency`, `balance_after`, `note`, `created_at` | Server rows; indexed by `(account_id, created_at DESC)`. |
| `outbox` | `op_id`, `op`, `account_id`, `cash_kind`, `amount`, `note`, `created_at`, `state`, `error`, `attempts` | `state` is `pending` or `rejected` (a `CHECK`). `attempts` counts sends tried. |
| `meta` | `key`, `value` | The session, the owner's user id, the last sync time, the memory pull cursor (`memory_cursor_seq`), the acknowledged product-local memory consent epoch, and Library's durable hosted device id/plaintext-local label/ciphertext/`registered` marker (`library_hosted_device_*`). The ciphertext is written before first network use; the marker means only that the server answered that exact registration successfully. |
| `memories` | The memory record's fields, plus `consent_revision`, `change_seq`, `embedding` and `embedding_model` | Migration 2 (`src/migrations/0002_memory.sql`); migration 42 adds the acknowledged consent revision and server change sequence. Constraints hold the record's invariants; a tombstone has no text. See [Core](Core.md#memory). |
| `memory_outbox` | `seq`, `memory_id`, `op`, `payload`, `created_at`, `state`, `error`, `attempts`, `operation_id`, `expected_epoch`, `expected_revision` | Memory changes not yet confirmed by the server, in order. `state` is `pending`, `rejected` or `held` (a legacy positive/content operation awaiting an explicit fresh choice); every row has a durable operation UUID. |
| `guide_lines` | `id`, `section`, `kind`, `body`, `mode`, `sort_order`, `source`, `affirmed_at`, `created_at`, `updated_at`, `archived_at`, `revision`, `sent`, `error`, `link_type`, `link_ref`, `pair_id`, `provider_include`, `sync_op_id`, `server_revision` | Migration 4 (`src/migrations/0004_guide.sql`); the link and the pair in migration 5 (`0005_guide_links.sql`), the provider flag in migration 7 (`0007_guide_provider.sql`), the durable operation UUID in migration 55 (`0055_guide_sync_operation_ids.sql`), and the authoritative server revision in migration 71 (`0071_guide_server_revisions.sql`). The field guide's lines; `CHECK`s hold the sections, kinds, length, and no Mira line on the hard-day card. See [Core](Core-Wellness.md#the-field-guide). |
| `habits` | `id`, `name`, `small_version`, `sort_order`, `created_at`, `archived_at`, `revision`, `sent`, `error`, `sync_op_id`, `server_revision` | Migration 6 (`0006_habits.sql`); migration 53 (`0053_habit_sync_operation_ids.sql`) adds the durable operation UUID for the waiting revision, and migration 72 (`0072_habit_server_revisions.sql`) the authoritative server revision used as the conditional-write base. Wellness's habits; see [Core](Core-Wellness.md#habits-and-your-days). |
| `habit_logs` | `habit_id`, `day`, `done`, `revision`, `sent`, `error`, `sync_op_id`, `server_revision` | Migration 6; migration 53 adds the durable operation UUID, and migration 73 (`0073_habit_tick_server_revisions.sql`) the authoritative present/absent server revision used as the conditional-write base. One tick state per habit and day; a tick taken back stays as `done = 0` until the server has dropped it. |
| `journal_entries` | `id`, `body`, `shared_at`, `created_at`, `local_day`, `updated_at`, `deleted`, `embed`, `revision`, `sent`, `error`, `sync_op_id`, `server_revision` | Migration 8 (`0008_journal.sql`); migration 50 (`0050_journal_local_days.sql`) adds the captured member-local day, migration 51 (`0051_journal_sync_operation_ids.sql`) the durable operation UUID for the waiting revision, and migration 69 (`0069_journal_server_revisions.sql`) the authoritative server revision used as the conditional-write base. Wellness's private pages; a deleted page stays as `deleted = 1` until the server has dropped it, and `embed` asks the next push to index or withdraw it for Mira. See [Core](Core-Wellness.md#the-journal-the-letter-and-your-record). |
| `record_items` | `id`, `kind`, `title`, `note`, `occurred_on`, `mira_shared`, `created_at`, `deleted`, `revision`, `sent`, `error`, `sync_op_id`, `server_revision` | Migration 8 (`0008_journal.sql`); migration 52 (`0052_record_sync_operation_ids.sql`) adds the durable operation UUID for the waiting revision, and migration 70 (`0070_record_server_revisions.sql`) the authoritative server revision used as the conditional-write base. Your record, the five kinds as a `CHECK`. |
| `letters` | `week_key`, `lang`, `body`, `created_at` | Migration 8. The Sunday letters this device has seen, one per week. |
| `guide_sections` | `section`, `mira_shared_at`, `revision`, `sent`, `error`, `sync_op_id`, `server_revision` | Which sections Mira may read; never `s6` (a `CHECK`). The durable operation UUID arrives in migration 55 (`0055_guide_sync_operation_ids.sql`), and the authoritative server revision in migration 71 (`0071_guide_server_revisions.sql`). |
| `checkins` | `day`, `mood`, `energy`, `sensory_load`, `mira_reads`, `note`, `day_mode`, `updated_at`, `revision`, `sent`, `error`, `mode_revision`, `mode_sent`, `mode_error`, `sync_op_id`, `mode_sync_op_id` | Migration 3 (`src/migrations/0003_checkin.sql`), sensory load in migration 10 (`src/migrations/0010_checkin_sensory.sql`), who may read it in migration 11 (`src/migrations/0011_checkin_visibility.sql`), durable operation UUIDs in migration 54 (`0054_checkin_sync_operation_ids.sql`), and the separate mode refusal in migration 74 (`0074_checkin_server_revisions.sql`). Wellness's recent check-ins, one per day, with the scales and modes as `CHECK`s. A content or mode revision ahead of its sent revision is waiting to go out; the matching error is the server's refusal. See [Core](Core-Wellness.md#check-ins). |
| `checkin_sync_states` | `day`, `server_revision`, `mode_server_revision` | Migration 74 (`0074_checkin_server_revisions.sql`). Independent authoritative server revisions for check-in content and day modes. The metadata survives mode-only physical-row cleanup and local content pruning; it is synchronization authority, not member content. |
| `journey_privacy`, `journey_privacy_withdrawn` | A part, whether Mira may read it, whether the server knows that state, the queued revision, durable `sync_op_id`, authoritative `server_revision`, refusal `error`, and what a closed part withdrew | Migration 12 (`src/migrations/0012_journey_privacy.sql`); migration 43 (`0043_journey_privacy_sync.sql`) adds the sync state, migration 56 (`0056_journey_sync_operation_ids.sql`) the revision's durable operation UUID, and migration 75 (`0075_journey_server_revisions.sql`) the per-part conditional-write base and refusal. Wellness's four master consent switches. A part with no row reads as shared; a local change is dirty until sync admits it, and a conflicted choice stays held rather than being silently rebased. See [Core](Core.md#the-core-api). |
| `money_feelings` | `day`, `feeling`, `amounts_shown`, `updated_at` | Migration 14 (`src/migrations/0014_steady.sql`). Invest's money check-in, one row a day (a `NULL` feeling is a day shown anyway before answering); local only, never synced. See [Core](Core-Invest.md#steadying). |
| `positions`, `price_marks`, `fx_rates`, `book_marks`, `index_marks`, `overnight` | Holdings; prices per instrument and source; exchange rates; the whole book's daily values; the market index's closes; the overnight insights in both languages | Migration 15 (`src/migrations/0015_portfolio.sql`). Invest's portfolio as the device last read it: a copy of the server's rows, amounts as decimal text, replaced whole on every sync, never written by the holder. See [Core](Core-Invest.md#the-portfolio). |
| `charters`, `decisions` | Charter versions and the decision log; a draft also carries `sync_revision` | Migration 19 (`src/migrations/0019_charter.sql`); migration 57 (`0057_charter_sync_revisions.sql`) adds the server-owned revision used for draft compare-writes; migration 58 (`0058_charter_unsent_sidecar.sql`) marks the sidecar representation boundary. Server rows are replaced on sync; an unsent draft's working body and base revision stay in the separate `charter.unsent_draft` sidecar so the row remains server truth. See [Core](Core-Invest.md#writing-the-charter). |
| `shelf_items`, `shelf_collections`, `shelf_members`, `shelf_text` | An item's kind, type, title, size, header and wrapped file key, its own fields and where it was left off; collections and who is in them; the FTS5 index of titles, tags, notes and file words | Migration 28 (`src/migrations/0028_shelf.sql`). Dutiva Library's shelf; an item's bytes are never here: the app keeps them sealed, a file per item. See [Core](Core-Library.md#library). |
| `shelf_hosted_collections`, `shelf_hosted_cursor` | Dirty hosted collection state, its mirror/server revision, a durable prepared deterministic operation id/base revision/ciphertext, and the shared server-feed cursor | Migration 60 (`src/migrations/0060_library_hosted_collection_sync.sql`). Hosted Library collection sync state inside the encrypted vault. Operation envelopes are written before first network use so uncertain retries are byte-for-byte identical; because metadata-write ids/ciphertext are deterministic under the library key, even losing only an unflushed browser envelope regenerates the same exact write. See [Core](Core-Library.md#library). |
| `shelf_hosted_uploads`, `shelf_hosted_upload_chunks` | Durable hosted object-upload operation/session state and per-chunk completion evidence | Migration 61 (`src/migrations/0061_library_hosted_uploads.sql`), with commit intent added by migration 63 (`0063_library_hosted_commit_intent.sql`). Operation ids are deterministic under the library key for one exact chunk shape and object-upload epoch (the latest admitted server revision, with terminal rotations chaining from the prior id); they are written before `open_upload` can first reach the network, and `commit_started` is written before `commit_upload` can first reach it; rows intentionally survive item deletion because deleting local mutable state must not erase evidence of an uncertain network effect. Chunk rows are local completion evidence only, while the server manifest/object ledger remains authority. See [Core](Core-Library.md#library). |
| `shelf_hosted_items` | Dirty hosted item state, its mirror/server revision, and durable prepared deterministic operation id/base revision/ciphertext/manifest id | Migration 62 (`src/migrations/0062_library_hosted_item_sync.sql`). Mutations of `synced` items mark dirty state atomically in the encrypted vault. `deleted` is local removal-mode state: 0 for an item-record upsert, 1 for removal from hosted storage while device copies remain, and 2 for erase-everywhere. Recently deleted remains part of the item record upsert. See [Core](Core-Library.md#library). |
| `shelf_hosted_items.object_cleanup_done` | Durable local evidence that exact item-scoped hosted object cleanup has drained | Migration 64 (`0064_library_hosted_object_cleanup.sql`) adds the flag; migration 65 (`0065_library_replacement_cleanup.sql`) marks pre-replacement-capture live rows complete because they had no captured replacement rows to drain, while tombstones remain pending exact evidence. See [Core](Core-Library.md#library). |
| `shelf_hosted_rewrites` | Durable hosted rewrite operation id and exact replacement ciphertext for one chunk | Migration 66 (`src/migrations/0066_library_hosted_rewrites.sql`). The row is written before the replacement file is handed out or any rewrite network call, so crash recovery can exact-retry the same server operation and can repair a missing local chunk file. It is deleted only after server completion and the local chunk length update commit together; definitive terminal server evidence rotates only the operation id, and forgetting the chunk itself cascades the rewrite ciphertext away. See [Core](Core-Library.md#library). |
| `shelf_chunks` | `id`, `sealed_len` | Migration 29 (`src/migrations/0029_shelf_pack.sql`), with `shelf_items.format` and `manifest`; migration 30 (`0030_shelf_transform.sql`) adds `shelf_items.transform` (0 none, 1 `jpeg_jxl`, 2 `png_jxl_pixels`); migration 31 (`0031_shelf_recompact.sql`) adds `shelf_chunks.packed` (recompaction has tried the chunk). The `shelf@2` chunks this device holds for the library, each once however many items list it; the bytes are the app's files. `sealed_len` describes the generation of the local ciphertext bytes, so applying a pulled record does not overwrite it with a different valid hosted generation; a pulled record's length only seeds a chunk row this device does not already have. See [Core](Core-Library.md#library). |
| `mira_unsent` | `thread_id`, `text`, `lang`, `self_harm`, `others`, `held_at` | Migration 9 (`src/migrations/0009_mira_unsent.sql`). A crisis turn held unsent, one per thread (`thread_id` the key, a new hold replacing the old); local only, never synced. See [Core](Core-Wellness.md#mira). |
| `mira_unsent_photos` | `thread_id`, `position`, `photo` | Migration 9. The held turn's photos as blobs, in order; `ON DELETE CASCADE` from `mira_unsent`. |

All tables are `STRICT`. Each connection runs `journal_mode = WAL`,
`foreign_keys = ON` and `secure_delete = ON`, so deleted rows are
overwritten on disk.

## Migrations

`MIGRATIONS` is an ordered list of SQL batches, each `include_str!`'d
from `src/migrations/`; migration 2 (`0002_memory.sql`) has its
constraint check `check_0002.py` beside it. `PRAGMA user_version`
records how many have run. Opening a database runs the missing ones in
one transaction. A file whose `user_version` is **newer** than the app's
`SCHEMA_VERSION` is refused (`Store("schema_newer_than_app")`) rather
than risk corrupting it.

To change the legacy schema: append a batch to `MIGRATIONS` and never edit a
batch that has shipped. `SCHEMA_VERSION` is derived from
`MIGRATIONS.len()`, so adding the batch is the only version change. Existing
products remain on this linear compatibility path.

Économie is the first product-scoped composition. It reuses this encrypted
connection hardening but not the legacy global migration chain: ordered
append-only migrations carry a product namespace, one-based contiguous
version and SHA-256 checksum, and applied rows live in
`dutiva_schema_migrations`. Opening refuses a newer, noncontiguous or
checksum-mismatched product schema. New composable product schemas use that
mechanism; existing product migration files and `user_version` behavior do
not change merely because the infrastructure exists.

## Wipe

`Store::wipe` deletes the rows in every product table in the final legacy schema,
including assistant proposals, privacy/vault state, and Library's shelf,
hosted sync/upload/rewrite, collection, membership, search and chunk tables.
A store regression enumerates the migrated database's tables and requires the
batch to name each one, while the FTS5 shadow tables remain owned by their
virtual table. It runs on destructive sign-out/erasure and, for
products whose server copy can be restored, when a different person signs in on
the same device, so the next person starts from nothing. Library refuses that
different-account sign-in instead because device-only or unsynced records can
be the only copy; erasing them is never a sign-in side effect. Library's
self-serve erasure uses the wipe only after the hosted operation is committed
or accepted, then rekeys the empty SQLCipher store to a fresh random library
key. For a scoped Économie store, wipe instead enumerates the product schema's own
tables and deletes member rows while preserving `dutiva_schema_migrations`;
schema state is not member data. When the namespace uses the vault-identity
convention, wipe rotates that random identity in the same transaction rather
than retaining pre-erasure recovery lineage. The scoped composition may also
supply a wipe seed hook; Économie uses it to restore the non-member semantic
uncategorized fixture so the empty vault remains structurally usable. The
table names come from SQLite's schema, never member input.

Because `secure_delete` is on, rows deleted by an explicit wipe are
overwritten in the file.

## What is on disk

The Invest app keeps its database at `invest.db` in the platform's
application-support directory, with `-wal` and `-shm` beside it, all
readable only by the app. On Unix the core pre-creates a missing database
`0600`, tightens an existing loose database/WAL/SHM before opening it, and
SQLite gives new sidecars the database's owner-only mode. The plaintext never
reaches the disk: the store test `a_wrong_key_does_not_open_the_file` checks
the file has no `SQLite format 3` header and does not contain a value written
into it.

### Native unreadable-copy recovery

A native key-store failure is not an unreadable-vault failure. When the
platform key store is unavailable, locked, unwritable, or holds malformed key
material, every one of the eight product apps shows the shared bilingual
key-store explanation. It says that the encrypted copy was not touched and
asks the member to unlock or start the key store and reopen the app; it has
no "Start fresh" action because erasing the vault cannot repair the key
store. The Linux runtime drill proves this distinction in the real Invest
and Wellness bundles.

A native vault whose valid key cannot open its file (`StoreLocked`) is never
reset automatically and is never silently deleted. Every one of the eight
product apps shows the shared bilingual device-copy explanation instead of a
generic store error, with a separately confirmed "Start fresh on this device"
action.
Cancellation changes nothing. Confirmation quarantines the database and its
SQLite `-wal`, `-shm` and `-journal` sidecars into a freshly created sibling
`.quarantined-…` directory. That directory is created exclusively and
owner-only before anything moves, which is the no-replace race boundary; the
bytes stay on the device for recovery or inspection. Only after quarantine
succeeds does the app boot again and open a new empty copy with the install's
key. A quarantine failure is shown beside the action, does not reboot, and can
be retried. Careers, HR, Press, Ops, Sentinel and Invest reboot through the
shared `DeviceVaultRecoveryScope`; Library uses its existing boot-future
replacement for key recovery; Wellness uses its existing restart host so the
server-specific vault path is the one currently configured. This is startup
recovery for an unreadable local copy, not account erasure and not deletion of
server data. Linux desktop key-store/runtime evidence is separate from, and
does not replace, the remaining physical-device/mobile OS-keychain evidence.

### Snapshot and recovery safeguards

The shared browser opener first checks `crossOriginIsolated`: the WebAssembly
core's worker pool cannot start without the deployment's cross-origin
isolation. Missing isolation is a `WebVaultUnsupportedFailure`, never a
`WebVaultOpenFailure`; each app shows the shared bilingual unsupported-browser
setup explanation and offers no destructive action, because nothing about the
encrypted copy has been found corrupt. Once isolation is available, a browser
vault that cannot be opened is preserved, including unsynced changes; the
shared browser opener marks that failure as a `WebVaultOpenFailure` carrying
only the product vault name and diagnostic cause type. Each app then offers
the shared bilingual "start fresh" recovery action, which erases only that
browser's encrypted copy after explicit confirmation; it never resets
automatically and never treats an unrelated startup failure as permission to
erase. The reset leaves only a one-reload browser hint distinguishing that
explicit fresh start from a never-started replacement browser; Library uses
the hint to boot empty rather than asking its first-run restore question
again. In Invest this means the passkey reset callback is passed through only
when the failure is a `WebVaultOpenFailure`; ordinary network/store startup
failures have no destructive browser-vault action. An unexpected erasure
failure is caught and shown beside the action in the member's language instead
of disappearing as an unhandled asynchronous error, without claiming whether
the copy was erased, and the action can be tried again. Native snapshot restore
writes to a sibling temporary file with
owner-only Unix permissions (`0600`), fsyncs it, publishes it without
replacing an existing vault, and fsyncs the containing directory. Desktop Unix
publishes through an atomic no-replace hard link; Android uses the kernel's
no-replace rename because SELinux denies hard links in app-private storage.
Disposable loop-device regression proves exact restored bytes and mode on ext4,
fail-closed behavior without a partial vault on vfat (no hard links) or a
full ext4 filesystem, and that a killed restore leaves no target and does not
block a later retry. Native snapshot export uses SQLite's online backup API
so committed transactions stay atomic while WAL readers and writers continue;
browser snapshot export still refuses an incomplete checkpoint. A failed
browser save is retried and shown as a persistent bilingual warning until a
write succeeds. Network-affecting exact-retry preparation may instead await the
product vault's explicit flush: unlike the quiet periodic retry, that flush
fails its caller when the durable write does not complete, so no network use is
made from an unpersisted claim. When a vault opens from bytes already durable, the keeper's
first pass compares the memory snapshot with those bytes and does not rewrite
an identical copy; a fresh, missing or changed vault still writes immediately.
Once any write has failed, even an unchanged snapshot is written again because
the durable copy's state is uncertain. Rewriting an unchanged vault on every
open would widen the interruption window without changing the durable state. The shared frame keeps application content
behind a semantics boundary so a route modal barrier cannot drop that
browser-level warning or the testing notice from the web accessibility tree.
Library's browser matrix injects a page-local OPFS write failure for
`library.vault`, requires the persistent warning in browser semantics (and
Chromium's accessibility tree), requires a later retry to clear it, and
verifies after close/reopen that the retried vault write survived. The
cross-product release-WASM matrix applies the same forced OPFS write failure
to every product in Chromium, Firefox and WebKit: the localized warning must
be persistent and browser-accessible, the failed write must leave no partial
vault, an unforced retry must clear the warning and write ciphertext, and a
later tab close/reopen must preserve the exact bytes without any unnecessary
rewrite. The same matrix corrupts a synthetic saved vault,
reopens the persistent profile, requires the exact shared recovery explanation
and destructive action in browser semantics (and Chromium's accessibility
tree), proves cancellation preserves the unreadable bytes, then proves explicit
confirmation replaces them and returns Library to a usable fresh state. Every
product app's widget suite covers its unreadable-browser-copy recovery action
in English and French, and covers the unsupported-browser-setup explanation in
English and French with no destructive action. The cross-product release-WASM
matrix then rebuilds all eight product shells from current source, seeds an
unreadable product vault behind synthetic unreachable loopback server
configuration, and runs the real browser recovery flow in Chromium, Firefox
and WebKit. Firefox runs in French and Chromium/WebKit in English. In every
product/browser pair cancellation must preserve the exact unreadable bytes and
wrapping-key record, while explicit confirmation must replace both, return the
compiled shell to its fresh product screen, and leave ciphertext rather than a
plaintext SQLite header. Before that successful replacement, the matrix
forces the browser's OPFS removal operation to fail once: the localized
failure explanation must appear in persistent browser semantics, the unreadable
bytes and wrapping key must remain exact, and an unforced retry must then
complete recovery. A separate partial-erasure drill lets vault-file removal
succeed, forces IndexedDB key deletion to fail, requires the same truthful
failure with the key record preserved, and proves an unforced retry completes
recovery. The matrix also reconstructs three historical partial states in
Wellness in each browser, across real browser restarts: valid ciphertext whose
key record is missing, a surviving key whose vault file is missing, and valid
ciphertext whose key record is malformed. In the first and third shapes the
ciphertext must remain byte-for-byte exact behind the recovery explanation until
explicit confirmation replaces it. A missing vault file alone must not rotate
or erase the surviving key and must not offer destructive recovery, because
there is no ciphertext to recover. Wellness carries this generic drill because
it uses exactly the product-named vault key; Library does not, since its store
key is derived from the separate `library-items` key and its product-named key
is only legacy migration input. The same compiled-shell matrix serves each
product without cross-origin isolation and requires the bilingual
unsupported-setup explanation instead: the browser is told that nothing was
erased, and no destructive start-fresh action may appear.

Real Chromium regression overrides the origin's storage quota, observes the
over-quota write fail as `QuotaExceededError`, verifies the prior vault bytes
remain intact, verifies a small replacement still writes under the same quota,
resets the override and verifies a later write succeeds. Browser-shaped smoke
also saves and reloads vault bytes and the wrapped key in Chromium, Firefox and
WebKit persistent profiles, then verifies erasure and key replacement. The
same matrix now kills each disposable browser process with `SIGKILL` after at
least two real OPFS chunk writes of an eight-megabyte replacement have been
accepted but before the writable closes. On reopen, the prior vault bytes and
wrapped key must be exact, with no partial replacement visible, and a normal
later save must still replace them. The instrumentation controls write
granularity and timing only; the bytes still pass through the browser's real
`FileSystemWritableFileStream.write`. A separate stricter one-origin
fixture proves Invest, hosted Wellness and own-server Wellness vault namespaces keep distinct bytes and wrapping keys in
Chromium, Firefox and WebKit across reload and targeted erasure; a shared-file
mutation breaks that probe. The Chromium browser-vault regressions and the
Chromium/Firefox/WebKit storage matrix run in non-quick full gates, so this
evidence is not manual-only. These safeguards require native and browser
regression execution before release.
