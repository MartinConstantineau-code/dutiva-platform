# Validation 0157: browser-vault save-warning accessibility and retry durability

Date: 2026-12-21

## Scope

This validation covers the browser vault's durable-save failure warning: when
the encrypted vault snapshot cannot be written, the member must receive a
persistent accessible warning, the keeper must keep retrying, a later successful
write must clear the warning, and the retried write must survive a real browser
close/reopen cycle. It also covers the Flutter web accessibility defect found
while establishing that evidence.

The evidence uses Library's production-shaped release-WASM browser build in
automated Chromium, Firefox and WebKit persistent profiles. It is not physical
Safari/Firefox evidence, physical assistive-technology evidence, installed-PWA
evidence, production deployment evidence, quota/eviction evidence under real
disk pressure, or evidence for a browser-native screen reader's speech output.

## Reproduction and root cause

A real Chromium probe opened Library, imported the synthetic text fixture,
patched only `FileSystemFileHandle.prototype.createWritable` so writes for the
file handle named `library.vault` rejected with `NoModificationAllowedError`,
then made a small vault write. The OPFS instrumentation observed repeated
`library.vault` write attempts, so the keeper was retrying. The warning was
visibly rendered at the top of the window, but was
absent from the browser semantics tree and Chromium accessibility tree:

```text
attempts ['library.vault', 'library.vault', 'library.vault', 'library.vault', 'library.vault', 'library.vault']
body full contains False
text locator count 0
ax contains False
warning missing TimeoutError
```

(`/home/ubuntu/probe-save-warning-ax.log`)

The root cause was the missing semantics boundary around the app content below
the browser-level strip. Flutter route modal barriers use semantics blocking
for content painted before them. Without a boundary between the navigator's
route content and frame-level strips painted before the navigator, that
blocking reached the strips on Flutter web: they remained visible visually but
were dropped from the browser accessibility tree. This affected the save
warning and the always-visible testing notice. The defect was therefore in the
shared `VaultSaveWarning` frame integration, not in the vault keeper's retry
loop or in the warning copy.

## Implemented correction

`packages/dutiva_web/lib/src/vault_save_warning.dart` now wraps the application
content in a `Semantics(container: true)` boundary whether or not the warning
is currently visible. Route modal-barrier blocking stays inside the application
content instead of escaping to browser-level warning/status strips. The visible
warning layout, bilingual copy and keeper behavior are unchanged.

## Regression coverage

`apps/library/test/browser_app_matrix.py` now makes the save-failure drill part
of the production-shaped browser matrix:

1. import the synthetic file and wait for Library's assistant-mode question;
2. let the initial import snapshot settle;
3. patch only `library.vault` OPFS writable creation to reject;
4. answer the assistant question, which is a small real vault write;
5. require the exact persistent English warning in browser semantics;
6. require the instrumentation to contain `library.vault`, proving the drill
   hit the intended vault write;
7. in Chromium, require the warning text in the full accessibility tree;
8. restore the original `createWritable` implementation and require the
   persistent warning to disappear after a successful retry;
9. continue the existing ciphertext/open/close/reopen matrix; and
10. after reload, require the assistant question to remain answered. If the
    retried write had not durably persisted, the unanswered question would
    appear again.

The persistent-semantics locator is deliberately scoped away from Flutter's
separate live-region announcement element. The announcement is useful, but the
regression proves the persistent strip itself.

## Evidence

Before the correction, the Chromium probe above showed the visible warning
missing from semantics/accessibility while vault writes retried.

After the correction, the same probe reported:

```text
body full contains True
text locator count 1
ax contains True
warning visible
warning cleared
```

(`/home/ubuntu/probe-save-warning-afterfix.log`)

The shared `dutiva_web` widget suite passed 15/15
(`/home/ubuntu/dutiva-web-tests-0157.log`).

The production-shaped Library browser matrix then passed in Chromium, Firefox
and WebKit:

```text
Ran 3 tests in 62.605s
OK
```

(`/home/ubuntu/browser-matrix-savewarning2.log`)

Those three tests include the three browser subtests for the key/import matrix,
the missing-isolation matrix, and the French first-render/key-flow matrix. The
final exact-tree execution is the canonical full-gates run because validation
0156 wires this matrix into non-quick `tool/gates.sh`.

## Related non-regression evidence

The same browser matrix continued to prove first-party-only resources,
ciphertext-only OPFS before/after opening, close/reopen persistence, keyboard
activation, browser semantic plaintext exposure, Chromium accessibility-tree
plaintext exposure, Chromium keyboard copy, missing-isolation fail-closed
behavior, and the French first render/key flow. No test was removed or weakened.

## Boundaries

No production deployment, production migration, merge, release authorization,
real member data access, hosted-provider activation or cross-product data
sharing occurred. The OPFS failure is synthetic and page-local. This evidence
does not claim physical-browser, physical assistive-technology, real quota
pressure, installed-PWA, pointer-drag, cross-product release/full-screen or
production-runtime coverage. Browser strips outside the covered Library flow
remain subject to their own product/browser matrix evidence, although the fix
is in the shared frame component used by the web apps.
