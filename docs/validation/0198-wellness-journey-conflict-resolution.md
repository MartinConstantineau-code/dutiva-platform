# Validation 0198: Wellness journey-consent conflict resolution evidence

Date: 2026-12-22
Status: implemented; validation passed

## Scope

This validation covers the technical prerequisites for resolving a Wellness
journey-consent compare-write conflict without inventing the member-facing
resolution UX. It proves that the authoritative server choice is preserved
beside a conflicted local consent choice, that accepting that copy reconciles
locally without a network mutation, and that deliberately keeping the local
choice rebases it as a new operation. Because these switches control what Mira
may read, accepting a different authoritative choice must apply the same
privacy consequences as an explicit switch.

This is not a production migration, a server schema change, member-facing
resolution UX, or authorization to merge, deploy, activate hosted AI or change
privacy policy.

## Reproduction

Validation 0182 established the failure state: a stale offline journey-consent
choice was correctly refused as `sync_conflict`, but the encrypted local row
had no device-local copy of the authoritative server choice and the public
core had no resolution primitive. Before this correction the pre-fix tree
contained no journey server-copy capture, no `journey_use_server_part`, no
`journey_keep_local_part`, no migration 0079, no probe resolution mode and no
live reconciliation proof:

`/home/ubuntu/journey-resolution-prefix.log`
SHA-256: `00f1d224741ca3ef91c06965737b731ed71fb4ffab2278a49d31f341a66d255d`

## Root cause

The conditional-write fix correctly stopped silent last-writer-wins for the
four independent journey switches, but the pull kept no separate authoritative
choice for a conflicted part. A device therefore knew that its consent choice
was refused without having the server facts needed for explicit resolution.
Unlike journal, record or guide content, accepting the server's choice can
also change what Mira may read; a raw state write without the existing privacy
consequences would be incorrect.

## Correction

Migration 0079 adds device-local journey shadow columns and a read marker. The
post-conflict pull now keeps the authoritative choice and its exact per-part
server revision beside the conflicted local choice. The shadow never appears
as a second switch and is never written back implicitly.

The public Wellness facade now exposes two primitives through both binding
surfaces:

- `journey_use_server_part` accepts the authoritative choice last read without
  making a network mutation, then applies the same indexing, withdrawal or
  sharing consequences as an explicit switch when that choice changes the
  effective state;
- `journey_keep_local_part` reapplies the conflicted local choice over the
  authoritative revision last read, increments the local revision and mints a
  new operation id.

A further choice made while the conflict is unresolved still does not clear
the conflict or pretend the base was repaired.

Validation exposed one implementation defect before evidence was accepted:
factoring the existing privacy cascade into a helper initially reacquired the
encrypted store guard while the caller still held it, so the journey tests
deadlocked. The helper now receives the already-held store reference; the
focused tests complete normally. Strict clippy also required factoring the
copy-state row types. Mutation validation exposed a second evidence-harness
defect: the mutation script restored backups with their old timestamps, so the
final restored source could be treated as fresh while the last mutated test
binary remained current. The harness now refreshes the restored file timestamp;
focused product evidence was rerun against the corrected tree before
acceptance. The first canonical-gates attempt exposed one more integration defect: the extracted
privacy-cascade helper was compiled even for non-Wellness feature compositions,
where its journal-only imports and memory methods do not exist. It is now
feature-gated like its callers; `tool/check_product_features.sh` evidence is
required again before commit.

## Regression evidence

Prepared implementation patch, excluding this validation record:

`/home/ubuntu/journey-resolution-0198.patch`
SHA-256: `fae34ff874afd2f2d251f1b0bb10c646d6993bdc968b0933bd8a8caae5b6dd0c`

Migration idempotence passes 1/1 and the focused real-repository journey suite
passes 7/7 after the corrected tree was rebuilt:

`/home/ubuntu/journey-resolution-focused-test.log`
SHA-256: `b315f9e9d302b7be0744df3b071e2ad7af8aad05e291fb7e4641b61985ddef64`

Those tests prove that the shadow copy is captured after refusal, accepting it
restores the authoritative consent state without a new network mutation,
keep-local increments the local operation over exact server revision 4 and then
admits as server revision 5, a further unresolved choice remains conflicted
with the original operation identity, and accepting an open mood-chart choice
requeues the check-in state that Mira may read.

Live disposable PostgreSQL/PostgREST evidence passes end to end:

`/home/ubuntu/journey-resolution-live-postgrest.log`
SHA-256: `e717ca5fee256390f1f0335111b20b33e8281e24ed48c248fe67878e06de5542`

The exact final journey proof is:

```text
wellness core journey consent conflict-resolution probe: {"keep_local_allowed": false, "keep_local_part": "milestones", "use_server_allowed": true, "use_server_part": "mood_chart", "use_server_without_network_mutation": true} state=1|4|0|5
```

The state means the authoritative mood-chart choice is open with four server
receipts and no mutation added by use-server, while the deliberately kept local
milestones-closed choice was rebased and admitted as the fifth receipt. The
same live run also preserved the prior journal, record, guide, habit,
habit-tick, check-in and day-mode evidence.

Static contract evidence passes:

`/home/ubuntu/journey-resolution-static.log`
SHA-256: `774d1086a37de6d8b9e2865f12621648cb23ee1c9a1e8f5919ee23e907dcf70c`

The focused contract requires the migration/schema pair, copy capture, privacy
consequence reuse, conflict preservation, facade methods, both binding
surfaces, generated Dart/Kotlin/Swift clients, probe modes, core regressions
and live assertions. The complete static suite passes 41/41:

`/home/ubuntu/journey-resolution-static-all.log`
SHA-256: `cefb3d53842f1d9c08de2d9c90599234b245de74b17c94ee3ab6ab7343732854`

The Wellness migration contract and SQL-aware migration scanner both pass:

`/home/ubuntu/journey-resolution-migration-contract.log`
SHA-256: `bb6bbf16463d12461b33a13ea0ef0cab9bcc35b3f21d6aa6b0ea72308c128415`

Strict formatting and clippy pass:

`/home/ubuntu/journey-resolution-clippy.log`
SHA-256: `f2066ca264b9a8598ecd436c70919e1efe1acea4098ad2a13b5d82d67bc049ec`

Per-product feature-composition evidence passes after the feature-gate
correction:

`/home/ubuntu/journey-resolution-product-features.log`
SHA-256: `b4ac8b3b782ec677c1b6aef19f83c8d291dbd3ae9b313185e34cf02dd3798523`

Flutter-Rust bridge generation passes:

`/home/ubuntu/journey-resolution-frb.log`
SHA-256: `caab60ddef7add13d08b91755379f78f12f67e682f6262e9a8238d2ef1e96cf2`

UniFFI generation passes. Its formatter warnings are environmental only
(`ktlint` and `swift-format` are not installed); generation itself completed
and the generated source is the committed source:

`/home/ubuntu/journey-resolution-uniffi-regenerate.log`
SHA-256: `78decf4ab8b6fbfb0de6c74eba9e67c8c696664aba7c4be219637efae8b0553a`

The UniFFI dynamic library builds:

`/home/ubuntu/journey-resolution-uniffi-build.log`
SHA-256: `1b46512932c07c001279c91d134c0d5dab729d492276d885ec83058ff6db1814`

Kotlin/JVM binding evidence passes 33/33:

`/home/ubuntu/journey-resolution-kotlin.log`
SHA-256: `fcac95ead87e49710f04dbefb29090b93f2b5a82bd742914f0a140126832d541`

Swift binding evidence passes the 33-test core suite plus the six token tests:

`/home/ubuntu/journey-resolution-swift.log`
SHA-256: `b5e9abc8412ed63b3b781629567243a932e5b26ad2a1632f7568767f6dabf4d0`

Mutation evidence:

`/home/ubuntu/journey-resolution-mutations.log`
SHA-256: `6c59d66ccc66999400c6c1164ea2dc564c87090b40d7f51161aac0e3bf790367`

All six targeted mutations were detected and the tree was restored: omitting
the shadow-read marker, leaving the refusal marked after use-server, failing
to create a new local revision for keep-local, losing the exact server base,
allowing an unresolved newer choice to clear the conflict, and skipping the
privacy consequences when accepting the server choice.

## Full gates

The first canonical-gates attempt failed at `tool/check_product_features.sh`
because the extracted privacy-cascade helper was not feature-gated:

`/home/ubuntu/gates-0198-feature-composition-failure.log`
SHA-256: `e3d5524706b5f014bfb95e1f157a08d66c4112e77893754910a99e9f4062cb2b`

After that correction, canonical `tool/gates.sh` passed end to end, ending with
`linux native runtime: passed` and `== all gates passed`:

`/home/ubuntu/gates-0198.log`
SHA-256: `d4c80cc06f345c612ce49c1b9e2e21d8caa438df4c2d24523bc6ae64699bf4fe`

Final documentation validation is clean across 363 Markdown files:

`/home/ubuntu/docs-0198.log`
SHA-256: `d40bc03549461ce55edee950ba845d032869eb3f140cf579f884ee91cc496081`

## Boundaries

This is device-local encrypted-vault and disposable PostgreSQL/PostgREST
integration evidence. It is not physical-device evidence, not production
deployment evidence, not a production migration, and not member-facing
resolution UX. The exact member-facing Wellness conflict-resolution design
remains undecided and must not be inferred from these primitives. The privacy
semantics themselves are unchanged: opening or closing a journey part has the
same consequences as an explicit switch. No merge or deployment is authorized.
