# Validation 0160: Invest browser-preview gate wiring and export date-line proof

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and validation gaps

This validation covers two related Invest browser-evidence gaps:

1. validation 0153's automated copyable-text browser harness was still
   manual-only because it required non-checked-in web build artifacts; and
2. Invest's realized-gains export had exact Rust calendar-rule tests but no
   automated browser-runtime proof that the WASM core really receives and uses
   the browser's IANA zone through `Intl` at a date-line boundary.

The second gap matters because the numeric offset in the `now` argument must
not choose the export year. A fixed offset cannot represent a calendar rule,
and a browser integration regression could use the wrong zone even while the
pure Rust calendar tests pass.

## Reproduction and root cause

The new static wiring regression first failed because
`tool/invest_browser_preview_matrix.sh` did not exist and `tool/gates.sh` did
not run it. The same contract now has direct mutation evidence: removing the
`run bash tool/invest_browser_preview_matrix.sh` gate line makes
`test_local_full_gates_execute_invest_browser_preview_matrix` fail with
`AssertionError: 'run bash tool/invest_browser_preview_matrix.sh' not found`
(`/home/ubuntu/invest-browser-gate-mutation-0160.log`).

The browser date-line regression was then added before the preview fixture
correction. In the original preview book, the only executed VTI fill was a
buy, so it could never produce a realized-sale row. In Chromium, Firefox and
WebKit the new Kiritimati case captured no share at all:

```text
AssertionError: 0 != 1
```

(`/home/ubuntu/export-zone-prefix-0160.log`). This was a validation-fixture
gap, not evidence that the export rule itself was wrong.

The fixture correction exposed a harness defect in the first version of the
browser test: monkey-patching JavaScript `Date` prototype getters did not
control the compiled Dart clock consistently in Chromium. Firefox and WebKit
passed, while Chromium still behaved according to the unfixed clock. The
correction is explicit and product-shaped rather than more JavaScript patching:
`DUTIVA_PREVIEW_NOW` is a preview-only compile-time clock input, read only in
the `_preview` boot branch and passed through the existing injectable `Book`
clock. Normal preview demos and production-shaped builds leave it empty and
read the device clock.

## Implemented corrections and regression coverage

The seeded preview now has one deterministic executed sale:

- symbol VTI, quantity `2`, price `255.10`, basis `240.00`;
- filled at `2026-12-31T10:30:00Z`, which is the first half-hour of 2027 in
  Pacific/Kiritimati (UTC+14) and still 2026 in Pacific/Pago_Pago (UTC-11).

`tool/invest_browser_preview_matrix.sh` now performs the complete evidence
build from current source:

1. `tool/build_web_core.sh invest --dev`;
2. a debug WASM application build with `DUTIVA_PREVIEW=true` and the explicit
   fixed preview clock `2027-01-15T12:00:00`; then
3. `apps/invest/test/browser_copyable_text.py` in Chromium, Firefox and
   WebKit.

The browser matrix retains validation 0153's copyable-text evidence and adds a
real date-line export drill in every engine. The harness captures the exact
text handed to `navigator.share`; it does not mock the core or the export.
With the fixed clock in January 2027:

- Pacific/Kiritimati must share exactly one CSV whose complete contents are:

```text
order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at\r\n
preview-o3,2,255.10,240.00,30.20,2026-12-31T10:30:00Z\r\n
```

- Pacific/Pago_Pago must instead show exactly `No sales recorded this year.`
  and must not call the share API.

`tool/gates.sh` runs the matrix in the non-quick browser section, and
`AGENTS.md` lists it in the same before-committing contract.
`tool/ci_static_contracts_test.py` requires the gate invocation, the script's
debug preview defines and the harness command.

## Evidence

The corrected matrix passed all browser engines and both covered behaviors
(`/home/ubuntu/invest-browser-preview-fixed-0160.log`):

```text
Ran 2 tests in 67.421s
OK
```

The two tests are the cross-browser copyable-text matrix and the export
date-line matrix. Each export subtest ran in Chromium, Firefox and WebKit in
both Pacific/Kiritimati and Pacific/Pago_Pago.

Runtime mutation evidence: moving the deterministic fill one hour earlier, to
`2026-12-31T09:30:00Z`, makes the sale 2026 in both zones. Rebuilding and
rerunning the matrix then failed in the Kiritimati case in all three browser
engines with `AssertionError: 0 != 1`
(`/home/ubuntu/export-zone-mutation-0160.log`). The source file was restored
byte-identically after the drill.

Wiring mutation evidence is the gate-line removal quoted above. The restored
wiring contract passed 16/16
(`/home/ubuntu/invest-browser-gate-fixed-0160.log`).

The matrix also keeps validation 0153's stale-artifact protection: the web-core
artifact must match the artifact copied into the application build and must not
predate current core/bridge Rust source. The shell script deliberately rebuilds
both artifacts on every gate run, so a green browser result belongs to the
current tree rather than to a stale manually built artifact.

## Boundaries

This is automated browser-engine evidence over the synthetic offline preview
book in a debug WASM build. It is not release-WASM evidence, signed-in
synchronization evidence, physical-browser evidence, physical
assistive-technology evidence, installed-PWA evidence or production deployment
evidence. `navigator.share` is captured in the browser harness so the exact CSV
payload can be asserted; no operating-system share sheet or accountant
consumption is claimed. The fixed preview clock is an explicit evidence-build
input, not a production time source.

The pure Rust date-line and daylight-saving tests remain the exhaustive
calendar-rule evidence. This validation proves the browser integration path at
one exact date-line boundary in three engines; it does not exhaust every zone
or DST transition in a browser.

## Final tree checks

Canonical full gates completed with `rc=0` on the source tree whose only later
edit was this final evidence paragraph (`/home/ubuntu/gates-0160.log`). The
same run included both required browser matrices: the production-shaped Library
matrix passed `4/4` tests in 108.089 seconds, and this Invest preview matrix
passed `2/2` tests in 67.064 seconds. The gates therefore ended in
`== all gates passed`; this paragraph records the outcome rather than adding a
new product claim.
