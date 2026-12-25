# Validation 0210: Invest check-up collection pagination

## Defect and reproducible failure

Before the correction, each Invest synchronization read check-ups, goals, scan
topics and alert rules in one unordered-or-singly-ordered response apiece and
then replaced the device's complete cache from that answer. `PostgREST` caps a
response independently of the client's requested limit, so a capped response
silently dropped server-held rows.

The pre-fix disposable PostgreSQL/PostgREST harness staged 1,001 synthetic rows
in each collection while each direct first page held exactly 1,000 rows. The
real public Invest core then reported:

```text
"checkup_rows": 1000, "checkup_target_present": false
"goal_rows": 1000, "goal_target_present": false
"topic_rows": 1000, "topic_target_present": false
"rule_rows": 1000, "rule_target_present": false
RuntimeError: complete Invest check-up collection paging omitted server-held rows
rc:1
```

Pre-fix log: `/home/ubuntu/invest-checkups-prefix.log`, SHA-256
`72e86d4418ab096d37418be295dff7209dcdddccdd35e53f64beabca1278b33c`.

## Root cause

The replacement-cache reads confused one successful response with a complete
collection. There was no deterministic tie-break or continuation cursor, and no
empty-page proof of completion.

## Correction

The four current-state collections are read through complete ascending
`(created_at, id)` keyset pages. `created_at` is selected only as pagination
evidence and ignored by the product row models. Only an empty page ends a read;
malformed or duplicated rows fail closed before the replacement cache is
written. Historical/operational collections that were deliberately bounded
remain bounded: answers, alerts, rule runs and check-up events are unchanged.

No public product facade API changed; binding regeneration was not required.

## Evidence

Fixed repository-owned disposable PostgreSQL/PostgREST log:
`/home/ubuntu/invest-checkups-live.log`, SHA-256
`c81a0ac8d9ffc2404c1ec600be438e8a62992388032c72cea08c5ded72f5e771`, `rc:0`.
Exact passing evidence:

```text
"direct_rows": {"checkups": 1000, "goals": 1000, "rules": 1000, "topics": 1000}
"checkup_rows": 1001, "checkup_target_present": true
"goal_rows": 1001, "goal_target_present": true
"topic_rows": 1001, "topic_target_present": true
"rule_rows": 1001, "rule_target_present": true
```

The same harness also reran the pre-existing exact-retry, key-conflict,
device-order, tombstone, legacy-compatibility, real-core lost-response,
positions/trades pagination and internal-tier export evidence.

Focused Rust regression: `/home/ubuntu/invest-checkups-rust-focused.log`,
SHA-256 `26706b98d86ce089492c6473c513e2e096c5ed29f066a66cf9e4f08a6e5b83dd`,
1/1, `rc:0`.

Documentation validation: `/home/ubuntu/checkups-docs-main.log`, SHA-256
`0cb49a8d7d3cc5bc24ea426a19fd9da3b6f2a9e9f3c490c2a85bce3d1b879d43`, 375
Markdown files clean, `rc:0`.

Migration contract evidence: `/home/ubuntu/checkups-migration-main.log`,
SHA-256 `1ed458c54b24c174107a7806b9a549f60cd6a2a22d9c3a0c61c4f385cac94454`,
`rc:0`.

Mutation evidence: `/home/ubuntu/invest-checkups-mutations.log`, SHA-256
`2876fe525509f9de87bbfc6962b949b5b7c803fce3c8d4e19caeb257e2c2354f`, `rc:0`.
All four targeted wiring mutations were detected: first-page-only check-ups,
goals, topics and rules. The byte-identical restored control passed.

Static contracts: `/home/ubuntu/checkups-static-main.log`, SHA-256
`888c07448802c2fb8266bd2643f21980bd2982cf3786f332fef43fe80c6265ac`, 54/54,
`rc:0`. One earlier static attempt ran while a mutation fixture had temporarily
reverted the source; that artifact was discarded and the passing result above
was rerun only after byte-identical restoration.

Strict Rust evidence: `/home/ubuntu/invest-checkups-rust-strict.log`, SHA-256
`71f5454da811e08e2f4ab767ea98c1cade591a1e54952946dbea132d924bd740`, `rc:0`:
rustfmt check, strict all-products clippy and 1,196 passed/10 ignored tests.

Canonical full gates: `/home/ubuntu/gates-0210.log`, SHA-256
`47b34981038cd9a40bb8ddd0f93a0a11d331d86d9f6c1736482b0a40056dab78`, `rc:0`,
ending `== all gates passed`. The run included strict Rust, dependency and
browser/WASM/native-runtime gates, 24/24 browser recovery coverage and the
required Linux native runtime proof.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers check-ups (`invest_theses`), goals
(`invest_goals`), scan topics (`invest_scan_items`) and alert rules
(`invest_strategies`). It does not claim complete paging for Invest accounts,
Charter versions, news source mutes, Mira/Tally collections or other product
reads. Answers, alerts, bot runs and thesis events retain their documented
recent-history limits. This is synthetic disposable evidence, not hosted
Supabase, production deployment or member-data evidence.
