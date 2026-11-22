# HR app

Back to [Home](Home.md). Dutiva HR's Flutter app (`apps/hr`, package
`dutiva_hr`), the native HR product of
[ADR-0019](../adr/0019-hr-press-ops-sentinel-native.md): phone first, a
rail on wide windows, and the same app installed from the browser
([ADR-0008](../adr/0008-web-apps.md)). It is the first slice of HR's
redesign from the prototype: the shell, the empty workspace, and the
statutory estimates from the core. It has no HR account, store or sync
yet, so it opens straight to Home.

## What it shows

- **Five destinations**, from the prototype's bottom bar: Home, Advisor,
  People, Cases and All areas. A Material navigation bar on phones, the
  Cupertino tab bar on iOS, a navigation rail from 840 px; each tab keeps
  its own stack, and tapping the current tab returns to its first screen.
- **An empty workspace, on purpose.** Home, People and Cases say there
  is nothing yet. No sample person, case or number is in the app, in any
  build (ADR-0019, decision 5); a demo lives only on a separate test or
  landing site.
- **The Advisor's statutory estimates**, from the core's `hr` module
  ([Core](Core.md)): Ontario's termination pay in lieu of notice (ESA
  s. 57 bands and the salary over 52) and one week's overtime (ESA
  s. 22(1)). Québec and Federal show their statute's name and a hedge,
  never a figure. Every result carries "Estimate — verify", and the
  page carries the standing disclaimer.
- **All areas**: the prototype's areas, grouped as it groups them. Those
  not in the app yet say so plainly ("Dutiva HR on the web has it").
  Below them, the language and theme, and the crisis line: 988, in fixed
  words, with "Dutiva HR does not screen, assess or diagnose anyone."

## The look

`hrTheme` (`package:dutiva_design/hr.dart`): the one palette every app
shares ([ADR-0017](../adr/0017-one-shared-look.md), Amended), the top bar
on the cream page, and Lora for page and card titles, HR's one face of
its own. A care moment (a decision about a person) takes the shared
gold edge. Money goes through `formatMoney` and `dataStyle`.

## Files

| File | What it holds |
|---|---|
| `lib/main.dart` | Boot: edge to edge, Lora's licence, the core's library, `HrApp`. |
| `lib/app.dart` | `HrApp` (themes, locales, the system bars) and `Prefs`, the language and theme for the session. |
| `lib/core_port.dart` | `CorePort`, the app's whole view of the core, `Jurisdiction`, and `BridgeCore`, the real one (the bridge's free functions `hrTerminationPay` and `hrOvertimePay`). |
| `lib/shell.dart` | The five destinations, a bar or a rail, each tab with its own stack. |
| `lib/screens.dart` | `HrPage` and `HrCard`, Home, People, Cases, the Advisor page, All areas and an area not in the app yet. |
| `lib/estimates.dart` | The two estimate cards: the jurisdiction, the fields, the answer or the hedge. |
| `lib/adaptive.dart` | `isCupertino` and `Feel` (haptics), as Invest's. |
| `web/` | The installable web app: manifest, page, offline shell (`sw.js`), HR's own mark as its icons. No share target: HR never receives a carried memory (ADR-0002); `tool/check_pwa.dart` checks that it has none. |
| `test/fake_core.dart`, `test/app_test.dart` | The fake core and 12 widget tests: phone and laptop, English and French, light and dark, iOS. |

## Strings

`package:dutiva_l10n/hr.dart`: `HrCommon` (the shell, the areas, the
notices) and `HrEstimates`. The disclaimer, the estimate's hedge, the
statute names and several area names are ported with the HR web app's
authored French; the rest is `[FR self-authored]`, and all of it is on
the French review list (`tool/fr_review.dart`).

## Not yet

- HR's account, workspace and sync in the core: people, cases, tasks,
  documents, policies, and the Advisor's conversation on the one AI
  pattern ([ADR-0018](../adr/0018-one-ai-pattern.md)), adopted in an HR
  ADR of its own first.
- The shared sensory and access settings (ADR-0017, Amended).
- Language and theme kept between visits (they last the session today).
- The Kotlin and Swift bindings for the `hr` functions, regenerated on
  Linux (the Windows GNU toolchain cannot link the UniFFI library).
- Seen on a device or emulator, and the web build served and installed.
