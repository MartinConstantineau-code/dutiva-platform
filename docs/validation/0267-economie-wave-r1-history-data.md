# Validation 0267 — Économie Wave R1 history and data controls

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: passed
products: economie
-->

Date: 2026-12-30
Status: passed — local automated, compiled-browser and native-Linux evidence
only. This is not real-phone, public hosting, production deployment or complete
Wave R1 evidence.

## Scope

This validation covers Économie's Wave R1 history and local data controls:
stable keyset-paged Activity history, encrypted backup creation, restore
preview and merge-only restore, exact CSV export, generated-then-confirmed
artifact completion, local file history and permanent local erasure. It also
covers native vault-generation/key retirement used by Linux, Windows, macOS,
Android and iOS native shells. It does not cover Activity intelligence, Coach,
sensory capture, multi-device sync, legacy import or a public installable
deployment.

## Evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and all 30
tests in the Économie widget evidence file. Evidence log:
`/home/ubuntu/economie-data-gates-evidence.log`, SHA-256
`5bc138432a1f7f65b21417c10e050960756c49fa7f14990807ef88861247af49`.

`cargo test -q -p dutiva-core --features economie` passed 124/124 tests, and
`cargo clippy -p dutiva-core --features economie --all-targets -- -D warnings`
passed. No Rust source changed in this slice; these checks confirm the shared
core composition remained intact. The SQLCipher HMAC lines in the test log are
expected negative-path wrong-key/corruption drill output, not test failures.
Evidence log: `/home/ubuntu/economie-data-cargo-evidence.log`, SHA-256
`709805dc27a9e4fea3240e00d831331dd38a404fd6e60eeb3ee94fb2552be89c`.

The targeted `packages/dutiva_vault/test/native_key_test.dart` suite passed
8/8, including deleting existing vault-key material, tolerating prior erasure
and failing closed when the Linux Secret Service is unavailable. Evidence log:
`/home/ubuntu/economie-vault-native-tests-evidence.log`, SHA-256
`3f843529d0c95311b9a71fd6cfbc93d716376a82bd4e8a6ee7f3b009e286ccad`.

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` after the Économie web core
bridge build. The compiled shell contained non-empty `pkg/dutiva_bridge.js`
(40,299 bytes) and `pkg/dutiva_bridge_bg.wasm` (3,342,569 bytes) before the
browser drill ran.

A Chromium phone-sized browser drill over the real compiled WASM core opened
first-run setup, created an account with `CA$1,234.56`, added a `CA$12.34`
Browser groceries expense and verified it in Activity history. It created an
encrypted `economie-backup-2026-12-30.dutivabak` artifact (10,176 bytes),
created an exact `economie-transactions-2026-12-30.csv` artifact (500 bytes),
recorded both generated and member-confirmed completion receipts, erased local
data back into first setup, restored the backup into the fresh vault after a
passphrase preview showing 27 insertable rows, one identical row and zero
conflicts, and verified restored tracked cash of `CA$1,222.22`. Evidence log:
`/home/ubuntu/economie-data-controls-browser.log`, SHA-256
`5160c799cf8cd6b46943183d485b33bddd8bc84036efe78e31555583fea5deef`. Final
browser screenshot: `/home/ubuntu/economie-data-controls-browser.png`, SHA-256
`1b2a474c7ec7814ea89e53369e1dc2c2599ee2242b5b47809288b8c4ce241f20`.

A native Linux drill used the final release build in a disposable HOME and
empty disposable Secret Service. Guided setup created Main chequing with
`CA$1,234.56` and starter buckets. Confirming permanent erase recorded the
pending replacement generation before destructive retirement, retired the
original `economie.db*` generation, opened only `economie-1.db*`, left only
the generationed `dutiva.economie.db_key.v1.g1` key in secure storage, wrote
generation marker `1`, cleared the pending marker after successful completion,
returned visibly to first setup and survived an app close/relaunch without the
old account or cash amount returning. Evidence log:
`/home/ubuntu/economie-native-erase-evidence.log`, SHA-256
`6cd915b3e1708503949b8624e7f6c2156b438ec2879f13e2e000f9ad4f397288`. Native
post-reboot screenshot: `/home/ubuntu/economie-native-erase.png`, SHA-256
`2cb91fbdc9a19924daf7de8f891bf3910326659c531d79ddfeffd52adfae832a`.

The supporting static checks passed: Économie's product feature-composition
shard, cross-product isolation contracts, wording validation, documentation
validation, `cargo fmt --check` and `cargo deny --workspace check advisories
bans sources`. Combined evidence log:
`/home/ubuntu/economie-data-static-evidence.log`, SHA-256
`8fe6ed1a4a8dc5a16c98a56ece8959de639eb4786e98835a40435cc844a1a6a4`.

## Limits

The browser drill used a local HTTP server and fresh browser profile. To prove
bytes and completion-state behavior deterministically, it injected a capturing
`navigator.share` implementation before application scripts ran. That proves
the explicit outcome contract and artifact bytes through the real web facade;
it does not prove a real browser download shelf, operating-system share sheet,
mobile Safari/Chrome installation, offline restart, long-running browser
storage or multi-browser vault persistence.

Widget tests cover different-vault merge confirmation, restore disabled states,
stable history paging, artifact failure copy and native erase workspace
replacement. The compiled-browser restore drill covers fresh-vault restore;
it does not cover a cross-vault merge in a real browser. The native Linux drill
covers the happy-path native erase/key rotation flow in one disposable desktop
environment. It does not cover Android, iOS, Windows or macOS secure-storage
behavior, file-deletion denial, device loss during deletion, corrupted keyring
state or interruption recovery in the narrow interval between retirement steps.

The full `packages/dutiva_vault` test suite still has the pre-existing
unrelated `device_vault_test.dart` asset failure for
`packages/material_ui/shaders/ink_sparkle.frag`; the targeted native-key suite
covering this slice passed. This slice did not benchmark a maximum-size 16 MiB
backup or test legacy KindBudget imports because legacy import is deferred.
