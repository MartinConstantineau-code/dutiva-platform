# Validation 0156: Library browser matrix gate wiring

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and defect

Validation 0150 established a production-shaped Library browser matrix:
release WASM, `/app/` base href, Chromium/Firefox/WebKit persistent profiles,
cross-origin-isolation failure behavior, first-party resources, ciphertext-only
OPFS, keyboard activation, French localization, browser semantic text and
Chromium accessibility-tree evidence. Validation 0152 strengthened its copyable
text evidence. The remaining defect was operational: that evidence depended on
a person remembering several manual commands. It was not part of the repository
gate contract, so a later core, bridge, UI, build or browser-harness change
could regress the browser product while the normal gates stayed green.

The exact pre-change tree reproduced the gap: `tool/gates.sh` had no
`library_browser_matrix` invocation, and the toolchain wiki explicitly said the
matrix was validated locally but not wired into CI or the full gates
(`/home/ubuntu/library-browser-wiring-reproduction-0156.log`).

## Root cause and correction

The browser matrix existed as a test file plus scattered documented commands,
but no single executable contract owned the required sequence. The correction
adds `tool/library_browser_matrix.sh`, which:

1. requires Python Playwright 1.66.1 or newer;
2. rebuilds the Library web core from current Rust/bridge source with
   `tool/build_web_core.sh library`;
3. builds the production-shaped application with
   `flutter build web --release --wasm --no-web-resources-cdn --base-href /app/`;
4. runs `python3 apps/library/test/browser_app_matrix.py`.

`tool/gates.sh` now executes that script in its non-quick Dart/browser section.
Because the optional `gates-dart` CI job invokes `tool/gates.sh --dart` on the
project's local full-gates runner, the same executable path is wired into the
local-runner CI gate path without duplicating a second divergent job definition.
`AGENTS.md`, the toolchain wiki, and the executable CI static contract were
updated with the same boundary.

## Evidence

The script completed end to end on the final implementation
(`/home/ubuntu/library-browser-matrix-wiring-0156.log`):

```text
build_web_core: wrote .../apps/library/web/pkg (7817991 bytes)
✓ Built build/web
Ran 3 tests in 51.890s
OK
exit:0
```

This was not a reuse of a stale artifact: the web core was rebuilt from the
current source in 56.80 seconds, then the application was compiled for the web
in 63.2 seconds before the matrix ran. The matrix's own stale-artifact guard
also compares source and build WASM bytes and rejects a web-core artifact older
than current core/bridge Rust source.

The passing matrix evidence includes the production-shaped release-WASM build
in Chromium, Firefox and WebKit, missing-isolation fail-closed behavior,
first-party resources, persistent-profile close/reopen, ciphertext-only OPFS,
keyboard activation/copy evidence, French localization, browser semantic text,
and Chromium accessibility-tree evidence. WebKit remains browser-engine
evidence, not physical Safari evidence.

Mutation/wiring evidence:

- Removing the `run bash tool/library_browser_matrix.sh` gate line made the
  executable static contract fail exactly in
  `test_local_full_gates_execute_library_browser_matrix`
  (`/home/ubuntu/library-browser-wiring-mutation-0156.log`).
- The gate file was restored byte-identically and the restored contract passed
  14/14 (`/home/ubuntu/ci-static-library-browser-0156.log`); the same contract
  also requires the matrix to stay in the non-quick gate section and requires
  `gates-dart` to inherit the explicit `dutiva-local`/`DUTIVA_LOCAL_RUNNER=1`
  local-gate path.
- Acceptance-index matrix validation passed after recording this validation
  under ADR-0008-L136 (`/home/ubuntu/acceptance-browser-wiring-0156.log`).

## Boundaries

This validation wires and proves the executable local/full-gates path. It does
not claim that the temporary Docker runner used for controlled MR validation is
a permanent full-gates runner, and it does not enable production deployment.
The current `gates-dart` CI job remains conditional on the project's explicit
`DUTIVA_LOCAL_RUNNER=1` configuration, as designed for the future local shell
runner. Physical Safari, physical assistive technology, pointer-drag copy,
cross-product release/full-screen coverage, and production runtime evidence
remain outstanding.

## Final tree checks

An intermediate full-gates run was intentionally stopped while the static
contract was strengthened to pin the non-quick/local-runner wiring explicitly;
it is not evidence (`/home/ubuntu/gates-0156-stopped.log`). The final tree then
completed `tool/gates.sh` end to end (`/home/ubuntu/gates-0156-final.log`),
including the newly wired matrix step:

```text
== bash tool/library_browser_matrix.sh
build_web_core: wrote .../apps/library/web/pkg (7817991 bytes)
✓ Built build/web
Ran 3 tests in 46.162s
OK
== all gates passed
```

The final gate run reused the already verified current-source build artifacts,
so its Rust/web application compile steps were incremental (0.31 seconds and
1.685 milliseconds respectively). That is not the sole build evidence above:
the standalone first validation of this implementation rebuilt the same current
source in 56.80 seconds and compiled the application in 63.2 seconds before the
passing 51.890-second matrix. The matrix itself reran fully in both runs.
