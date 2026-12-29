# Architecture

## Overview

Dutiva’s apps share an underlying foundation so common rules do not have to be rebuilt separately for each device. The individual apps provide the screens and collect input. Products keep their information and authorization boundaries separate, subject to specific documented exceptions. The current design and the intended future server design are not the same thing.

[Understanding Dutiva](../README.md) · [Detailed reference index](Home.md)

## More technical details

Back to [Home](Home.md). This page records the current platform layering.
[ADR-0043](../adr/0043-platform-public-surface.md) governs the public surface;
[ADR-0045](../adr/0045-local-first-storage-backend.md) governs the
[backend target](../architecture/backend/architecture.md). The latter is
not implied to be implemented by the compatibility diagram below.

## Layers

```
 Flutter apps (apps/invest)          Native clients (apps/invest-wear)
   Dart; screens, input, copy          Kotlin + Compose for Wear OS
   dutiva_design, dutiva_l10n          (later: SwiftUI on watchOS, visionOS)
          │ flutter_rust_bridge 2.13          │ UniFFI 0.32 (Kotlin via JNA, Swift)
 packages/dutiva_bridge/rust          bindings/uniffi
   adapter: plain types, Failure        adapter: records, DutivaError
          └──────────────┬───────────────────┘
                 core/dutiva-core (Rust 2024)
   money · store · ledger · api (Core) · remote · supabase · preview
                         │ links
                 core/dutiva-sqlcipher
   SQLCipher 4.20 (SQLite 3.54.1) + libtomcrypt 1.18.2, static, no OpenSSL
                         │ HTTPS (ureq 3)
                 Hosted Supabase compatibility backend
   GoTrue (sign-in) · PostgREST (reads, RLS) · edge functions (writes)
```

Four rules hold the layers apart ([`AGENTS.md`](../../AGENTS.md),
Architecture rules):

1. **The core is the product; every UI is a thin client.** State, sync
   and domain rules live in `dutiva-core`. An app never recomputes a
   balance, decides what may be cancelled, or orders the sync queue.
2. **The core stays portable.** No UI toolkit, platform SDK or binding
   generator inside `dutiva-core`. Bindings are adapters, and neither
   adapter holds a rule.
3. **Shared/external verdicts have server authority.** For example, the
   existing hosted Invest settlement path computes authoritative balances
   and decides admission server-side. The core owns deterministic private
   local records and calculations under ADR-0045; an ordinary sync receipt
   does not grant shared/external authority.
4. **Money is fixed-precision decimal**, carried as text across every
   boundary (UI, database, wire). No amount passes through a float.

## Repository layout

| Path | What it is |
|---|---|
| `core/dutiva-core/` | The core library. See [Core](Core.md). |
| `core/dutiva-sqlcipher/` | Build-only crate that compiles SQLCipher with libtomcrypt. See [Store and encryption](Store-and-Encryption.md). |
| `packages/dutiva_bridge/` | Flutter FFI plugin: `rust/` (the adapter crate), `lib/src/rust/` (generated Dart), `cargokit/` (builds the Rust per platform). |
| `packages/dutiva_assistant/` | How much an assistant may do (ADR-0047), the screens every app shares: the first-use question, the suggestions, the settings section and the log. An app gives its workspace (`AssistantHost`) and its words (`AssistantLook`). See [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy). |
| `packages/dutiva_carry/` | Flutter plugin: carrying one memory between Dutiva apps through the share sheet (send everywhere, receive on Android). See [Carrying memories](Carrying-Memories.md). |
| `packages/dutiva_design/` | JSON tokens in `tokens/`, generated for Flutter, Kotlin and Swift; two themes. See [Design system](Design-System.md). |
| `packages/dutiva_files/` | Owner-only native file writes for plaintext exports, decrypted copies and sealed Library bytes: POSIX creation at `0600`, verified tightening of pre-existing loose files/directories, sibling temporary files, filesystem-level atomic no-replace publication, and file-plus-directory synchronization before success. Browser callers use memory/OPFS instead. |
| `packages/dutiva_l10n/` | The en/fr `Msg` type, money/date formats, ported Invest and Wellness catalogues, and generated Android/Apple resources in `native/`. See [Internationalization](Internationalization.md). |
| `packages/dutiva_sync/` | The thin clients' shared open-app sync recovery triggers: connectivity return, foreground resume and a 15-minute interval. Ordering, durable queues and conflict rules stay in each product core. See [Sync](Sync.md). |
| `packages/dutiva_web/` | What an app needs only in the browser (ADR-0043): `openWebVault` (the vault kept between visits), `paintBrowserBar` (the browser's bar and the page's background under the app, in a theme chosen in the app), `InstallOffer` and `InstallCard` (installing the app from inside it, at the top of each app's settings: the browser's prompt, or how to add it from Safari's Share menu or Chrome's), each with a device stub. Used by every app. |
| `packages/dutiva_mira/` | Mira's illustrated figure for Wellness: `MiraFigure` (a painter and the rig) and `MiraController`; its still art is generated by `tool/gen_mira.dart`. See [Mira's voice](Voice.md). |
| `packages/dutiva_voice/` | Flutter plugin: the device's ear and voice for Wellness. See [Mira's voice](Voice.md). |
| `apps/invest/` | Dutiva Invest, Flutter. See [Invest app](Invest-App.md). |
| `apps/invest-wear/` | Dutiva Invest for Wear OS (`:app`) and the Kotlin binding check (`:core-check`). See [Wear OS](Wear-OS.md). |
| `bindings/uniffi/` | UniFFI adapter for native clients (Wear OS, Android XR, watchOS and visionOS; intended targets are not release claims): `src/`, generated Kotlin (`kotlin/`) and Swift (`swift/`), the Swift check (`swift-check/`) and the host-only generator (`bindgen/`). See [Bindings](Bindings.md). |
| `packages/dutiva_access/` | Shared sensory and accessibility settings (ADR-0044). |
| `packages/dutiva_device_ai/` | Device model runtimes and the shared pinned public model store (ADR-0047). |
| `packages/dutiva_vault/` | Confirmed native encrypted-vault recovery: fail-closed quarantine and reboot. |
| `core/dutiva-speech/` | On-device June voice engine; `local-voice` feature only. |
| `core/dutiva-jxl/` | Library JPEG XL encoder, outside default builds (ADR-0055). |
| `bindings/june-web/` | June's browser engine (ADR-0047). |
| `apps/wellness/` | [Santé](Wellness-App.md); Flutter, separate account and vault. |
| `apps/hr/` | [Personnel](HR-App.md); Flutter workspace. |
| `apps/careers/` | [Carrières](Careers-App.md); Flutter candidate app on HR's project. |
| `apps/library/` | [Archive](Library-App.md); local/testing by default, compile-time hosted sync capable, no hosted project yet. |
| `apps/press/` | [Communication](Press-App.md); backend source in `backends/press`. |
| `apps/ops/` | [Gestion](Ops-App.md); backend source in `backends/ops`. |
| `apps/sentinel/` | [Contrôle](Sentinel-App.md); backend source in `backends/sentinel`. |
| `apps/kindbudget/`, `apps/nova/`, `apps/genai/` | Imported Android budgeting, web/PWA and Android assistant, and standalone AI reference sources respectively. See [the consolidation inputs](Imported-personal-apps.md); none is yet a core-native product app. |
| `apps/imported-personal-sources.json` | Exact imported source commits, file/byte counts and unmerged draft-pull-request heads. |
| `site/` | Static marketing site; [site README](../../site/README.md). |
| `deploy/` | Current Vercel routing and headers (`vercel.dart`, `middleware.js`), and the shared model-store origin `models.dutiva.ca`; not the approved future deployment topology. |
| `docs/` | [Documentation map](../README.md#documentation-areas-and-truth-type); authoritative explanation of documentation areas. |
| `docs/adr/` | Architecture decision records. |
| `docs/wiki/` | This wiki. |
| `tool/` | Repository gates (`gates.sh`), documentation checks (`check_docs.dart`), token/string/pronunciation generators (`gen_tokens.dart`, `gen_strings.dart`, `gen_pronunciation.dart`). See [contributor commands](../../README.md#commands). |
| `pubspec.yaml` | The Dart pub workspace: one lockfile for every app and package. |
| `Cargo.toml` | The Cargo workspace: every crate above, shared lints and the release profile. |

Product backend source lives in `backends/` after the verified cutover:
each product's Supabase migrations, RLS policies, edge functions and tests
remain isolated by project. See [Backend](Backend.md).

## Shared native packaging

For HR, Careers, Press, Ops and Sentinel, the Android build follows Invest's:
Android 8.0 and up, the NDK used to build the Rust core, upload signing via
`android/key.properties` or `DUTIVA_UPLOAD_*`, and no app-data backups. The
store ID is permanent once published. Each app uses its own launcher and
adaptive icon with a themed monochrome variant, and the shared light/dark
launch page with its own mark. iOS uses that product's same mark and launch
screen. Product pages own their store IDs, marks, platform-specific
exceptions and device evidence. See [release signing](../../README.md#release-signing-android).

## Cargo features: one core, sliced per device

`dutiva-core` builds only what a product and device class need
([ADR-0043](../adr/0043-platform-public-surface.md)). The core's default set is
only `store` + `sync`. One umbrella feature per product composes its
granular rules:

| Feature | Pulls in | Used by |
|---|---|---|
| `store` | rusqlite, libsqlite3-sys, `dutiva-sqlcipher` | every stateful build |
| `sync` | `store`, ureq and the browser binding crates | everything that talks to a server |
| `preview` | `sync` | seeded offline books/vaults for previews and binding checks |
| `memory` | `store`, `dutiva-types` | the memory record (`memory.rs`) |
| `invest`, `wellness`, `hr`, `careers`, `press`, `ops`, `sentinel`, `library` | each product's granular modules | one per app/product object |
| `ai` | `memory`, unicode normalization | device-only memory embeddings (`lexical-v1`) and similarity-ranked assistant retrieval; small local model runtimes remain open |

The granular module features (`steady`, `portfolio`, `checkups`,
`trades`, `charter`, `news`, `checkin`, `mira`, `guide`, `practice`,
`community`, `photo`, `live`, `habits`, `journal`, `voice`, `safety`,
`reminders`, the workspace features, `shelf`, `agent` and the rest) are
documented where they are defined in `core/dutiva-core/Cargo.toml`; the
product umbrellas above compose them. `all-products` is only the explicit
aggregate check surface; product clients should not name it.

The Flutter bridge has an empty default surface; each app's cargokit
configuration builds `--no-default-features --features <product>` (debug
builds may add `preview`, `local-voice` or `voice-tuning`). The UniFFI
crate's default is `all-products,preview` because the committed
Kotlin/Swift sources are the cross-product check surface; a native client
names only its own product, as Invest Wear does with `invest,preview`.

## Threading

`Core` methods are synchronous and thread-safe (`Core` holds the store
behind a `Mutex`). The adapters run them off the UI thread:
flutter_rust_bridge does so by default, and the Wear client wraps each
call in `Dispatchers.IO`. The database lock is **never held across a
network call**, so reads stay instant while a sync is in flight. See
[Sync](Sync.md) for how a sync releases and retakes the lock around each
send.

## How a deposit travels

1. The member types an amount in the record sheet. The app passes the
   text as typed (`"1 234,50"` is fine) to `Book.record`.
2. `Book` calls `CorePort.recordCash`, which reaches
   `DutivaCore.record_cash` in the adapter and `Core::record_cash` in the
   core.
3. The core parses the amount ([money rules](Core.md#money)), refuses an
   overdraft against the *projected* balance, and writes an outbox row
   with a fresh UUID as its `op_id`. The entry shows at once as pending.
4. `Book` reloads (accounts, totals, last sync time) and starts a sync
   without waiting for it.
5. `Core::sync` posts the entry to the `invest-bot` edge function with
   the same `op_id`. The server applies each `op_id` once, so a retry
   after a lost response is safe.
6. On success the outbox row is removed, and the device's copy of the
   accounts and the last 500 cash events is replaced from the server in
   one transaction. The pending line becomes a synced one with the
   server's balance.

## Release profile

`[profile.release]` in the workspace `Cargo.toml`: fat LTO, one codegen
unit, `opt-level = 3`, symbols stripped, `panic = "abort"`. The same
profile serves phones and watches. Workspace lints deny `unsafe_code`,
warn on `missing_docs`, and turn on Clippy `all` and `pedantic`.
