# Architecture

Back to [Home](Home.md). The reasoning behind every choice here is in
[ADR-0001](../adr/0001-native-platform.md).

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
   SQLCipher 4.19 (SQLite 3.53.4) + libtomcrypt 1.18.2, static, no OpenSSL
                         │ HTTPS (ureq 3)
                 Supabase, one project per product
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
3. **The server writes verdicts.** Clients record and read; the server
   computes balances and decides whether an entry is accepted.
4. **Money is fixed-precision decimal**, carried as text across every
   boundary (UI, database, wire). No amount passes through a float.

## Repository layout

| Path | What it is |
|---|---|
| `core/dutiva-core/` | The core library. See [Core](Core.md). |
| `core/dutiva-sqlcipher/` | Build-only crate that compiles SQLCipher with libtomcrypt. See [Store and encryption](Store-and-Encryption.md). |
| `packages/dutiva_bridge/` | Flutter FFI plugin: `rust/` (the adapter crate), `lib/src/rust/` (generated Dart), `cargokit/` (builds the Rust per platform). |
| `packages/dutiva_carry/` | Flutter plugin: carrying one memory between Dutiva apps through the share sheet (send everywhere, receive on Android). See [Carrying memories](Carrying-Memories.md). |
| `packages/dutiva_design/` | Tokens and the two themes. See [Design system](Design-System.md). |
| `packages/dutiva_l10n/` | The en/fr `Msg` type and helpers. See [Internationalization](Internationalization.md). |
| `apps/invest/` | Dutiva Invest, Flutter. See [Invest app](Invest-App.md). |
| `apps/invest-wear/` | Dutiva Invest for Wear OS (`:app`) and the Kotlin binding check (`:core-check`). See [Wear OS](Wear-OS.md). |
| `bindings/uniffi/` | UniFFI adapter (`src/`), generated Kotlin (`kotlin/`) and Swift (`swift/`), the Swift check (`swift-check/`) and the host-only generator (`bindgen/`). See [Bindings](Bindings.md). |
| `docs/adr/` | Architecture decision records. |
| `docs/wiki/` | This wiki. |
| `tool/` | Repo scripts (`check_docs.dart`). |
| `pubspec.yaml` | The Dart pub workspace: one lockfile for every app and package. |
| `Cargo.toml` | The Cargo workspace: every crate above, shared lints and the release profile. |

Backends are **not** here. Supabase migrations, RLS policies and edge
functions stay in the product repos (`dutiva-canada/invest`,
`dutiva-canada/wellness`). See [Backend](Backend.md).

## Cargo features: one core, sliced per device

`dutiva-core` builds only what a device class needs:

| Feature | Pulls in | Used by |
|---|---|---|
| `store` | rusqlite, libsqlite3-sys, `dutiva-sqlcipher` | everything |
| `sync` | `store`, ureq | everything that talks to a server |
| `preview` | `sync` | both adapters (the seeded offline book) |
| `memory` | `store` | default, and both adapters: the memory record (`memory.rs`) |
| `voice` | `mira` | default, and both adapters: Mira's voice (`voice.rs`, `call.rs`) |
| `ai` | `memory` | on-device inference; not written yet |

The default set is `store`, `sync`, `memory`. The Flutter adapter takes
the default set plus `preview`. The UniFFI adapter is the watch slice:
`default-features = false` with `store`, `sync`, `memory`, `preview`.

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
