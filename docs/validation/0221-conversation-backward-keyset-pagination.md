# Validation 0221 — conversation backward keyset pagination

## Defects

Four independent defects bounded or lost Mira and private-note history:

1. PostgREST can cap one response below the requested page size. The
   conversation reads treated that short response as the end of history:
   Mira requested `PAGE + 1` but truncated before continuing, and private
   notes treated `rows.len() < NOTE_PAGE` as completion. A 40-row transport ceiling
   therefore returned only 40 of 51 Mira rows and only a capped
   prefix of 151 note rows.
2. Backward remote paging used only `created_at`. equal-timestamp messages
   at a page boundary have no unique timestamp-only cursor, so an explicit
   older page could omit rows sharing that timestamp.
3. Local Mira paging compared the whole public `before` value with a
   message id. Production-shaped binaries currently use this local branch
   because hosted inference is off, so a composite `created_at|id` cursor —
   and the earlier timestamp-only form — failed to locate the boundary and
   returned the newest page again instead of older local history.
4. After a member explicitly loaded earlier Mira messages, a newest-page
   refresh replaced the whole visible list with only that newest page,
   discarding the older pages from the screen.
5. A Mira earlier-page response already in flight was applied even after the
   member opened another conversation, prepending the old thread's rows into
   the newly opened thread and replacing its `has_more` state.

The private-note screen also never offered its already catalogued
“Show earlier messages” action, so even a correct `has_more` result could
not be used by a member.

## Root cause

Both remote reads ordered only by `created_at.desc` and issued one limited
PostgREST request. There was no unique tie-breaker, no continuation rule,
no malformed/duplicate/out-of-order pagination-evidence validation, and no
composite boundary token. Local Mira paging used the cursor as though it
were a bare id even though the public contract passed a timestamp. The Mira
controller did not distinguish explicit older pages from the refreshable
newest page. The note UI loaded only the first page. The earlier-page
controller also trusted an asynchronous response without rechecking that its
conversation was still open.

## Correction

Mira and private-note backward remote reads now:

- order by `(created_at desc, id desc)`;
- continue with a quoted PostgREST `(created_at, id)` keyset filter until
  the requested page size plus the probe row is reached or an explicit
  empty page ends the read;
- validate canonical lowercase UUID and RFC 3339 key evidence;
- fail closed as `bad_pagination` on duplicated or non-descending key
  evidence;
- accept `created_at|id` as the explicit `before` cursor while preserving
  the legacy bare-timestamp form for compatibility;
- reject malformed composite cursors before transport.

Local Mira paging now honours the same public composite cursor and legacy
bare timestamp against device-held history, and rejects malformed composite
cursors as `InvalidMessage` before paging.

The Flutter callers pass the oldest visible message's `created_at|id`.
The private-note screen now offers the existing bilingual earlier-messages
action when `has_more` is true, prepends the older page, and keeps it while
the latest page refreshes. Mira separately tracks explicitly loaded older
pages, so newest-page refreshes after loading, sending, stopping or taking
back a turn preserve those older messages while replacing only the newest
page. The merge removes overlap by message id because a take-back can delete
newer turns and make the replacement newest page reach backward over an
explicitly loaded page. An earlier-page response is discarded when its
thread is no longer open.

## Evidence

Exact pre-fix private-note regression:
`/home/ubuntu/notes-prefix.log`, SHA-256
`94591d7fd95109d082d5566b2247bae39a1586281a0400e9ec911aeb45a18aca`, `rc:101`:
a 100-row cap produced 100 rows where the corrected contract requires 150.

Exact pre-fix remote Mira regression, reconstructed at the pre-correction
revision: `/home/ubuntu/mira-prefix.log`, SHA-256
`5246a1e27dbdcc2396205a44dc503599c9d91abd1f1aa3c28bf29608198bc4d5`, `rc:101`:
a 40-row transport cap produced 40 rows where the corrected contract requires
51 (`left: 40`, `right: 51`).

Exact pre-fix local-Mira regression, reconstructed byte-for-byte and then
restored byte-for-byte: `/home/ubuntu/local-mira-prefix.log`, SHA-256
`659cf5d628ca8de5d0693efff87a6d5662705df42885d8984a0f791c6b7b8c3c`,
`rc:101`: an older-page request produced the newest 50 rows again (`left: 50`,
`right: 1`).

Exact pre-fix Mira refresh regression, reconstructed byte-for-byte and then
restored byte-for-byte: `/home/ubuntu/mira-refresh-prefix.log`, SHA-256
`d8baebd7737588170dd7aee78fde3ec8fe8060d9c8fc9f4be1de8c4e6b8e3e13`,
`rc:1`: after loading an equal-time older message, a newest-page refresh lost
that older message from the controller.

Final focused regression evidence:
`/home/ubuntu/conversation-focused-main.log`, SHA-256
`771ed9695ccb4e856f6f2a60a824eac2dbfd47bd0afeed8ccc8f5ab71cd114e9`, rc0 for
13/13 independent conversation regressions plus the adjacent validation-0220
memory paging control in the transferred tree: capped Mira/note reads,
composite equal-time cursors, malformed composite cursors,
malformed/noncanonical key evidence, duplicated key evidence, out-of-order key
evidence and local-device composite paging. The local regression also uses
same-second generated rows, so it covers equal timestamps in the
production-relevant local branch.

Additional focused local/pre-transport evidence:
`/home/ubuntu/conversation-local-focused.log`, SHA-256
`d7cd0d31756778a12b124dac383b3ba836ea814a196f558922171dd8459fa0b2`, rc0:
the local composite regression passes and a malformed composite note cursor
is rejected with no note transport read.

Widget/caller evidence:
`/home/ubuntu/note-ui-widget-main.log`, SHA-256
`36d41c1f4139d3919f2fd00468d1c79e09a69835fcb8aed430807926a8c56963`, rc0: the
French private-note screen shows its earlier-message action, pages with the
oldest visible note's composite cursor and prepends the older note.
`/home/ubuntu/mira-ui-widget-main.log`, SHA-256
`116cd06162a10e0bcd2bada863e794019c8d31b8c1166f9ff170a2192087fc23`, rc0:
Mira's conversation controller pages with the oldest visible message's
composite cursor, prepends the equal-time older message, preserves it through
a newest-page refresh, and shows it once when a replacement newest page overlaps
the explicitly loaded page.

Exact pre-fix stale-thread regression, reconstructed byte-for-byte and then
restored byte-for-byte: `/home/ubuntu/mira-stale-refix.log`, SHA-256
`cf5d6c41526122ad38433b1bd907c45e8f553d815eab066bc9bc9f8cbfa73692`, inner
`rc:1`: after switching threads before the response completed, the old
thread's earlier row became the first visible row of the new thread. Corrected
widget evidence: `/home/ubuntu/mira-stale-widget-main.log`, SHA-256
`917551f4d92eda5c450f4b9fc24c3f279b370ef5f4346d667179d5ecfb016e46`, rc0:
the stale response is discarded and the newly opened thread keeps its own
page and `has_more` state.

Focused static-contract evidence:
`/home/ubuntu/conversation-static-focused-main.log`, SHA-256
`4c9cadcfd20b9e4db751e3547a3e742239f3db173b94860ebef1039017507e07`, rc0.

Flutter bridge regeneration evidence:
`/home/ubuntu/conversation-frb-main.log`, SHA-256
`21638fbfa05f3ffb8ad38274287ef05cb982b671b24aab365169ca5557a1a062`, rc0.
The regenerated surface carries the composite-cursor contract and corrected
path-finish documentation without unrelated API drift.

Disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/conversation-live-main.log`, SHA-256
`eafaff15f73640258ff0d39a8d7c7cd4c63942721b5f55857df459d20fdaa438`, rc0.
The fixture replayed the Wellness migration history, capped PostgREST at 40
rows, and proved both direct first responses exactly 40 rows with their
equal-time targets absent. The corrected transport/page shape returned 50
visible Mira rows with the target present, one older Mira row containing the
oldest row, 150 visible note rows with the target present, and one older note
row containing the oldest row; both second pages reported no further history.
The transferred-tree rerun is byte-identical to the scratch-tree rerun because
the disposable fixture and probe output are deterministic.

Hosted inference remains off in the production-shaped binary, so the public
Mira facade legitimately reads device-local conversations in this fixture. The
probe therefore exercises the corrected public remote transport surface
directly with the same authenticated gateway and then exercises private notes
through the public Wellness facade. No inference request is made. The first
probe attempt exposed that posture as `assistant brain: device`; the probe was
corrected rather than weakening the transport assertions. Two harness defects
were also corrected before acceptance: direct bare-PostgREST probes must not
carry the gateway's `/rest/v1` prefix, and direct fixture errors are printed
rather than collapsed to `null`.

UniFFI generation/parity evidence:
`/home/ubuntu/conversation-uniffi-parity-main.log`, SHA-256
`702454770dbe6c1aa4bdf875f411e9cdc833c8425a2892a5f59c03958739a879`, rc0.
Fresh Kotlin and Swift generation completed; the checked-in generated Kotlin,
Swift, FFI header and module map have zero whitespace-insensitive differences
from that generated output. The checked-in files preserve the repository's
existing generated-whitespace normalization rather than adding thousands of
format-only lines.

Regeneration exposed a pre-existing documentation parity defect: the core type
and both binding adapters still described path completion as though the finish
write alone carried `finished_at`, while the implemented behaviour and already
checked-in generated documentation correctly say the server writes it when a
path finishes and clears it when one reopens. The core type and both adapter
sources were corrected in this commit; this was a wrong fact, not a behaviour
change.

Kotlin binding evidence: `/home/ubuntu/conversation-kotlin-main.log`, SHA-256
`db0577e89c66612971b8ceb38adb722221d23a37d66e4fac7d56ed934803258b`, rc0,
`BUILD SUCCESSFUL` with the provisioned JDK 25.

Swift binding evidence: `/home/ubuntu/conversation-swift-main.log`, SHA-256
`419fb05ceb6976f8f2bdf1e060fbe865f28e9562b9c4c4763e6f86efc743d5e3`, rc0,
6/6 tests passed with the provisioned Swift toolchain.

Mutation evidence: `/home/ubuntu/conversation-mutations-main.log`, SHA-256
`bb92754a0f3a971526a4cc6ccdbf276ba7a003d8195f72ba66b6c98afbac65ba`, rc0:
12/12 product mutations were detected and 5/5 corrected controls passed in the
owning Wellness feature composition. The mutation set covers single-request
termination, malformed/duplicate/out-of-order key acceptance, dropped id
tie-breaks, ignored local composite cursors and accepted malformed local
cursors; all three edited Rust source files were restored byte-exactly.

Flutter analysis evidence: `/home/ubuntu/conversation-flutter-analyze.log`,
SHA-256 `a24a43e0253a2b9db0bd54a1d8e1eab50fc1c061373946fc518254020181b586`,
rc0, no issues.

Full static-contract evidence: `/home/ubuntu/conversation-static-main.log`,
SHA-256 `4bbe4c5f122834e9099b6149dd074eb97300952a8ed3db3000ccc96eb444c345`,
rc0, 65/65 tests.

Strict Rust evidence: `/home/ubuntu/conversation-strict-clippy-main.log`,
SHA-256 `2d91cead1daedea63b4c37b227c63620f67fba2ad9229888c2392be4a65a1d2d`,
`cargo fmt --all --check` rc0 and `cargo clippy --all-targets -- -D warnings`
rc0. The first transferred strict-clippy run exposed four style-level
integration findings (`map_or`, a collapsible test-only conditional, a plus-one
range and manual divisibility); they were corrected without weakening
assertions.

Documentation validation evidence: `/home/ubuntu/conversation-docs-main.log`,
SHA-256 `056db3357cc7cafbe58789b5baeb126f4715d06b804a0d5f3038ae59ecc95f3b`,
rc0, 386 Markdown files clean.

The first canonical-gates attempt was stopped after workspace tests because
feature-composition output exposed 105 new dead-code warnings from the
conversation pagination helpers in products without Mira/community evidence.
Those helpers are now feature-gated. The same review exposed a pre-existing
misplaced gate that left journey-consent copy types visible in non-journal
products; that independent hygiene defect was corrected too. Focused Invest
and Wellness feature checks then completed rc0 with no warning output. The
interrupted gates log is preserved as
`/home/ubuntu/conversation-gates-feature-warnings.log`, SHA-256
`6816161cce67438a204eacc6e161d5cadbbe4686344870ddb211d85b80a5940c`.

A second canonical-gates attempt was stopped before acceptance when review of
the older-message controller exposed the stale-thread race documented above.
That interrupted log is preserved as
`/home/ubuntu/conversation-gates-before-race-fix.log`, SHA-256
`79bb9dc2c58655efe8b7677278744e2856474a9053df46e967b9fa7172800c9d`.

The third canonical-gates attempt then reached the generated French-review
check and correctly refused the tree: using the already catalogued
`WellnessCommunity.earlierNotes` string made its generated review metadata
stale (`not shown yet` became `Community: private notes`). The review artifacts
were regenerated rather than weakening or bypassing the check. That failed
gates log is preserved as `/home/ubuntu/conversation-gates-fr-review.log`,
SHA-256 `44ce6aa68694f9682f0ca9aea076d0056d17d13c6594dae7ecd260f37b3ece7e`.
Regenerated French-review evidence: `/home/ubuntu/conversation-fr-review.log`,
SHA-256 `2decbf00a1c6a95df145eb060af5127a514a1462941dbccd92a4271f5b352d6d`,
rc0, 6,045 strings up to date.

Canonical full gates: `/home/ubuntu/conversation-gates-main.log`, SHA-256
`9ce8026807f83d2f137dd38814395936abf457cfa9f7a6b7957e4f56fc71d6dc`, rc0,
`all gates passed`. The successful run included the required browser vault,
Library, Invest preview and 24-browser/product recovery matrices and the
compiled Linux native-runtime drill.

Controlled pipeline and issue evidence remain to be recorded before closure.

## Boundary

This validation covers backward conversation reads and the member-controlled
older-message surfaces. It does not make multi-request paging
snapshot-isolated, does not change message retention or moderation policy,
does not deploy a migration, and does not authorize merge or release. Fixtures
are synthetic and disposable.
