# Running the Wellness app

## Contents

- [Running it](#running-it)

## Running it

```bash
cd apps/wellness && flutter run --dart-define=DUTIVA_PREVIEW=true      # the preview vault, no server
cd apps/wellness && flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
cd apps/wellness && flutter build apk --release --target-platform android-arm64,android-x64
```

Android push registration additionally takes the Wellness Firebase app's
public configuration as dart-defines (none is a delivery secret; APNs
signing keys and FCM service-account credentials stay in the backend).
iOS registers with APNs directly through Runner and needs no Firebase
configuration:

```bash
--dart-define=FIREBASE_PROJECT_ID=...
--dart-define=FIREBASE_SENDER_ID=...
--dart-define=FIREBASE_ANDROID_API_KEY=...
--dart-define=FIREBASE_ANDROID_APP_ID=...
```

The Firebase Android app is package `ca.dutiva.wellness`; the iOS bundle
and the backend's APNs topic are `ca.dutiva.dutivaWellness`. Without the
Android dart-defines the app still runs; Android reminders stay hidden, as
they do when a platform cannot receive push.

The Supabase settings are Wellness's own project, never Invest's or
Dutiva Web's. The launch activity is
`ca.dutiva.wellness/ca.dutiva.dutiva_wellness.MainActivity`.

**On the web ([ADR-0008](../archive/adr/0008-web-apps.md)):** `web/` holds the
page, the manifest ("Dutiva Wellness", standalone, the theme's
background in both themes) and the icons `tool/brand_icons.py` draws.
The app builds for Wasm with the real core: `tool/build_web_core.sh`
builds the core and bridge into `web/pkg/`, then Flutter builds the
app. With `DUTIVA_PREVIEW=true` it opens the core's seeded preview vault
in the browser (SQLCipher in memory, nothing sent). Seen in Chrome: the
four places, Story's shelves from the core, and a Mira suggestion
confirmed into What Mira remembers.

```bash
tool/build_web_core.sh wellness           # in WSL (--dev: a debug core, faster to build)
cd apps/wellness && flutter build web --wasm --no-web-resources-cdn --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
dart run tool/web_shell.dart wellness     # stamps the offline shell; from the repo root
```

`--dart-define=DUTIVA_PREVIEW=true` builds the preview instead, and
`-t integration_test/four_places_preview.dart` the tests' fake core.

**The installable app:** `web/sw.js` is the offline shell. The page
tries the network first, asking the server itself rather than the
browser's HTTP cache so its headers (the Content-Security-Policy above
all) are always current, and falls back to the cached app. The app's own
files use the cache for the page's stamped build first, then the
network. A build cache counts only after a completion marker is written
following its whole precache; if the page names a build whose complete
cache is absent, the worker uses the network rather than another build's
files. Offline, it serves only a cached page stamped with its own build,
so a slow network or interrupted update cannot mix two builds. An open
tab keeps the cache for the build it is running until it closes or moves
on, so cleanup never pulls its files out from under it. The renderer
stays cache-first while the page is the worker's build, its cache named
for its files. Until 2026-11-20 the app's files were cache-first without
this version check, so a page fetched fresh ran the previous build's
code: every member was one build behind after a deploy, and a browser
that rarely visited far behind. Until 2026-12-03 a four-second network
timeout could still fall back to the previous build during an update.
The shell never touches another origin, so the member's data goes only
through the core. `tool/web_shell.dart` stamps it after each build: a
version hashed from the built files, so a new build is a new cache (the
version goes into the page too, as
`dutiva-build`, so each build changes the page and every browser fetches
it whole: a "not modified" reply carries no Content-Security-Policy, and
a page that never changed kept the policy of the copy first cached; the
precache is fetched from the server, never the HTTP cache), and what a cold start needs, precached (about
18 MB raw). The app runs on skwasm, Flutter's faster renderer, which draws on its own
thread (`flutter build web --wasm`; a browser without WasmGC falls back to
the JavaScript build on CanvasKit by itself). From 2026-11-18 to
2026-11-19 it was forced onto CanvasKit: Flutter 3.47.9's skwasm corrupted
its memory drawing Mira's figure. Flutter 3.50.1 fixed it: a minute of
her animating, in Chrome with and without a GPU, gave no error. Measured
on a phone-size page with the CPU slowed 4x, skwasm held about 60 frames a
second through tab switches, page changes and scrolling where CanvasKit
dropped one to nine frames each, and opening You took a 67 to 117 ms
frame against CanvasKit's 280 ms. `tool/web_shell.dart` precaches the
renderer the bootstrap starts. Mira moves only where she's large and in a call; her avatars
(Home's greeting, Talk's row, her header) and her figure atop an empty
conversation hold a still pose that follows her expression
(`MiraFigure.animate`): redrawn every frame, her drawing held a phone's
browser near 12 to 16 frames a second, idle. The renderer is served from the app
(`--no-web-resources-cdn`), not Google's CDN: no third party on a visit,
and it opens offline. Its variant is cached on first use in a cache of its
own, named for the renderer's files (`RENDERER_VERSION`, stamped by
`tool/web_shell.dart`), so a new build with the same renderer still opens
offline; a new renderer starts a new one. A notification's tap focuses
only a window inside the app's scope. Pushes arrive with no payload; the worker shows
the web's fixed reminder, one at a time and silent. You offers "Install
Dutiva Wellness" where the browser has an install prompt
(`web/install.js`), on iPhone or iPad says how to add it from
Safari's Share menu, and on Android how to install it from Chrome's
menu, opening the page in Chrome first when another app opened it in its
own browser tab (`InstallCard`, shared from `dutiva_web`); background
sync's switch is hidden in the browser. Installed, a link to the app
opens in its window (the manifest's `launch_handler`), and the page
neither pulls to refresh nor bounces at its edges.

**The app lock in the browser** (`web/passkey_lock.js`, `web_lock*.dart`,
the same files in Invest): a passkey on the device's own authenticator
(Face ID, Touch ID, Windows Hello, a fingerprint), user verification
required, made when the lock is turned on (`enroll`, through
`deviceEnroll`) and asked for at each unlock. Unlocking never makes one:
with no passkey kept (the site's storage cleared), the app stays locked
and "Sign out" is the way out. Offered only where the browser has such an
authenticator. Like the lock on a phone it covers the app; the vault's key
is kept apart and does not wait for it, so it keeps out someone who picks
up the open device, not someone with the browser's developer tools.
Binding the vault's key to the passkey (WebAuthn PRF) is planned in
[ADR-0032](../archive/adr/0032-web-vault-key-on-the-passkey.md).

**Reminders** (`reminders_card.dart`, on You; `web/push.js`;
`device_push.dart` and `native_push.dart` on Android/iOS; `reminders.rs`
in the core): the web's rhythm for one quiet daily push, in the web's
words. A switch turned on while this browser has no subscription (the
first one on, or any change in a second browser while reminders are
already on) asks the browser's permission and subscribes it (with the
product's public key, `--dart-define=VAPID_PUBLIC=...`, the web's
`VITE_VAPID_PUBLIC`); the address and keys go to the server through the
core. On Android and iOS the same switch asks the system's notification
permission and saves the native address through `save_device_token`: FCM
on Android, the operating system's APNs device token on iOS through
Runner's direct platform channel (Firebase's iOS app-delegate proxy
stays off). A later open re-saves a rotated token without prompting;
both off, sign-out and erasure remove the server registration as their rules require. While
on: the time, the days (one always stays) and a quiet week. Both off
unsubscribe and forget the address. Notifications blocked, a browser
that can't (on iPhone, before the app is installed) and a failed save
each read as the web's line. Native delivery still needs the founder's
APNs/FCM server secrets, Android's Firebase dart-defines, iOS signing and
a live hardware wake. A refusal from the browser's push service reads as the
failed save. 9 widget tests plus 6 native-registration tests.

**Carrying a memory** (ADR-0002) in the browser: sending uses the
browser's share sheet (`navigator.share`, through `share_plus`);
receiving uses the manifest's share target, which posts the text to the
offline shell (a `POST` to `./?share-target`, so the words never sit in
an address or a server log); `sw.js` keeps it in the `dutiva-carry`
cache and opens the app at its plain address, `CarryInbox` takes it once
(the cache emptied as it is read), and the app shows it in full to keep
or let go. An address's `?text=` from an older manifest is still read
once and cleared. Seen in Chrome, before the move to `POST`: "Keep
this?" with the shared words, and the address cleared; the `POST` path
not yet seen in a browser.
The release core goes through `wasm-opt -O3` (Binaryen, when
installed): 5.2 MB, 1.9 MB gzipped.

**Speed (measured 2026-11-18, Chrome, this laptop under load,
localhost so download time is out):** the page preloads the core, the
compiled app and the renderer together, so the core's download no
longer waits for Dart to start; the core starts after the first frame,
so the opening screen paints at once. First frame 320–440 ms and the
vault ready 570–740 ms on a warm start (the offline shell), against
470–590 ms for the first frame before. On a real network the download
adds about 5 MB gzipped in all, once. The page notes both times
(`dutivaFirstFrameMs`, `dutivaVaultReadyMs`), sent nowhere. flutter_rust_bridge's web pool now starts with two workers instead of
one per CPU thread (`tool/frb_pool.dart` rewrites the generated handler
after codegen; the pool still adds workers when all are busy): measured
five loads each, the vault was ready at 403–445 ms against 484–1001 ms
with twelve. A first visit after a new build also compiles the core
once (about 600 ms more here); the browser keeps the compiled code after
that. Not done: the same pass on a device. Seen in Chrome: the
worker in control, the renderer from the app, and the app opened with
its server stopped. The install prompt itself wasn't seen: the embedded
browser used for checks doesn't offer one.

Serve `build/web` with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp` (ADR-0008, decision 6).
Outside the preview, the browser opens the real core with its vault
kept between visits (`web_core.dart` over `dutiva_web`'s
`openWebVault`, shared with Invest; `web/vault_store.js`): the
core's encrypted bytes in the site's private file system, saved when
they change and when the tab is hidden, and its key wrapped by a
non-extractable WebCrypto key in IndexedDB. One window at a time: the
window that opens the vault holds a Web Lock (`claim`) while it is open,
since a second tab would save its own copy over the first's or bring
back a vault the first signed out of; another window says the app is
open elsewhere and opens it itself once that window closes. The shared
store can also hand the vault to a newer window (`takeOverVault`, and
`openWebVault(takeOver:)`, which Invest uses for its sign-in links and
a "Use it here" button); Wellness doesn't offer it yet. Signing out
or erasing the account also clears Mira's greeting, the letter, an
unkept guide edit and a "Download my data" copy left in a device's
cache; in the browser that copy is handed over from memory (the share
sheet, or a download). Seen in Chrome: the vault
saved encrypted (no SQLite header), the same vault reopened after a
reload, and a sign-in request from a browser worker answered offline
by an unreachable test address.

**Live (2026-11-18; unified hosting since 2026-11-28):**
`wellness.dutiva.ca/app` serves this app from this repo's one Vercel
project, replacing the old member app; the landing pages, the privacy
policy and the staff console (`/community/review`) come from the
Wellness repo's site in the same deployment, and `/fr/app` and the
member community pages redirect here. How:

1. In this repo, run `tool/deploy_web.sh --build wellness --sites
   wellness --wellness-site <wellness repo> --prod` with the live
   project's public address in `WELLNESS_SUPABASE_URL` and its
   publishable key in `WELLNESS_SUPABASE_ANON_KEY`. The script rebuilds
   the browser core, refreshes the pinned device-model runtimes, builds
   and stamps the app, validates the hardened build marker and assets,
   assembles the product site, and deploys.
2. After a rollback, promote the known-good deployment by hand (`vercel
   promote <url>`).

`/app` has its own headers there (`deploy/hosted/wellness.json` in this
repo, applied on the Wellness host by `deploy/vercel.dart`):
cross-origin isolation, and a policy with scripts only from the site,
never inline, Wasm compiled and eval allowed (flutter_rust_bridge's
loader evaluates one line at start). The policy may frame
`https://models.dutiva.ca` for the shared model store (ADR-0030). The
first deploy forbade eval and failed to open;
it was rolled back within minutes. Seen live in Chrome: the app opens
(first frame 608 ms, vault ready 946 ms, cold), and a code request for
an uninvited address gets the server's invite-list answer. The live
site sets no push key, so reminders aren't offered (as on the old app).
Not tried live: signing in with an invited address. `mira-chat` already
exposes its `x-mira-member-id` header to browsers on both of its
streamed answers, so the core reads it in the browser as on a device.

**The memory vault is live** on the Wellness project since 2026-11-20
(its migration `20261120000000_portal_memory_items`, from the memory
spec's draft): `portal_memory_items` and its functions answer, and a
signed-in sync of memories has yet to be watched end to end. Mira's
`mira-chat` reads the vault's `portal_memory_context` (live
2026-11-20), so a memory kept in this app is in her context
([Roadmap](Roadmap.md)). A project without the vault
leaves memories queued and still lands its sync
([Sync](Sync-Wellness.md#memories)). The check-in's table, `portal_checkins`,
the field guide's tables and `mira-chat` are applied there and written
to the web's contract. A sync sends and pulls check-ins and the guide
before memories, so a memory failure does not hold them back.
