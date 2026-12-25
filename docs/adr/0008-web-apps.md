# ADR-0008: Each app is also a web app, built from the same code

**Status:** Accepted (2026-11-17)
**Amended 2026-11-24** by [ADR-0027](0027-one-project-app-subdomains.md): every web app is served from one Vercel project, each on its own subdomain at `/app`.
**Date:** 2026-11-17
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva product web app, the shared Rust core and Flutter bridge.
**Builds on:** [ADR-0001](0001-native-platform.md), which planned "the
Flutter Wasm build of the same apps" for the web and left open "whether
Flutter web is good enough for the signed-in web app, or the web needs
its own thin client over `dutiva-core`". This ADR settles that question.
**Keeps:** [ADR-0002](0002-identity-and-cross-domain-memory.md) (one
account per product, nothing joined across products), ADR-0004 (June's
on-device engine never ships in a web build),
[ADR-0005](0005-local-first.md) and
[ADR-0007](0007-wellness-social-first.md).

## Current reading

Applies to all product web apps, subject to their domain requirements. [ADR-0027](0027-one-project-app-subdomains.md) supersedes the old HR shared-origin exception: each app has its own subdomain and canonical `/app`. The shared public model origin in [ADR-0030](0030-shared-model-store.md) is a narrow exception to first-party asset isolation; [ADR-0016](0016-wellness-mind-on-the-phone.md) and ADR-0004 record model download/voice amendments. [ADR-0032](0032-web-vault-key-on-the-passkey.md) proposes PRF wrapping, not a general shipped guarantee. Explicitly distinguish display lock, at-rest encryption and protection of a live unlocked core. Browser storage and capability limits must be disclosed.

**Residual risk recorded, 2026-12-10:** the browser policy is intentionally not a complete XSS barrier. Flutter web still needs inline styles; the core/vault glue and the vendored model runtime need code evaluation; and member-owned model endpoints mean Wellness's and Invest's hosted policies cannot yet enumerate every lawful egress host. If script injection ever exists, script running in the origin can drive the live unlocked core even though the vault wrapping key is non-extractable. That risk is documented explicitly, not treated as solved: no new evaluative runtime or broadened source may be added, `unsafe-eval` stays out of products whose glue does not need it, and any future member-endpoint proxy or explicit endpoint-registration model should narrow the hosted `connect-src` rather than preserve broad egress by habit.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

- **The founder's goal:** each product's web app replicates its
  dedicated mobile app in full. It's installable, opens in its own
  window, works offline as far as the phone app does, and looks and
  behaves the same. Wellness first, then Invest the same way.
- **What exists on the web today:** each product has a web app of its
  own in its product repo (Wellness: Vite and React with a service
  worker; Invest: its web app). They're separate code from the native
  apps, with their own rules in TypeScript.
- **The spike (2026-11-17, branch `web-pwa`) showed the core is close:**
  - **Already fine:** the pure modules (crisis check, Mira's lips,
    money) compiled to `wasm32-unknown-unknown` unchanged.
  - **The store:** it compiles with SQLCipher on Wasm.
    `rusqlite` 0.41 uses `sqlite-wasm-rs` there, whose `sqlcipher`
    feature builds the same version-4 format with libtomcrypt (the
    reason for ADR-0001's open question 1). So the store's code is
    the same on every platform.
  - **HTTP:** it now goes through one seam, `http.rs`. On a device
    that's `ureq` as before. In the browser it's the page's
    `XMLHttpRequest`, synchronously, which a Web Worker allows. The
    `Remote` trait and every rule stay as they are.
  - **Live updates:** their rules (the channel, the join and heartbeat
    frames, what each server frame means) are now a small protocol on
    `LiveWatch`. An adapter can drive it over a socket the core doesn't
    own.
  - **The result:** the whole core, every feature, and the bridge crate
    compile for Wasm with clippy clean. On a device nothing changed:
    256 core tests pass.

## Decision

1. **The web app is the same Flutter app, built for the web (Wasm).**
   Not a separate client. Same screens, same `CorePort`, same core
   compiled to Wasm, same strings and tokens. A screen is written once
   and runs on phone, tablet, laptop and browser.
2. **It's a progressive web app.** It has a manifest
   (standalone display, both themes' colours, the product's icons) and
   a service worker that keeps the app's shell and the core's Wasm
   offline. Everything it loads comes from its own origin, the
   renderer included: no third-party CDN on a visit. It installs to the home screen or dock and opens in its own
   window. Offline it works as far as the phone app does, because the
   vault is on the device.
3. **Parity is the rule; the browser's limits are the only exceptions,
   each with the web's own equivalent:**

   | On a device | In the web app |
   |---|---|
   | Keychain / Keystore / libsecret holds the database key | A non-extractable WebCrypto key, kept in IndexedDB, wraps the database key (see 5) |
   | Face ID / fingerprint app lock | A passkey (WebAuthn, platform authenticator, user verification required) unlocks the app; like the device lock it covers the app, and the vault's key is kept apart |
   | APNs / FCM push | Web Push (VAPID), which the products' servers already send |
   | The OS share sheet carries a memory (ADR-0002) | The Web Share API to send; the manifest's share target to receive, shown in full and kept only if the member says so |
   | The on-device recognizer (ADR-0003) | A speech model in a worker (Moonshine tiny for English, Whisper tiny for French), downloaded once; Dutiva's service only while it first downloads (amended 2026-11-21, [Voice](../wiki/Voice.md#the-ear-in-a-browser)) |
   | June's on-device voice (ADR-0004) | Not in the web build; the server's voice, as on a laptop without the engine, played through Web Audio; else the browser's on-device voice (`speechSynthesis`) |
   | Health Connect / HealthKit (ADR-0007) | Not available in a browser; Story says where to add it (the phone app) |
   | Haptics | None; motion and sound cues only, as on a laptop |

4. **The core runs in a worker, never on the page's main thread.**
   - **Calls:** the bridge calls it as it does on a device. Its
     blocking calls are allowed there, and the UI never waits on them.
   - **HTTP:** synchronous `XMLHttpRequest` in that worker.
   - **Mira's streamed reply:** it streams as it does on a phone. The
     first web build reads it once it's complete; true streaming comes
     from a reader the page's `fetch` fills.
   - **Live updates:** the page's WebSocket carries the bytes, driven by
     `LiveWatch`'s protocol. Until that lands, a watch ends at once and
     the screen keeps its poll, as the module already allows.
5. **The vault stays encrypted at rest in the browser.**
   - **Where:** the core runs SQLCipher in memory (`sqlite-wasm-rs`'s
     memory VFS, which every worker shares behind the core's store
     lock). The page keeps the database file's bytes, still encrypted,
     in the browser's private file system (OPFS): saved whenever the
     core's change count moves (checked every second) and when the tab
     is hidden, and given back to the core before it opens
     (`vault_snapshot`, `vault_changes`, `restore_vault_snapshot`).
     A change in the last second before an abrupt tab close can still be
     lost on that browser; a synced change is still on the server. When
     another window takes the vault over, the losing window first gets one
     best-effort final save (up to 750 ms) before it reloads, and the
     newer window waits up to 1.6 s for that handoff before loading. This
     closes the ordinary handover gap; it is still best effort when the
     losing window is hung or destroyed, storage is unavailable, or the
     write exceeds those bounds.
   - **The key:** 32 random bytes from `crypto.getRandomValues`, stored
     only encrypted (AES-GCM) under a non-extractable WebCrypto key kept
     in IndexedDB (`web/vault_store.js`). A saved vault the key no
     longer opens is preserved, including entries not yet synced. When
     the vault cannot open, the app may offer a member-confirmed
     start-fresh recovery; it erases entries not yet synced and never
     does so silently. A failed periodic save keeps retrying and shows a
     persistent bilingual warning until a write succeeds: the member is
     told the changes remain in the open tab and to export or copy what
     they cannot lose before closing.
   - **What that protects against:** the site's data copied off the
     disk, and other sites. It doesn't protect against malware running
     as the member, which a phone's keychain partly does. Each app says
     so in its "Your data", in both languages.
   - **Clearing the site's data** erases the vault on that browser. The
     server keeps what was synced, as with a lost phone.
6. **Hosting:** each product's web app is served from its own origin
   with cross-origin isolation (`Cross-Origin-Opener-Policy: same-origin`,
   `Cross-Origin-Embedder-Policy: require-corp`), which shared Wasm
   memory needs. Nothing else is served from that origin. There's still
   no shared sign-in, storage or service worker between products
   (ADR-0002).

   **Amended 2026-11-23 (the founder's decision), for HR:** HR's web app
   is served under `dutiva.ca`, the origin its customers already use,
   not an origin of its own, at `/app` (the cutover, ADR-0020 as amended
   the same day; `/workspace` links redirect there). The isolation
   headers and the app's own content security policy are sent on its
   path only, so the marketing pages and the React workspace keep their
   third-party scripts. What this gives up: the origin is shared with
   those pages, so the browser's storage for the origin is too. HR's
   vault stays encrypted under its own non-extractable key (decision
   5), and no other product's web app is served there (ADR-0002 holds:
   Invest's and Wellness's native web apps get their own origins). On that path the app also
   gets its own permissions policy: the core's browser requests are
   synchronous (from its workers) and the app lock uses a passkey, both
   of which the site-wide policy forbids; and the page itself is never
   cached, so its headers always arrive with it.
7. **Every screen is checked in a browser before it's called done,** as
   on a device (`AGENTS.md`, rule 8): Chrome and Safari, phone-sized
   and laptop-sized, both themes, both languages, installed and in a
   tab.

## Consequences

- **The core gains one rule:** it compiles for
  `wasm32-unknown-unknown`, every feature, clippy clean. A dependency
  that can't is put behind a target or replaced. The pre-commit gate
  checks it (`AGENTS.md`).
- **The Rust toolchain:** the web build needs a nightly toolchain with
  `rust-src`. flutter_rust_bridge's web thread pool shares one Wasm
  memory across workers (`+atomics`, `-Z build-std`). That's the only
  nightly use, and only for the web build. Device builds and every
  test stay on stable.
- **The existing web apps:** once a product's web app reaches parity,
  its old web app in the product repo is retired and its routes point
  to the new one. Until then the old one keeps running and only takes
  fixes.
- **Marketing sites:** they stay static pages, as ADR-0001 says.
- **First load:** a Flutter Wasm app is heavier than a small page. The
  service worker caches it after the first visit. The sign-in screen
  is the first paint, and nothing indexable lives in the app.

## Open technical questions

1. ~~**Which worker holds the database.**~~ Settled (2026-11-18): no
   worker holds a file. OPFS's synchronous handles belong to the worker
   that opened them, and frb calls the core from any worker in its
   pool, so the database lives in shared memory and the page keeps its
   encrypted bytes (decision 5).
2. **Streaming Mira's reply in the worker:** a reader filled by the
   page's `fetch` (shared memory and `Atomics.wait`), or the bridge
   streaming on the web as it does today from a thread.
3. **iOS Safari:** it supports install, Web Push (16.4 and later, when
   installed) and OPFS. Its storage limits and eviction rules for an
   installed app are measured before Wellness's web app replaces its
   old one.
