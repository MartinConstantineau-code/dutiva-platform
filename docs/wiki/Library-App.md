# Library app

[Lire le survol en français (à réviser)](../fr/Library-App.md)

## Overview

**Dutiva Archive** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Library, used by the code and existing app strings.

**Purpose.** Archive is a private place for a person’s own documents, books, films, music and photos.

**What you can do.** Keep real files and arrange them in the app. See [places](#places) and [help with tidying](#help-with-tidying).

**Your information and choices.** The ordinary testing build keeps real files on the device and does not require sign-in. See [where the files and keys are](#the-keys-and-where-the-bytes-are).

**Availability and limits.** An unconfigured build opens a real local vault, not sample data. A configured build can offer hosted encrypted sync, and a paired portable endpoint is another path. The repository does not establish a production Library project or public release. See [the portable backend pilot](../plans/library-pilot.md) and [build and test modes](Testing.md#build-and-test-modes).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-Library.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [A testing build that keeps real files](#a-testing-build-that-keeps-real-files)
- [The keys, and where the bytes are](#the-keys-and-where-the-bytes-are)
- [Places](#places)
- [Help with tidying](#help-with-tidying)
- [The web app](#the-web-app)
- [Tests](#tests)
- [Android and iOS](#android-and-ios)

Back to [Home](Home.md). Dutiva Library's Flutter app (`apps/library`,
package `dutiva_library`; Bibliothèque Dutiva in French), a private vault
for a person's own documents, books, films, music and photos
([ADR-0055](../adr/0055-library.md)). Phone first, a rail on
wide windows, and the same app installed from the browser
([ADR-0043](../adr/0043-platform-public-surface.md)), meant for `library.dutiva.ca/app`
([ADR-0043](../adr/0043-platform-public-surface.md)) once its project
exists.

## A testing build that keeps real files

Library has no production Supabase project yet, so an ordinary build is
still a testing build (ADR-0055): no sign-in, a standing notice
on every screen (`TestingNotice`), and every item kept on this device only.
Unlike an injected in-memory test core, it runs the real core and keeps what is added: a vault that forgot its files on reload would test nothing. Press, Ops and Sentinel ordinary builds without server configuration do not open a simulated workspace. See [build and test modes](Testing.md#build-and-test-modes). `LibraryCore::open` opens it with an
always-offline backend ([Core](Core-Library.md#library)).

A build given `SUPABASE_URL` and `SUPABASE_ANON_KEY` at compile time opens
`LibraryCore::open_hosted` instead and drops the no-account testing notice:
Settings then offers Dutiva sync. Because no production project exists, such
a build is still local/disposable validation evidence, not a release. The
compile-time values are build configuration, never member input. If a portable endpoint has been chosen, it takes precedence over the hosted configuration (`apps/library/lib/main.dart`). Pairing and device registration remain separate steps.

The browser build cannot run without cross-origin isolation: the WebAssembly
core's worker pool uses shared memory. When a deployment or browser misses
that capability, the shared vault opener stops before treating the vault as
corrupt. Library explains the unsupported setup in the member's language and
offers no destructive start-fresh action; a genuinely unreadable vault still
uses the confirmed recovery path documented in
[Store and encryption](Store-and-Encryption.md).

It starts empty; no app ships a demo in any build.

## The keys, and where the bytes are

- **The library key is the root key**, made once per install. It opens
  the items, and the SQLCipher store key is derived from it with
  `BLAKE3.derive_key("dutiva library store v1", library key)`, so the
  recovery code below really is enough for both metadata and items. On a
  device it lives in the platform's secure store
  (`dutiva.library.items_key.v1`); in a browser it is 32 random bytes
  wrapped by a non-extractable WebCrypto key as
  `webVaultKey('library-items')`. `dutiva.library.db_key.v1` on a device,
  and the browser vault's own wrapped key, are only migration fallbacks
  for vaults written before derivation; `Store::rekey` moves such a vault
  once the library key proves itself, then the fallback is no longer
  needed. The core holds the library key in memory and never writes it; a
  different key is refused (`wrong_key`) before anything is read.
  Browser “start fresh” resets the vault snapshot and its store key but keeps
  this same install's library key, so the recovery code the member was already
  shown still matches the install. That explicit reset leaves a one-reload
  browser hint, so the fresh boot does not re-ask the replacement-browser
  empty-or-restore question. The sealed payload files do not survive as
  readable library content: their metadata is gone with the vault, the fresh
  shelf's orphan sweep removes their OPFS files before it finishes loading,
  and a failed removal remains visible in Settings until it is cleaned up.
- **Recovery and a second device** (ADR-0055; the core's
  `shelf_key.rs`, the app's `key.dart`): agreeing to the first-use key
  notice shows the recovery code once, and Settings can show it again.
  The code is the library key itself in grouped, versioned base32 with a
  checksum (`DLR1`), so anyone who reads it can open the library. It can
  be adopted only in an entirely empty vault: the core never rewrites
  files another key made. For hosted sync, empty also means no durable
  device registration, hosted sync content/exact-retry state or advanced
  sync cursor; signing in by itself does not block adoption because the
  auth state is not sealed under the library key. When the platform key no longer opens the
  vault, the opening error offers the recovery code, validates its form
  in the core, writes it back to the platform key store and opens again (a
  browser reloads so the failed window's vault lock is released).
  **Add a device** is a two-device ceremony with no server: the new,
  empty device makes a ten-minute one-time hybrid X25519 + ML-KEM-768 invitation (`DLT1`),
  the device holding the library wraps the library key to it in a
  transfer code (`DLT2`), and the new device opens and adopts it. QR
  scanning uses `mobile_scanner` on Android, iOS and browsers with their
  own BarcodeDetector (camera permission declared on Android and
  localized on iOS). A browser never loads the plugin's third-party
  scanner script; Linux and browsers without the native detector use
  paste, as every platform also can. Because either copied code can be
  substituted — a copied invitation can steal the wrapping destination,
  and a copied reply can carry an attacker-chosen key — both sides show
  short invitation and transfer checks. The sending device cannot make
  the transfer, and the receiving device cannot accept it, until the
  person confirms that they match. A mistyped or wrong reply does not
  consume the invitation; a successful adoption does. `Workspace` writes
  the adopted key back to the platform store;
  on the web that is `replaceWebVaultKey`, the shared vault store's
  explicit key replacement, which refuses a passkey-wrapped record.
- **The core seals and opens; the app keeps files by name** (`files.dart`).
  A new item is `shelf@2`: each 1 MiB slice of the picked file goes to the
  core, which hands back the chunks new to the library (`<id>.chunk`); the
  app writes each (whole or not at all: a `.part` file renamed on a device,
  a closed writable stream in a browser) before finishing. A chunk two
  items share is one file. An item kept by an earlier build is one
  `<item>.shelf` file. On a device they live in `library/` in the app's
  support folder; on desktop Linux and macOS that folder is `0700`, every
  new sealed temporary file is created `0600` before bytes are written,
  pre-existing loose sealed files are tightened before use, and a
  filesystem that cannot enforce that fails closed. In a browser, they
  live in the same folder of the site's private
  file system (OPFS). Reading asks the core for the item's pieces and opens
  each; an item the core kept as JPEG XL (`ShelfItem.transform`, a device
  build's JPEG or agreed PNG) is read whole and handed back by the core as
  the original file (`original`). A chunk is read as its whole file
  (recompaction may change its size). The browser's store is snapshotted whole every second
  (`dutiva_web`), so file bytes never go in it. Deleting for good is
  metadata-first in the core, so a file that remains is the durable sign
  that cleanup is still owed: the app retries a failed removal once at
  once, again whenever it opens or syncs, never claims success while a
  file remains, keeps the library openable, and carries a Settings
  warning until the orphan sweep is clean. A browser removal failure is
  propagated unless OPFS says the file is already absent; it is never
  hidden as "already gone".
- **Recompaction** (`Workspace.recompactNow`, every minute while the app
  is open): the app reports whether the device is charging and on an
  unmetered network (`device_state.dart`) and how long since the last
  tap, scroll or key; the core says which chunks to try, the app reads
  each, writes the core's checked replacement over it and reports it.
  For a hosted chunk the core's report is also the exact rewrite network
  operation; if the chunk file is missing the app still asks the core with
  empty input so a durable rewrite row can repair the file before that
  operation is retried. Any input stops the pass at the next chunk. In a
  browser the answers
  come from the Battery Status API (Chromium only; elsewhere the answer
  is no) and the Network Information API (cellular or "save data" is
  metered; a browser that gives no type, as a laptop's Chrome, counts as
  unmetered). Library has no device build yet, and `battery_plus` can't
  join the workspace (its Linux part needs an older `dbus` than
  Wellness's `wakelock_plus`), so a device answers no for now.
- **Object-only backup and first-run restore** (`backup.dart`,
  `first_run*.dart`; the core's `shelf_backup.rs`): once Your own storage is
  configured, Settings gains Backup. The app starts or exactly resumes the
  core's durable `DLB1` publication, reading sealed local files in at most
  8 MiB parts, showing durable progress, cancelling an incomplete prefix or
  listing completed backups. Opening Backup also asks the core for best-effort
  cleanup of incomplete backup prefixes older than 24 hours; complete backup
  manifests, unknown foreign objects and the active local job are never
  removed by that cleanup. Operational credentials are deliberately not in
  the backup. When no vault exists — no vault file on a native platform, or
  no browser OPFS vault — the first screen offers Start empty or Restore a
  backup. Restore asks for the recovery code and object-storage
  location/credentials, uses them only in an in-memory core reader, lists
  complete backups, writes and validates every external sealed file first,
  and publishes the validated vault snapshot last; an interrupted restore
  therefore leaves no database and can resume valid ciphertext files on the
  next first run. Browser restore publishes files through OPFS whole-file
  replacement and replaces the library-items key inside the same Web Lock as
  first vault publication, so a concurrent fresh boot cannot keep a key for
  a different vault. Browser publication uses the same core backup path.
- **Decrypted copies** (`PlainOut`): a video, a song or a PDF opens from a
  copy the platform's player can read, dropped on close: in a browser a
  Blob behind a `blob:` address (each chunk its own part, so the bytes
  leave the app's memory as they come; Chrome keeps large Blobs on disk),
  on a device a file in the app's cache. On desktop Linux and macOS the
  cache folder is `0700`, the copy itself is created `0600` before bytes
  are written, and failure refuses the copy. "Save a copy" decrypts to the
  browser's download or a save dialog, owner-only on those desktop
  filesystems too. No server runs on the device
  (ADR-0047).
- **A place of your own** (ADR-0055; `own.dart`, the core's
  `shelf_own` feature): an item can be kept on an S3-compatible server
  the person runs — MinIO, Garage, a NAS — beside "this device". Settings
  gains "Your own storage": the server's address, bucket, a prefix, the
  region and the key pair, a Test that tries it (the core refuses a
  public-looking address with `not_private`), "Sync now", "new items go
  there by default", and Forget (what the server holds stays; the site
  is dropped). On an item's screen the kept line says which place it is
  in and a button moves it: to the server (its chunks upload sealed, its
  record after) or back to this device. Sync runs when the app opens and
  after each change; sealed records merge last-writer-wins on
  `updated_at`, tombs carry forgets. A piece the device doesn't hold is
  fetched sealed (`shelf_fetch`), opened and validated by the core, then
  kept as this device's sealed copy when the item opens. Moving back to
  this device downloads any missing pieces before the server is told to
  forget the item. The words for the server's refusals are `LibraryRules.rejected`
  (a bad address, a wrong key, no such bucket, no room, slow down).

  **Dutiva-hosted encrypted sync** (`hosted.dart`, in a compile-time-configured
  build): Settings offers Dutiva sync. The screen says that files are encrypted
  on this device first, that Dutiva cannot open them or reset the library key,
  and that nothing uploads by itself. The person enters an email, receives a
  bilingual one-time code from the project's configured email template, enters
  that code, and names this device. The core keeps the session in the encrypted
  vault; the device label leaves only as ciphertext in a stable client-generated
  device registration. Before a new registration identity is written, before
  an owed exact retry, and again before completion is accepted, the core proves
  the account's existing device ciphertext opens under this vault's library key;
  otherwise activation fails closed as `incompatible_devices`. The complete
  registration ciphertext is durable before the first registration call that
  carries it and is retried byte-for-byte after a lost answer; the vault's
  separate `registered` marker is written only after the server's success
  answer or an authenticated inventory row proving that registration, plus that
  key-consistency proof. Signing into another Library account is
  refused with
  `different_account` rather than erasing device-only or unsynced content.
  Activation and later hosted content mutations start a coalesced background pass; the
  active screen also has Sync now. The shared connectivity-return,
  foreground-resume and 15-minute open-app triggers call the same coalesced
  hosted/own-storage sync when either is configured. Manual sync says it is up to date only
  when no hosted upload work remains. A chunk absent from this device is first
  checked against the hosted server ledger, so ciphertext another device
  already uploaded completes without a needless download or reupload; a chunk
  still absent there stays waiting. The core's stable `upload_incomplete`
  answer or a remaining upload queue leaves the person with an honest
  still-waiting message. After each hosted pass the workspace also asks the
  core for the server-maintained synced-storage gauge. The core reads only the
  member's own `shelf_accounts.allowance_bytes` and `shelf_usage` row through
  authenticated PostgREST/RLS, renewing an expired session as other hosted
  reads do. The active screen shows that current gauge as sealed synced bytes
  against the fixed launch allowance and, on a separate factual line, the
  server-measured encrypted record bytes currently stored. That metadata
  measurement is not included in the allowance gauge while the product policy
  decision remains open. A failed read discards the stale gauge
  and says it cannot be read. That presentation never authorizes an upload:
  reservation and ledger enforcement stay server-side. Settings' separate
  Storage tile remains device-local usage and is not the hosted quota. When
  active, the screen reads the account's device
  inventory through the core and shows each locally decrypted label, marking
  this device and any revoked device; manual Sync now also refreshes that list.
  An active device row has Rename. The core seals the new label under the
  library key before the first network send, keeps that exact operation for an
  uncertain retry, updates this vault atomically when it is the renamed device,
  and adopts an authenticated rename made by another key-holding device when
  inventory next reads it. Another active device row also has Revoke; this
  device does not offer that action to itself. The destructive confirmation is
  explicit that revocation stops only that registration's sync/storage access:
  files already on the device are not erased, its sign-in is not revoked, and
  the shared library key does not change. The core stores a random operation id
  in the encrypted vault before the first revocation send and replays that exact
  operation after an uncertain answer; a definite pre-commit refusal is not
  mistaken for an uncertain effect. Revoked rows remain visible in inventory and
  have no rename or revoke action. The labels remain ciphertext on the server.
  When a hosted object or metadata call is rejected because the presented device
  is not active, the core reads authoritative inventory. If this vault's row is
  revoked, it deletes only the local registration triplet: that id can never be
  registered again. The account session, library key, hosted content state and
  user-scoped exact operation ids stay. The workspace reads the vault after
  every hosted pass, so the screen returns to device setup; finishing setup
  creates a fresh client-generated replacement id under the same unchanged key
  and can sync again. Registration treats authenticated revoked inventory
  before or after its network write as a restart boundary, so an uncertain
  first exact retry cannot resurrect a revoked id. This is continuity after
  access revocation, not key
  rotation or compromise remediation. Whenever the vault is signed
  in, active or still waiting for device setup, its Sign out action first asks
  with the core's local counts: items only on this device, items in the person's
  own storage, items chosen for encrypted Dutiva sync, and how many sync or
  cleanup steps are waiting. Confirming revokes only the current auth session
  server-side and then removes that session from the encrypted vault. The
  library, device registration and owed sync work stay on the device; an
  uncertain revocation keeps the session so the person can retry, and an
  already absent session is already the terminal state. Device revocation is
  access-control/inventory housekeeping only, not key-compromise remediation:
  device ids are client-generated, Supabase sessions are account-level and
  hosted devices share the library key. Key-rotation semantics and the
  founder-decided hosted recovery-envelope flow remain open.

  The active screen (after the device list) and the signed-in device-setup
  pending screen both have Delete account and library behind a bilingual
  destructive confirmation. Pending activation does not strand the leave path:
  the server needs only the verified member session because erasure deletes
  every device row and never needs to open library ciphertext. The confirmation counts the
  same local places and says that copies already in the person's own storage,
  on another device, exported, or opened outside Library are not deleted there.
  Confirming calls the core's exact
  hosted erasure operation. A pre-commit refusal, open import/stream or uncertain
  network effect forgets nothing and stays retryable. Once the server has
  committed or accepted erasure, the core wipes the vault, discards any
  waiting transfer secret, plaintext manifest cache, rewrite handoff cache and
  person-owned object client, and rekeys the empty store to a fresh random
  library key; the workspace persists that key through
  the platform key store, clears in-memory plaintext/thumbnail/piece caches,
  and treats every remaining sealed file as orphan ciphertext for its ordinary
  retrying deletion sweep. Completion is honest: the success words appear only
  when server erasure finished and no rows/files/auth/registration evidence
  remain locally; otherwise the person is told server cleanup is finishing or
  device cleanup is incomplete without being told to create a second erasure.
  SQLCipher rekeying and the platform key store are separate writes; a process
  killed between them can leave the already-wiped vault unopenable. That is
  fail-closed cleanup state, not recovery of the erased library: starting fresh
  removes the empty copy and a still-unfinished server erasure remains
  server-owned or can be erased again after sign-in.

  The byte-carrier plumbing is explicit: `Workspace.hostedSync` commits hosted
  object transfer before the core's serialized collection/item metadata pass,
  because the server admits an item record only after the manifest it names.
  Completing portable encrypted device registration starts that same coalesced
  background pass; portable endpoint access uses the reference hosted plumbing
  without exposing the compile-time hosted sign-in choice. The active portable
  screen exposes the same manual retry and endpoint-neutral device inventory,
  rename and revocation controls, factored out of the hosted screen rather than
  reimplementing those operations. Portable credentials renew automatically
  through exact rotation during use before their endpoint expiry. If access is
  lost, expired or revoked, the signed-out portable screen accepts a fresh
  `DLP1` pairing as endpoint-access recovery: the core pairs a replacement
  device identity, atomically retires only the local registration identity,
  and preserves the library, sync queues and exact receipts. It never moves
  the Library key and never revokes the prior server device implicitly; after
  registration the person reviews inventory and revokes a device they no
  longer use.
  Metadata-write operation ids/ciphertext and upload-open ids are deterministic
  under the library key for their exact local write shape. Because browser
  vault persistence is asynchronous, losing only a just-prepared envelope in a
  restart regenerates the same exact network operation rather than a
  conflicting duplicate. Compression is not byte-stable across zstd or core
  upgrades, so that exact regeneration is a same-version optimization. When
  the returning feed row is visible first, the
  core treats a row exactly equal to the dirty local record as already-applied
  desired state; a differing remote row still becomes the base for a non-blind
  retry, and a genuinely different local mutation is never cleaned by that
  reconciliation.
  An item still waiting for object bytes is pending work, not a blocker for
  unrelated item records in that pass. Uploads follow ADR-0055's metered-network
  rule: the app reports the current Network Information answer with each chunk,
  and the core refuses an item strictly over 100 decimal MB with
  `large_upload_waits` before chunk signing or object network use while the
  network is metered. Whenever the vault has a remote sync upload path (the
  compile-time hosted profile or a configured portable endpoint), Settings has
  a bilingual per-device large-files control; small independent items continue,
  manual sync says large files are waiting rather than up to date, and the
  minute maintenance pass retries a deferred upload when the network becomes
  unmetered. The rule applies to endpoint encrypted sync; the person's own
  S3-compatible storage remains their own network/policy choice.
  Server object-deletion evidence is generation-specific: retiring a
  superseded rewrite generation does not make the chunk's current live
  generation unavailable, while deletion of that current generation still
  blocks admission. That same serialized pass retries exact object cleanup for
  admitted item replacements and tombstones; live rows first use one bounded
  batched exact
  status read so ordinary first admissions do not each cost a mutation-shaped
  cleanup call. Completion is the server's per-item answer, never a guess from
  the user-wide deletion backlog. Both share one app-side turn with chunk
  repair so hosted reads, writes and cleanup never interleave.

## Places

Four places (`shell.dart`): **Library** (the shelf), **Collections**,
**Search** and **Settings**. A bottom bar on phones (the Cupertino tab bar
on Apple platforms), a navigation rail at 840 px and wider; each place
keeps its own stack; Ctrl+1 to Ctrl+4 switch places (Alt in the browser).
On a computer each place has an address and a tab title
(`/app/collections`); the rail names its places beside their icons from
1280 px; Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). `test/desktop_test.dart`.

- **The shelf** (`shelf_screen.dart`): kind chips (All, Documents, Books,
  Videos, Audio, Images, Other), a sort menu (newest first, by title,
  recently opened), a grid that fits the window (two across on a phone),
  each card with its thumbnail or its kind's icon and a bar for how far
  through it is. Before anything is added, the key's notice says what
  end-to-end encryption costs (decision 3): Dutiva can't open the files or
  reset the key, and losing every device and the recovery code loses them;
  in a browser, its storage limits and clearing the site's data. Read once
  (`library.key_notice`), it moves to Settings, and the recovery code is
  shown for keeping. **Add files** picks any
  number; each is encrypted chunk by chunk with its progress shown, and a
  file that fails leaves nothing behind, and a file no item owns (an
  import the app was closed during) is removed when the app opens. In a
  browser the picked file's Blob is read once and sliced (`picked.dart`):
  `cross_file`'s `openRead` fetches the whole file again for every range.
- **An item** (`item_screen.dart`): Open (or "This device can't open this
  file" and why), Save a copy, its details (author, type, file, size,
  pages, added, where it is kept — this device, encrypted sync or your own
  storage — where it was left off, tags, notes), its collections as chips,
  Edit (title, author, tags, notes; the core's refusals in words), a move
  between places where one is set up, and Delete, to Recently deleted with
  Undo. New items still start on this device (or the person's own storage
  when that default was chosen): choosing encrypted endpoint sync is explicit
  for each item. Moving an endpoint-synced item back downloads every missing
  sealed chunk before the place changes.
- **Viewers and players** (`viewer.dart`): pictures (zoom), text and
  subtitles, books chapter by chapter from the core's EPUB reading (where
  it was left off kept as `chapter:N`), PDFs in the browser's own viewer
  in a frame, video and audio on `video_player` with play, pause, ten
  seconds back and forward and a scrubber, resuming where it was left off
  (`ms:N`, kept on pause and close). Plain text uses a static `Text` inside
  `SelectionArea`, rather than a read-only editable-text control: on Flutter
  web the editable form reaches the browser accessibility tree as an empty
  node, while the static form is exposed and still selectable. The recovery
  code, device-transfer codes and item facts follow the same static-text
  shape: screens sit in the frame's selection surface, and the recovery
  dialog gives its code a local one because dialogs are outside that surface.
  In a browser
  an MP4 the core can
  stream plays as a stream (`stream.dart`): the app walks the decrypted
  file's top-level boxes to its index (a few chunks opened, wherever the
  index is), the core plans fragments over it (`shelf_media.rs`), and
  Media Source Extensions take them as the player needs them, 30 seconds
  ahead, letting go of what is a minute behind; a seek outside what is
  buffered starts again from the fragment it lands in. Anything else
  (WebM, HEVC, a browser without Media Source) plays from the whole
  decrypted copy.
- **Collections** (`collections.dart`): make, rename, delete (its items
  stay); an item joins from its own screen.
- **Search** (`search.dart`): as you type, over titles, tags, notes,
  authors and the words inside files, with the words around each match.
  It says that search runs on this device.
- **Settings** (`settings.dart`): what the device holds ("5 items ·
  6.6 MB", "5 éléments · 6,6 Mo"), Recently deleted (restore, or delete
  for good after one question), Your own storage (the setup and manage
  screen above), Dutiva sync in a configured hosted build (the sign-in,
  activation state and Sync now screen above), portable sync when a portable
  endpoint is configured (pairing, active state, manual sync and endpoint
  devices), the key's notice and the key
  screen (recovery and adding a device), theme, language, and the sensory and
  access settings every app has. Under what the device holds
  it says what that takes after compression and duplicates kept once
  (`ShelfUsage.stored`, the core's count). Where the build repacks
  images (`ShelfSettings.canTransform`: a device's, not a browser's), a
  switch asks once whether PNGs may be kept as their pixels, saying a
  saved copy shows the same image but may not be the same file; it is
  off until turned on. In a browser that hasn't
  promised to keep the site's storage (`navigator.storage.persisted()`,
  asked for on open), a warning says the browser may remove the library
  when space runs low, and to install the app and save copies. If sealed
  file cleanup is incomplete, a second warning says the item is already
  gone from the library, that its encrypted files will be retried by
  maintenance, and that the person need not delete it again.

Words are `package:dutiva_l10n/library.dart` (`LibraryCommon`,
`LibraryShelf`, `LibraryRules`), all French marked `[FR self-authored]`
and on the French review list. Sizes read the person's way
(`formatBytes`: `12.4 GB`, `12,4 Go`).

## Help with tidying

Library's assistant settings ([ADR-0047](../adr/0047-ai-speech-autonomy.md);
`assistant.dart` over the shared screens of `dutiva_assistant`; the core's `agent.rs`, see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)).
Once the key's notice is read and a first file is kept, the shelf asks
once how much Alma should do: "Just let me work" (`off`), "Help when I
ask" (`suggest`, the default until answered) or "Do the legwork for me"
(`prepare`), worded alike, none marked as the one to pick (`AgentText` in
`dutiva_l10n`, shared by every app). What it suggests waits on the shelf
with "Do it" and "No, thanks"; nothing changes until one is pressed.
Settings hold the level, "Do it without asking" for tidying (only at
`prepare`), "Pause Alma", "Look now" (suggestions only, at `suggest` or
above) and "What Alma did", the log with Undo while a change can still
be taken back. Alma suggests two things, both on the device and
reversible: moving an exact copy that holds nothing of its own to Recently
deleted, and gathering three or more items by one author in a collection.
The app runs the core after opening and after each import; the core does
nothing below `prepare` or while paused. Widget tests drive each level, a
suggestion approved, declined and undone, and tidying without asking, at
phone and laptop sizes, in English and French.

## The web app

`apps/library/web` is Careers' shell with Library's names: the manifest
(`Dutiva Library`, standalone, the page's colours, a link opening in the
installed app's window), the vault store, the install offer (offered at
the top of Settings, `InstallCard`), the passkey lock and the offline shell (`sw.js`, caches
`dutiva-library-*`; a share POST is answered with the app and read by
nothing). Icons from `tool/brand_icons.py library`: two upright books and
one leaning on a shelf, in the page's cream on the shared navy.
`tool/check_pwa.dart` checks it.

```bash
tool/build_web_core.sh library            # in WSL (about 6.0 MB after wasm-opt, ADR-0043 product surface)
cd apps/library && flutter build web --wasm --no-web-resources-cdn
dart run tool/web_shell.dart library      # from the repo root
```

**Its page needs `blob:` in three places of the security policy**, beyond
what `deploy/vercel.dart` gives the other apps: `connect-src` (a picked
file is read through its `blob:` address by `file_selector`), `media-src`
(the player) and `frame-src` (the PDF frame). Under the other apps' policy
every file fails to add ("That didn't work") and nothing plays. Library's
`connect-src` also carries the scheme-wide `https:` because the person's
own storage endpoint cannot be known when the policy is written; scripts
stay first-party, and everything sent that way is already sealed.
`deploy/vercel.dart` gives Library's page all three (and HR's and
Careers' the first), and `tool/deploy_web.sh --build library` ships it
at `library.dutiva.ca/app` (live since 2026-11-25: a CNAME to
`cname.vercel-dns.com` at Cloudflare, DNS only, like the other apps);
its bare host goes to the site's home page, since Library has no fact
sheet for a page of its own yet.

Seen in Chrome (2026-11-24, a laptop, cross-origin isolated, the deployed
headers with those three additions): five files added (a text, an EPUB,
a PDF, a PNG, a six-second 1080p MP4); the kinds right, the EPUB's own
title and author, the PDF's page count and the PNG's thumbnail made by the
core in WebAssembly; the book read by chapter, the video played and
scrubbed, the PDF in Chrome's viewer, the text; search in English and
French (accents folded) for words inside the text, the book and the PDF;
delete, Undo, Recently deleted and restore; French throughout; and after
a reload everything still there and opening, where each was left off
kept. What the browser kept was checked byte by byte: each item's file
is its size plus 16 bytes a chunk with none of its words or magic bytes
in the clear, and the store has no SQLite header and no titles. The
phone layout in the light theme seen in the desktop app's browser pane.
Chrome's PDF viewer shows its own "Summarize"; that is Chrome's, not the
app's.

Streaming, seen in Chrome the same day: a 3-minute 1080p film at
8 Mbit/s (183 MB), one copy with its index at the start and one at the
end. Kept (encrypted, sealed, in OPFS) in 6.9 s, 26 MB/s, against about
2.5 minutes before the picked file was read once. From the tap on Open
to a playing frame: 2.9 s with the index at the end. Seeks into what
was not buffered were ready in 180 to 312 ms, into what was in 31 ms;
what was a minute behind was let go.

**A browser may clear the library.** While testing, Chrome cleared the
site's whole storage (the store and every sealed file) when the disk
ran short of space: the site's storage was not persistent. The key's
notice and Settings now say so; installing the app is what makes Chrome
keep it.

Automated browser-shaped evidence now covers Chromium, Firefox and WebKit
release-WASM profiles: first-party-only resources, the key flow with keyboard
activation, the exact recovery code exposed in browser semantic text and
Chromium's accessibility tree after the explicit Copy action, importing a
text file, its detail facts exposed the same way, opening it with plaintext
exposed in browser semantic text in every engine and in Chromium's
accessibility tree, Chromium keyboard copy of that plaintext, Chromium
pointer-drag selection/copy of the exact same plaintext, ciphertext-only
OPFS bytes before/after opening, a synthetic `library.vault` OPFS write failure
showing the persistent save warning in browser semantics (and Chromium's
accessibility tree) then clearing after retry, close-and-reopen persistence in
the same profile including the retried write, missing-isolation fail-closed
recovery copy in all three engines, and the French first render/key flow in
Chromium. These are automated engine profiles, not physical Safari/Firefox
installs or browser-distribution release evidence.

Not yet seen: physical hardware, the system share sheet (Android's
intent filter, iOS's share extension, and the web's share target are
not built), the offline shell in control, installing, physical Safari or
Firefox installs, a film over a few hundred megabytes, and WebM or HEVC films
(they play from the whole decrypted copy).

## Tests

157 widget tests (`apps/library/test`, the matrix-expanded cases
included) over `FakeCore` (an in-memory `CorePort` whose sealing is the
identity) and `MemoryFiles`:
every place at phone and laptop sizes, in English and French, light and
dark; a file kept, opened, edited, saved as a copy, deleted and brought
back; kinds; a file this device can't open; a book by chapter; collections
and their names; search; Recently deleted; settings; sizes and times in
each language; the warning when the browser hasn't promised to keep
the library; the key screen at each size, language and theme, the first-use
recovery code, and recovery/transfer adoption persisting the platform key;
a file no item owns removed on open; a transient final-delete file
failure retried before completion, a lasting one reported without
locking the library out and recovered by maintenance, with its Settings
warning; browser publication of an encrypted object-only backup, no plaintext in
the storage fixture, the completed backup still listed after the browser
profile closes and reopens, replacement-profile first-run restore opening
the decrypted item again, and expired-prefix cleanup never hiding a complete
backup when that maintenance fails; backup failures stay pinned in view,
copyable and without moving deep history, first-run failure words are scrolled
into view, immediately when reduced motion asks for that, and backup sizes never break
their numbers from their units; the PNG switch only where the build repacks,
in each language; a JPEG kept as JPEG XL read whole through the core; recompaction waiting for
charging, an unmetered network and two idle minutes, writing and reporting
what the core hands back, and never running where the device can't tell;
your own storage: set up, tested, forgotten, in French too, an item moved to
the server and back (a remote-only piece fetched, validated, cached and downloaded
before the server forgets it), new items going there by default, and the
server's refusals in words. The real rules are tested in Rust
(`shelf.rs`, `shelf_crypt.rs`, `shelf_own.rs` — 28 own-sync tests over an
in-memory `S3` fake simulating two devices, including version-1 records,
plus live SigV4 object, backup/restore-input and incomplete-prefix sweep
round trips against a disposable pinned `rclone serve s3` fixture, run by
`tool/library_s3_provider_test.py`) and from Kotlin and Swift through UniFFI.

## Android and iOS

`android/` (store ID `ca.dutiva.library`, permanent once published; the
build file follows Invest's: the NDK the Rust core is built with, Android
8.0 and up, the upload key from `android/key.properties` or
`DUTIVA_UPLOAD_*`, nothing backed up). Android declares the camera only for
scanning transfer codes (the feature optional); iOS's purpose string is
localized in English and French through `InfoPlist.strings`. The app's shared
`cargokit.properties` passes `--no-default-features --features
library` to the Android bridge in every build type, the same
typed-stub product build as the web
([ADR-0043](../adr/0043-platform-public-surface.md)); iOS's pod build reads the
same flags, as Linux desktop's CMake integration does. The launcher and adaptive icons are the shelf
(`tool/brand_icons.py library`), with a themed monochrome variant; the launch screen
is the shared light or dark page with the app's mark. iOS carries the same mark and launch screen. Under the assistant's settings, "Look while the
app is closed" schedules the look about once an hour on Android and through BGTaskScheduler
on iOS, which chooses when it runs (no server: it only looks, with no network
constraint), and "Tell me when a suggestion waits" a
low-importance notification, never what it is
(`lib/background_look.dart`, `dutiva_notice`; [ADR-0047](../adr/0047-ai-speech-autonomy.md)).
Off by default. Checked on an Android 17 emulator: the closed look opened the
same encrypted library, and tapping the quiet word opened the waiting
suggestions. On an Android 16/API 36 emulator, object-only backup publication,
replacement-device restore through the kernel's no-replace rename, relaunch of
the restored encrypted library, and the first-use automatic recovery-code
dialog were checked end to end.
