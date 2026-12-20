# Validation 0142: Invest export calendar zone and binding parity

Date: 2026-12-20

## Scope

Invest's annual realized-gains CSV chooses its calendar year through the
device's current IANA time-zone rules. `now` supplies the current instant; its
numeric RFC 3339 offset is not the calendar rule. This validation covers the
exact date-line/DST boundary evidence, truthful member/API wording, and the
binding-generation defects exposed while regenerating that API documentation.

It does not decide home-versus-travel tax-zone semantics. That is a legal,
tax and product decision outside this implementation's authority. The exact
unresolved decision is whether the export year must follow (a) the holder's
tax-residence/home zone, (b) the device zone at export time, or (c) the zone
where each sale occurred, and whether the member needs an explicit override.
Until that is decided, the screen discloses the device-zone dependency instead
of silently presenting the export as an unconditional tax-year boundary.

## Reproduced defects

Before the change, the member-facing export copy did not mention the device
time zone and no date-line regression existed:

```text
member-facing copy discloses device time zone: MISSING
date-line export regression exists: MISSING
```

The core, Flutter and UniFFI API documentation also described the year as
`now`'s offset-calendar year, while the implementation actually used the
device/system IANA zone. The numeric offset in the `_localNow()` argument was
therefore misleadingly documented as if it chose the year.

Regenerating Invest's product-only UniFFI surface exposed a second defect:
Wellness's `SpeechChunkListener` foreign callback was exported even when the
crate was built with only `invest,preview`. A controlled mutation that removed
the new feature gate reproduced that boundary failure; the generated Invest
binding contained 25 `SpeechChunkListener` occurrences, including the public
interface declaration. With the gate in place it contains none.

## Implemented corrections

- `member_zone::year_bounds` now has exact Kiritimati (UTC+14) and Pago Pago
  (UTC-11) annual-boundary regression evidence.
- Realized CSV tests cover the first and last nanosecond of 2026 on both
  sides of the date line, in addition to the existing southern-DST boundary.
- The bilingual export hint says the year follows the device's current time
  zone and tells the member to check it before relying on the export.
- Core, Flutter and UniFFI API documentation now states the actual device
  IANA-zone rule and the unavailable-zone failure. Flutter and UniFFI
  generated sources were regenerated in the same commit.
- `SpeechChunkListener` is behind the `wellness` feature, and
  `tool/check_product_features.sh` rejects that Wellness callback in Invest
  Wear's generated product-only surface.
- The wiki records the exact export-zone semantics and the product-only
  UniFFI regeneration command/library-ordering constraint.

## Regression evidence

Focused evidence passed:

```text
cargo test -p dutiva-core --features invest
206 passed; 0 failed; 1 ignored

(cd apps/invest && flutter test)
184 passed

(cd packages/dutiva_l10n && flutter test)
49 passed
```

The date-line regression is mutation-sensitive. Temporarily evaluating fill
instants in UTC instead of the supplied IANA zone made
`the_csv_year_boundary_follows_date_line_zones` fail with rc 101: rows around
the Kiritimati/Pago Pago boundary were included or excluded under the wrong
calendar rule. The source was restored before final validation.

The gains-copy widget regression passes in French and verifies the visible
`gainsHint` rather than only the constant.

## Binding evidence

Invest's committed product-only Kotlin binding was stale before this slice:
it did not include several passive exact-shape records already added to the
UniFFI source by earlier Sentinel/voice slices. Regeneration therefore adds
`SentinelManagedEnrollmentStatus`, `SentinelManagedExecutionStatus`,
`SentinelManagedInvitation`, `SentinelManagedPlan`,
`SentinelManagedPlanPage` and `VoicePermit` beside the records already
present. Those are passive generated data records, not callable Sentinel or
Wellness product objects; the product guard still rejects every other
product's core object. This regeneration corrects binding parity debt rather
than enabling a new runtime product surface.

The product-feature composition check passed after regeneration:

```text
bash tool/check_product_features.sh
rc=0
```

That check includes the new negative guard: Invest Wear's generated
product-only Kotlin binding must not contain `interface SpeechChunkListener`.
The generated Invest binding does, correctly, still contain `InvestCore` and
none of the other product core objects.

The all-products Kotlin binding was compiled and exercised against the real
locally built core after the checksum/documentation regeneration:

```text
JAVA_HOME=/home/ubuntu/toolchain/jdk25-download/jdk-25 \
DUTIVA_LIB_DIR=/home/ubuntu/repos/dutiva-platform/target/debug \
./gradlew :core-check:test
33 PASSED; 0 FAILED; BUILD SUCCESSFUL
```

Swift evidence is not claimed: no Swift executable exists on this Linux VM.

After the final source, generated-binding, documentation and validation-record
edits, the full platform gate completed:

```text
tool/gates.sh
rc=0
== all gates passed
```

The final documentation guard also passed independently after the validation
record's exact-decision wording was completed (`dart run tool/check_docs.dart`,
rc 0).

## Boundary

This validation does not decide the correct tax home/travel zone, add a
member setting, migrate member data, or give tax advice. It does not prove a
physical device's zone database, a browser's runtime `Intl` zone behavior, or
production export behavior. Native date-line evidence uses the host IANA
database through `jiff`; browser-runtime evidence remains a separate release
matrix requirement. No production migration, deployment, merge or release
authorization occurred.
