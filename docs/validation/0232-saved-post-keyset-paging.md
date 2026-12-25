# Validation 0232: Wellness saved-post keyset paging

## Defect

`saved_posts()` read the member's private shelf through one PostgREST request
ordered by save time with `limit=200` and no continuation cursor. A shelf with
more than 200 server-held saves silently omitted older saved posts. The method
then read the posts, hold flags and save flags through unbounded `in` lists;
beyond the shelf cap, those reads could also exceed server collection or
request-path boundaries. Missing rows were not represented as pending,
conflicted or otherwise incomplete evidence.

## Reproducible failure

The regression fixture seeds 201 published posts and 201 member-owned save
rows. Before the correction, the real public Wellness core returned 200 rows
instead of 201:
`/home/ubuntu/saved-posts-prefix.log`, SHA-256
`f3ca97cec23694557b27cf6a02331ae465d4793e5143536133cc6cb3eda71b92`, rc101.

Disposable PostgreSQL/PostgREST reproduced the same defect through Auth,
JWT/RLS and the migrated Wellness schema. The direct capped shelf query
returned 200 rows with the oldest save absent, and the real public Wellness
core returned 200 posts instead of 201 with the oldest saved post absent:
`/home/ubuntu/saved-posts-live-prefix.log`, SHA-256
`941dc2150ba0b6d290fe3485da67d96573d852f99bb1d66adb54435621e6e5c8`, rc1.

## Root cause

The shelf read treated an explicitly limited ordered response as the complete
collection. It had no stable scan key independent of display order, no terminal
empty-page proof, and no malformed, duplicate or nonascending pagination
validation. Save time is display order, not a sufficient scan key by itself;
for one member the immutable UUID `post_id` is unique in
`community_saves(post_id, member_id)` and is the appropriate complete-scan key.
The downstream post and flag reads also treated one `in` list as safe at any
size.

## Correction

`saved_posts()` now reads member-owned save rows in ascending `post_id` keyset
pages limited to 200 rows, applying `post_id=gt.<cursor>` until an empty
terminal page. It validates canonical lowercase UUID cursor keys and RFC 3339
save timestamps, fails closed on malformed, duplicated or nonascending paging
evidence, and only then sorts the complete row set locally by newest save and
post id. Published post rows, hold flags and save flags are read in bounded
100-id batches so one batch stays below the server collection cap and the
request-path boundary. Removed or expired posts still leave the shelf quietly.
The correction does not change posting, holding, saving, moderation,
authorization or privacy boundaries.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/saved-posts-focused.log`, SHA-256
`96573f322963793a2a35e37db3b3c8d4556e1aa61ea94c7e3f84beeb0ad2da3f`, rc0:
the capped shelf regression, malformed-evidence fail-closed regression and
duplicated-evidence fail-closed regression pass. The capped regression also
requires the terminal empty-page read after the highest scan key.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/saved-posts-live.log`, SHA-256
`75c7c139aaca74147ac9a69e94132e4b80ea87de1ab4cbd33f70fa635626e09d`, rc0.
The real public Wellness core returned all 201 saved posts, including the
oldest save omitted before the correction, in newest-save order with every
post marked saved.

Mutation evidence:
`/home/ubuntu/saved-posts-mutations.log`, SHA-256
`98c2e6602c36f967b626dad1fac341eb0e440ce71750dd20469a9e2a9bd3c778`, rc0:
4/4 compile-valid product mutations were detected, corrected controls passed,
and the edited Rust source file was restored byte-exactly. The mutations
separately disabled the keyset cursor, kept only the first page, accepted
uppercase cursor evidence and disabled pagination-evidence validation.

Static-contract evidence:
`/home/ubuntu/saved-posts-static-main.log`, SHA-256
`16c631b8e0a8f3343d55dbe25d59219b3b983a45879282fe5312d8c46cd2a53e`, rc0,
75/75 tests on the transferred main tree.

Documentation validation:
`/home/ubuntu/saved-posts-docs-main.log`, SHA-256
`675f050d027a5282a833422a042fba3d00279e1fefcbf2da3105a2b30dcee3dd`, rc0,
397 Markdown files clean.

Transferred focused regression confirmation:
`/home/ubuntu/saved-posts-focused-main.log`, SHA-256
`300a9a0f5b853051f25ae34ec3fdde6b3f0e44fd2ab716d5db26daf222780538`, rc0,
3/3 saved-post regressions.

Strict Rust evidence:
`/home/ubuntu/saved-posts-rust-strict-final.log`, SHA-256
`091b93c912dc579d415282032ad63bd876584a6f4f82ceaad074ec673773950c`, rc0:
`cargo fmt --check`, `cargo clippy --workspace --all-targets -- -D warnings`
and `cargo test --workspace` pass; 1,260 first-library tests pass and 13 are
ignored environment/live drills.

Canonical full-gates evidence:
`/home/ubuntu/0232-0233-gates-main.log`, SHA-256
`4ad2c35e8f26e355813fc91c054702f5c7b73355f01b9736e859dcee7fa86fb8`, rc0. The one canonical run covered the batched validations
0232-0233, including the required browser matrices and native Linux runtime
drill.

Controlled pipeline:
[`3243066999`](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3243066999)
passed 39/39 executable jobs; manual `voice-tuning` and `voice-local` were
not run. Docker Hub rate-limited image pulls after local cache pruning;
the exact pinned images were restored through the immutable mirror digests
and only those infrastructure-failed jobs were retried. Issue evidence is posted as issue #3 note
`4567188504`.

## Boundary

This validation covers only the Wellness saved-post shelf collection read and
its dependent post/flag evidence reads. It does not change posting, holding,
saving, moderation, blocking, note requests, authorization, encryption or
server-side constraints; does not deploy a migration; and does not authorize
merge/release. Multi-request keyset paging is complete but not snapshot isolation. Fixtures are synthetic and disposable.
