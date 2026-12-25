# Validation 0172: controlled local shell-runner gates

Date: 2026-12-21

## Scope

This validation covers the first controlled execution of the repository's
`dutiva-local` full-gates jobs on a temporary project-locked shell runner. It
is evidence that the shell-runner path can execute the real `tool/gates.sh`
Rust and Dart/browser suites under CI control. It is not a durable runner
decision, production deployment, release authorization, merge evidence or
physical-device evidence.

## Reproduction and root cause

The first controlled shell-runner attempts failed before repository checkout:

- `gates-rust` jobs `19189653643` and `19189829972`;
- `gates-dart` jobs `19189653644` and `19189830195`.

Each trace ended after the hostname and CPU probe with
`prepare environment: exit status 1` and GitLab Runner's shell-profile hint;
the traces are `/home/ubuntu/job-19189653643-failed-prepare-trace.log`,
`/home/ubuntu/job-19189653644-failed-prepare-trace.log`,
`/home/ubuntu/job-19189829972-failed-prepare-trace.log` and
`/home/ubuntu/job-19189830195-failed-prepare-trace.log`.

The root cause was the host login-shell logout hook, not a product gate.
GitLab Runner's shell executor starts login Bash and its generated scripts
enable `errexit`. Because the runner process itself has no `SHLVL`, the job
shell is level 1 and reads `/home/ubuntu/.bash_logout` when it exits. The
host's historical logout hook ran `/usr/bin/clear_console -q` whenever
`SHLVL` was 1. That command returns 1 without a TTY. Under the generated
script's active `errexit`, the logout-time failure turned even an explicit
successful script exit into shell status 1.

The exact mechanism was reproduced in isolation in
`/home/ubuntu/shell-runner-logout-reproduction-0172.log`:

```text
probe: printf "set -o errexit\nexit 0\n" | HOME=<isolated> SHLVL=0 bash --login
pre-fix .bash_logout status: 1
tty-guarded .bash_logout status: 0
clear_console status: 1
```

A simpler shell probe without `errexit` did not reproduce the failure, which
is why the generated-script shell mode mattered. The correction was to keep
the logout hook but guard it with `[ "$SHLVL" = 1 ] && [ -t 1 ]`, so it only
clears a real terminal. No CI gate or product test was weakened.

The runner's configured isolated `HOME` is exported inside job scripts; it
cannot prevent login-shell startup/logout files in the runner account's real
home from being read before those scripts begin. That is why the host profile
itself had to be corrected.

## Controlled runner configuration

Temporary shell runner `61930020` (`devin-ephemeral-shell-d4b006a5`) was
registered as a project runner, locked to this project, non-shared,
`run_untagged=false`, `access_level=not_protected`, maximum timeout 7200 and
tagged `dutiva-local`. Its builds and caches are isolated under
`/home/ubuntu/gitlab-runner-shell`, and its injected environment uses the
canonical local toolchain paths. The redacted configuration is
`/home/ubuntu/shell-runner-config-redacted-0172.toml`; the live config and
runner token remain local mode `0600` and are not copied into this record.

Project variable `DUTIVA_LOCAL_RUNNER=1` was set only for the controlled run
so the `.local-gates` rules in `.gitlab-ci.yml` would include `gates-rust`
and `gates-dart` in pipeline `3229391626`.

## Regression evidence

The retried jobs then executed the real gates on commit
`ae6c67a2079c41db91b4f4d7755b248108675628`:

- `gates-rust` job `19189861577` succeeded on runner `61930020` in
  912.308 s. Its evidence excerpt is
  `/home/ubuntu/job-19189861577-rust-evidence-excerpt.log`; it ends with
  `== all gates passed` and `Job succeeded`.
- `gates-dart` job `19189861979` succeeded on runner `61930020` in
  2854.602 s. Its evidence excerpt is
  `/home/ubuntu/job-19189861979-dart-evidence-excerpt.log`; it includes
  browser recovery coverage count 24, unsupported-setup coverage count 24,
  partial-erasure coverage count 3, then `== all gates passed` and
  `Job succeeded`.

Pipeline `3229391626` finished successfully at the same commit. Its final
current-job listing in `/home/ubuntu/pipeline-3229391626-final-jobs.json`
has 41 successful jobs and two manual voice jobs not started; no current job
failed. The including-retried listing in
`/home/ubuntu/pipeline-3229391626-jobs-including-retried.json` preserves the
four earlier prepare-environment failures as retried evidence rather than
hiding them. Pipeline metadata is
`/home/ubuntu/pipeline-3229391626-final.json`.

This pipeline also completed validation 0170's controlled CI requirement.
The browser-erasure validation itself is recorded in
`0170-browser-vault-erasure-failure.md`.

## Cleanup evidence

After completion, both controlled runners were paused through the GitLab API:

- Docker runner `61880346`: `/home/ubuntu/runner-61880346-paused-after-3229391626.json`;
- shell runner `61930020`: `/home/ubuntu/runner-61930020-paused-after-3229391626.json`.

Both records show `active: false` and `paused: true`.
`DUTIVA_LOCAL_RUNNER` was then deleted; the follow-up read returned 404, so
future pipelines will not wait on the temporary runner or expose branch code
to it accidentally.

## Boundaries

This is temporary controlled evidence only. It does not satisfy the separate
durable local-runner availability decision, reviewed protected SHA pins,
staging reproducibility, release-SHA signing checks, real-device matrix,
production smoke evidence or merge authorization. The runner remains paused
and must not be used for untrusted future branch code without a separate
security decision. No production deployment, migration, real member data,
hosted AI provider or merge occurred.
