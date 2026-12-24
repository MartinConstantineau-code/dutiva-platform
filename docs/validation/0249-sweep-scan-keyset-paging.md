# Validation 0249: Ops/HR sweep scan keyset paging

## Defect

The server-side sweep scans in Ops (`ops-sweep`'s shared `scan`, the
`finance_commitments` scan in `ops-ai` drafting) and HR
(`record-score-snapshots`' `fetchAll`) read every row of a table in offset
pages ordered by `id`. Offset paging is not stable under concurrent writes:
a row deleted after its page was read shifts every later row backwards by
one position, so the next offset page silently skips a live row. For
`record-score-snapshots` the slice feeds compliance-score snapshots,
including the frozen month-close row written only during the first UTC hour
of the first of the month; an org scored on a truncated slice in that
window keeps the wrong frozen score for the month.

## Reproducible failure

Ops scan pre-fix evidence:
`/home/ubuntu/sweep-scan-prefix-unit.log`, SHA-256
`aa836be3b95a19d2232ea6ba968dc94f3de26f9aa6cbf5921d63faa023b46442`, rc1.
With 1,001 rows and the first page's first row deleted exactly when the
scan came back for page two, the regression fails: the row behind the page
boundary is never scanned. The in-memory fixture models PostgREST
`range`/`limit` slicing exactly over a live table.

HR fetchAll pre-fix evidence:
`/home/ubuntu/hr-fetchall-prefix-unit.log`, SHA-256
`6f12006556d37444a2433c4378cee29b9ff9fd2b249928a448307fd72ee455c7`, rc1:
the same concurrent-deletion fixture fails while the quiet-table control
passes.

Ops drafting pre-fix evidence:
`/home/ubuntu/drafting-paging-prefix-unit.log`, SHA-256
`c942e55762a38b3193b4c7d721f235c4b44c9ba9d76cb0f11887443bbeadb236`, rc1:
a finance summary driven end to end through the ops-ai router counts only
1,000 of 1,001 commitments when one already-read commitment is deleted
mid-scan.

## Root cause

Offset paging addresses rows by position, and positions move when rows are
inserted or deleted ahead of the scan frontier. The scans need only
completeness over rows that existed when reached, which a keyset watermark
on the immutable `id` ordering provides exactly.

## Correction

All three scans now page by keyset: `order('id').limit(PAGE)` with
`gt('id', watermark)` from the last row of the previous page, never an
offset. A full page whose last row carries no `id` fails closed
(`read_failed`), because the select itself must be broken. Three ops-sweep
scan call sites (`notifications`, `documents`, `crm_contacts`) did not
select `id`; they now do. HR's `fetchAll` was extracted into its own module
so it is directly testable; its call sites already selected `id` every
time. No scan rows, counts, or pass behavior change for a quiet database.

## Regression and integration evidence

Corrected regression evidence: the same three fixtures now pass — the row
behind the boundary is scanned in every scan. Final full Ops Deno suite:
`/home/ubuntu/ops-deno-final.log`, SHA-256
`afac18b7c761e6c530fbaf4fe6d8cf327265dcb25ebd27e00bdfaea289480a57`, rc0:
66 tests / 74 steps pass, including the end-to-end sweep reminders run
paging past one thousand notifications and the drafting deletion fixture.
Ops Deno type checks:
`/home/ubuntu/ops-sweep-deno-check.log`, SHA-256
`fd72d68537b06dda3de4667b44fecdf67d83d3e5eea427c46cdac92f66951dfe`, rc0
(ops-ai, ops-sweep and the eval entrypoint).

Final full HR vitest suite:
`/home/ubuntu/hr-vitest-full.log`, SHA-256
`1a90c85a35fbfbdfc13245198412d2a2dfe67cf4481f1dd45c576c468f69edfc`, rc0:
644 tests across 56 files pass, including both fetchAll paging
regressions. HR record-score-snapshots Deno type check:
`/home/ubuntu/hr-snapshots-deno-check.log`, SHA-256
`4a72b36490fb91bfd26f55b24a31e09e9469ee6c1c3380e6db171e815b2320c4`, rc0.

## Transferred-tree and canonical-gates evidence

Transferred Ops Deno suite: `/home/ubuntu/ops-deno-main-final.log`, SHA-256
`e6666ece564376faca1082eac71ba7f057225ff8d57233a6c2fda1da5df96e91`, rc0:
66 tests / 74 steps pass. Transferred HR vitest suite:
`/home/ubuntu/hr-vitest-main-final.log`, SHA-256
`7ef568330022f614e46a1beb5ec42d902eef55f71c1d5f1e33e893d7f46332fc`, rc0:
649 tests across 57 files pass. Transferred type checks:
`/home/ubuntu/ops-deno-check-main.log`, SHA-256
`bf9aa3c990d130726e5a6ceacdf6a0a9bfbffff89fa2e03b5028b9fc34788849`, rc0;
`/home/ubuntu/hr-deno-check-main.log`, SHA-256
`4ea923f6a9953561b64dedaf03e71a581121f9c9d97f162b5df5e293ad7ed53a`, rc0.

Canonical full-gates evidence:
`/home/ubuntu/sweep-scan-gates.log`, SHA-256
`070fd53f466fc50a8e112c9b214c3212f8f96bb71fd85c4cb377be4835cf6f63`, rc0:
`== all gates passed`, including strict Rust, the WASM compositions, Flutter
analysis/tests, migration contracts, static contracts, browser matrices and
the native Linux runtime drill.

Final static-contract evidence:
`/home/ubuntu/sweep-scan-static-final.log`, SHA-256
`449c20b3655b8ad572f7df9b7aa0ba0661c9184a404fded800ca361e0e576319`, rc0, 91/91 tests.

Final documentation validation:
`/home/ubuntu/sweep-scan-docs-final.log`, SHA-256
`fea991dd5f26af37345604d60d50b132249cf7da3b42cc5246dd1a0a15d130b8`, rc0: `check_docs: clean
(417 Markdown files)`.

Controlled-pipeline and issue evidence: pipeline
[3244920434](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3244920434)
passed 39/39 executable jobs on commit
`e6318466` (manual voice jobs not run);
the ephemeral runner was paused/inactive afterwards. Issue #3 evidence note:
`4570624213`.

## Mutation evidence

`/home/ubuntu/sweep-scan-mutations.log`, SHA-256
`c9471cdbdd8ec8a15638d4c3149a7106a8201c870e41b332be349dd12fae5276`, rc0:
6/6 compile-valid product mutations were detected — for each of the three
scans, reverting the keyset to offset paging and stopping after the first
page. Baselines passed before mutation, edited sources were restored
byte-exactly, and final controls passed after restoration.

## Boundary

The in-memory fixtures model PostgREST `range`/`limit` slicing semantics
exactly (offset and count over the live ordering); the defect and the
correction are in client-side paging arithmetic, not in URL encoding or
server SQL, so no disposable PostgreSQL fixture adds evidence here. HR's
`export-audit-trail` interactive admin list keeps its numbered-page offset
UI by design: it is a browsed forensic list with an exact count, not a
completeness-sensitive scan. This validation does not change any scan's
filter, cadence, lease or write behavior; does not deploy a migration; and
does not authorize merge/release. Fixtures are synthetic and disposable.
