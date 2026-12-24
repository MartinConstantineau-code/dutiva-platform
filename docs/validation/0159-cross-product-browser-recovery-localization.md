# Validation 0159: cross-product browser recovery localization coverage

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and gap

Issue #2 requires bilingual accessible recovery/reset screens in all eight
apps. The shared implementation already routed `WebVaultOpenFailure` to the
shared confirmed `VaultRecoveryButton` and routed `WebVaultUnsupportedFailure`
to a non-destructive bilingual unsupported-setup explanation. Library had
direct English/French unsupported-setup widget coverage; the other seven apps
had only English unreadable-vault presence checks and no direct unsupported-
setup coverage. The defect was therefore validation coverage, not a newly
reproduced product behavior failure: a product could regress its French
recovery screen or misroute an unsupported setup while the rest of the suite
stayed green.

This validation adds direct widget regression coverage in every product app:

- English and French unreadable-browser-copy recovery state, including the
  exact shared explanation and the `start-fresh` action; and
- English and French unsupported-browser-setup state, including the exact
  shared explanation and the required absence of the destructive action.

The products are Careers, HR, Invest, Library, Ops, Press, Sentinel and
Wellness.

## Evidence

The focused cross-product matrix passed. Each product ran both unreadable-copy
tests and both unsupported-setup tests (`2/2` for each suite). Logs:

- Careers: `/home/ubuntu/unreadable-careers-0159.log`,
  `/home/ubuntu/unsupported-careers-0159.log`
- HR: `/home/ubuntu/unreadable-hr-0159.log`,
  `/home/ubuntu/unsupported-hr-0159.log`
- Invest: `/home/ubuntu/unreadable-invest-0159.log`,
  `/home/ubuntu/unsupported-invest-0159.log`
- Library: `/home/ubuntu/unreadable-library-0159.log`,
  `/home/ubuntu/unsupported-library-0159.log`
- Ops: `/home/ubuntu/unreadable-ops-0159.log`,
  `/home/ubuntu/unsupported-ops-0159.log`
- Press: `/home/ubuntu/unreadable-press-0159.log`,
  `/home/ubuntu/unsupported-press-0159.log`
- Sentinel: `/home/ubuntu/unreadable-sentinel-0159.log`,
  `/home/ubuntu/unsupported-sentinel-0159.log`
- Wellness: `/home/ubuntu/unreadable-wellness-0159.log`,
  `/home/ubuntu/unsupported-wellness-0159.log`

Mutation evidence:

- Removing Ops's `WebVaultUnsupportedFailure` mapping made both new Ops
  unsupported-setup tests fail (`/home/ubuntu/unsupported-ops-mutation-0159.log`).
- Misreporting Invest's `WebVaultUnsupportedFailure` as the generic store error
  made both new Invest unsupported-setup tests fail
  (`/home/ubuntu/unsupported-invest-mutation-0159.log`).
- Both files were restored byte-identically after the drills.

The mutation drills prove the new tests detect destructive-action misrouting in
representative simple and custom startup-error implementations. They are not
claims that those defects existed in the product source.

## Related runtime evidence

Validation 0158 independently proves the shared recovery behavior in Library's
production-shaped release-WASM browser shell across Chromium, Firefox and
WebKit: exact browser-semantics exposure, Chromium accessibility-tree exposure,
cancellation preserving unreadable bytes byte-identically, and explicit
confirmation replacing them. This validation adds the cross-product bilingual
integration matrix rather than repeating that runtime drill eight times.

## Boundaries

These are widget-integration tests over the real app composition. They are not
physical-device, physical assistive-technology or per-product release-WASM
browser-shell evidence. Shared-component confirmation and failure behavior is
covered in `packages/dutiva_web/test/vault_recovery_test.dart`; per-app tests
verify integration, localization and destructive-action absence, not every
shared-component state again. No production deployment, migration, merge, real
member data or hosted-provider activation occurred.

## Final tree checks

Canonical full gates completed successfully in `/home/ubuntu/gates-0159.log`.
The run covered 119 gate sections and ended:

```text
Ran 4 tests in 97.434s

OK

== all gates passed
```

The final Library browser-matrix section is included in that total. The focused
cross-product matrix, mutation evidence, `check_docs` (`324 Markdown files`),
the acceptance matrix checker (`359` indexed anchors) and the acceptance-index
unit tests (`Ran 11 tests ... OK`) all passed. This validation record was
completed after the runtime gate run; no product or test source changed after
that run.
