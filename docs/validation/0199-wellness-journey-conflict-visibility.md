# Validation 0199: Wellness journey-consent conflict visibility evidence

Date: 2026-12-23
Status: implementation evidence and canonical full gates passed; controlled CI pending

## Scope

This validation covers conflict visibility for Wellness journey-consent
switches. It proves that the real public core exposes the durable transport
state for a conflicted part, that an independently admitted part is not
misreported as conflicted, and that the member-facing card states the conflict
in English and French without erasing or silently replacing the local choice.

This is not member-facing conflict-resolution UX, a production migration, a
server schema change, or authorization to merge, deploy, activate hosted AI or
change privacy policy.

## Reproduction

Validation 0198 made journey-consent conflicts resolvable through core
primitives, but the pre-fix tree had no public way to read a part's refusal
state, no generated binding surface for that state, no member-facing journey
conflict copy and no live visibility proof:

`/home/ubuntu/journey-visibility-prefix.log`
SHA-256: `e0b72e2711ed594ae42f1943b4d8b77544640002adf18131197bedc00a52ec84`

## Root cause

The encrypted vault already preserved `sync_conflict` on the conflicted
journey row after validation 0182/0198. That state remained internal to the
synchronization engine: neither the product facade nor the Flutter/UniFFI
binding surfaces exposed it. The journey card therefore rendered the switch as
an ordinary local choice even when the server had refused that choice as a
conflict.

## Correction

The core now exposes `journey_sync_error(part)` as transport state, never as
member-facing copy, through the Wellness facade and both binding surfaces. The
vault reload reads the state for the four independent journey parts. The card
uses the shared synchronization-state line with journey-specific bilingual
copy: a conflict is stated without a resolution action because that product
decision remains undecided.

Generated Flutter, Kotlin and Swift bindings are regenerated in the same
commit, preserving the binding-parity rule.

## Regression evidence

Implementation patch (excluding this validation record):
`/home/ubuntu/journey-visibility-0199.patch`
SHA-256: `9c8c52a7d1cc6ea70f9d241f882675df5ee9432488721ee7a0dc6300d8ce6ff7`

Focused core and static-contract evidence passed before mutation testing:
`/home/ubuntu/journey-visibility-focused.log`
SHA-256: `4ba6664320b8a51bb1e722a258469ba6189629967f9e9477c91c9fd3a0c58901`

The post-mutation restored tree passed the exact focused core regression,
strict formatting and strict clippy:
`/home/ubuntu/journey-visibility-rust-final.log`
SHA-256: `a7a5cab770d91591e7caa15ce975dfe79bbbc4c1e358689e367539465bd2e028`

The final widget suite passed 7/7, including the English and French conflict
regressions. Both widget tests first set the local switch off, inject
`sync_conflict`, prove the journey-specific conflict line is present and prove
the switch still reads off:
`/home/ubuntu/journey-visibility-widget-final.log`
SHA-256: `39295cf861963aa11927094da57fb58fb510d9a406639b99f6dc03c1eb18287f`

Flutter analysis passed without issues:
`/home/ubuntu/journey-visibility-flutter-analyze.log`
SHA-256: `a9ae4448ef10be63232d7125e9b4475a7d5d02923c88fdceb3b429ec53cbc58b`

Live disposable PostgreSQL/PostgREST integration passed against the real
public core. The exact visibility proof is:

`wellness core journey consent conflict-visibility probe: {"independent_journal_clean": true, "part": "mood_chart", "sync_error": "sync_conflict"} state=1|0|4|1`

The same live harness retained the prior resolution proof:

`wellness core journey consent conflict-resolution probe: {"keep_local_allowed": false, "keep_local_part": "milestones", "use_server_allowed": true, "use_server_part": "mood_chart", "use_server_without_network_mutation": true} state=1|4|0|5`

`/home/ubuntu/journey-visibility-live-postgrest.log`
SHA-256: `dbadab6f5db1dabb5e6472bfffd582b2295058bc7bcbdee40d40a038535e3b1e`

Targeted mutation testing detected 4/4 mutations: hiding the stored conflict,
accepting an unknown journey part, hiding the card's conflict state and
weakening the French copy to the English copy:
`/home/ubuntu/journey-visibility-mutations.log`
SHA-256: `82ecde525725a6e3e6347ceddfef1e22cf950ce9973c2abd1b552fe35af5f22a`

The full static-contract suite passed 42/42, including the end-to-end journey
visibility wiring contract:
`/home/ubuntu/journey-visibility-static-all.log`
SHA-256: `222a5b8ad31fc2c3d9017dca9154fd69eee208193b20b5ac150b04a501959d7a`

Flutter Rust bridge generation completed successfully:
`/home/ubuntu/journey-visibility-frb.log`
SHA-256: `f3677eca88a5c825f1e880175e7f585df537a86784025c04ec052facf0f7ebbb`

UniFFI generation completed successfully; its only warnings were the absent
optional `ktlint` and `swift-format` executables:
`/home/ubuntu/journey-visibility-uniffi.log`
SHA-256: `f0f07e567fcde6a01475b7954172c775a5439fe34a92147d42907e2fc32496d9`

The Kotlin/JVM binding suite passed 33/33 after adding a direct
`journeySyncError("mood_chart")` runtime assertion:
`/home/ubuntu/journey-visibility-kotlin.log`
SHA-256: `a64f39f9180b4867c24bbd53c6bee6f05ea0e6d6afa8354d76cbbf01d22521b9`

The Swift binding evidence passed the 33-test core suite, including a direct
`journeySyncError(part: "mood_chart")` runtime assertion, plus six generated
token tests. The log also contains expected SQLCipher diagnostics from the
suites' deliberate wrong-key checks; no test failed:
`/home/ubuntu/journey-visibility-swift.log`
SHA-256: `9815175ad5db5bac3aade31430286642affc3df171b5d6cd9a9a0eaae6f9fc37`

## Full gates

The first canonical `tool/gates.sh` attempt stopped at the required French
review freshness check because the three new bilingual strings had not yet
been added to `docs/review/french.md` and `docs/review/french.csv`. That was
an integration omission in this validation patch, not a product assertion
failure. The reviewed generated metadata is now regenerated rather than the
gate being weakened:
`/home/ubuntu/gates-0199-fr-review-failure.log`
SHA-256: `0238f26c87dcf9e238657f8d2ba1ff42ce0b12f8cfd767475b9be95f6eb48f57`

French-review generation evidence:
`/home/ubuntu/journey-visibility-fr-review-generate.log`
SHA-256: `dc33f0a1b0336d2749090c28775d35091105f33fb4565e67bdcd8aae593a85cf`

The second canonical `tool/gates.sh` attempt stopped in the Wellness
catalogue test because the exact ported-entry count still expected 50 rows in
`wellness/record.dart`. The corrected file now carries 53 entries: the three
journey synchronization strings live in the same generated catalogue file as
the record strings. The test expectation was corrected to count the real
catalogue, not weakened, and the focused catalogue regression passes:
`/home/ubuntu/gates-0199-catalogue-count-failure.log`
SHA-256: `19ccaebfd91f37990e87f03c35156e61f41233f2d9e9b746c05e9e3dcb94ebea`
`/home/ubuntu/journey-visibility-catalogue-focused.log`
SHA-256: `2b2ae0349d09d95d2b7edd8c33653f8617552d5265bb123c0e148a2414806e71`

Canonical `tool/gates.sh` passed end to end on the corrected tree, including
the required native Linux runtime drill. The log ends with
`linux native runtime: passed`, `== all gates passed` and `rc:0`:
`/home/ubuntu/gates-0199-final.log`
SHA-256: `48b2dc1786dc76c890cd2dbf4cac06fe271ead16dfa7fa66d5cb73935ba5d0d4`

The gates run exposed the repository's recurring generated-file executable-bit
noise in `packages/dutiva_bridge/cargokit/run_build_tool.sh`; only the mode
noise was restored before commit. No generated content was weakened or
excluded.

Final documentation validation is clean across 364 Markdown files:
`/home/ubuntu/docs-0199.log`
SHA-256: `cccd3e16e0c66ca42592bec5debf37a71407b3fe29c99e32fe16e9e17522aee6`

## Boundaries

This is device-local encrypted-vault, widget and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
production deployment evidence, a production migration, or member-facing
resolution UX. The exact Wellness conflict-resolution design remains undecided
and must not be inferred from this visibility. No merge or deployment is
authorized.
