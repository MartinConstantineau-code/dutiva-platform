# Validation 0243: deployment revision object-ID documentation

Date: 2026-12-24

## Scope

This validation corrects a deployment-documentation defect found during the
final review of validations 0239–0242. It is documentation and static-contract
evidence only: no deployment input, release variable, product runtime or
production system changed.

## Reproduction and root cause

Validation 0189 correctly changed the deployment checkout controls to accept
both SHA-1 and SHA-256 Git object IDs, because the sibling deployment-input
repositories use Git's SHA-256 object format. One earlier paragraph in
`docs/wiki/Build-and-Toolchain.md` still said the assembly recorded “exact
40-character revisions” for every source input. That contradicted the actual
SHA-256 sibling inputs and the later paragraph on the same page.

The pre-correction repository diff is preserved at
`/home/ubuntu/0243-doc-prefix-diff.log`, SHA-256
`d5d20c58ac9c041790f74c42e5346c1a4ca0dd131539eb994bc2ab199cbe18f2`. It shows
the incorrect 40-character-only wording and its correction in the working tree.

## Correction

The wiki now says the assembly records exact full 40- or 64-character commit
object IDs. `tool/ci_static_contracts_test.py` now rejects both loss of that
wording and regression to the 40-character-only claim, alongside the existing
executable deployment-input object-format contract.

## Regression evidence

Final static contracts: `/home/ubuntu/0239-0243-static-main.log`, SHA-256
`3ceba97c95fe527bdd3de3440f0a65c5a98d72fa3e0bfd0bf11ab92d8ae978b3`, rc0,
85/85 tests passing.

Final documentation validation: `/home/ubuntu/0239-0243-docs-main.log`,
SHA-256 `b8213b249cac9d8f48a0c4d8d86111c682716ad4a92edf46aab3dc3998fca9c5`,
rc0, clean across 408 Markdown files.

The combined validations 0239–0242 canonical full-gates run passed before this
documentation-only correction with `/home/ubuntu/0239-0242-gates-main.log`,
SHA-256 `49c302ec40c00e72516357a05ad65a1e1d18189e17115b0d48ab1a2ac7e94d15`,
rc0 and `== all gates passed`. Because this slice changes only Markdown facts
and a static documentation assertion, the final static and documentation
validation above is the applicable additional evidence; no product runtime
assertion was weakened or skipped.

Controlled pipeline: [3244169744](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3244169744)
succeeded on commit `88ce8f248ec15b31f759519827c15a2cecbe12e9` with 39
successful executable jobs; the two manual voice jobs were not run. The
ephemeral Docker runner was then paused/inactive. Issue evidence:
[issue #1 note 4569349128](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/1#note_4569349128).

## Boundaries

This is not staging deployment evidence, release-input review, protected
variable configuration, production deployment or merge authorization. The
release decision to choose and protect exact sibling object IDs remains open.
