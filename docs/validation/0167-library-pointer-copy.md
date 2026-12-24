# Validation 0167: Library browser pointer-drag copy

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope

Validation 0150 corrected Library's read-only plaintext viewer so browser
semantics and Chromium's accessibility tree expose static text inside the
framework selection surface. It proved keyboard select-all/copy, but explicitly
left pointer-drag copy outside the evidence. This validation closes that
automated browser evidence gap in Chromium.

This is browser-engine evidence only. It is not physical mouse, touch,
trackpad, Safari or assistive-technology evidence.

## Reproduction and root cause

Before implementation the production-shaped Library browser matrix had no
pointer-drag copy drill:

```text
browser pointer-drag copy drill: MISSING
missing markers: assert_chromium_pointer_copy_text, mouse.down, clipboard.writeText
```

(`/home/ubuntu/repro-0167-missing-pointer-copy.log`)

The root cause was a validation gap, not a newly reproduced product defect.
Rehearsals were deliberately classified before implementation:

- Immediate use of the freshly published Flutter semantics box was unstable
  and produced empty clipboard results; waiting for the box to settle was
  required (`/home/ubuntu/pointer-copy-0167-stale-geometry.log`).
- Using Escape as a harness cleanup gesture navigated Library back to the
  shelf. That was a harness artifact, not a product navigation defect
  (`/home/ubuntu/pointer-copy-0167-escape-harness.log`).
- Dragging from inside the first glyph to inside the last glyph copied
  `ibrary plaintext probe marke`, missing the endpoints
  (`/home/ubuntu/pointer-copy-0167-partial-control.log`). This is a useful
  negative control: the exact assertion can detect an incomplete selection.
- Dragging across the settled text box from one pixel inside its left edge to
  one pixel inside its right edge, aimed at the painted glyph line rather than
  the vertically padded centre of the browser semantics box, copied exactly
  `library plaintext probe marker`
  (`/home/ubuntu/pointer-copy-0167-exact-control.log`).

No product correction was needed: the existing static `Text` inside
`SelectionArea` supports pointer selection when the browser-driven pointer
uses the correct glyph geometry.

## Implemented regression coverage

`apps/library/test/browser_app_matrix.py` now runs
`assert_chromium_pointer_copy_text` after the existing accessibility-tree and
keyboard-copy assertions. The drill:

1. waits until the text locator's browser semantics box is stable;
2. clears the clipboard so a stale keyboard-copy result cannot satisfy the
   assertion;
3. drags horizontally across the painted glyph line from one pixel inside the
   text box's left edge to one pixel inside its right edge, over multiple
   pointer-move frames;
4. copies with Control+C; and
5. requires the clipboard to be exactly `library plaintext probe marker`, with
   no missing endpoint characters and no added newline.

The comment in the helper records the geometry constraint: Flutter's browser
semantics box is taller than the painted glyph line, so aiming at the padded
centre can focus the selection surface without selecting text.

`docs/wiki/Library-App.md` and `docs/wiki/Build-and-Toolchain.md` now include
pointer-drag copy in the browser matrix evidence summary.

## Regression evidence

Python compilation passed:

```text
python3 -m py_compile apps/library/test/browser_app_matrix.py
```

The first complete matrix run on this tree reached the close/reopen step and
then timed out waiting for `library-fixture` in Chromium
(`/home/ubuntu/browser-library-pointer-0167-first.log`, 4 tests, 1 error,
159.124 s). No pointer-copy assertion failed. That run overlapped the controlled
GitLab pipeline's maximum parallel job startup on this same VM; the slowdown
was visible in the total runtime. The exact same tree was rerun without
starting additional local work and passed completely:

```text
python3 apps/library/test/browser_app_matrix.py
....
----------------------------------------------------------------------
Ran 4 tests in 106.785s

OK
rc:0
```

(`/home/ubuntu/browser-library-pointer-0167-second.log`)

The passing run includes the new Chromium pointer-drag assertion in the real
production-shaped release-WASM browser shell, plus the existing
Chromium/Firefox/WebKit persistence, ciphertext, recovery, accessibility,
keyboard-copy and localization checks.

## Architectural assessment

No product code changed. The correction is validation coverage at the browser
accessibility/input layer. It confirms that the existing static-text plus
`SelectionArea` implementation supports both keyboard and pointer copying in
the automated Chromium runtime.

## Boundaries

- Chromium evidence is automated browser-engine evidence, not proof of a
  physical mouse, trackpad, touchscreen, Safari, or assistive-technology
  session.
- The drill uses Playwright mouse input and clipboard permissions. It does not
  prove native browser distribution behavior or every text length/layout.
- The one-time close/reopen timeout in the first concurrent run is not counted
  as product evidence and is not claimed as a reproduced product defect. The
  final canonical gates must pass on the exact final tree before commit.
- No production deployment, migration, member data, hosted provider or merge
  was involved.

## Final tree checks

Canonical full gates completed successfully in
`/home/ubuntu/check-0167-gates-final.log`, ending `== all gates passed` with
`rc:0`. That final-tree run rebuilt Library's current production-shaped
release-WASM artifact and passed the complete browser matrix:

```text
Ran 4 tests in 116.697s

OK
```

The gate sequence also passed the Chromium/Firefox/WebKit browser-vault
storage/interruption matrix, cross-product browser isolation probe, browser
speech tests, Rust/Flutter/backend/generated/documentation/static checks, and
the Invest browser preview matrix. This validation record was completed after
the runtime gate run; no product or test source changed after that run.
