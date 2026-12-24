# Validation 0223 — conversation overlap pagination

## Defects

A member-controlled backward conversation page could be duplicated when it
overlapped a newest-page refresh in the same conversation:

1. In Mira, an earlier page already in flight was prepended without checking
   the messages a refresh had meanwhile loaded. A take-back can make that
   newest page reach backward over the held earlier page, so one message
   appeared twice.
2. A private-note thread had the same in-flight prepend defect. It also kept
   already loaded earlier rows beside a later refresh even when that refresh
   reached backward over them, so the overlap appeared twice.

## Reproduction

Exact pre-fix Mira widget regression:
`/home/ubuntu/overlap-mira-prefix.log`, SHA-256
`a77dfa82c72eefabeaad843cdaba136a11082c7039d85c022fb8a7e847bb526d`, rc1.
The held earlier page `[older, overlap]` arrived after the refresh had shown
`[overlap, newest]`; the controller exposed `overlap` twice.

Exact pre-fix private-note widget regression:
`/home/ubuntu/overlap-note-prefix.log`, SHA-256
`38fedf83626631d020b38254bf82bb17b55d35cf67d066077c86c1f0fe59648b`, rc1.
The rendered thread contained two widgets with the overlapping note's exact
text. The first asynchronous harness attempt used `pumpAndSettle` while the
deliberately pending earlier request kept a progress indicator alive; that
harness error was corrected before the product reproduction above was
accepted.

## Root cause

Both clients treated a backward page as though the newest visible page could
not change while the backward request was in flight. Private notes likewise
treated stored earlier rows as disjoint from every later newest-page refresh.
Conversation pages are not snapshot-isolated, so those page sets can overlap.

## Correction

When a backward page arrives, both clients now filter it by message id
against the current merged visible history before prepending only rows not
already visible. A newest-page refresh merges by ordering key and id as
recorded in validation 0224, so rows the refresh now contains are represented
once by the server's current copy. Ordering, cursor values, `hasMore`, and
the stale-thread guard are unchanged. This is client-side overlap
deduplication, not snapshot isolation. Each overlapping message is shown once.

## Evidence

Final exact Mira overlap regression:
`/home/ubuntu/overlap-mira-fixed.log`, SHA-256
`ece8cf919ae273fdfc977e0908b7928f2f3b3a38c821e0f732d88d01d4c027ee`, rc0.

Final exact private-note overlap regression:
`/home/ubuntu/overlap-note-fixed.log`, SHA-256
`fa17d7046850784a9e4dcc70ad08012e7739864c23ae52833afa415ac03a1c97`, rc0.

Related regression evidence: the pre-existing composite-cursor Mira
regression still passes (`/home/ubuntu/overlap-mira-composite.log`, SHA-256
`dd7a2ae517bedf3527c53e527e9e99130c7c1ca57669a13853a9ac882c2d76f9`, rc0),
and the private-note paging regression with the refresh-overlap assertion
passes (`/home/ubuntu/overlap-note-paging.log`, SHA-256
`27179b417765b1feb540f8355e9a6ec46c30ab798732ce351fbd6a0d55de2852`, rc0).

Mutation evidence on the final merged implementation:
`/home/ubuntu/boundary-mutations.log`, SHA-256
`b9da764f6cb4c02e72add035ccc86f9b70c01e5fd20cf8652d0247b020917740`, rc0:
4/4 mutations were detected, all four corrected controls passed, and all
edited source files were restored byte-exactly. Two mutations separately
removed Mira and private-note prepend filtering; two continuity mutations
are recorded in validation 0224.

Flutter analysis on the final implementation:
`/home/ubuntu/boundary-flutter-analyze.log`, SHA-256
`ba376c5540dd422608b25e91fb46bb13ec7ae6e960f1410e29293205b14fc496`, rc0,
no issues.

Transferred regression evidence:
`/home/ubuntu/conversation-pages-mira-final-main.log`, SHA-256 `92ad569f2fdf79f2feeaf84912000a0231267e37f99184e7576d49293cfa183f`,
rc0, 39/39 Mira data tests; `/home/ubuntu/conversation-pages-app-final-main.log`,
SHA-256 `362e84d463c49f6feee0123f8c3487e08b5b26dea3c7ab441720e2761863b219`, rc0, 321/321 app tests.

Static-contract evidence: `/home/ubuntu/conversation-pages-static-main.log`, SHA-256
`222a800560a6dd9edb1747c95277ee4ebc14f5264b6abd0097be85455b5e6f10`, rc0, 68/68 tests.

Documentation validation: `/home/ubuntu/conversation-pages-docs-main.log`, SHA-256
`843e2494915d774c36c17785968bb4ace147246868e56dfef0c1d9db6ed2e0fc`, rc0, `check_docs: clean`.

Canonical full gates on the transferred tree:
`/home/ubuntu/conversation-pages-gates-main.log`, SHA-256 `6c286608dfe4ce169d82396f21b3e685e0edf12edee52a470d28870b570d6121`, rc0,
`all gates passed`. Controlled pipeline and issue evidence remain to be
recorded before closure.

## Boundary

This validation covers deduplication of overlapping pages in already open
Mira and private-note conversations. It does not claim snapshot isolation,
does not change server pagination and does not itself repair forward newest-page
window continuity; that separate defect is recorded in validation 0224. It
does not merge the merge request and does not deploy anything. The
reproductions use synthetic in-memory fixtures.
