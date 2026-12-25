# Validation 0193: native Linux runtime drill is a required gate

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

This validation closes the evidence-execution gap left after validation 0190:
the real Linux native key-store runtime drill existed and passed, but the full
local gate path did not execute it. The correction wires the drill into the
non-quick Dart/full gates and into the documented required gate list. It does
not change the harness, key-store behavior, production deployment, production
migration or member data handling.

## Reproduction

Before the correction, neither `tool/gates.sh` nor the required gate list in
`AGENTS.md` contained `linux_native_runtime`; the static contract suite also
had no wiring assertion:

`/home/ubuntu/native-gate-prefix.log`
SHA-256: `5c9502123cc165b8482da61f9ff1577ff7e720b261b6d36fbdacfa957cd88c96`

Consequently a regression could remove or bypass the real Linux runtime drill
while ordinary gates still passed.

## Root cause

Validation 0190 correctly prioritized proving and fixing the product behavior
with a disposable session bus, home directory and Secret Service keyring. The
harness was intentionally not wired before its runtime cost and service
requirements were understood. Once the harness proved self-contained on the
Linux full-gates machine, leaving it manual-only became an execution defect:
release evidence depended on an operator remembering a separate command.

## Correction

`tool/gates.sh` now runs `bash tool/linux_native_runtime.sh` in the non-quick
Dart/full gate path, after the browser-vault matrices. `AGENTS.md` lists the
same command so the documented gate list and executable script stay together.
The static contract suite requires both the executable wiring and the
documented required-gate entry.

Because `gates-dart` on the project shell runner invokes `tool/gates.sh
--dart` in non-quick mode, the same wiring is exercised by controlled GitLab
CI whenever the approved local runner is active. The command itself creates a
disposable home, session bus and Secret Service keyring; it does not use the
developer keyring or application data.

## Regression evidence

Static contract suite:

`/home/ubuntu/static-0193-fix.log`
SHA-256: `c9b2e4fadbbdcd5789f7830c0eef75db73a0d07174591c569b107953d6d3cedf`

Thirty-six tests passed.

Mutation evidence:

`/home/ubuntu/native-gate-mutations.log`
SHA-256: `47abcdc65e358ee4a8c18697b7b811901355aee57af97066df637522deec2f40`

Three targeted mutations were detected and the files were restored byte-exact:

1. removing the executable native-runtime command from `tool/gates.sh`;
2. omitting the command from the documented required gate list; and
3. making absent optional `xdotool` window inspection hard-fail again.

The underlying runtime drill's final validation-0190 evidence remains:

- `/home/ubuntu/linux-native-final.log`, SHA-256
  `d55a2cfa888f4a23e5185d622a8335fba5d42ceecbfd847d45127ef27d1f5243`;
- `/home/ubuntu/linux-native-final.json`, SHA-256
  `6147b5eee14ca914441b1134ac7f21668099d4245567c0556f4ba4be8fc15960`;
- harness mutation evidence `/home/ubuntu/native-key-mutations.log`, SHA-256
  `ba08288e196188b348d2d2a554202cedc55ef0beb88bfaf6ea88256f59a214bf`.

That drill proved exact key/vault reuse, ciphertext and owner-only files,
malformed-key preservation without destructive recovery, valid-key
restoration, missing-Secret-Service non-destructive behavior, product key
separation and process cleanup for real compiled Invest and Wellness Linux
profile bundles.

The first required-gates attempt exposed one harness portability defect that
the earlier manual evidence had missed: optional `xdotool` window-pid
inspection hard-failed when the canonical gates PATH did not contain that
executable, even though the harness already treated the mapping as
nonessential. The failed gates log is preserved at
`/home/ubuntu/gates-0193-xdotool-missing.log`, SHA-256
`71ef803053416bf15a9639a7389c9167d4be123645f35206f37c226bc0a38b8d`. The
harness now treats a missing executable the same as an unmapped window, while
process liveness and accessibility text remain required. After that correction
the exact command passed in the same canonical PATH environment:
`/home/ubuntu/native-runtime-0193-fix.log`, SHA-256
`67d02c2927b08d0e0c48e0985af58a65e07b4e067099858472a488a26ad5192a`.

## Boundaries and remaining decisions

- This is Linux runtime evidence only. It is not physical-device, Android,
  iOS, macOS or Windows evidence.
- The drill remains outside `--quick` because it builds two Linux profile
  bundles. Full gates and controlled shell-runner CI are the required release
  evidence path.
- No production keychain custody, production connectivity, production
  migration, deployment or merge is authorized or performed.

## Final tree checks

Canonical `tool/gates.sh` passed on the final source tree with rc 0 and
`== all gates passed`; its output includes `linux native runtime: passed` for
both real compiled Linux profile bundles.

Log: `/home/ubuntu/gates-0193.log`
SHA-256: `8031fe2b84910f14e7ce0825cd9a7cc4319287eea621623ea42a4fff9e3b5d4b`

Documentation validation passed after the final evidence edit:
`/home/ubuntu/docs-0193-fix.log`, SHA-256
`5fb8c6ec53c7d96983a24e836a809c203ecd04cf796e4ebeda79305397338fd4`.

Controlled GitLab CI evidence is recorded on issue #2 after push.
