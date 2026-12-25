# Validation 0188 — Legacy Wellness journal dates use historical member calendar rules

Date: 2026-12-22
Status: local implementation evidence passed; canonical gates and controlled CI pending

## Scope

Wellness journal rows written after the capture contract carry an immutable
member-local `local_day`. Rows written before that contract do not. Those
legacy rows were still interpreted through a UTC date prefix on the server
and through a fixed current offset in the core. Neither representation is a
calendar rule: daylight-saving transitions, travel across the date line and
the member's historical zone can put the same instant on a different local
day. This slice makes legacy rows use the best available IANA calendar
conversion while preserving captured days as immutable history. Validation
also exposed and fixed fixed-elapsed-day subtraction in Mira's lookback
windows, which crossed daylight-saving boundaries at the wrong wall-clock
day.

This is not a production migration or deployment. Server evidence is local
edge-function evidence; core evidence uses in-memory encrypted stores and
deterministic IANA zones.

## Reproduced defects

Server pre-fix log: `/home/ubuntu/iana-context-prefix.log`
SHA-256: `45bf92ffbe94041b1477b3f85163983799a357e85540914101c06755fada52b5`

In `America/Toronto`, Mira context dated the legacy page
`2026-11-10T03:30:00Z` by its UTC prefix as `(2026-11-10)` although that
instant was still 2026-11-09 in the member's zone. The pre-fix regression
failed as expected with rc 1.

Core pre-fix log: `/home/ubuntu/iana-core-prefix.log`
SHA-256: `fcb6ecf67a1c342d9be13515a6d3a2cf8c7316ebdc3955acb7213b7a01cd7043`

Under controlled `TZ=America/Toronto`, the real public-core journal test did
not carry a legacy row on the member's own day. It failed as expected with
rc 101.

Calendar-window pre-fix probe: `/home/ubuntu/iana-daysago-prefix.log`
SHA-256: `7d07713c4dee396f4316df3e6e7015f4008e46f3cb8cfc42fe162a5fa3ad659e`

At 2026-03-09T04:30Z (00:30 EDT on 2026-03-09 in Toronto), subtracting one
day as 24 elapsed hours produced 2026-03-07 although the member's calendar
yesterday was 2026-03-08.

## Root cause

The server used `created_at.slice(0, 10)`, which is the UTC prefix of a
stored instant. The core used only the caller's current fixed UTC offset. A
fixed offset is a fact about one instant, not a zone's historical rule; it
rewrites old instants across DST boundaries. The Sunday-letter assembly also
filtered legacy rows by UTC prefix before the client ever had a chance to
apply the member calendar. Separately, lookback windows subtracted fixed
24-hour intervals from the current instant instead of subtracting calendar
days from the member's current day key.

## Implementation

- Added `dayKeyAt` in `mira-chat/day.ts`. It converts one stored instant
  through `Intl` and the supplied IANA zone, keeping malformed legacy input
  on the prior non-throwing prefix fallback.
- Corrected `dayKeyIn` lookback arithmetic: once the member's current day is
  known, subtracting N days is Gregorian calendar arithmetic on that day key,
  not subtraction of N fixed 24-hour intervals from the instant.
- Mira's consent-scoped journal context now uses immutable `local_day` when
  captured and `dayKeyAt` with the request/stored member zone otherwise.
- Added `member_zone::rfc3339_day_in_zone` in the core.
- `your_days` now converts uncaptured legacy journal instants through the
  device's historical IANA calendar rules where available. The existing
  `offset_minutes` argument is explicitly only a portable fallback.
- Sunday-letter journal lines now use a bounded SQL scan followed by exact
  converted member-local filtering and sorting in Rust. Captured days are
  compared directly. Legacy rows use a two-day-widened UTC prefilter only as
  a scan bound; the zone-aware conversion decides inclusion, so exact
  behavior is not the old UTC prefix. This avoids reintroducing an unbounded
  journal-history read while keeping historical calendar correctness.
- Captured `local_day` values remain authoritative and immutable in both
  paths; no unknowable travel history is invented.
- Updated the product facade, Flutter bridge, UniFFI adapter, generated
  binding surfaces and wiki contract in the same commit.
- Made the crate's existing `Offline` test backend available to unit tests
  under `cfg(test)` without adding it to production feature builds.

## Regression evidence

### Focused server conversion and context

`/home/ubuntu/iana-server-focused-final.log`
SHA-256: `68243e224c133c6c587e584c09c26f57082206abd8eba877cab91109ecd1a1c0`

Five focused Deno tests passed. They cover captured-day precedence, the
Toronto legacy-page correction, DST conversion, Kiritimati/Pago Pago date-line
behavior, malformed legacy input behavior and calendar-day subtraction across
the Toronto spring-forward boundary.

### Focused core conversion and letter evidence

`/home/ubuntu/iana-core-focused.log`
SHA-256: `c55200f6c3943a29788d9eda0b773a668d6a906719f1d7bedaad8ae60b45eccf`

Four focused core tests passed: historical Toronto rules, date-line zones,
week-line conversion and clean legacy server-revision reconciliation.

`/home/ubuntu/iana-week-bounded.log`
SHA-256: `a510ff3a8b9227135febcde27512d537389107ee8e35627ceda8ddb7b711ef89`

The final strengthened week-line regression passes. Mutation evidence first
exposed that the initial fixture did not distinguish the correct IANA date
from the old UTC prefix; the fixture was corrected before final validation.
It now uses `2026-03-08T04:30:00Z`, which is 2026-03-07 in historical
Toronto time but 2026-03-08 as a UTC prefix.

### Public-core integration boundary

`/home/ubuntu/iana-core-integration.log`
SHA-256: `1c611920c27cff0a83ea575542c75e0a181db89b6d8a40d5a990bc975c36a90c`

Under controlled `TZ=America/Toronto`, the real public-core journal test
passes. The final portable assertion keeps captured-day immutability exact
and verifies that the legacy row remains surfaced without depending on the
host zone of shared CI runners; deterministic zone conversions are covered
by the focused tests above.

### Full product suites

`/home/ubuntu/iana-core-wellness-final.log`
SHA-256: `e08751b3c35108dfb78d802a18117e74525a65d59770bfc829c23b8bab50d7db`

Core Wellness suite: 424 passed, 0 failed, 1 ignored.

`/home/ubuntu/iana-wellness-deno-final.log`
SHA-256: `d3d715bbe2615b91799eb443b89c957eff8b36796ba6eac67a7bd37f12e50f05`

Wellness Deno suite: 86 passed (64 steps), 0 failed, followed by successful
`deno check` of every edge entrypoint.

### Mutation evidence

`/home/ubuntu/iana-mutations.log`
SHA-256: `b752f6126a75c9371af2b48ce16bb6c061110055ae0342b702e76face00b42a7`

Four targeted mutations were detected:

1. reverting server context to the UTC prefix failed the permanent Deno
   context regression;
2. reverting lookback windows to fixed elapsed-day subtraction failed the
   daylight-saving calendar regression;
3. bypassing the core IANA conversion and using the fixed-offset fallback
   failed the historical/date-line core regressions;
4. bypassing the Sunday-letter conversion failed the strengthened
   week-line regression.

All mutated files were restored byte-exact; the log records matching original
and restored SHA-256 hashes.

### Binding regeneration

`/home/ubuntu/iana-frb-gen.log`
SHA-256: `db75ffb5af05615fb718e6a310f1ffee1ab4914ecadd47295abaafec3d1b60f3`

Wellness Flutter bridge generation completed with rc 0; only the semantic
`yourDays` documentation changed in the generated Dart surface.

`/home/ubuntu/iana-uniffi-gen.log`
SHA-256: `e80e6c953a3c5a6a14a0ba263a8d7da6dc582fae18a935be5ce8a7621912b475`

UniFFI Kotlin and Swift generation completed with rc 0; only the semantic
`yourDays` documentation changed in the generated Kotlin/Swift surfaces. The
generator reported that optional ktlint/swift-format executables are absent,
as it does on this host; generation itself completed.

### Static architecture and parity contracts

`/home/ubuntu/iana-static.log`
SHA-256: `0dbaa14ff89400fb45902c4ee39bfbef4d35788e8b6a710b5a4b81200f6b8375`

Static contracts passed 34/34. They require the server conversion,
core conversion, bounded Sunday-letter scan, regression names,
facade/Flutter/UniFFI semantic parity and wiki facts, and reject the stale
UTC/fixed-offset wiki wording.

`/home/ubuntu/iana-core-clippy.log`
SHA-256: `d903821cf04d3dc60e68bb119cbd720ee92f1c6a81853e6af91d550948fd0366`

Focused `cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed with rc 0.

## Architectural effect

Captured journal days remain immutable history. Legacy rows receive the best
available interpretation using the current device or request/stored IANA
zone and that zone's historical rules. The implementation does not claim to
reconstruct travel history that was never captured. Clients still do not
write server verdicts, and no cross-product or production-data boundary is
involved.

## Boundaries

- No production migration, deployment, provider activation or merge.
- Legacy rows without captured member-local days cannot perfectly represent
  travel history; current-zone conversion is the best available evidence,
  not invented history.
- The full-gates browser matrix is regression evidence for application boot
  and vault behavior, not a semantic browser proof of journal date conversion.
  This slice does not claim physical-device evidence.
- This slice does not decide member-facing conflict-resolution UX or legacy
  cutoff policy.

## Final tree checks

`/home/ubuntu/iana-docs-final.log`
SHA-256: `6fd7fd139e006f9e39a66530a4d6d31ec5f77517924fa312f70f3e79672df871`

Final documentation validation passed with rc 0:
`check_docs: clean (353 Markdown files)`.

Canonical full gates on the final source tree passed with rc 0 and
`== all gates passed`.

Log: `/home/ubuntu/gates-0188.log`
SHA-256: `53209b4017461bbe7430e0e74a3a7f155779709f03fe9de7c592a22b285d3455`

Controlled CI and the final commit hash are recorded on the linked issue
after push.
