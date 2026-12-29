# Build and toolchain

## Contents

- [Machines and what runs where](#machines-and-what-runs-where)
- [Independent product gates](#independent-product-gates)
- [Setting up a machine](#setting-up-a-machine)
- [Commands](#commands)
- [CI](#ci)
- [Android builds](#android-builds)
- [Running on an emulator](#running-on-an-emulator)
- [The Linux build](#the-linux-build)
- [Generated code](#generated-code)

Back to [Home](Home.md). Every tool and dependency uses its latest
stable release ([`AGENTS.md`](../../AGENTS.md), Versions). The pinned
versions are in [`README.md`](../../README.md), Toolchain; update that
table, not this page, when a version moves.

## Machines and what runs where

| Work | Where | Why |
|---|---|---|
| Rust tests, clippy, codegen | Linux (WSL Ubuntu or CI) | Windows is not a product target, and its host build links libtomcrypt's random source in the wrong order. |
| Flutter tests and analyze | Linux or Windows | Widget tests use the fake core, not the native library. |
| Android and Googlebook OS builds | Windows or Linux | SQLCipher compiles from C with the NDK alone. |
| Linux desktop build | WSL Ubuntu | Needs GTK and libsecret. |
| The core for the web (`wasm32-unknown-unknown`) | WSL Ubuntu | The check runs on stable; SQLCipher compiles from C with the system clang (ADR-0008). |
| Invest browser-vault regression | GitLab CI's pinned Playwright image, or Linux locally | Uses a virtual WebAuthn authenticator; the manual rollout matrix still needs real browsers and authenticators. |
| Acceptance-index and pure Dart static/generated-file checks | GitLab CI's untagged shared or project runner capacity, or Linux locally | They are seconds-long merge contracts and do not wait for the optional full-gates runner; Flutter-dependent generation checks remain in the full gates. |
| Browser voice/player regression | Linux with Chrome, through the full gates | Runs `packages/dutiva_voice/test/browser_speech_test.dart` in real Chrome; the normal VM package suite does not execute it. |
| Browser own-endpoint transport regression | GitLab CI's pinned Playwright image, or Linux with Playwright browsers locally | Runs the exact embedded worker against synthetic loopback fixtures in Chromium and WebKit, plus the Node lifecycle harness in its own shared-runner job. |
| Library browser runtime/accessibility matrix | Linux with the repository Flutter/Rust toolchain and Playwright browsers locally, or the optional local full-gates CI runner | `tool/library_browser_matrix.sh` rebuilds the current release-WASM web core/application and covers Chromium, Firefox and WebKit persistent profiles, cross-origin-isolation failure behavior, OPFS ciphertext, keyboard activation, localization, text-viewer semantics, Chromium keyboard/pointer-copy evidence, and encrypted backup publication/listing plus replacement-profile first-run restore/open validation through the browser fetch/CORS path against a TLS S3-shaped fixture. Full local gates run it; the optional `gates-browser-library` local-runner CI job executes the same gate when Library inputs change. |
| Cross-product browser-vault recovery matrix | Linux with the repository Flutter/Rust toolchain and Playwright browsers locally, or the optional local full-gates CI runner | `tool/cross_product_browser_recovery_matrix.sh` rebuilds every product's current release-WASM web core/application with synthetic unreachable-loopback server configuration, seeds an unreadable product vault, and proves confirmed recovery, erasure-failure recovery and missing-isolation fail-closed behavior in Chromium, Firefox and WebKit. Firefox runs in French; Chromium and WebKit run in English. Cancellation must preserve the unreadable bytes and wrapping key, while confirmation must replace both and return the product to its fresh sign-in or home screen with a ciphertext vault. A forced OPFS removal failure must show the localized failure explanation, preserve the unreadable bytes/key, and then recover on retry; a separate partial-erasure drill removes the vault file, forces key deletion to fail, and proves the retry completes without misleading success. It also reconstructs valid-ciphertext/missing-key, missing-vault/surviving-key and valid-ciphertext/malformed-key states in Wellness across real browser restarts, requiring exact preservation where ciphertext remains and no destructive action when only the vault file is absent. Wellness carries that generic drill because Library's effective store key is derived separately (`library-items`); Library's product-named key is legacy migration input. A non-isolated origin must show the bilingual unsupported-setup explanation and must never offer destructive vault recovery. The matrix also forces an initial OPFS write failure in every product, requires the persistent localized save warning and browser-accessible retry, proves exact ciphertext survival across tab close/reopen, and requires no redundant rewrite of unchanged durable bytes. Full local gates run it; the optional `gates-browser-recovery` local-runner CI matrix executes only the affected product shard when its inputs change. |
| Kotlin binding check | Any JDK machine | `:core-check` needs no Android SDK. |
| Swift binding check | Linux or macOS | Swift 6.4.2 on Linux. |
| iOS | macOS | Xcode 26.6 and CocoaPods 1.17.0; debug builds run here. A simulator runtime check needs the normal signed debug build: `--no-codesign` compiles, but its keychain use fails with `errSecMissingEntitlement`. The wasm gate needs Homebrew LLVM because Apple clang has no wasm target. |
| watchOS, visionOS | macOS (a hosted runner) | Not set up yet. |

## Independent product gates

Ordinary product work does not need the full platform sweep. Use
`tool/gates_app.sh <product>` for one app's product-only bridge composition
and Flutter member gate, `tool/gates_backend.sh <product>` for one backend,
and `tool/gates_member.sh <workspace-member>` for one app or package. Backend
`vitest` mode covers HR/Careers and Invest without coupling them together. Add
`--browser` to the app gate when compiled browser-shell behavior changed; it
builds only that product's browser shell. The cross-product recovery matrix
also accepts `--apps <product>` (or a comma list) for the same shard directly.

CI mirrors that shape: Flutter member jobs, backend SQL/Deno jobs and the
heavy browser-shell matrices are independent. Job and matrix `rules:changes`
inputs avoid starting irrelevant products; member and product-shell jobs
then use `tool/gate_scope.py` for reverse-dependency cases GitLab cannot
express. Product-local app/backend files run only their own jobs; shared
core, package, bridge, build and validation inputs conservatively run
dependents; unresolved revision input fails open. `tool/gates.sh` remains
the full release/shared-change sweep.

## Setting up a machine

- **Windows:** turn on Developer Mode (Settings, System, For
  developers). Flutter needs it to build any app with plugins. The
  Android SDK lives at `C:\Users\Marti\src\android-sdk` on the
  development laptop; Java is Corretto 25.
- **WSL / Linux:** `clang cmake ninja-build pkg-config libgtk-3-dev
  libsecret-1-dev`, Flutter, Rust and Chrome. The keyring needs a login
  collection (`gnome-keyring-daemon --login`, as a desktop session
  provides); without one the app waits at "Waiting for this device's key
  store".
- **Sentinel managed-enrollment lab proofs:** `python3 -m pip install --user
  cryptography==51.0.1`. Python's standard library has no Ed25519 signer; the
  disposable POSIX lab uses this maintained cryptographic primitive for its
  owner-only device-key proof. `tool/sentinel_validate.sh python` fails closed
  when the pinned dependency is absent or mismatched.
- **Browser regressions (ADR-0008 and ADR-0032):** `python3 -m pip install
  --user playwright==1.66.1`, plus Chrome for the manual rollout check;
  without Chrome the vault suite uses Playwright's Chromium. Run `python3
  apps/invest/test/browser_vault.py`, `python3
  apps/invest/test/browser_vault_matrix.py`, `python3
  tool/test_cross_product_browser_isolation.py`, `python3
  tool/test_own_transport_browser.py --browser chromium` and the same
  transport check with `--browser webkit` and `--browser firefox`. After
  `flutter build web --release --wasm --no-web-resources-cdn --base-href /app/`
  in `apps/library`, run `python3 apps/library/test/browser_app_matrix.py`.
  Playwright 1.66.1 is required because 1.65.x Firefox automation fires a
  spurious file-chooser cancel before change. CI uses the pinned image in the
  toolchain table.
- **JPEG XL for Library (ADR-0029, step 3):** the core's `shelf_jxl`
  feature (and the bindings' `shelf_jxl`, which turn it on) builds
  libjxl's encoder in `core/dutiva-jxl`. Run `tool/fetch_libjxl.sh` once
  (git: libjxl v0.13.0 pinned by commit, with highway, brotli and skcms,
  about 150 MB in the git-ignored `third_party/libjxl`; the Rust crates
  that wrap libjxl carry GPL-3.0 code, so the platform builds it itself),
  and have cmake and a C++ compiler. `dutiva-jxl` is outside the
  workspace's `default-members`: plain `cargo build`, `test` and
  `clippy` leave it out; `-p dutiva-jxl` or `--features shelf_jxl` build
  it (libjxl always optimized). The browser's build never takes it: it
  reads JPEG XL items with `jxl-oxide` and keeps JPEGs as they are.
- **Core product features (ADR-0031):** `dutiva-core`'s default is only
  `store,sync`. Each product has one umbrella feature (`invest`,
  `wellness`, `hr`, `careers`, `press`, `ops`, `sentinel`, `library`) that
  composes its granular features; `all-products` names them all. Every
  product now has an owned core facade and product objects in Flutter and
  UniFFI; their behavior is off the monolithic compatibility surfaces.
  `preview` is separate and composes with the product whose seeded book a
  debug or binding-check build opens. `tool/check_product_features.sh`
  proves each umbrella composes without another product, natively and for
  the browser target when wasm32 is installed. With no argument it runs
  the shared foundation/aggregate shard and every product; `shared`, one
  product, or a comma-separated list runs only those composition shards.
  The Flutter bridge has an empty default feature set: each app's web and
  native build names its own product feature, and `all-products` is only
  an explicit aggregate check surface.

- **The web (ADR-0008):** `rustup target add wasm32-unknown-unknown`.
  The core's check (`cargo clippy -p dutiva-core --target
  wasm32-unknown-unknown --features preview -- -D warnings`) needs
  nothing else. The web build of the core, `tool/build_web_core.sh
  <app> [--dev]`, also needs nightly with `rust-src` (`rustup toolchain
  install nightly --component rust-src --target wasm32-unknown-unknown`)
  and `wasm-bindgen-cli` at the version `Cargo.lock` pins (`cargo install
  wasm-bindgen-cli --version <pinned> --locked`; the script checks). It
  builds the bridge with shared memory for flutter_rust_bridge's worker
  pool: `+atomics`; the linker told outright (`--shared-memory`,
  `--import-memory`, the thread-local exports), since current Rust no
  longer turns shared memory on from `+atomics` alone; and the C side
  built `-ftls-model=local-exec` (the only TLS model the bare wasm
  target accepts). The release profile's symbol stripping is off for
  this intermediate so wasm-bindgen can read the features section; where
  Binaryen's `wasm-opt` is installed, it optimizes the output. It writes
  `apps/<app>/web/pkg/` (ignored by git), which `flutter build web`
  copies. Then `flutter build web --wasm --no-web-resources-cdn` (the
  renderer served from the app, never Google's CDN) and `dart run
  tool/web_shell.dart <app>`, which stamps the offline shell's version
  and precache list into `build/web/sw.js`, and the version into
  `build/web/index.html` (so each build changes the page). The shared
  `web/boot.js` also nudges Flutter's web engine to measure the restored
  viewport when a mobile browser brings the page back from another app,
  when focus leaves or enters a field, and through each same-document
  navigation: Android can otherwise keep the keyboard-height viewport it
  measured while the keyboard was closing, collapsing a page under its
  fixed bar or leaving its bottom navigation where the small viewport's
  bottom had been. Sign-in pages deliberately do not unfocus a field just
  because the page hides: Flutter's web engine treats that backgrounding
  blur as transient and keeps the editing connection open, which preserves
  the full page as its physical size. Forcing the blur makes the smaller
  keyboard viewport eligible to become the page size instead.
  Every app is a per-product bridge build ([ADR-0031](../archive/adr/0031-per-product-cores.md)):
  `tool/build_web_core.sh <app>` passes `--no-default-features --features
  <product>`. Each app imports only its generated product surface
  (`package:dutiva_bridge/<product>.dart`); product behavior and records do
  not compile in from another product. Invest and Wellness add `preview` in
  `--dev` builds only; release builds leave it out. Android reads the same
  flags through cargokit's Gradle plugin; iOS's pod build and Linux's CMake
  integration read the same per-app `cargokit.properties`.
  Every web surface is served from one Vercel project, `dutiva-website`
  ([ADR-0027](../archive/adr/0027-one-project-app-subdomains.md)): the site
  (`site/`) on dutiva.ca, HR's React build for the shell routes still
  interactive there (`/sign`, the demo, the job board's postings at
  `/careers/<…>`, `/workspace/auth/confirm`; contact, status, the
  jurisdiction tool and the job board's front page are the site's own
  since 2026-11-26), and each
  Flutter app on its own subdomain at `/app` (`hr.`, `careers.`,
  `press.`, `ops.`, `sentinel.dutiva.ca`, and `library.dutiva.ca`; `invest.` and `wellness.dutiva.ca` whole since
  2026-11-28: their app at `/app`, their React sites (`--sites
  wellness,invest`, from their repos) everywhere else, Invest's daily
  sweep as the project's cron). `tool/deploy_web.sh [--build
  hr,careers,…|all] [--prod]` builds what it is asked with base `/app/`
  (HR and Careers with `HR_SUPABASE_URL` and `HR_SUPABASE_ANON_KEY`;
  Press, Ops and Sentinel with their own `PRESS_`, `OPS_` or
  `SENTINEL_SUPABASE_URL` and `…_SUPABASE_ANON_KEY`, each project's
  public address and publishable key; Library with no backend but its
  core, a testing build that keeps files on the device), assembles everything in `build/deploy`
  (each app under a private prefix such as `/_hr/`) and deploys; without
  `--prod` it is a preview, and `--test-hosts` makes a preview's host
  rules answer an `x-dutiva-host` header. Before each Flutter build the
  script rebuilds that app's browser core itself, so a stale git-ignored
  `web/pkg` cannot be paired with a new application build. Wellness's
  ear, Mira's web runtime and June's engine, and Invest's Tally web
  runtime, are refreshed the same way from their pinned inputs. Each
  hardened build writes `apps/<app>/build/web-deploy.env` (ignored by
  git) with the checked-out revision and a hash of the required browser
  files; assembly refuses an app whose marker is absent, whose revision
  or files no longer match, or whose required runtime files are missing.
  Production also refuses a build made from a dirty worktree. Every
  source input is checked as one immutable committed revision: the
  platform repository, HR's React repository and each product site
  repository must be clean git worktrees, and the script records their
  exact full 40- or 64-character commit object IDs in
  `build/deploy/source-revisions.env`
  after assembly. React and product-site builds carry source markers in
  the ignored `build/deploy-inputs/` tree: assembly refuses a missing
  marker, a dirty-source production build, a revision mismatch, or files
  changed after the build. If an input moves or becomes dirty during the
  build, production stops rather than deploying unverifiable source.
  `--allow-incomplete-web` is a preview-only escape hatch and can never
  be used with `--prod`. `--vault-passkey-preview` is preview-only too:
  it builds Invest with ADR-0032's passkey-wrapped vault flag, requires
  Invest to be rebuilt in the same run, records that in the marker, and
  assembly refuses to reuse the build without the same flag.
  When Invest's site ships, assembly also reads its two
  `.well-known` verification files. Until the native release signing
  fingerprint and Apple Team ID exist, the paired `REPLACE_WITH_…`
  placeholders are an explicit deferred state: assembly warns and
  continues. Production still refuses a missing or malformed JSON file,
  a wrong app target, a partial migration (only one placeholder
  replaced), a placeholder left beside a real release identifier, a
  malformed Android SHA-256 signing fingerprint or a missing Apple Team
  ID. HTTP 200 is not evidence that sign-in handoff verification is
  ready.
  `deploy/vercel.dart` writes the
  routing and headers: the site's strict policy, the React CSP read from
  the HR repo's `vercel.json`, and for each app cross-origin isolation, a
  security policy that allows the Wasm build's code evaluation and the
  app's own Supabase host, a permissions policy that allows the core's
  synchronous requests and the lock's passkey, noindex and an uncached
  page. HR, Careers and Library
  may also read `blob:` addresses (a picked file is read through one);
  Library may play media and frame a PDF from them (ADR-0028). Every app
  page's policy names `frame-src https://models.dutiva.ca` for the shared
  model store (ADR-0030); the store's frame answers with same-site CORP
  and its own `require-corp` isolation. Deployment generation refuses an
  app or store policy that omits those embedding requirements, and the
  live smoke checks them.
  `deploy/middleware.js` proxies the invest and wellness hosts, sends
  www to the apex and hides the private prefixes; `deploy/sw.js`
  retires the old service workers at `/sw.js`, `/app/sw.js` and
  `/careers/portal/sw.js`.

  The GitLab `deploy-web-production` job runs the same script on the
  `dutiva-local` runner and is manual on `main`: merging prepares the
  cutover, while the operator chooses when production moves. GitLab's
  `production-web` resource group serializes manual runs so an older
  assembly cannot finish after a newer one. It is
  inert until protected CI/CD variables set `DUTIVA_WEB_DEPLOY=1`,
  `DUTIVA_DEPLOY_GIT_TOKEN` (read access to the HR, Wellness and Invest
  React repositories), `VERCEL_TOKEN`, and every product's public
  `SUPABASE_URL` / `SUPABASE_ANON_KEY` pair (`HR_`, `PRESS_`, `OPS_`,
  `SENTINEL_`, `WELLNESS_` and `INVEST_`; `INVEST_SITE_ANON_KEY` may
  override Invest's site form). The job clones those three sibling
  repositories shallowly, builds all eight browser apps and both React
  sites, assembles one revision-marked deployment and deploys it through
  `tool/vercel_deploy.py`: a standard-library-only implementation of
  Vercel's documented REST API that uploads every staged file under its
  SHA-1, creates the deployment from those exact file references, and waits
  for a terminal state. No unpinned Vercel CLI or interactive CLI login is
  deployment input. Do not connect the monorepo directly to Vercel:
  its default build would bypass this assembly, routing and provenance
  validation. A production deploy finishes with `tool/live_smoke.py`, the
  anonymous canonical-host smoke: exact HR/Careers CORS origins, every
  app's security/HSTS headers, the public legal page's tracker-free CSP,
  and Invest app-link metadata — real identifiers once they exist, or
  the explicitly deferred pre-release placeholder pair until then. The
  same script is the manual GitLab
  `live-production-smoke` job on `main`. It proves only anonymous browser
  behavior; authenticated journeys, push delivery, physical voice/model
  behavior and rollback rehearsal remain separate runtime evidence.
  Dependency and secret review are ordinary merge checks: `osv-scan`
  scans the committed Cargo, Pub, npm and Deno locks through OSV (known
  vulnerabilities fail; unmaintained-package advisories print as
  supply-chain warnings unless their exact package, version and advisory
  carry a dated, reasoned acceptance in
  `tool/osv-unmaintained-acceptances.json`), and GitLab's
  secret-detection template scans the patch.
  Web rollback uses Vercel's immutable deployment file sets:
  `VERCEL_TOKEN=... python3 tool/vercel_redeploy.py <known-good-dpl>
  --production` creates a production deployment with `deploymentId`
  redeploy semantics, so it restores those exact files without a rebuild
  or framework inference. Keep the current and previous production
  `dpl_` ids in the release note; database/schema rollback still needs
  its own rehearsed migration path and is not covered by the Vercel
  artifact.
  Backend production deployment is product-scoped and deliberately
  separate. `SUPABASE_ACCESS_TOKEN=... tool/backend_deploy.sh inventory
  all` reads remote functions and migration ledgers;
  `tool/backend_deploy.sh deploy-functions <product> [function ...]`
  redeploys only that product's functions through Supabase's server-side
  bundler, never with `--prune`. Schema pushes stay an explicit reviewed
  operation: inspect `npx supabase db push --remote <project-ref>
  --workdir backends/<product> --dry-run` first, then repeat without
  `--dry-run` only when the listed migrations are exactly the reviewed
  set. HR uses the non-mutating workdir from
  `tool/backend_hr_migration_workdir.sh` because production's ledger
  cannot represent the preserved duplicate-prefix archaeological files.
  Record the project, migration versions, function list, deployment time,
  rollback artifact and anonymous/authenticated smoke result in the
  release note. Database rollback is not the inverse of `db push`; capture
  a schema/data backup appropriate to the change and rehearse restoration
  before calling the rollback proven.
  The runtime scripts can also be run on their own when preparing a
  build by hand: `tool/fetch_web_ear.sh wellness` (the ear),
  `tool/fetch_web_gemma.sh wellness` or `invest` (Mira's or Tally's
  mind: the shared Gemma worker and LiteRT-LM for the web, bundled with
  esbuild, 118 MB with its four WebAssembly builds), and
  `tool/build_web_june.sh wellness` (June's engine,
  `bindings/june-web`, on Linux like the core). June's three own files
  still come separately from the approved offline recipe (`dart run
  tool/june_web.dart <a tool/pocket_voice --out dir>`); without them her
  card says she is not offered here, and the rest of the app works.
- **Android cross-builds:** `cargo-ndk` and the Rust targets
  `aarch64-linux-android`, `armv7-linux-androideabi` and
  `x86_64-linux-android`. For `local-voice` the x86_64 baseline is
  x86-64-v2: Pocket TTS's desktop builds want AVX2, which Android
  x86_64 does not guarantee.
- **The local voice** (`core/dutiva-speech`, Cargo feature
  `local-voice`): Kyutai's Pocket TTS runtime on CPU. Wear OS and any
  build without the feature never compile it — the engine, its
  dependencies and its assets stay out of the watch. The asset set
  (config, weights, tokenizer, voice state) is produced offline by
  `tool/pocket_voice` and checked by SHA-256 at load; iOS builds may
  use `accelerate` (unverified — report what works).
- **`local-voice` in a debug Wellness build** is already wired:
  `apps/wellness/cargokit.properties` sets
  `dutivaBridgeCargoFlags.debug=--no-default-features --features wellness,preview,local-voice,voice-tuning`;
  profile and release use `--no-default-features --features wellness`,
  and the Wear app stays without it. Measured 2026-11-21 on an arm64 release
  build with symbols kept (`CARGO_PROFILE_RELEASE_STRIP=none` and
  cargokit's own `-C strip=symbols` off): the pins put dot-product and
  FP16 instructions in `serde_json` and the core too, not only the
  engine, so release waits on the engine having its own library. Cargokit injects
  `CARGO_ENCODED_RUSTFLAGS`, which beats `.cargo/config.toml`, so the
  architecture pins live in `android_environment.dart` as per-target
  `CARGO_TARGET_*_RUSTFLAGS`, gated on the feature: a build carries
  arm64 `+dotprod,+fp16` (Pocket TTS's FP16 kernels) and the x86-64-v2
  baseline only when its cargo flags include `local-voice`. The pins
  must never reach Wear or Invest builds — Cortex-A53 chips lack
  dotprod/fp16 and would trap; `build_tool`'s
  `android_environment_test.dart` and `bin/print_android_env.dart`
  prove the scope. 16 KB page alignment
  (`-C link-arg=-Wl,-z,max-page-size=16384`) and
  `--hash-style=both` stay on every 64-bit Android target;
  `strip=symbols` is release-only, so debug backtraces keep names.
  No Android target section exists in `.cargo/config.toml`: cargo-ndk
  reads it (and sets no `CARGO_ENCODED_RUSTFLAGS` of its own), so
  flags there would reach the Wear build too.
  `dart run tool/check_voice_builds.dart` guards the whole rule: it
  fails when `local-voice` or `voice-tuning` appears in a release or
  Wear/Invest build setting, when a Cargo `default` feature list turns
  either on, or when `.cargo/config.toml` grows an Android target
  section. `cargo test -p dutiva_bridge --release -- --ignored` adds
  the symbol-level proof: a release `libdutiva_bridge.so` is built and
  scanned for ptts/xn symbols (run by hand — a full release build).
- **June's files in a release:** `dart run tool/june_packs.dart <a
  tool/pocket_voice --out dir>` copies them into the two Play asset
  packs after checking each SHA-256 against `approved.rs` (`--clear`
  empties them); `flutter build appbundle` then includes the packs.
  Packs reach a phone only from Play (or `bundletool install-apks
  --local-testing`); a plain APK carries none.
- **June's files on a debug device:**
  `dart run tool/install_june.dart <a tool/pocket_voice --out dir>`
  adb-pushes them and `run-as` copies them into the app's private
  `files/june-voice/` — never in the APK, never in git, still
  hash-checked against `approved.rs` on every load. The founder's
  listening board is in You → "June voice (debug)" (debug builds
  only): fixed sentences plus the ending knobs (`framesAfterEos`,
  sound level, fade, pad) applied live through `LocalVoice.tune`.
- **One-ABI local builds** (a smaller APK for an emulator):
  `./gradlew assembleDebug -PwellnessAbis=x86_64` filters the packed
  `lib/` — Flutter's own tooling ignores it for `flutter build apk`,
  so for a Flutter-built APK strip and re-sign a copy outside the
  repo (`.so` files and `resources.arsc` must stay stored
  uncompressed, aligned 4 / page-aligned 16).
- **Separate target directories.** When Windows and WSL share the
  checkout, give WSL its own `CARGO_TARGET_DIR` so the two hosts never
  write the same build files.

## Commands

```bash
# Core
cargo test -p dutiva-core --all-features
cargo clippy --workspace --all-features --all-targets -- -D warnings
cargo fmt --all -- --check

# Dart workspace
flutter pub get
flutter analyze apps packages/dutiva_design packages/dutiva_l10n packages/dutiva_bridge packages/dutiva_carry packages/dutiva_voice packages/dutiva_mira
cd apps/invest && flutter test
cd apps/wellness && flutter test
cd packages/dutiva_design && flutter test
cd packages/dutiva_voice && flutter test
cd packages/dutiva_mira && flutter test
cd packages/dutiva_l10n && flutter test
cd packages/dutiva_carry && flutter test
dart run tool/check_docs.dart
dart run tool/gen_tokens.dart --check
dart run tool/gen_mira.dart --check
dart run tool/gen_strings.dart --check
dart run tool/gen_pronunciation.dart --check
dart run tool/fr_review.dart --check

# The Flutter app
cd apps/invest && flutter run --dart-define=DUTIVA_PREVIEW=true             # no server needed
cd apps/invest && flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
cd apps/invest && flutter build apk --release --target-platform android-arm64,android-x64
cd apps/invest && flutter build linux --release
```

The binding and Wear commands are in [Bindings](Bindings.md) and
[Wear OS](Wear-OS.md).

## CI

`.gitlab-ci.yml` separates untagged light merge contracts from the optional
`dutiva-local` full-gates shell runner. Untagged jobs can use GitLab shared
runner capacity or a project-owned Docker executor. Shared quota exhaustion is
therefore an infrastructure failure, not a passing-product result: when it
happens, restore controlled runner capacity and rerun the exact pipeline
before treating CI as evidence. A temporary project runner used for validation
must be non-production, locked to this project, explicit about untagged jobs,
and paused or deleted after its controlled evidence run; it is not the durable
`dutiva-local` full-gates runner.

The pipeline runs `voice-builds` (`check_voice_builds`) and `build-tool`
(`dart pub get`, `dart analyze`, `dart test` on `dart:stable` — the standalone
SDK; `ANDROID_SDK_ROOT` gets an `ndk/` stub since `envFor` only reads the
version dir's name) on the default `test` stage, and keeps the heavy
local-voice matrix —
clippy and tests for `dutiva-speech`, `dutiva-uniffi` and
`dutiva_bridge` in their Wellness composition with `local-voice` and with
`voice-tuning` — manual in the `voice` stage, with `allow_failure` on both:
a manual job that nobody starts must not hold the pipeline open.

`dutiva_voice`'s Kotlin side has a JVM unit suite (`JUnit 5` in the
plugin's `android/src/test`, run through the app as
`:dutiva_voice:testDebugUnitTest`): the audio-focus ledger and the
CPU-feature parse are pure Kotlin for exactly this — what only a
device can show (the real focus grant, the real `/proc/cpuinfo`) is
what the tests leave to it.

## Android builds

- **ABIs.** The Android build is also the Googlebook OS and Chromebook
  build, so it ships arm64-v8a **and** x86_64 (Intel laptops). It never
  requires a touchscreen and runs in resizable windows.
- **First builds are slow.** Cargokit builds the Rust core per ABI
  during Gradle; the first build of each compiles SQLCipher from C,
  about 4 minutes on a quiet machine. Later builds reuse it: a release
  APK rebuild after a Dart-only change took about 2 minutes.
- **Size.** The x86_64 release APK of Invest is 24.8 MB.
- **Ids.** Application id `ca.dutiva.invest`. The Kotlin namespace is
  `ca.dutiva.dutiva_invest`, so the launch activity is
  `ca.dutiva.invest/ca.dutiva.dutiva_invest.MainActivity`.

## Running on an emulator

The SDK has two AVDs on the development laptop: `dutiva_phone` (Android
17, API 37.2, 16 KB memory pages) and `dutiva_watch` (Wear OS 7). Both
run on the Windows Hypervisor Platform.

```bash
emulator -avd dutiva_phone -no-snapshot -no-boot-anim -gpu swiftshader_indirect
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -n ca.dutiva.invest/ca.dutiva.dutiva_invest.MainActivity
adb emu screenrecord screenshot <directory>
```

What this emulator image needs, none of it caused by the app:

- **Software rendering** (`-gpu swiftshader_indirect`). Without it the
  system server crashed after a long session.
- **Three-button navigation.** With gesture navigation, SurfaceFlinger's
  region sampling crashes every few seconds and takes the package
  service with it. Switch once per boot:
  `adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton`.
- **Host-side screenshots.** `screencap` inside the guest fails on the
  same graphics path, so use `adb emu screenrecord screenshot`.
- **A quiet UWB service.** Its HAL crash-loops every 5 seconds; with
  `adb root`, `adb shell setprop ctl.stop vendor.uwb_hal` stops it.
- **Memory.** Each emulator takes 2 to 3 GB. On a 16 GB laptop, run one
  at a time and stop idle build daemons (`gradlew --stop`, `wsl
  --shutdown`) first. The watch emulator did not boot with under 1 GB
  free.

## The Linux build

`flutter build linux --release` from WSL. The app keeps its database at
`~/.local/share/ca.dutiva.dutiva_invest/invest.db` and its key in the
login keyring through libsecret.

## Generated code

Never edit generated files by hand. Regenerate them, in the same commit
as the change that needs it:

| Generated | From | Command |
|---|---|---|
| `packages/dutiva_bridge/lib/src/rust/`, `rust/src/frb_generated.rs` | `packages/dutiva_bridge/rust/src/api/core.rs` and `api/wellness_voice.rs` | `flutter_rust_bridge_codegen generate`, then `cargo fmt --all` and `dart format lib` in `packages/dutiva_bridge` (the generator writes Dart at width 80; the repo's is 100) |
| `packages/dutiva_bridge/lib/src/rust_library/`, `rust/src/frb_generated_library.rs` | `packages/dutiva_bridge/rust/src/api/library.rs` | `tool/gen_library_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_careers/`, `rust/src/frb_generated_careers.rs` | `packages/dutiva_bridge/rust/src/api/careers.rs` | `tool/gen_careers_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_press/`, `rust/src/frb_generated_press.rs` | `packages/dutiva_bridge/rust/src/api/press.rs` | `tool/gen_press_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_sentinel/`, `rust/src/frb_generated_sentinel.rs` | `packages/dutiva_bridge/rust/src/api/sentinel.rs` | `tool/gen_sentinel_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_ops/`, `rust/src/frb_generated_ops.rs` | `packages/dutiva_bridge/rust/src/api/ops.rs` | `tool/gen_ops_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_invest/`, `rust/src/frb_generated_invest.rs` | `packages/dutiva_bridge/rust/src/api/invest.rs` | `tool/gen_invest_bridge.sh` |
| `packages/dutiva_bridge/lib/src/rust_wellness/`, `rust/src/frb_generated_wellness.rs` | `packages/dutiva_bridge/rust/src/api/wellness.rs` | `tool/gen_wellness_bridge.sh` |
| `bindings/uniffi/kotlin/`, `bindings/uniffi/swift/` | `bindings/uniffi/src` | the `dutiva-uniffi-bindgen` commands in [Bindings](Bindings.md) |
| `packages/dutiva_design/lib/src/tokens.g.dart`, `lib/src/wellness_tokens.g.dart`, `lib/src/mira_tokens.g.dart`, `packages/dutiva_design/native/kotlin/`, `native/wellness/kotlin/`, `native/swift/`, `native/wellness/swift/` | `packages/dutiva_design/tokens/invest.json`, `wellness.json`, `mira.json` | `dart run tool/gen_tokens.dart` ([Design system](Design-System.md)) |
| `packages/dutiva_mira/lib/src/art.g.dart`, `packages/dutiva_mira/art/room.svg`, `art/figure.svg` | `tool/mira/*.dart` (the port of the prototype's generators) and `packages/dutiva_design/tokens/mira.json` | `dart run tool/gen_mira.dart` (`--check` verifies) |
| `core/dutiva-core/export/pronunciation.json` (read by Wellness's `portal-voice`) | `core/dutiva-core/src/data/pronunciation.json` | `dart run tool/gen_pronunciation.dart` (`--check` verifies; [Mira's voice](Voice.md#how-she-says-words)) |
| `packages/dutiva_l10n/native/android/invest/`, `native/apple/invest/Localizable.xcstrings` | `packages/dutiva_l10n/lib` (the entries named in `tool/gen_strings.dart`) | `dart run tool/gen_strings.dart` ([Internationalization](Internationalization.md#native-clients)) |

The manual production deployment also requires `DUTIVA_LOCAL_RUNNER=1`
so the Rust and Dart gates run before deployment. Set protected
`DUTIVA_DEPLOY_HR_SHA`, `DUTIVA_DEPLOY_WELLNESS_SHA` and
`DUTIVA_DEPLOY_INVEST_SHA` to reviewed full commit object IDs for the
release; the current sibling repositories use Git's SHA-256 object format,
so those pins are 64 lowercase hex characters, while a SHA-1 input remains
40. `tool/checkout_pinned_source.sh` initializes the matching object format,
fetches exactly that commit, and refuses a missing, malformed, mismatched or
reused input. No moving sibling branch is used. Confirm the runner and
merge-success project setting separately.
