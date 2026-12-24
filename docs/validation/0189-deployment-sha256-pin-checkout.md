# Validation 0189: SHA-256 deployment pin checkout

Date: 2026-12-22

## Scope

This validation covers the production deployment input boundary for the three
sibling web-source repositories. It verifies that an exact reviewed Git object
ID can be fetched and checked out without a moving branch, including the
SHA-256 object format those repositories actually use. It is not a production
deployment, a staging deployment, a release review, or authorization to set
production release variables.

## Reproduction

The current sibling repository heads are 64-character Git object IDs:

```text
hr       adfdd4c2638905552928efc61803865b1e7c5ca21b39f4ea33a20b91243235ea
wellness a8322dc55570972d9074c41d4f711e61d40e6b3995dca623f53147bea861a671
invest   280961b845e6eaa2ae3e854748620ae0934649922b42c1f67fc6493cee625ad6
```

The fact log is `/home/ubuntu/deploy-sha256-sibling-facts-prefix.log`
SHA-256: `abf1eda2dbf1343deb3b8d184062aab43f7e9f25f196bfd84b629c07888d3b3e`.

Before the correction, a clean disposable Git repository initialized with
`--object-format=sha256` produced a 64-character commit ID but was rejected by
`tool/verify_source_revision.sh` as having “no immutable commit revision”:

```text
length=64
verify_source_revision: fixture has no immutable commit revision
rc=1
```

Log: `/home/ubuntu/deploy-sha256-prefix.log`
SHA-256: `79ec1a29f0b06f5717549585e114a35333ca0bb80963a11085cc7cd894f554a9`.

## Root cause

The deployment tooling treated “immutable Git commit” as synonymous with a
40-character SHA-1 object ID. The deployment job also initialized a default
SHA-1 repository before fetching. Git SHA-256 repositories use 64-character
object IDs and require a SHA-256 object-format worktree before the exact pin
can be fetched. The input remained immutable; the tooling's object-format
assumption was wrong.

The existing unit fixture used only a default SHA-1 repository, so the defect
was invisible even though the real sibling repositories use SHA-256.

## Correction

`tool/verify_source_revision.sh` now accepts exactly a full lowercase 40- or
64-character Git object ID. It still rejects dirty, unversioned or malformed
inputs.

The production job now uses `tool/checkout_pinned_source.sh` rather than an
untested inline shell function. The script:

1. accepts only a full lowercase 40- or 64-character object ID;
2. initializes the matching SHA-1 or SHA-256 object format;
3. refuses to reuse an existing input directory;
4. fetches exactly the pinned object with depth one;
5. checks out `FETCH_HEAD` detached;
6. requires `HEAD` to be byte-identical to the pin; and
7. requires the pinned object to be a commit.

`tool/gates.sh` and `AGENTS.md` now include the deployment immutability and
Vercel deployment state-machine tests, so these controls are executable local
merge evidence as well as shared-runner CI jobs. The wiki records the SHA-256
pin format and fail-closed checkout behavior.

## Regression evidence

Focused deployment immutability suite:

`/home/ubuntu/deploy-immutability-focused.log`
SHA-256: `9df74777e7924dd9e042566c59176de25d624c3bb2fe4a9934ec9bb690dd310b`

The suite passes with clean SHA-1 and SHA-256 inputs accepted and dirty,
unversioned, malformed, reused and mutable inputs rejected. It also exercises
the existing protected assembly behavior: committed input revision manifests,
post-build tamper detection, dirty input refusal and build-time mutation
refusal.

Vercel deployment state-machine tests:

`/home/ubuntu/deploy-vercel-tests.log`
SHA-256: `2ea2f3fb095fb9fdcd4704132f42872e1560e2b8ff1075f8f541fd6da1a8859f`

Four tests passed.

Static CI/gate contract suite:

`/home/ubuntu/deploy-static.log`
SHA-256: `12df6008990e038585b65e82ed414a7bcbb22acd431a09e5e31425f59cc294ef`

Thirty-five tests passed. The deployment contract requires both immutability
test commands in local gates, shared-runner CI and `AGENTS.md`; requires the
40/64-character object-ID shapes, object-format selection, exact-head check,
commit-object check and reused-input refusal; and requires exactly three
production sibling checkout invocations.

## Real sibling integration evidence

The corrected script fetched the current exact heads of all three real
sibling repositories without authentication or deployment. Each checkout had
the exact pinned `HEAD`, object format `sha256`, and zero dirty status lines:

`/home/ubuntu/deploy-sha256-real-fetch.log`
SHA-256: `d8ca7abf83b5d721a53369368a2d7c885fe4ddb9afa0845cd6d8a72b7044ea1a`

This is transport/object-format evidence only. It is not a review or approval
of those heads for release.

## Mutation evidence

`/home/ubuntu/deploy-mutations.log`
SHA-256: `a7e1d3f0464a8eea876d4c537e3491115cfc0fc062ed70d0f91036d11d6c926b`

Four targeted mutations were detected:

1. removing SHA-256 revision-shape acceptance;
2. removing SHA-256 object-format selection;
3. removing exact-`HEAD` verification;
4. removing the reused-input-directory refusal.

All mutated files were restored byte-exact; the log records matching original
and restored SHA-256 hashes.

## Boundaries and remaining decisions

- No production deployment, staging deployment, production migration or merge
  occurred.
- The protected `DUTIVA_DEPLOY_*_SHA` variables are still release inputs and
  were not set by this validation. Choosing and protecting the reviewed
  release object IDs remains a release decision.
- Fetching the current sibling heads proves only that the corrected mechanism
  works with their real SHA-256 repositories; it does not mark those heads as
  reviewed or approved.
- The fact log records that the sibling projects currently report
  `only_allow_merge_if_pipeline_succeeds=false` and unresolved-discussion
  enforcement false. Exact immutable pins reduce exposure to moving branches,
  but the appropriate review process for those repositories remains a founder
  or release-governance decision; this validation does not change those
  project settings.
- Staging reproducibility, release-SHA signing checks, production smoke
  evidence and explicit release authorization remain outside this slice.

## Final tree checks

Canonical full gates on the final source tree passed with rc 0 and
`== all gates passed`.

Log: `/home/ubuntu/gates-0189.log`
SHA-256: `7749c92aa858ab8d3c7d88eee9603ebff7f5a13d2fc169886093a1877a655a50`

Controlled CI and the final commit hash are recorded on the linked issue
after push.
