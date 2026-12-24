# Validation 0152: Library copyable browser text accessibility

Date: 2026-12-20

## Scope

This validation covers Library's remaining browser accessibility gaps for
read-only text the person must be able to read, select and copy: the recovery
code, device-transfer codes and comparison fingerprints, and item detail fact
values. It uses the production-shaped release-WASM build in automated Chromium,
Firefox and WebKit profiles, plus structural widget regression evidence.

This is not physical-browser evidence, physical assistive-technology evidence,
an installed-PWA proof, a pointer-drag selection proof, production deployment
evidence, or a cross-product audit of every other app. The synthetic recovery
code is generated inside a disposable browser profile and is not real member
data.

## Reproduction and root cause

The browser regression was added before the correction. In the pre-fix
release-WASM build, Chromium's explicit Copy button placed an exact synthetic
`DLR1-` recovery code on the clipboard, but browser semantics never exposed
that code. The run failed after five seconds waiting for the exact code text:

```text
page.get_by_text(recovery_code, exact=True).wait_for(timeout=5000)
TimeoutError: Locator.wait_for: Timeout 5000ms exceeded.
```

(`/home/ubuntu/library-browser-recovery-prefix-0152.log`; the full synthetic
code in that local log is not reproduced here.)

Focused structural widget regressions were also written before the correction.
They require each copyable value to be a static `Text` widget inside a
`SelectionArea`. The pre-fix recovery-code and item-size checks failed because
the located widget was read-only `EditableText`, not `Text`:

```text
Expected: <Instance of 'Text'>
Actual: EditableText:<EditableText ... readOnly: true ...>
```

(`/home/ubuntu/library-selectable-widget-prefix-0152.log`)

The root cause was the same Flutter web semantics defect already proven for
the plaintext viewer, now in the remaining Library surfaces: `SelectableText`
is a read-only editable-text control and reaches release-WASM browser
semantics as an empty editable node. Library still used it for the recovery
code, transfer comparison/copy panels and item fact values. The recovery
dialog additionally sits outside the page's selection surface, so replacing
its control with static text without a local selection surface would have
solved exposure while weakening drag selection.

## Implemented correction

Every remaining `SelectableText` use in `apps/library/lib` was replaced with
static `Text`:

- the recovery code is static text inside a local `SelectionArea` in its
  dialog;
- transfer codes and human comparison fingerprints are static text inside the
  key screen's existing selection surface;
- item detail fact values are static text inside the item screen's existing
  selection surface.

The explicit Copy buttons are unchanged. This is not removal of selection:
static text remains selectable through the enclosing `SelectionArea`, while
browser semantics can expose it. No core rule, binding surface, backend
behavior or user-facing string changed.

## Regression evidence

The focused structural regressions passed on the final implementation:

```text
the key notice is agreed to once and gives the recovery code
recovery and device transfer adopt the key and persist it
a file is kept, opened, edited and deleted: phone, EN, light
```

Each passed independently (`/home/ubuntu/library-selectable-widget-fixed-0152.log`).
They cover the recovery dialog, both transfer directions' copyable codes, and
an item fact value. The assertions require both static `Text` and a
`SelectionArea` ancestor, so simply exposing text while dropping the selection
surface does not satisfy them.

The complete Library widget suite then passed 131/131
(`/home/ubuntu/library-tests-0152.log`).

## Browser runtime evidence

The web core was rebuilt for the exact current Rust/bridge source before the
final application build:

```text
tool/build_web_core.sh library
Finished `release` profile [optimized] target(s) in 1m 01s
build_web_core: wrote .../apps/library/web/pkg (7817461 bytes)
```

(`/home/ubuntu/library-web-core-build-0152.log`)

The production-shaped application build then succeeded with
`flutter build web --release --wasm --no-web-resources-cdn --base-href /app/`
(`/home/ubuntu/library-web-build-selectable-final-0152.log`).

The strengthened matrix passed all three tests in 40.507 seconds:

```text
python3 apps/library/test/browser_app_matrix.py
...
Ran 3 tests in 40.507s

OK
```

(`/home/ubuntu/library-browser-selectable-final-0152.log`)

Within that production-shaped release-WASM matrix:

- Chromium's explicit Copy action placed the exact synthetic recovery code on
  the clipboard; the same exact code then appeared in browser semantic text
  and in Chromium's accessibility tree;
- the item detail fact group `Size 31 B` appeared in browser semantic text in
  Chromium, Firefox and WebKit, with `31 B` also present in Chromium's
  accessibility tree;
- the pre-existing plaintext-viewer semantic and Chromium keyboard-copy
  assertions, ciphertext-only OPFS checks, close/reopen persistence,
  first-party-resource checks, missing-isolation fail-closed checks and the
  French first-render/key-flow checks all still passed.

The matrix groups a detail label and value into one semantic text group
(`Size` plus `31 B`). An early harness draft incorrectly required a standalone
exact `31 B` DOM node even though the exposed group contained the value; the
final assertion checks the product-relevant grouped text instead of Flutter's
internal DOM grouping. That was a harness correction, not removal of the
product assertion.

The validation also exposed a harness/build reproducibility gap: the matrix
instructions did not require the non-checked-in web core artifact to match the
current Rust/bridge source, so a newly built application could run against a
stale core artifact and fail for reasons unrelated to the product change. The
matrix now documents the required `tool/build_web_core.sh library` step and
fails fast when the source and build web-core artifacts differ or when the
artifact predates current core/bridge Rust source. The final evidence above
uses matching rebuilt artifacts.

## Documentation and acceptance state

`docs/wiki/Library-App.md` now records that recovery/transfer codes and item
facts use the same static-text-in-selection-surface shape as the plaintext
viewer, with the dialog carrying a local selection surface. Its automated
browser-evidence summary names exact recovery-code and item-fact exposure.
ADR-0008-L136, ADR-0028-L106 and ADR-0028-L218 remain partial, but their
evidence notes now include validation 0152 without overstating physical,
installed-PWA, production or cross-product coverage.

## Final tree checks

The product and configuration tree passed the canonical full gate sequence in
`/home/ubuntu/gates-0152-final.log`, ending with `== all gates passed`. That
run included Rust formatting, linting and tests; product-feature composition;
dependency-security policy; browser-WASM, JPEG XL and local-voice gates;
Flutter formatting, analysis and tests across the apps and packages;
browser-speech tests in real Chrome; generated-artifact and documentation
checks; the migration/static contract suites; PWA and voice-build checks; and
the cross-product browser-isolation probe. After this result was recorded,
the final documentation, ADR acceptance matrix-only, acceptance-test and
changed-Dart formatting checks passed together in
`/home/ubuntu/final-record-checks-0152.log`. The validation-specific evidence
remains the focused widget regressions, the 131-test Library suite, the
production-shaped Chromium/Firefox/WebKit matrix and those final record
checks.

## Boundaries

No production deployment, production migration, merge, release authorization,
real member data access, hosted-provider activation or cross-product behavior
change occurred. Pointer-drag copy and physical assistive technology remain
outstanding evidence areas.
