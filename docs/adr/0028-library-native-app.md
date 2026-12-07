# ADR-0028: Dutiva Library, a private vault for a person's own files

**Status:** Accepted (2026-11-24). The founder confirmed that day that
Library is its own product that fits within the family, and agreed to
the proposed answers at the end, folded into decisions 1, 2, 10 and 11.
Build order step 1 (the spike) started: the `shelf@1` format is in the
core (`shelf_crypt.rs`, feature `shelf`), with 10 tests and a measurement
behind `--ignored`: 906 MB/s opening on a cloud x86 machine. Re-run
2026-11-24 in release: 824 MB/s on a Windows laptop (AMD Ryzen AI 5
340), and 442 to 558 MB/s over three runs on an x86_64 Android emulator
(API 37, 4 cores, same host), the test binary cross-compiled with
`cargo ndk -t x86_64` and run through `adb shell`. That is over 100
times the 4 MB/s budget, but an emulator on a laptop is not a modest
ARM phone; the number on one is still owed.
Playback in Chrome, 2026-11-24 (Chrome 158, same laptop): a 3-minute
1080p H.264 film at 8.1 Mbit/s (183 MB, 175 chunks), sealed as
`shelf@1` and fetched by byte range from a local stand-in for the
storage provider, opened by the core's `shelf_crypt` built to
WebAssembly in a worker and fed to Media Source Extensions. Three runs
each, against the same film unencrypted in a plain `<video>`:
opening ran at 160 to 207 MB/s; first frame 1.63 to 1.76 s encrypted
against 1.88 to 2.42 s plain; a seek had its data ready (`seeked`) in
85 to 367 ms encrypted against 107 to 576 ms plain, and the next frame
painted about 1.0 s after a seek in both, so that second is the
browser's, not the decryption's. The finding: Media Source Extensions
take fragmented MP4 with an index (`sidx`), so an ordinary MP4 has to
be fragmented on the device at import or by a demuxer in the worker;
which one is still open.
Playback on Android is not measured: the only emulator image here (API
37.2, 16 KB pages) restarts its framework every 30 seconds on this
host (its compositor fails an assertion on the host's
`ReadColorBufferDma`, and its UWB service panics), under every GPU
mode tried. The Android harness is built, outside the repo (ExoPlayer
with a data source that opens each 1 MiB chunk in memory, against a
full decrypt to a cache file and the unencrypted file), and waits for a
phone or another image. Gate 1 stays open until it runs.
The founder then chose to finish the web app first (2026-11-24), the
Android measurement deferred. Build order steps 2 and 3 are built for
the web: the core's `shelf` domain (`shelf.rs`, migration 28) and
`apps/library` as a testing build, seen in Chrome on the real core
([Library app](../wiki/Library-App.md)). Its limits, confirmed by the
founder the same day: 16 GiB a file on a device, words read and thumbnails
made for files up to 64 MiB, 2 MiB of words kept per item, titles and
authors 200 characters, 20 tags of 40, notes 4,000, collection names
80. Fragmented MP4 is settled without changing the file: the core
plans fragments over the file's own index and the app streams them
(`shelf_media.rs`); a 183 MB film with its index at the end played
2.9 s after the tap, seeks ready in 180 to 312 ms. A browser that
hasn't made the site's storage persistent can clear the library when
the disk runs short (seen in Chrome): the app says so and asks people
to install it. The app pages' security
policy needs `blob:` in `connect-src`, `media-src` and `frame-src` for
this app.
Decision 14 is built (2026-11-25): the `own` place in the core —
`shelf_own.rs` behind a minimal S3 client (`shelf_s3.rs`, feature
`shelf_own`, store migration 32) — and in the app (`apps/library`'s
own-storage screen, a place move on an item, `shelf_fetch` for a piece
the device doesn't hold). Item and collection records sync
last-writer-wins on sealed `rec-`/`tomb-` keys; sealed chunks upload
by name under `chunks/`. `synced` and `shelf@1` items are refused for
`own` (`not_supported`): the former has no backend, the latter no
remote upload path. Verified by 9 core tests over an in-memory `S3`
fake simulating two devices; a live SigV4 round-trip against a real
S3 server (`rclone serve s3`) checked the signing — the ignored test
`shelf_s3::tests::live_round_trip`, run with `DUTIVA_OWN_E2E` set.
**Date:** 2026-11-24
**Deciders:** Martin Constantineau (founder)
**Applies to:** a new app, `apps/library`; `dutiva-core`'s new domain
`shelf`; a new Supabase project for the product, with its tables,
bucket and edge functions.
**Builds on:** [ADR-0001](0001-native-platform.md) (one Rust core,
thin clients),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (one account per
product),
[ADR-0005](0005-local-first.md) (offline is whole),
[ADR-0006](0006-who-pays.md) (free on the device, paid for heavy server
use),
[ADR-0008](0008-web-apps.md) (web apps at parity),
[ADR-0027](0027-one-project-app-subdomains.md) (each app on its own
subdomain at `/app`; a build with no backend is a testing build).

## Current reading

Library is a standalone private vault; ADR-0029 amends the chunk format and storage accounting, not the end-to-end privacy goal. Its disclosed within-library deduplication leakage is a narrow exception to the original metadata statement. ADR-0033 records preview pricing, not an activated paid plan. Alma follows ADR-0034's reversible personal-organization limits; file plaintext must not be disclosed to Dutiva's server. The own-storage route and device-only use remain authorized; the browser's quota, eviction and recovery risks must be stated. Unresolved release gates and hardware measurements remain open.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-24):** a full digital library in
  the platform, for documents, movies and everything else. It is a
  **vault**: people keep files they already own. Dutiva provides no
  catalog and licenses no content.
- **Two names are already taken in the repo.** "The library" is
  Wellness's shelf of short reads (`library.rs`,
  `apps/wellness/lib/library_screen.dart`). "The vault" is each app's
  encrypted local store (`dutiva-sqlcipher`, `packages/dutiva_web`'s
  `openWebVault`). So the product is called Dutiva Library (a working
  name), and its core domain is `shelf`. Neither word is used for
  anything else here.
- **What the core already has:**
  - the encrypted store, the outbox and sync (`Store-and-Encryption.md`,
    `Sync.md`);
  - reading a document's words on the device: PDF, Word, Excel and plain
    text (`doc_text.rs`, built for HR's attachments and the Careers
    résumé);
  - re-encoding an image and dropping its metadata (`media.rs`);
  - uploads to a private bucket under the person's own folder, read back
    through signed links (`media.rs`, Wellness's community photos).
- **What is new and costs money:** storage, by the gigabyte and by the
  month. Video is most of it. A film is 1 to 5 GB; a document is a few
  megabytes. Under ADR-0006 that must be paid for by the person who
  keeps it, past a small free allowance.
- **What a vault must not do:**
  - Read the person's files on the server. Medical records, tax returns
    and IDs are what people keep in a vault.
  - Become a way to distribute files. Public links turn a private vault
    into a file-sharing host, with copyright takedowns and abuse
    handling to match.
  - Lose files. A sync bug in a journal loses a line; here it loses a
    family's photos.

## Decision

1. **Its own product and app.** Dutiva Library is `apps/library`, a
   Flutter app on `dutiva-core` like the others. In French it is
   Bibliothèque Dutiva. It ships for phone, tablet, laptop and the web
   (ADR-0008), at `library.dutiva.ca/app` (ADR-0027). It has its own
   Supabase project and its own accounts (ADR-0002). It is a personal
   product, not part of Dutiva Web (HR), and it is not joined with
   Wellness or Invest on any server. Until its project exists, its
   builds are testing builds (ADR-0027, decision 5): no sign-in, items
   kept on the device only, and a standing notice.

   **How it fits the family without a server link:**
   - the shared look and tokens (`dutiva_design`, ADR-0017), with
     Library's own mark;
   - every string as an en/fr pair (`dutiva_l10n`);
   - Library receives files through the system share sheet, from any
     app. That includes what other Dutiva apps already hand out: HR's
     generated documents, Invest's realized-gains CSV, a Wellness or
     Invest data export. The other app shares a file the person chose;
     no account, table or token is shared (ADR-0002, decisions 2 and 5);
   - "Keep in Library" appears in another Dutiva app only as a share
     target the platform offers, never as a link between products.
2. **End-to-end encrypted. The server holds ciphertext only.**
   - Each item gets its own random 256-bit file key. Its bytes are
     encrypted on the device before they leave it, in 1 MiB chunks with
     XChaCha20-Poly1305. Each chunk's position and the item's id are
     bound into it, so chunks can't be swapped, reordered or cut off
     unnoticed, and a player can seek to any chunk.
   - File keys are wrapped by the person's library key. The library key
     is kept in the device's key store the way each app's store key is
     (Keychain, Android Keystore, libsecret). The core receives it on
     `open` and never writes it anywhere.
   - Titles, tags, notes, file names and extracted text are encrypted
     too. The server sees only what it must to store and bill: the
     owner, the number of items and chunks, their sizes and when they
     changed.
   - The crates are RustCrypto's (`chacha20poly1305`, `hkdf`), with no
     cryptography of our own beyond putting them together. The format
     is versioned (`shelf@1`) so it can change later without rewriting
     everyone's files at once.
3. **A second device, and losing every device.**
   - A new device gets the library key from one already signed in, by
     scanning a code. The key travels wrapped by a one-time key in the
     code, never in the clear and never through Dutiva's server
     unwrapped.
   - At setup the person is given a recovery code to print or keep in a
     password manager. It is the only other way in.
   - The app says plainly, before the first upload: **if every device
     and the recovery code are lost, Dutiva cannot open the files.**
     There is no password reset for the contents. That is the price of
     decision 2, and it is the person's to accept.
4. **One item model for every kind of file.** An item has a kind
   (`document`, `book`, `video`, `audio`, `image`, `other`), a title, its
   file's type and size, tags, collections, notes, and fields that
   belong to its kind (pages, duration, a book's author, where a film
   was left off). Collections hold items of any kind. Rules in the core,
   not the apps:
   - which file types each kind takes, judged from the bytes, never the
     name;
   - the limits on a file's size and on titles, tags and notes;
   - how a deleted item behaves: it goes to Recently deleted for 30
     days, then its chunks are removed from the server. Deleting from
     there is final and asked once;
   - where an item was left off, kept per item and synced.
5. **Search runs on the device.** The server can't read the files, so
   it can't search them. At import the core extracts each item's words
   (`doc_text.rs`, plus EPUB and subtitle files) into a full-text index
   (SQLite FTS5) inside the encrypted store. Search works offline and
   finds words inside documents, not only titles. A second device builds
   its index from the synced, encrypted text, not by downloading every
   file.
6. **The device does what a server usually would.**
   - **Thumbnails and covers** are made at import: an image's, a PDF's
     first page, a video's frame at 10 %. They are encrypted and synced
     like the item, so browsing never downloads a whole file.
   - **No transcoding.** The app plays what the device can play: MP4
     and WebM video, MP3, AAC, Opus and FLAC audio, PDF, EPUB, images
     and text. Other files are kept, downloadable and searchable by
     title, with "This device can't open this file" in place of a
     viewer. Converting video on a phone fights the platform's rule of
     modest hardware and low battery drain, so it is not done.
   - **Looking up a film's poster or a book's cover** would send its
     title to a third party (TMDB, Open Library). It is off by default,
     offered per item, and says where the title goes.
7. **Where an item is kept: synced or this device only.** As in
   ADR-0012, the person chooses per item and as a default:
   - `synced`: encrypted, uploaded, available on every device, counted
     against storage;
   - `device`: never uploaded, free, gone if the device is.

   A synced item can also be marked "keep on this device" to play
   offline. Otherwise a synced file is fetched when opened and kept in a
   cache the person can size and empty.
8. **Uploads survive a bad connection.** Chunks go through the outbox
   one at a time, resumable, on Wi-Fi first for anything over 100 MB
   unless the person says otherwise. An item appears on other devices
   only once every chunk has landed and its checksum matches. A
   half-uploaded file is never shown as kept.
9. **Private by design in v1. No sharing, no public links.** An item is
   visible to its owner only, on their own devices. Sharing with named
   people (wrapping a file key for them) is a later ADR. The terms say
   people may keep only files they have the right to keep. The legal
   review before launch covers what a provider of private encrypted
   storage must do in Canada, including mandatory reporting.
10. **Who pays (ADR-0006).** Everything on the device is free: `device`
    items, search, viewing and playing, with no limit but the device's.
    Synced storage:
    - **Free: 5 GB.** At decision 11's rate a full free library costs
      about US$0.04 a month to store, so it can be given to everyone.
    - **Plans, by the amount kept, sold in the stores** (ADR-0006's
      store rules): proposed at 200 GB and 2 TB. The prices are set
      before launch from the provider's invoice, the store's commission
      and the exchange rate, so that a full plan still covers its own
      storage and downloads after the commission.
    - **Launch does not wait for plans.** Library launches with the free
      5 GB and `device` items only; plans follow when billing is built.
    - Going over the allowance never deletes anything: new uploads stop
      and already-kept items stay readable and downloadable.
11. **The backend: tables, a bucket and RLS.**
    - Tables: `shelf_items` and `shelf_collections` (encrypted blobs plus
      the plaintext columns decision 2 allows), `shelf_chunks` (the
      upload ledger), `shelf_keys` (the wrapped library key for recovery
      only) and `shelf_usage`.
    - A private bucket, `shelf-chunks`, under `owner/<user id>/<item
      id>/<chunk>`. RLS gives each person their own rows and folder;
      nobody else, Dutiva included, has a reason to read them, since
      they are ciphertext.
    - **Where the bytes live: Backblaze B2, Canada East (Toronto).** It
      is S3-compatible, priced for large files (US$6.95 a TB-month as
      published in November 2026) and keeps the files in Canada.
      Supabase, in `ca-central-1`, keeps the accounts, the tables and
      RLS. An edge function checks that the person owns the item and
      hands out short-lived signed upload and download links for its
      chunks; the app never holds a B2 key.
    - **Not Supabase Storage for the chunks:** its storage is cheap
      (US$0.0213 a GB-month past the Pro plan's 100 GB) but downloads
      past 250 GB cost US$0.09 a GB, and a library of films is mostly
      downloads.
    - **Not Cloudflare R2 first:** it charges nothing for downloads, but
      Canada was not among the jurisdictions it lets a bucket be pinned
      to when this was written. It is the fallback if B2's download
      terms don't hold up.
    - B2's download allowance and price are confirmed on the first
      invoice, before plans are priced. Because the files are already
      encrypted, moving to another object store later is a copy, not a
      migration.
12. **Assistant: Alma.** Amended 2026-12-06: the original decision
    said Library had no assistant in v1. ADR-0034 has since been
    adopted: Alma is Library's assistant, using the shared assistant
    scheme for reversible tidying proposals. Any broader assistance
    still runs on `device` or `own` first, since the server can't read
    the files.
13. **The web build stays inside the browser's limits (ADR-0008,
    decision 3).** It uploads, browses, searches and plays synced items.
    `device` items in a browser are limited by its storage quota, and
    the app says so. Big files are streamed through the core's worker,
    never held whole in memory.

14. **Self-hosting is allowed (the founder, 2026-11-24).** A third
    place an item can be kept, beside `synced` and `device`: `own`, the
    person's own storage. It follows ADR-0012 and ADR-0014:
    - **Any S3-compatible server the person runs:** MinIO, Garage, a
      NAS with an S3 service, or a bucket they rent themselves. One
      protocol, so the core has one client for it.
    - **Where it may be:** `https` with the person's own access key, or
      `http` at a private address only (localhost, the home network),
      as ADR-0012 decision 3 sets. The key is typed by the person, kept
      in the vault and never read back.
    - **Still end-to-end encrypted.** The same `shelf` format goes to
      their server, so a stolen disk or a careless host reveals nothing.
    - **No Dutiva account needed.** Someone who keeps everything on the
      device and on their own server can use Library without signing
      in. Their item records and manifests sync between their devices
      through their own server, sealed the same way. Signing in is only
      for `synced` items.
    - **Free.** Their own storage costs Dutiva nothing per use, so it
      never counts against the allowance or a plan (ADR-0006).
    - **The person runs it.** The app offers "Test the connection" and
      plain errors (can't reach it, wrong key, out of space), and says
      that Dutiva can't recover files from a server it doesn't run.
    - **In a browser,** only an `https` server that allows the app's
      origin works; a home server over `http` is the native apps' only.
      The app says so (ADR-0008, decision 3).

## Consequences

- **Good:** Dutiva can say truthfully that it can't read a person's
  files. Search, browsing and playback work offline. The core's existing
  pieces (store, outbox, `doc_text.rs`, `media.rs`) do most of the
  groundwork. Storage can be moved between providers without anyone
  re-uploading.
- **Costs:**
  - No server-side search, previews or transcoding. Every device does
    that work, once per item.
  - No password reset for the contents. Lost devices plus a lost
    recovery code means lost files. Support can't help, and the app has
    to make that clear without frightening people off.
  - Files the device can't play stay unplayable.
  - The first storage bills arrive before revenue.
- **Risks to test first (step 1):**
  - Playing an encrypted video smoothly. Flutter's player reads a file
    or a URL, and no server may run on the device (ADR-0018, amendment
    1). The spike tries decrypting ahead of the playhead into a cache
    file in the app's own folder, removed on close. On the web it tries
    Media Source Extensions fed from the worker.
  - Decrypting fast enough on a modest Android phone. Budget: 1 MiB
    chunks at least four times faster than a 1080p film plays.
  - A 4 GB upload resumed after the app is killed halfway.

## Build order

0. This ADR accepted, and the open questions answered.
1. **Spike:** chunked encryption in the core with its tests, and an
   encrypted MP4 played on an Android phone and in Chrome. If playback
   doesn't hold its budget, this ADR comes back before anything else is
   built.
2. **The core's `shelf` domain** (Cargo feature `shelf`, a migration):
   items, collections, kinds and their rules, the search index,
   Recently deleted, where each item was left off, and the preview book's
   sample items for `DUTIVA_PREVIEW` only. Both bindings.
3. **`apps/library` as a testing build:** import, browse, collections,
   search, the viewers (PDF, EPUB, image, text) and the players (audio,
   video), with `device` items only. Seen on a phone and in a browser.
4. **The Supabase project:** the tables, bucket and RLS, sign-in,
   resumable uploads and sync of encrypted items, then the second device
   and the recovery code.
5. **The web build at `library.dutiva.ca/app`**, checked by
   `tool/check_pwa.dart`.
6. **The allowance and plans,** once the provider's real costs are
   known, and the legal review.

## Open questions, with proposed answers (2026-11-24)

1. **Its own product:** answered by the founder. Its own product that
   fits within the family (decision 1).
2. **The name:** keep **Dutiva Library / Bibliothèque Dutiva.** It names
   what the app is in both languages, as Invest, Wellness and Careers
   do. The clash with Wellness's library is inside the code only, and
   the core avoids it by calling this domain `shelf`.
3. **End-to-end encryption:** yes, as decision 2 sets it. A vault that
   Dutiva can read is a weaker product and a bigger liability, and the
   only things given up (server previews, search and transcoding) are
   done on the device. The cost is no password reset for the contents
   (decision 3).
4. **The storage provider and region:** Backblaze B2 in Canada East for
   the files, Supabase in Canada for everything else (decision 11).
5. **The free allowance:** 5 GB synced, unlimited on the device, and
   launch without paid plans (decision 10).

Agreed by the founder, 2026-11-24.
