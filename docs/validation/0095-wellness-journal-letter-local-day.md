# Validation 0095: Wellness journal letter member-local days

Date: 2026-12-19
Status: disposable synthetic validation; no production migration, deployment or merge

## Reproduced defect and root cause

Issue #3 requires historically correct Wellness journal dates. Journal rows
already capture an immutable member-local `local_day` when written, and “Your
days” uses it. Two letter-context paths still used the UTC `created_at`
prefix instead:

1. The core regression
   `the_sunday_letter_uses_the_journal_member_day_not_the_utc_prefix`
   reproduced the defect before the fix. For a shared page written at
   `2026-11-10T02:30:00Z` but captured on member-local `2026-11-09`, the
   local/own-model Sunday-letter prompt incorrectly contained:

   ```text
   2026-11-10 — journal page: “A late-night page”
   ```

2. The server regression
   `member context dates shared journal pages by their captured local day`
   reproduced the same defect before the fix. `mira-chat` context labelled
   the page `(2026-11-10)` instead of `(2026-11-09)`, affecting both chat
   context and the server-written weekly letter.

Root cause: the immutable member-local day existed in the synchronized row,
but letter/context assembly still used the easier UTC timestamp prefix. This
could move a late-night or date-line-crossing page into the wrong day or week
after travel/time-zone change.

## Implemented correction

- The device letter prompt now filters, orders and labels shared journal
  pages by `coalesce(local_day, substr(created_at, 1, 10))`. Only legacy rows
  whose `local_day` is null use the UTC compatibility fallback; no date is
  invented for them.
- `mira-chat` now selects `local_day` and labels shared journal excerpts by
  that captured day when present, with the same UTC fallback only for legacy
  null rows.
- The Core wiki now records that both device and server letter assembly use
  the immutable captured day.

No schema, binding or public API change was needed.

## Evidence

Pre-fix reproductions:

- focused Rust regression failed with the wrong line
  `2026-11-10 — journal page: “A late-night page”`;
- focused Deno regression failed because the context contained
  `"A late-night page" (2026-11-10)` instead of `(2026-11-09)`.

Post-fix:

- `cargo test -q -p dutiva-core --features wellness
  the_sunday_letter_uses_the_journal_member_day_not_the_utc_prefix` passed
  1/1;
- `deno test ... supabase/functions/mira-chat/context_test.ts` passed 1/1,
  including legacy-null UTC fallback coverage;
- `cargo test -q -p dutiva-core --features wellness` passed 393/393 counted
  tests, with one pre-existing ignored test;
- canonical `bash tool/backend_checks_local.sh wellness-deno` passed 82 tests
  (64 steps) and typechecked every Wellness edge entrypoint;
- canonical `bash tool/backend_checks_local.sh wellness-sql` replayed the
  migration chain in disposable PostgreSQL, passed the journal-local-day,
  journal-server-sync and remaining SQL/concurrency suites, and ended
  `test:db passed`.

## Full-tree verification

Final `tool/gates.sh` ended `== all gates passed`. The run included:

- `cargo fmt --all --check`, strict workspace Clippy, feature-composition,
  workspace/native/WASM binding compilation and Clippy checks;
- `cargo test` with the shared core suite at 1098/1098 counted tests and six
  pre-existing ignored tests;
- the real dependency-security scan (`cargo deny --workspace check advisories
  bans sources`), JPEG XL and local-voice gates;
- backend static and migration-contract checks;
- generated token/catalogue/string/pronunciation/crisis/French-review/PWA/
  voice-build/worker-pool checks;
- Flutter format/analyze/test for every app and package, including Invest
  181/181, Wellness 588/588, Library and every other product suite;
- real-Chrome browser speech tests, 5/5;
- docs validation clean across 260 Markdown files.

## Boundaries

This proves date selection in synthetic core/server context assembly. It does
not prove production deployment, physical-device time-zone changes, provider
model behavior, complete server-ordered sync rollout, old-client production
compatibility, or merge readiness. No production data or migration was used.
