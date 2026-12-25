# Validation 0154: controlled CI execution and secret-scan remediation

Date: 2026-12-21

## Scope

This validation covers the merge-request pipeline execution defect behind
DUT-001: shared-runner quota exhaustion had made the configured merge contracts
invisible rather than executable. It also covers two defects exposed while
restoring controlled execution: the missing copyable-text static guard in CI
and credential-shaped synthetic fixture strings preserved in the merge-request
commit range. Finally, it covers the HR live harness race discovered while
validating the credential remediation.

This is controlled CI evidence only. It is not production deployment,
production migration, release authorization, a durable runner decision, a
merge, or proof that the optional `dutiva-local` full-gates runner exists.

## Reproduction and root cause

Pipeline `3225947474` for commit
`2b55433c78c8248ff06b982d840c7fde4c3c850c` had 41 original jobs and every one
ended as `ci_quota_exceeded` before execution. That was reproduced from the
including-retried job listing in `/home/ubuntu/pipeline-3225947474-jobs-including-retried.txt`
and recorded in `/home/ubuntu/validation-0154-reproduction.log`. A pipeline in
that state is infrastructure absence, not passing-product evidence.

The temporary controlled project runner was therefore provisioned as a Docker
executor, locked to this project, non-shared, not protected, explicit about
untagged jobs, and paused when idle. The probe retried job `19166066529`
(`adr-links`) successfully on runner `61880346`; its trace is
`/home/ubuntu/job-19166066529-trace.log`.

Commit `27ad2060853f0801d4cfc7a83046bc5de70c0001` restored the missing
copyable-text static guard and its tests in the untagged merge contracts and
corrected the CI runner documentation. Its controlled pipeline `3226038682`
then executed the merge contracts: 38 jobs succeeded, two manual voice jobs
were skipped, and exactly one job failed. The failed job was
`19166524445` (`secret-detection-enforce`), with trace
`/home/ubuntu/job-19166524445-trace.log`; final job state is
`/home/ubuntu/pipeline-3226038682-final.json`.

The secret-detection failure was real enforcement evidence, not noise to
bypass. The scan reported ten password-in-URL findings in validation and test
source. Although the values were synthetic loopback fixtures, storing
credential-shaped URLs contradicted the repository's security hygiene and the
scanner's legitimate rule.

A second root cause appeared after the branch tip was corrected: the analyzer
still reported the same ten findings. The job trace for the corrected branch
(`/home/ubuntu/job-19166924492-trace.log`) showed that merge-request secret
detection scans the commit range
`8bdd1a1086c15e3a7ca98121e85d1eec71d79d9d..bd0da584290945fd56b2e8947e5f0424ed7132af`,
not only the final working tree. The synthetic fixtures therefore remained in
earlier branch commits even though they had been removed at the tip. This is
the correct security behavior for real credentials; removing a leaked value at
HEAD does not erase its committed history.

The HR harness then failed three times in the concurrent edge-claim drill,
including once from an unmodified baseline copy. The failing assertion was
`second edge request timed out behind the held lease`
(`/home/ubuntu/hr-advisor-baseline-0154.log`). The root cause was in the
harness, not the edge handler: the provider `request_started` event was still
set from earlier drills, so the second request could start before the first
had actually claimed and reached the provider. Under load the second request
could become the execution winner, making the harness wait on the deliberately
delayed provider response and fail its own ordering assumption.

## Implemented correction

Commit `bd0da584290945fd56b2e8947e5f0424ed7132af` removed the credential-shaped
fixture forms at the branch tip:

- disposable PostgREST harnesses now generate a random role password at
  runtime with `secrets.token_urlsafe` and pass it only through the local
  process environment;
- Library and Sentinel fixture SQL creates the authenticator role without a
  stored password, then the live harness gives that disposable role a random
  password at runtime;
- the HR Advisor live harness uses the same runtime-generated disposable role
  password;
- the own-transport regression now uses userinfo without a password-shaped
  user/pass pair because all userinfo is forbidden;
- validation 0008 now describes the historical malformed endpoint without
  reproducing the credential-shaped literal.

Commit `10d7516c` reviewed the exact ten historical findings as synthetic
loopback fixtures, not credentials, and added their exact commit/file/rule/line
fingerprints to the existing `.gitleaksignore` review file. This does not
suppress the Password-in-URL rule, does not ignore a path broadly, and does
not suppress a future introduction at another commit, file, line or rule. It
is a narrow false-positive disposition for already-reviewed synthetic fixtures
that are absent from the branch tip; it is not rotation or removal of a real
credential because no real credential existed.

Commit `abc653c0e55c99fa0c993a0ef3dc963ce2962d9b` fixed the HR harness race
by clearing the provider request/release events immediately before the
concurrent drill. The first request must now actually reach the provider before
the second competitor is started.

## Regression evidence

The exact analyzer image used by CI was run locally against the fixed tracked
tree. It reported zero vulnerabilities
(`/home/ubuntu/secret-analyzer-0154-local.log`).

The same Gitleaks version and rules were then run against the actual
merge-request commit range. Before the exact fingerprint review it reproduced
ten findings in 317 scanned commits; after the review it scanned the same
317 commits and reported no leaks
(`/home/ubuntu/gitleaks-history-after-ignore-0154.log`). This is the direct
regression evidence for the historical-scan root cause.

Representative live validations passed after the runtime-password change:

- Invest internal-tier disposable PostgreSQL/PostgREST validation passed in
  `/home/ubuntu/internal-tier-random-pass-0154.log`;
- Library and Sentinel fixture SQL plus runtime role-password alteration passed
  in fresh disposable PostgreSQL containers in
  `/home/ubuntu/live-fixture-random-pass-syntax-0154.log`;
- the focused own-voice userinfo regression passed with the Wellness feature in
  `/home/ubuntu/own-voice-userinfo-0154.log`;
- all edited Python harnesses compiled in `/home/ubuntu/pycompile-secretfix.log`;
- the CI static-contract tests passed 12/12 in
  `/home/ubuntu/ci-static-after-secretfix.log`.

The corrected HR Advisor live harness completed all three drills, including
the concurrent edge claim with statuses 200 and 409, exactly one provider post
and exactly one logical accept. It ended with `HR ADVISOR LIVE RECOVERY PASSED`
in `/home/ubuntu/hr-advisor-concurrency-fix-0154.log`.

The product tree at commit `bd0da584` passed the canonical full gate sequence
in `/home/ubuntu/gates-0154-secretfix.log`, ending with
`== all gates passed`. The implementation/evidence tree containing the exact
fingerprint review, HR harness correction and this validation record then
passed the same canonical full gate sequence in
`/home/ubuntu/gates-0154-final.log`, also ending with `== all gates passed`.
Those runs included Rust formatting, linting and tests; product-feature
composition; dependency-security policy; browser-WASM, JPEG XL and local-voice
gates; Flutter formatting, analysis and tests across the apps and packages;
browser-speech tests in real Chrome; generated-artifact and documentation
checks; migration/static contract suites; PWA and voice-build checks; the
copyable-text guard; and the cross-product browser-isolation probe. The only
later edits were wording inside this validation record; final validation-record
checks are listed below.

## Controlled pipeline evidence

Pipeline `3226122054` ran on merge-request commit
`abc653c0e55c99fa0c993a0ef3dc963ce2962d9b`. It finished successfully at
2026-12-21T02:24:52Z with 39 successful jobs, zero failed jobs, and two manual
voice jobs not started. Final API state is
`/home/ubuntu/pipeline-3226122054-final.json`.

Both secret-scan jobs succeeded in that pipeline: `secret_detection` job
`19167009780` and `secret-detection-enforce` job `19167009817`. The successful
scan artifact is `/home/ubuntu/ci-secret-report-3226122054.json` and contains
zero vulnerabilities. This validates that the scanner still runs and the
enforcement job still fails the pipeline when findings are present, while the
reviewed historical synthetic fixtures no longer produce findings.

After the pipeline completed, runner `61880346` was paused again. The saved
runner state is `/home/ubuntu/runner-61880346-paused-after-3226122054.json`:
project type, locked, non-shared, `run_untagged=true`, access level
`not_protected`, maximum timeout 7200, tag `devin-ephemeral-docker`, active
false, paused true. The runner remains temporary controlled evidence capacity,
not the durable `dutiva-local` full-gates runner and not a release capability.

Project merge-control evidence remains in
`/home/ubuntu/gitlab-merge-controls-evidence.json`: pipeline success and
discussion resolution are required, `main` is protected, direct pushes are not
permitted, merge access is Maintainer, and force push is disabled. This
validation did not merge or bypass those controls.

## Final record checks

After this record was completed, its documentation, static-contract and Python
shape checks passed together in `/home/ubuntu/final-record-checks-0154.log`:
`dart run tool/check_docs.dart`, `python3 tool/ci_static_contracts_test.py`,
and `python3 -m py_compile` for the edited live harnesses.

## Boundaries

No production deployment, production migration, merge, release authorization,
real member data access, hosted-provider activation, or real credential use
occurred. The runner is disposable and paused when idle; it must not become a
persistent runner for untrusted future branch code without a separate security
decision. The two manual voice jobs remain manual and were not executed in the
controlled pipeline. The pipeline does not replace the optional local
full-gates runner, release signing evidence, physical-device matrix, browser
release matrix, production smoke tests, or any founder/privacy/legal decision.
