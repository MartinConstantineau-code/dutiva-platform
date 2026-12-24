# Validation 0224 — conversation page continuity

## Defects

A fixed-size newest conversation page can move forward as new rows arrive.
Before this correction, Mira and private-note refreshes replaced the newest
page instead of merging it with the history already open. Once the member
had paged backward, one or more boundary rows visible before the refresh
could fall between the explicitly loaded older rows and the replacement
newest page, disappearing even though they still existed.

## Reproduction

Exact pre-fix Mira widget regression:
`/home/ubuntu/boundary-mira-prefix.log`, SHA-256
`03415b0c9bf89ec6a8d07169fb0abde75aeed40778df09fe3482c2179ad4a622`, rc1.
After the newest page moved from `[boundary, newest]` to `[newest, arriving]`,
the open conversation exposed `[older, newest, arriving]`: the still-existing
boundary row was missing.

Exact pre-fix private-note widget regression:
`/home/ubuntu/boundary-note-prefix.log`, SHA-256
`c6aebdc44d021f689f94ef8ca5d0ba0a7947c91a046a037365a5aa64bbe462ca`, rc1.
The refreshed thread contained no widget with the boundary note's exact text.

## Root cause

The clients treated each newest page as a replacement for the previous
newest page. That is correct for rows inside the new page's authoritative
coverage, including rows removed by a take-back, but wrong for rows that
only fell outside the fixed-size window because newer rows arrived. Without
snapshot isolation the client cannot infer continuity from one replacement
page alone; it must merge by ordering key and message id.

## Correction

Both conversation clients now share `mergeConversationLatest`. The merge:

- orders rows by `(created_at, id)`, matching the core's conversation
  ordering;
- keeps already open rows strictly older than the newest page's first row,
  so rows evicted only by forward window movement remain continuous;
- treats rows at or after that first row as the server page exactly, so a
  take-back or removal inside the authoritative coverage does not linger;
- replaces overlapping rows with the server's current copy by id;
- sorts the union deterministically.

Backward pages still prepend only ids not already visible. Private-note
threads now keep one merged visible message list rather than parallel
earlier/latest copies. Mira uses its existing visible list as the merge
input. This is deterministic client-side continuity, not snapshot isolation.

## Evidence

Final exact Mira boundary regression:
`/home/ubuntu/boundary-mira-fixed.log`, SHA-256
`a6f457c35f0f6ba7161c82794ca6560dae4c114f658678fa9ff8c59557c0ea5b`, rc0.

Final exact private-note boundary regression:
`/home/ubuntu/boundary-note-fixed.log`, SHA-256
`4dc8f119d53aa274a6f4c6ff8c4d60bf7195bd58179ffd4fb2e5efdf9e83c96e`, rc0.

Overlap and related regression evidence on the final implementation:
`/home/ubuntu/boundary-overlap-mira.log`, SHA-256
`ece8cf919ae273fdfc977e0908b7928f2f3b3a38c821e0f732d88d01d4c027ee`, rc0;
`/home/ubuntu/boundary-overlap-note.log`, SHA-256
`fa17d7046850784a9e4dcc70ad08012e7739864c23ae52833afa415ac03a1c97`, rc0;
`/home/ubuntu/boundary-mira-composite.log`, SHA-256
`dd7a2ae517bedf3527c53e527e9e99130c7c1ca57669a13853a9ac882c2d76f9`, rc0;
`/home/ubuntu/boundary-note-paging.log`, SHA-256
`27179b417765b1feb540f8355e9a6ec46c30ab798732ce351fbd6a0d55de2852`, rc0.

The deletion control `/home/ubuntu/boundary-mira-takeback.log`, SHA-256
`6280f02f6ee32bba0c811d4ad550d02852bfdc15b700605644ebb84f72218701`, rc0,
proves a row absent from the authoritative newest coverage after a take-back
does not remain visible merely because it was open before the refresh.

Mutation evidence: `/home/ubuntu/boundary-mutations.log`, SHA-256
`b9da764f6cb4c02e72add035ccc86f9b70c01e5fd20cf8652d0247b020917740`, rc0:
4/4 mutations were detected, all four corrected controls passed, and all
edited source files were restored byte-exactly. The mutations separately
removed older-row retention, retained rows inside authoritative coverage
again after a take-back, and removed Mira/private-note overlap filtering.

Flutter analysis: `/home/ubuntu/boundary-flutter-analyze.log`, SHA-256
`ba376c5540dd422608b25e91fb46bb13ec7ae6e960f1410e29293205b14fc496`, rc0,
no issues.

Transferred regression evidence:
`/home/ubuntu/conversation-pages-mira-final-main.log`, SHA-256 `92ad569f2fdf79f2feeaf84912000a0231267e37f99184e7576d49293cfa183f`,
rc0, 39/39 Mira data tests; `/home/ubuntu/conversation-pages-app-final-main.log`,
SHA-256 `362e84d463c49f6feee0123f8c3487e08b5b26dea3c7ab441720e2761863b219`, rc0, 321/321 app tests.

Static-contract evidence: `/home/ubuntu/conversation-pages-static-main.log`, SHA-256
`222a800560a6dd9edb1747c95277ee4ebc14f5264b6abd0097be85455b5e6f10`, rc0,
68/68 tests.

Documentation validation: `/home/ubuntu/conversation-pages-docs-main.log`, SHA-256
`843e2494915d774c36c17785968bb4ace147246868e56dfef0c1d9db6ed2e0fc`, rc0, `check_docs: clean`.

Canonical full gates on the transferred tree:
`/home/ubuntu/conversation-pages-gates-main.log`, SHA-256 `6c286608dfe4ce169d82396f21b3e685e0edf12edee52a470d28870b570d6121`, rc0,
`all gates passed`. Controlled pipeline and issue evidence remain to be
recorded before closure.

## Boundary

This validation covers continuity of already open Mira and private-note
history across newest-page movement and overlap. It does not claim snapshot
isolation. A row created after the server's read can appear on a later
refresh. Deletions older than the newest page's first row cannot be
distinguished from window eviction without additional server evidence and
are outside this correction; Mira take-backs remove a suffix, so the
implemented authoritative-cover rule covers their deletion shape. This does
not change server pagination, resolve the separate `hasMore` refresh-state
candidate, merge the merge request, or deploy anything. The reproductions
use synthetic in-memory fixtures.
