# Validation 0195: Wellness record conflict visibility evidence

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

This validation covers truthful member-facing visibility of a Wellness record
compare-write conflict. It proves that the real public core exposes the durable
refusal state for a visible conflicted record row, that both binding surfaces
carry it, and that the compiled thin client explains the state in English and
French without exposing the server's raw code. It is not a production
migration, a server schema change, a member-facing conflict-resolution design,
or authorization to merge, deploy or activate any cutoff.

## Reproduction

Before the correction, the pre-fix `HEAD` tree had no `sync_error` on the
public `RecordItem`, no record `sync_error` in the real-core pull probe, no
record synchronization line in either Your days or Your record, and no probe
mode with which to stage the visible unshare mutation used by the live drill.
The executable pre-fix inspection against those exact `HEAD` blobs reproduced
each absence:

`/home/ubuntu/record-visibility-prefix.log`
SHA-256: `5b859867399bdb88a993ef37c65bb7a12453b70c72275097d4e2affcf0fa1de3`

The underlying failure was already reproducible in live form through validation
0177/0194: a second device could hold a refused visible record mutation, but a
member looking at that same row had no truthful conflict explanation.

## Root cause

The encrypted local store already retained the durable refusal internally after
the conditional-write correction, and validation 0194 added device-local
resolution evidence. The public record row projection, however, selected only
`pending_sync` from that state and dropped the stored error column. Both binding mirrors
therefore had nothing truthful to carry, and the thin client had no exact state
to render. The only existing synchronization-line widget was private to journal
day cards and its conflict copy specifically said “this page”, making it
incorrect for a record item even if it had been reused unchanged.

## Correction

`RecordItem` now carries `sync_error` through the core type, the encrypted-store
projection, the Flutter bridge, UniFFI, and the generated Dart/Kotlin/Swift
clients. Its documentation states that the code is transport evidence and must
never be shown raw.

The real-core probe now emits the exact record `sync_error` and has a
`record-unshare` mode, allowing a visible same-row conflict without using a
hidden deletion as the conflicted mutation. The monolithic live harness stages
a visible record on two devices: gamma's share is admitted first, delta's stale
unshare is refused, and the public row read back on delta must be locally false,
pending, and exactly `sync_conflict`.

The journal synchronization-line rendering is now a shared thin-client widget
parameterized by product copy. Journal rows keep the existing “page” wording;
record rows use new record-specific bilingual wording that says Dutiva has a
newer version of the item and that the version here was not erased. Your days
and Your record both render the same state under stable keys. No resolution
action is shown or invented.

Strict clippy exposed one integration defect after the probe gained a mode:
`main` exceeded the repository's 100-line function limit. Record dispatch is
now a named helper rather than an allowed lint exception. Final strict clippy
evidence:

`/home/ubuntu/record-visibility-clippy.log`
SHA-256: `31817f60d28de651a015e3fe0962596c8b0d53101742c71770e37433a4ff1a7a`

While correcting the first French widget regression, implementation review
also exposed that reusing the journal copy would literally call a record item a
“page”. That incorrect reuse was corrected before validation; the final
evidence below uses the record-specific wording.
The Wellness catalogue count and generated French review files were corrected
in the same commit rather than bypassed. The first canonical-gates attempt then
exposed one static-contract integration defect: the pre-existing journal
contract still asserted the old private widget implementation instead of the
shared widget's behavior, and an earlier edit had also made its journal probe
assertion less specific. The contract was corrected to prove journal defaults,
exact journal probe output, and exact journal call-site wiring rather than
weakened; all 38 static contracts then passed.

## Regression evidence

Focused real-repository core regression:

`/home/ubuntu/record-visibility-core-test.log`
SHA-256: `41efda9f470f8407e07acd888d895cee39fbc40127d8743696925f1f61e9788d`

The refused-record test passes and now requires the exact public
`Some("sync_conflict")` state.

Static contract evidence:

`/home/ubuntu/record-visibility-static.log`
SHA-256: `b850084182ad5285416df7aa20fd398662bbaa52fc653f74f29db25a91483bef`

The focused static contract passes, requiring the core/store projection, exact
probe output, record-specific slices of both binding surfaces and generated
clients, record-specific UI wiring, widget regressions and live-harness
assertions.

Widget/catalogue evidence:

- Final focused English/French widget regressions passed:
  `/home/ubuntu/record-visibility-widget-final.log`, SHA-256
  `d3c9505288053274202b58f4fbbedb2f4644b289a6c07d70f65f3e093a162ad3`;
  canonical full gates also ran the complete Wellness suite.
- Wellness catalogue tests passed:
  `/home/ubuntu/record-visibility-l10n-test.log`, SHA-256
  `479ee4942319b0fa6a78bb6318befd382a845234f1127ecc38f0851056efee2f`.
- Flutter analysis passed with no issues:
  `/home/ubuntu/record-visibility-flutter-analyze.log`, SHA-256
  `82708474758aa8d48817223aceb73132c26415bffc2b3475c54b6baad17f95c2`.
- French review generation/check passed at 6,031 strings:
  `/home/ubuntu/record-visibility-fr-review.log`, SHA-256
  `dc8bb4e2bc43de56d95f78221275c01a4f303a363a4b9d69c4a51b5bd0450e5f`.

Mutation evidence:

`/home/ubuntu/record-visibility-mutations.log`
SHA-256: `1c43de8766a1c013ca1f22efd1d362be405e6c9725502d6c23454480bcff1154`

All three targeted mutations were detected and restored: dropping the store's
public `sync_error`, making conflict wording fall back to the generic refusal,
and omitting the exact record state from the live probe.

Live disposable PostgreSQL/PostgREST evidence:

`/home/ubuntu/record-visibility-live-postgrest.log`
SHA-256: `fca52cd1c5a5c50aaea85c23855bb96fc0221ca748b421eb3e0c6c48ca5965eb`

The monolithic real-core harness passed. Its record-visibility output proves:
`sync_error` was exactly `sync_conflict`, the local visible mutation remained
unshared, the server row remained shared, and exact state was `1|2` (one shared
authoritative row, two admitted receipts). The final harness output explicitly
includes exact public record conflict visibility.

Binding evidence:

- Flutter bridge regeneration: `/home/ubuntu/record-visibility-frb.log`,
  SHA-256 `ad70042468bbb5ec924548840c955a691fa4a143e34b5b57acf9f23ae9621cc6`.
- UniFFI regeneration: `/home/ubuntu/record-visibility-uniffi-regenerate.log`,
  SHA-256 `ed4b11c86a10a6fdf632448a4569241ddc8dccffccc8e7df8552d8b4b8ea7c27`.
- Kotlin/JVM: `/home/ubuntu/record-visibility-kotlin-test.log`, SHA-256
  `07d2e2b25deafd0604cdaa347bc06940bb014e68050800b836a113e668f5672a`; 33
  tests passed, zero failed.
- Swift: `/home/ubuntu/record-visibility-swift-test.log`, SHA-256
  `2ecf9872b5bba29a9486ed306d52de76edb717cd9d149ca8640125585ede2e7a`; 33 core
  tests and 6 design-token tests passed.

Documentation validation before adding this validation record passed clean
across 359 Markdown files:

`/home/ubuntu/record-visibility-docs.log`
SHA-256: `2c5f313da1f2c02f846547d701a45f6701bb3e1b6c6fa9d9862d5d26e7637427`

## Full gates

Canonical `tool/gates.sh` passed in the real repository:

`/home/ubuntu/gates-0195.log`
SHA-256: `c0a571cac3f5c05c7e6c2a671b20d3073b8946c50cc08d5c0b236d8ce543e6c5`

The log ends with `linux native runtime: passed` and `all gates passed`.

Documentation validation after adding this record passed clean:

`/home/ubuntu/docs-0195.log`
SHA-256: `7e8cd3fe9767272c70d8566b37301b5bfc4b09a127efcdc1ad4159a44f4d33a9`

## Boundaries

This is encrypted-vault, compiled thin-client widget and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
not production deployment evidence, not a production migration, and not
member-facing conflict-resolution UX. The exact member-facing Wellness
conflict-resolution design remains undecided and must not be inferred from the
visibility state or validation-0194 primitives. No merge or deployment is
authorized.
