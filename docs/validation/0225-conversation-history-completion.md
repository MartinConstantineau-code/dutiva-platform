# Validation 0225 — conversation history completion

## Defects

1. In Mira, after a member explicitly paged backward to the oldest row, any
   later newest-page refresh replaced `hasMore` from that newest page. The
   control for older history could reappear even though the open merged
   history already reached the oldest row.
2. Accepting the first local Mira correction exposed the opposite edge: if
   enough new rows arrived while the controller was open that a refresh had
   no row in common with the open history, treating completion as permanent
   could hide rows that had never been seen.
3. Private notes had the corresponding page-jump defect. Their first-page
   `hasMore` state never changed on refresh, so a page-sized jump after an
   initially complete short thread left backward paging unavailable even
   though continuity was not proven.

## Reproduction

Exact pre-fix Mira regression in the composite-cursor paging test:
`/home/ubuntu/hasmore-prefix.log`, SHA-256
`d822d458bafe78ff980b74e5e622f972cab4ce08794ec2e85aac35d4ac200489`, rc1.
After backward paging reached the oldest row, a refresh still ended with
`hasMore` true.

Exact Mira page-jump regression, added before accepting the continuity-aware
correction: `/home/ubuntu/hasmore-jump-prefix.log`, SHA-256
`d6b78a347a07ef0b52648253bff819af1f2f7dc1926a25994476f3c69483ca83`, rc1.
A refresh whose rows had no overlap with the open history incorrectly kept
backward paging unavailable.

Exact private-note page-jump regression:
`/home/ubuntu/note-hasmore-jump-prefix.log`, SHA-256
`005b710598650a511204fecd15580f783ad0d87b14daaee60ef474c164607274`, rc1.
After an initially complete one-row thread refreshed to a non-overlapping
newest page with server-reported older rows, the earlier-history control was
still absent.

## Root cause

`hasMore` was treated as a property only of the newest server page in Mira,
and as immutable first-page state in private notes. In the merged-view model
it is a property of the open history: once backward paging proves completion,
a continuous refresh must not reopen it. Conversely, completion is not proven
when a newest page has no overlap with the rows already open, because rows
between those page sets may never have been seen.

## Correction

Mira and private-note threads now track history completion explicitly. Each
newest-page application:

- merges the page with the open history through validation 0224's ordering
  and id rule;
- clears completion when the page shares no row with non-empty open history,
  because continuity across the boundary is not proven;
- marks completion when the newest page itself has no older page, because the
  merged open rows plus that terminal page cover the visible history;
- exposes `hasMore` only when completion is absent and the server page says
  older rows exist.

Explicit backward pages mark completion when their response is empty or has no
further backward page. Switching Mira threads or changing the answering mind
resets Mira's state; each private-note thread screen owns its own state.
Server pagination is unchanged.

## Evidence

Corrected Mira composite-cursor/history-completion regression:
`/home/ubuntu/hasmore-fixed.log`, SHA-256
`dd7a2ae517bedf3527c53e527e9e99130c7c1ca57669a13853a9ac882c2d76f9`, rc0.

Corrected Mira page-sized jump regression:
`/home/ubuntu/hasmore-jump-fixed.log`, SHA-256
`60c63f7aedf47ea6904d5750606610b4401dbbdf404fa981966c36722f082176`, rc0.

Corrected private-note backward-paging regression:
`/home/ubuntu/note-hasmore-fixed.log`, SHA-256
`dfcf05b327d39c34aa1758fe28137c71847567980a2f703974d41a2300692a06`, rc0.

Corrected private-note page-sized jump regression on the formatted tree:
`/home/ubuntu/note-hasmore-jump-final-format.log`, SHA-256
`0056a9672613542d5cba10eac442f513b76276435085d5cd7a2c2ac2b1060df2`, rc0.

Related final private-note overlap and boundary regressions:
`/home/ubuntu/note-hasmore-overlap-final.log`, SHA-256
`fa17d7046850784a9e4dcc70ad08012e7739864c23ae52833afa415ac03a1c97`, rc0;
`/home/ubuntu/note-hasmore-boundary-final.log`, SHA-256
`4dc8f119d53aa274a6f4c6ff8c4d60bf7195bd58179ffd4fb2e5efdf9e83c96e`, rc0.

Full Mira data regression file: `/home/ubuntu/hasmore-mira-data.log`,
SHA-256 `3aae216f7cb91b7107c67f80b9d6f03f4f4603b0c2d90e5ff62a83d49f09ddde`,
rc0, 39/39 tests.

Mutation evidence: `/home/ubuntu/hasmore-mutations.log`, SHA-256
`9943a3d88d424ef3fee5f8e38c5e162a5956abcf35e1a56d88e3596921ea10f4`, rc0:
5/5 mutations were detected, all four corrected controls passed, and both
edited source files were restored byte-exactly.

Flutter analysis: `/home/ubuntu/conversation-completion-analyze.log`, SHA-256
`951df78cc34ba567774ad1590d94db641e498aeceb266ec04c7ba72f0a5c4107`, rc0,
no issues.

Dart format evidence: `/home/ubuntu/conversation-completion-format-final.log`,
SHA-256 `3cd3825323aa2a697235bc8949b844b8a42c04e11b2e4ba102f3fa234b512443`,
rc0, 125 files checked with zero changes. The first format attempt rewrote
only the new widget test's wrapping; the semantic regressions above were then
re-proven on the formatted tree.

Transferred regression evidence:
`/home/ubuntu/conversation-pages-mira-final-main.log`, SHA-256 `92ad569f2fdf79f2feeaf84912000a0231267e37f99184e7576d49293cfa183f`,
rc0, 39/39 Mira data tests; `/home/ubuntu/conversation-pages-app-final-main.log`,
SHA-256 `362e84d463c49f6feee0123f8c3487e08b5b26dea3c7ab441720e2761863b219`, rc0, 321/321 app tests.

Transferred Flutter analysis:
`/home/ubuntu/conversation-pages-analyze-main.log`, SHA-256 `82708474758aa8d48817223aceb73132c26415bffc2b3475c54b6baad17f95c2`, rc0,
no issues.

Static-contract evidence on the transferred tree:
`/home/ubuntu/conversation-pages-static-main.log`, SHA-256
`222a800560a6dd9edb1747c95277ee4ebc14f5264b6abd0097be85455b5e6f10`, rc0, 68/68 tests.

Transferred Dart format evidence:
`/home/ubuntu/conversation-pages-format-main.log`, SHA-256
`783cb5ece59daa97a6615fe0fb68b183df3ba0b57cd51130b1c483d611068fd6`, rc0,
125 files checked with zero changes.

Documentation validation on the transferred tree:
`/home/ubuntu/conversation-pages-docs-main.log`, SHA-256
`843e2494915d774c36c17785968bb4ace147246868e56dfef0c1d9db6ed2e0fc`, rc0, `check_docs: clean`.

Canonical full gates on the transferred tree:
`/home/ubuntu/conversation-pages-gates-main.log`, SHA-256 `6c286608dfe4ce169d82396f21b3e685e0edf12edee52a470d28870b570d6121`, rc0,
`all gates passed`. Controlled pipeline and issue evidence remain to be
recorded before closure.

## Boundary

This validation covers open-history completion state in Mira and private-note
threads only. It does not implement forward gap filling for a jump larger
than one newest page; the correction conservatively keeps backward paging
available rather than claiming continuity. It does not change server
pagination, inference posture, merge authorization, or deployment state. The
reproductions use synthetic in-memory fixtures.
