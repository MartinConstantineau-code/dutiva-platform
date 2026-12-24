# Validation 0091: Invest realized-export malformed rows

Date: 2026-12-19
Status: local implementation validation; no production data, deployment or merge

## Reproduction

Three holder-visible malformed-output defects were reproduced before the fix
with focused Rust regressions:

1. A sale whose valid fixed-precision inputs multiplied past the core decimal
   type's representable range produced a blank `realized_pnl` cell:

   ```text
   o1,79228162514264337593543950335,3,1,,2026-03-01T10:00:00Z
   ```

   The pre-fix regression `an_unrepresentable_export_gain_is_not_a_blank_cell`
   failed on that output.
2. A bare date (`2026-03-01`) was accepted through the shared loose timestamp
   helper as midnight UTC even though the export RPC contract is a UTC RFC
   3339 timestamp. The pre-fix regression
   `a_bare_or_non_utc_export_date_is_not_accepted_as_a_timestamp` failed with
   the row in the CSV.
3. A zero quantity was accepted and exported. The pre-fix regression
   `negative_or_zero_export_quantities_and_negative_amounts_are_refused`
   failed at `accepted quantity=0 price=3 avg=1`.

The canonical web implementation writes `realized_pnl` with two decimal
places, so this slice does not change the established two-place CSV semantics;
it makes malformed input and unrepresentable arithmetic fail closed instead of
emitting bad cells.

## Correction

`core/dutiva-core/src/trades.rs` now gives the realized export its own strict
UTC RFC 3339 timestamp parser rather than reusing the looser helper that also
accepts bare dates for other server rows. CSV construction validates every
sale row before writing it:

- exact fixed-precision decimal text;
- quantity strictly positive;
- price and average cost nonnegative;
- timestamp a UTC RFC 3339 instant;
- subtraction and multiplication both representable exactly in the core's
  decimal type.

A violation returns `CoreError::Server("bad_realized_fill")`. No row is
omitted silently and no blank/unrepresentable money cell is written. Rows
validly outside the requested member-local year are still excluded after
their timestamp is authenticated as well formed.

## Regression and integration evidence

- Post-fix `cargo test -q -p dutiva-core --features invest export_` passed
  7/7. The focused regressions now prove both refusal directions and the
  positive boundary: an exactly representable maximum gain still exports and
  is not blank.
- Post-fix `cargo test -q -p dutiva-core --features invest realized` passed
  3/3, including `malformed_server_realized_fills_fail_closed_before_csv`.
  That integration regression drives the public core path with a signed-in
  encrypted in-memory vault and a fake remote: extreme arithmetic, a bare
  date and a negative quantity all fail closed before CSV construction.
- Post-fix `cargo test -q -p dutiva-core --features invest` passed 199/199
  counted tests with 1 pre-existing ignored test.
- A feature-limited Clippy invocation was used only to check the new code;
  after the new `similar_names` warning was fixed, its sole remaining failure
  was the pre-existing feature-composition `QueuedJourneyPrivacy` dead-code
  warning. Final workspace Clippy evidence is the full gate below.

## Full-tree verification

The final uncommitted tree passed the complete `tool/gates.sh` sequence in the
same toolchain environment used for prior slices, ending `== all gates
passed`. Relevant evidence inside that run:

- workspace Rust: 1094/1094 counted tests, 6 pre-existing ignored;
- Invest Flutter: 181/181;
- shared localization catalogue: 49/49;
- browser speech in real Chrome: 5/5;
- documentation validation: clean across 256 Markdown files;
- dependency security (`cargo deny advisories bans sources`), feature
  composition, workspace Clippy, WASM Clippy, generated catalogues, backend
  static contracts and the remaining configured application/backend gates all
  passed before the final success line.

The focused and full-gate validation is implementation evidence for this
client/core correction only. It is not production, physical-device or merge
evidence.

## Boundaries

This slice validates malformed server-row handling in the client/core export
path. It does not change the web's established two-place `realized_pnl`
semantics, does not prove a concurrent PostgreSQL writer interleaving beyond
the existing one-statement snapshot design, and is not production deployment,
physical-device or merge evidence.
