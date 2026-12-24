# Validation 0251 — Invest realized export: member-chosen year zone at export time

Date: 2026-12-24
Status: implemented; focused, mutation and widget evidence passed

## Scope and product decision

The founder's open product-policy question for the realized-gains export —
device zone, tax-residence zone, sale-location zone or member override — was
settled by the founder delegating the recommendation: **an explicit member
zone override at export time, defaulting to the device zone**. Rationale
recorded in the session: correct for the common case, honest for travelers
and foreign accounts, requires no stored member data (no privacy review),
and avoids error-prone exchange inference. The choice applies to one export
only and is never stored, so it never becomes member data the vault must
hold. Invest remains informational tooling, not tax advice; the UI copy says
plainly which zone chooses the year.

## Implemented correction

`realized_csv(now, zone)` across the full parity surface in one commit:
core (`trades.rs`), the Invest facade delegate, the Flutter bridge
(`api/invest.rs` plus regenerated `frb_generated_invest.dart` family), the
UniFFI adapter (`lib.rs` plus regenerated Kotlin, Kotlin-invest and Swift
bindings). An empty or whitespace-only zone falls back to the device zone;
an unknown IANA name fails closed as `InvalidMessage` before any server row
is read. The Invest trades UI gains a zone affordance under the export
button: a dialog explains the rule in both languages, offers the device
zone or a named zone, and an unrecognized zone surfaces the bilingual
`gainsZoneInvalid` copy instead of a generic error. Wiki `Core.md` updated
in the same commit per the docs-sync rule.

## Regression evidence

Strict Rust (feature `invest`):

1. `the_export_zone_override_chooses_the_calendar_year` — one sale at
   2027-01-01T04:00:00Z is in the 2026 export under `America/Toronto` but
   outside it under `Pacific/Kiritimati`, through the real online export
   path against the row-sync fake server.
2. `an_unknown_export_zone_fails_closed_before_rows_are_read` — a bad zone
   fails `InvalidMessage` and no server read happens.
3. `whitespace_only_export_zone_falls_back_to_the_device_zone` — blank input
   is the device default, never a silent wrong zone.
4. All 16 pre-existing export regressions still pass (token renewal,
   offline/failed renewal sharing no partial CSV, malformed-fill fail-closed,
   count matrix).

Widget evidence (`apps/invest`, French locale): the zone row shows the
device-zone label by default, the dialog explains the rule in French, a
named zone reaches the core verbatim (`America/Winnipeg`), returning to the
device zone restores the default, and an unrecognized zone surfaces the
French `gainsZoneInvalid` copy. 211/211 Invest widget tests pass; analyzer
clean.

## Mutation evidence

Two compile-valid mutations, each applied to the real source, verified
detected, then reverted byte-exact:

1. ignoring the member's override entirely (always the system zone) — both
   zone regressions failed;
2. accepting an unknown zone silently as UTC — the unknown-zone regression
   failed.

Restore verified green (16/16 export regressions). One rerun artifact was
observed (same-second mtime fingerprinting during the scripted revert) and
disproven by a clean full rerun.

## Boundaries

Synthetic fixtures only; no production data, migration, deployment or
merge. The binding regeneration host lacks ktlint/swift-format; generated
files were whitespace-normalized to match the repository's formatted
output, and the parity checks in the canonical gates are the control.
Canonical gates: `/home/ubuntu/export-zone-gates.log` SHA-256
`4de55e023f0973f329e22bbdd3b3251de8f23b40425b7a17346d99c6d65a037a` — rc0,
`== all gates passed`, including strict Rust with warnings denied, the
Kotlin and Swift binding checks, the regenerated-binding parity gates, all
Flutter app matrices and browser matrices, and the native Linux runtime
drill.

Controlled-pipeline and issue evidence: pipeline
[3245184775](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3245184775)
passed all executable jobs on commit
`fb95a3ba` (manual voice jobs not run; browser-vault-family jobs not in
this pipeline per their change-scoped rules); the ephemeral runner was
paused/inactive afterwards. Merge request: !190. Issue #4 cross-reference
note records the founder-settled decision.
