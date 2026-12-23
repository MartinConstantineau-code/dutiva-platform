# Validation 0213: Invest account, Charter and mute pagination

## Defect and reproducible failure

Before the correction, each Invest synchronization read accounts, every Charter
version and every muted news source in one `PostgREST` response apiece and then
replaced the device's copy from those answers. `PostgREST` caps a response
independently of the client's requested limit, so a capped response silently
dropped server-held rows. For the Charter fixture, the dropped row was the
member's working draft; the public core then presented no draft to sign.

The pre-fix disposable PostgreSQL/PostgREST probe staged 1,001 synthetic
accounts, 1,001 Charter versions (1,000 signed or superseded versions plus the
target draft) and 1,001 muted sources. Each direct first response held exactly
1,000 rows and omitted its target. The real public Invest core then reported:

```text
"account_rows": 1000, "account_target_present": false
"charter_draft_id": null, "charter_target_present": false
"mute_rows": 1000, "mute_target_present": false
RuntimeError: capped Invest account/Charter/mute reads omitted server-held rows
rc:1
```

Pre-fix log: `/home/ubuntu/invest-accounts-prefix.log`, SHA-256
`b6266d53ab054614abb2f0ff574901a17f1310db0c49a37d1e0b256ef82cbf8b`.

## Root cause

The replacement-cache reads confused one successful response with a complete
collection. Accounts already had an ordering but no continuation cursor;
Charter versions had only version ordering; muted sources had no completion
ordering at all. None had an empty-page proof of completion.

## Correction

The core now has one creation-ordered keyset reader with a deterministic
tie-break. Accounts and Charter versions read complete ascending
`(created_at, id)` pages. Charter rows are then restored to the API's
version-descending order before the replacement cache is written. Muted news
sources read complete ascending `(created_at, source)` pages because the table
has no surrogate id; `(user_id, source)` is already unique and the read is
owner-scoped. Only an empty page ends a read; malformed or duplicated rows fail
closed before replacement. Headlines remain an intentionally bounded recent
read, and Charter decisions keep their explicit 200-row bound.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused standalone disposable PostgreSQL/PostgREST fixed log:
`/home/ubuntu/invest-accounts-live.log`, SHA-256
`8a3a08d8c48e22dd7d5f5beb008def9b82e5d2517bc8f1ef2da47fb76e8ed9b8`, `rc:0`.
Exact passing evidence:

```text
direct accounts/charters/mutes rows: 1000 each, targets absent
"account_rows": 1001, "account_target_present": true
"charter_draft_id": "ffffffff-0000-4000-8000-0000000000f2"
"charter_target_present": true
"mute_rows": 1001, "mute_target_present": true
```

Focused Rust regression: `/home/ubuntu/invest-accounts-rust-focused.log`,
SHA-256 `4e4d6e958d26200c73c137cf2c59dc3613c8c7412e2b07f13480c6cb4a453e40`,
1/1, `rc:0`. The regression uses equal `created_at` values and a source needing
percent-encoding, so the text tie-break is required and survives the query.

Mutation evidence: `/home/ubuntu/invest-accounts-mutations.log`, SHA-256
`42c712eb70648d92f1a13574187d2a18cefbd6c3ec7d510428a7d86026e84249`, `rc:0`.
All five targeted wiring mutations were detected: single-response accounts,
Charters and mutes; first-keyset-page-only continuation; and removal of the
tie-break. The byte-identical restored live and unit controls passed, including
the final-tree live control with every target present.

Static contracts in the transferred tree: `/home/ubuntu/accounts-static-main.log`,
SHA-256 `5ac9e813ead3993c1863ca09b41393a362a9fe7d371a6d5a721336ef9af88c98`,
57/57, `rc:0`. Documentation validation: `/home/ubuntu/accounts-docs-main.log`,
SHA-256 `8e5d3b0e1c9f217ec1e23431359079703af850f81dc70b24de81bed389464bcf`,
378 Markdown files clean.

Strict Rust evidence: `/home/ubuntu/invest-accounts-rust-strict.log`, SHA-256
`9fb7d6d23d424044f9f966bfd1b9ab6f1cea70baef09997194a0f40c92632d6c`, `rc:0`:
rustfmt check, strict all-products clippy and 1,199 passed/10 ignored tests.

Integrated repository harness evidence:
`/home/ubuntu/invest-accounts-integrated-live.log`, SHA-256 `96bb7e6ec29fd9c98c05aa5774352b4ee7156d269ae71d8e6cca44aec91f7b2c`, `rc:0`.
The real public core returned `account_rows:1001`,
`account_target_present:true`, `charter_target_present:true`,
`mute_rows:1001` and `mute_target_present:true` while every direct first page
capped at 1,000 without its target. The complete run also preserved the
existing row-sync, position/trade, check-up, market-price and Tally
pagination proofs.

Canonical full gates: first integration attempt `/home/ubuntu/gates-0213.log`,
SHA-256 `44d97c29f5998022d2ce2798b7efe859c72e7424c1ab352bed3aa5a1a3e37f6c`,
`rc:101`, exposed a real transfer defect: the text-key pagination regression
compiled in the JPEG XL feature composition while its paging test server did
not. The regression is now correctly gated to the Invest news feature, and the
exact failing composition passes (`/home/ubuntu/gates-0213-jxl-fix.log`,
SHA-256 `0e459938184c52538080236eb3a24cd1874d6b4f4310f041fe2aa74b94a2e0c4`,
`rc:0`).

Canonical full gates rerun: `/home/ubuntu/gates-0213-rerun.log`, SHA-256
`af4d826b35380a99d65a74a64919490b19ac19706bb3125099f91407b50cc2da`, `rc:0`,
ending in `linux native runtime: passed` and `all gates passed`.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers Invest accounts (`invest_accounts`), Charter versions
(`invest_charters`) and muted news sources (`invest_news_source_mutes`) as
replacement-cache reads. It does not claim complete history for intentionally
bounded cash events, headlines or Charter decisions; it does not yet validate
the separate large-watchlist news `in.(...)` URL shape. This is synthetic
disposable PostgreSQL/PostgREST evidence, not hosted Supabase, production
deployment or member-data evidence.
