# Validation 0074: Library hosted activation UI

Date: 2026-12-18. This record covers Library's first compile-time-configured
hosted sign-in/device activation UI, its durable registration-state facade, the
account-wipe protection needed before exposing sign-in, and the copied-code
email template needed to make that UI real. It is local disposable-backend
evidence only; it is not production deployment, B2 behavior, physical-device
evidence or release evidence.

## Reproduced defects and root causes

1. **A configured hosted build had no sign-in entry point.** The focused
   pre-fix widget regression opened Settings with hosted configuration and
   found zero `hosted-sync` entries. The core/backend primitives existed, but
   the app still opened only the offline testing core and offered no way to
   activate them.

2. **The sign-in email did not contain the code the UI needed.** Before the
   template correction, a real `/auth/v1/otp` request to the disposable local
   stack produced Mailpit text with only a browser magic link and no six-digit
   code. The root cause was the absence of a committed Library Auth template:
   Supabase's default template is browser-link oriented, while Library needs
   one activation path that works in the browser and future native shells.
   This also matched ADR-0002's binding email one-time-code model better than
   relying on a link alone.

3. **A different Library account could erase the only copy.** The shared
   sign-in adoption path wiped the vault whenever the newly authenticated user
   id differed from the stored owner. That shape can be appropriate for
   server-restorable products, but Library can hold device-only items and
   unsynced chunks whose only copy is local. Exposing sign-in without changing
   that rule would make an account mistake destructive.

4. **Registration presence was not completion evidence.** The first client
   registration implementation durably reused the exact ciphertext, but had no
   separate durable marker for “the server answered this exact registration
   successfully”. Treating local ciphertext presence as sufficient would skip
   a first send that might never have reached the server; treating every call
   as uncertain forever caused another network registration after success
   (the regression initially observed three registration calls where two were
   the correct exact-retry evidence).

5. **Registration could certify ciphertext it had not authenticated.** The
   regression first failed in the pre-fix implementation: after the durable
   ciphertext byte was tampered with and the completion marker removed,
   `library_register_device` returned success and spent another network call
   instead of failing closed. The root cause was validation in the read API
   only; the send path reused the stored ciphertext without opening it. The
   send path now proves canonical base64, shelf-seal authentication, version,
   label shape and label equality before any network use.

6. **An interrupted hosted item could be trapped away from device storage.**
   The widget regression first failed when a `synced` item, interrupted hosted
   activation and a configured personal server coexisted: the screen offered
   only the legacy personal-server move, not Move to this device. The cause
   was branch ordering in the item screen. The synced/interrupted state now
   offers Move to this device directly (and the separate personal-server
   choice when configured), and the regression taps Move to this device and
   proves the place becomes `device`.

7. **Manual sync claimed completion while ciphertext was still waiting.** The
   widget regression first failed because a pending hosted upload still ended
   in “Encrypted sync is up to date.” The cause was the manual button treating
   a returned serialized pass as complete even when the core's stable
   `upload_incomplete` answer or remaining upload queue proved otherwise. The
   workspace now carries a `complete` bit derived after the serialized pass;
   the button instead says some encrypted files are still waiting.

## Correction

- `LibraryCore` construction now marks Library as a product whose local data
  must survive an account-change attempt. `different_account` is refused
  before any wipe; the existing signed-in owner remains unchanged. Other
  products keep the prior server-restorable wipe behavior.
- Device id, local label and exact registration ciphertext are written in one
  encrypted-vault transaction before first network use. A separate
  `library_hosted_device_registered` marker is written only after the server's
  successful answer. Registration reuse is therefore exact after a lost answer
  and free after completion. `library_device_registration` validates the id,
  canonical ciphertext, authenticated label, version and length before any UI
  relies on it.
- The public facade method `library_device_registration` is exposed through
  both Flutter bridge and UniFFI in the same commit, with generated Dart,
  Kotlin and Swift code regenerated.
- A build given `SUPABASE_URL` and `SUPABASE_ANON_KEY` opens `open_hosted`;
  an unconfigured build remains the offline testing build with its standing
  notice. Settings in a configured build opens the Dutiva sync screen.
- The screen states the privacy boundary before sign-in: encryption happens
  on the device, Dutiva cannot open files or reset the library key, and
  nothing uploads by itself. It collects email, the real copied six-digit
  code and this device's label; it shows pending registration honestly and
  can finish the exact durable registration after interruption; active state
  shows the signed-in email/device label and manual Sync now.
- Library's committed Auth template sends one bilingual copied-code message
  with no browser-only confirmation link, and the core's Library OTP request
  no longer names a browser redirect it does not use. `config.toml` declares
  that template so a future authorized hosted project can be configured from
  source control; the deployment runbook now includes reviewed
  `config diff`/`config push` steps and a real code/sign-in smoke requirement.
- When activation succeeds, mutations and app open coalesce serialized hosted
  object+metadata passes in the background. Manual sync distinguishes a clean
  pass from ciphertext still waiting instead of claiming completion either
  way. Item details can explicitly move an item to Dutiva sync, to the
  person's own server where configured, or back to this device. Moving back
  still downloads every missing piece before the place changes.
- The UI copy and refusal strings are bilingual `Msg` entries; the new screen
  is widget-tested at phone/laptop sizes in English/French and light/dark.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --features library`: passed 224/224 runnable
  tests (5 pre-existing optional-input tests ignored, not counted). Coverage
  includes different-account refusal without erasing item bytes, exact
  registration retry across drop/reopen, no post-completion duplicate network
  registration, label-conflict refusal, canonical ciphertext transport,
  authenticated registration-state opening and refusal to send tampered
  registration ciphertext.
- `cargo clippy -q -p dutiva-core --features library --all-targets -- -D warnings`: passed.
- `cargo clippy -p dutiva-core --target wasm32-unknown-unknown --features shelf -- -D warnings`: passed.
- `bash backends/library/supabase/tests/library_hosted_client_auth.sh`: passed
  1/1 ignored live test when explicitly run on the final no-redirect request
  shape. Through real disposable Supabase, the emitted bilingual email
  contained a six-digit code; the real core verified that code, completed
  exact device registration, exposed `registered == true`, read the device
  inventory and synced collection/item state across a second vault/device
  identity.
- `bash tool/backend_checks_local.sh library-supabase`: passed local Supabase
  reset/auth/device/recovery/upload/second-device/export/erasure/end-to-end
  evidence and `LIBRARY HOSTED OBJECT CLIENT PASSED`.
- `bash tool/backend_checks_local.sh library-sql`: passed schema/RLS/storage/
  sync/export-erasure/lifecycle/recovery/recompaction/rollback/quota/sync-race
  suites.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  69/69 tests.
- `bash tool/backend_checks_local.sh library-live`: passed live PostgreSQL,
  PostgREST, edge/object, sync, export-erasure and lifecycle evidence.
- `python3 tool/backend_edge_config_test.py`: passed 2/2, including the static
  contract that Library's Auth template is declared, carries `{{ .Token }}`,
  omits `{{ .ConfirmationURL }}` and contains both language sections.
- `/home/ubuntu/toolchain/supabase-cli/.../supabase config validate --workdir backends/library`:
  reported schema version 1, valid true, complete true, zero errors.
- `flutter analyze` in `apps/library`: passed.
- `flutter test` in `apps/library`: passed 88/88. Coverage includes the hosted
  Settings entry, the sign-in screen at phone/laptop sizes in English/French
  and light/dark, real activation ordering through the fake core, manual sync,
  interrupted exact registration recovery, moving an item to Dutiva sync and
  back, direct return to device while activation is interrupted, the plain
  different-account warning, bad-email/bad-code explanations, honest
  still-waiting manual sync, and all pre-existing shelf/hosted
  object/recompaction regressions.
- `dart run tool/fr_review.dart`: regenerated the French review list with the
  new self-authored strings.
- `dart run tool/check_docs.dart`: passed cleanly over 239 Markdown files, including this record.
- `git diff --check`: passed on the final diff. Generated Kotlin/Swift diffs
  were kept to the semantic API additions rather than rewriting unrelated
  generator whitespace.

No skipped test was counted as passed.

## Browser automation evidence

Independent browser automation revalidated the final tree in real headed Chromium
with a fresh disposable profile, a compile-time-configured Flutter web/WASM
build, disposable local Supabase/Mailpit and a disposable SigV4-validating flat
object store. No production resource or credential was used. The required
activation assertions passed:

- the hosted build did not show the device-only testing notice;
- Settings exposed Dutiva sync, and the initial copy stated device encryption,
  no Dutiva key reset and no automatic upload;
- the browser network capture saw exactly `POST /auth/v1/otp`, with no
  `redirect_to` query;
- the bilingual Mailpit email used the committed subject and carried the same
  real six-digit code in its English and French sections;
- entering that real code plus “Final Validation Browser” activated the device
  and showed the signed-in synthetic address, device label and active encrypted
  sync state;
- manual Sync now completed with exactly “Encrypted sync is up to date.”;
- a 111-byte synthetic text file imported, explicitly moved from “On this
  device only, encrypted” to “With Dutiva sync, encrypted” and back;
- the signed browser object PUT returned 200 and the ciphertext object existed
  in the disposable object store with 137 bytes;
- manual syncs after the move to Dutiva sync and after the move back each
  completed with exactly “Encrypted sync is up to date.”;
- the desktop browser layout check reported zero overflow violations, zero
  console errors, zero page errors and zero failed browser requests.

One setup iteration used a plaintext Docker-bridge object endpoint; the edge
function correctly rejected it because plaintext HTTP is loopback-only. The
passing drill kept the signed endpoint loopback-shaped and proxied it inside
the edge container. That is validation-environment setup, not a product
defect. Immediately after moving the item back, the uploaded ciphertext object
was still present; deletion is lifecycle/sweep-led and was not part of this
browser proof. Negative pending-sync messaging, interrupted own-server branching
and browser-level durable-registration interruption are covered by widget/core
regressions rather than this browser pass.

## Final gate evidence

`tool/gates.sh` completed on the final implementation tree before this
record-only completion edit, ending with `== all gates passed`. The run covered
Rust formatting, Clippy and tests; the per-product native/WASM feature matrix;
WASM preview Clippy; JPEG XL and local-voice Clippy/tests; Dart formatting and
Flutter analysis/tests across apps, packages and the site; real-Chrome browser
speech tests; documentation validation; acceptance-index contracts; backend,
migration, request-envelope and CI static contract tests; assistant and wording
checks; and every generated-surface check. The script reported its standing
`cargo deny` skip because `cargo-deny` is not installed on this machine; that is
not claimed as passed evidence. Live/disposable tests outside the gate script
are evidenced separately above.

## Boundaries and remaining release defects

- This is local validation only. There is no production project, production
  migration, deployed Auth template, deployed edge runtime, B2 bucket, Canada
  East object evidence or production smoke.
- Generated Kotlin/Swift binding source was regenerated for parity, but this
  machine still lacks the Java 25/Swift compile evidence described in the
  repository's binding checks; formatting tools were absent during generation.
  Those native compile lanes are not claimed as evidence here.
- Registration completion is evidence about this vault's exact registration,
  not proof that the device remains authorized after a future revocation.
  Device inventory/revocation/rename UX remains open.
- Safe sign-out is intentionally absent. Because a Library vault can contain
  the only copy, sign-out must be a separate flow that distinguishes synced,
  device-only and unsynced content instead of reusing the destructive shared
  wipe.
- The hosted recovery-envelope/second-device flow, Auth-user deletion,
  erasure-receipt retention/purge, browser quota/eviction proof, native deep
  links, physical-device matrix, accessibility/device drills and production
  deployment evidence remain open.
- New items still default to device storage, or the person's own server when
  that existing default is selected. Dutiva sync is explicit per item; no
  default-to-synced product decision is claimed.
