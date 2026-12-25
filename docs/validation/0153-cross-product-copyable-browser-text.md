# Validation 0153: cross-product copyable browser text

Date: 2026-12-21

## Scope

This validation covers the cross-product defect class behind validation 0152:
read-only text the person may copy must not use Flutter's read-only
editable-text control. It covers the shared design-system correction, every
production `SelectableText` constructor then present in app and package `lib`
trees, structural/widget regressions, the static source guard, and automated
browser-engine evidence for an Invest conversation bubble.

The Invest browser evidence uses the synthetic offline preview book in a debug
WASM build because ADR-0031 keeps the preview core feature out of release core
builds. It is automated browser-engine evidence only. It is not release-WASM,
physical-browser, physical assistive-technology, installed-PWA, production
deployment, signed-in synchronization, or pointer-drag evidence. Validation
0152 remains the release-WASM evidence for the same static-text selection shape
in Library.

## Reproduction and root cause

The structural regression was written before the correction. It required
copyable read-only text to be a static `Text` inside a selection surface. On
the pre-fix shape it failed because `SelectableText` builds read-only
`EditableText`, not `Text`:

```text
Expected: <Instance of 'Text'>
Actual: EditableText:<EditableText ... readOnly: true ...>
```

(`/home/ubuntu/copyable-repro-prefix-0153.log`)

The root cause was the cross-product use of `SelectableText` for values a
person reads and copies but never edits. On Flutter web, especially in the
release-WASM shape already proven in Library, that control is exposed as an
empty editable semantics node. The correction therefore belongs in the shared
design system rather than as separate per-app rewrites.

The first Invest browser run also failed before any conversation appeared:
the release preview build rendered the startup failure words and the console
reported `invest: startup failed`. Investigation showed a documentation and
harness defect, not the service-worker scope warning and not a new product
startup defect: the wiki instructed a release-shaped preview build, while
`tool/build_web_core.sh` deliberately compiles the `preview` feature only in
debug web-core builds. `InvestCore.preview()` in a release core correctly
returns `unsupported_product`, which the app surfaces as a startup failure.
The wiki and browser harness now use the debug-only preview shape explicitly.

## Implemented correction

`packages/dutiva_design/lib/copy_text.dart` adds `CopyableText`:

- the rendered value is static `Text`, so browser semantics can expose it;
- selection comes from the nearest selection surface;
- a dialog, sheet or other overlay outside a page selection surface receives
  a local `SelectionArea`;
- `textKey` stays on the rendered static text, preserving keys used for
  scrolling, measurement and tests.

Every production `SelectableText` constructor in app and package `lib` trees
was replaced with `CopyableText`. The affected surfaces include assistant user
bubbles, carried-memory text, generated documents, posting/application text,
provider/knowledge text, managed plan identifiers/digests, newsroom URLs and
copy rows. No core rule, binding surface, backend behavior or user-facing
string changed.

`tool/check_copyable_text.py` is the permanent static regression guard. It
rejects `SelectableText` construction in production `lib` source while
allowing explanatory mentions that do not construct the control. The canonical
gate sequence and `AGENTS.md` now include that guard and its tests.

## Regression evidence

The focused design-system regressions passed:

```text
copyable read-only text is static inside a selection surface
copyable text uses the surrounding selection surface without nesting
the text key stays on the rendered static text
All tests passed!
```

(`/home/ubuntu/copyable-component-fixed-0153.log`)

The complete design-system suite passed 98/98
(`/home/ubuntu/copyable-tests-design-0153.log`).

Invest's focused conversation regression passed: after opening the preview
conversation, the exact user bubble is static `Text` with exactly one
`SelectionArea` ancestor (`/home/ubuntu/invest-copyable-widget-fixed-0153.log`).
The carried-memory browser-copy shape regression also passed
(`/home/ubuntu/invest-copyable-carry-widget-fixed-0153.log`).

Affected app suites passed before the browser-harness documentation edits:
Invest 184/184 in the HR/Invest batch (`/home/ubuntu/copyable-tests-b-0153.log`),
Wellness 589/589 (`/home/ubuntu/copyable-tests-wellness-0153.log`), and the
Careers/Ops/Press/Sentinel batch (`/home/ubuntu/copyable-tests-a-0153.log`).
The final full gate run is the cross-product non-regression evidence.

The guard and its mutation-style tests passed:

```text
check_copyable_text: clean
Ran 3 tests in 0.121s
OK
```

## Browser runtime evidence

The debug web core and application were built with the corrected preview
commands:

```text
tool/build_web_core.sh invest --dev
build_web_core: wrote .../apps/invest/web/pkg (44361803 bytes)
cd apps/invest && flutter build web --debug --wasm --no-web-resources-cdn \
  --dart-define=DUTIVA_PREVIEW=true --base-href /app/
✓ Built build/web
```

(`/home/ubuntu/invest-web-build-copyable-debug-0153.log`)

`apps/invest/test/browser_copyable_text.py` serves that build under `/app/`
with cross-origin isolation, opens `/app/tally` in fresh persistent Chromium,
Firefox and WebKit profiles, opens the synthetic conversation, waits for the
assistant reply's browser semantics, and requires the exact user bubble text
as a visible browser semantic label. In Chromium it additionally requires the
exact text as a node name in the full accessibility tree and proves keyboard
copy: after clicking the rendered bubble, Ctrl+A then Ctrl+C places exactly
`How much of my portfolio is XEQT?` on the clipboard.

The final matrix passed:

```text
Ran 1 test in 20.092s
OK
```

(`/home/ubuntu/invest-browser-copyable-debug-0153.log`)

The one test contains the Chromium, Firefox and WebKit subtests. The test is
not wired into `tool/gates.sh`; like validation 0152 it requires the
non-checked-in web build artifacts and is a manual browser-evidence harness at
this stage.

## Documentation and acceptance state

`docs/wiki/Design-System.md` now documents `CopyableText`, the reason static
text is required, the selection-surface behavior and the static guard.
`docs/wiki/Invest-App.md` now gives the correct debug-only preview build
commands. ADR-0008-L136 remains partial: validation 0153 adds cross-product
component and automated browser-engine evidence without overstating release,
physical, production, full-screen or pointer-drag coverage.

## Final tree checks

The product and configuration tree passed the canonical full gate sequence in
`/home/ubuntu/gates-0153-final.log`, ending with `== all gates passed`. That
run included Rust formatting, linting and tests; product-feature composition;
dependency-security policy; browser-WASM, JPEG XL and local-voice gates;
Flutter formatting, analysis and tests across the apps and packages;
browser-speech tests in real Chrome; generated-artifact and documentation
checks; the migration/static contract suites; PWA and voice-build checks; the
copyable-text guard; and the cross-product browser-isolation probe. After this
result was recorded, the final documentation, ADR acceptance matrix-only,
acceptance-test and changed-Dart formatting checks passed together in
`/home/ubuntu/final-record-checks-0153.log`.

## Boundaries

No production deployment, production migration, merge, release authorization,
real member data access, hosted-provider activation or cross-product data
change occurred. Cross-product release-WASM browser evidence, pointer-drag
copy, physical browsers, physical assistive technology, installed-PWA behavior
and production deployment remain outstanding evidence areas.
