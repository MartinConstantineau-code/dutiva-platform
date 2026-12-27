# Devin: Dutiva Invest (phone, laptop, web, Wear OS)

Paste after `shared-rules.md`.

---

## Task

Take Invest from "built and tested over its fake" to "seen working" on
an Android emulator, in the browser as an installed web app, and on a
Wear OS emulator, and close the gaps that turns up. Its backend is a
separate session (`backend-invest.md`); this one changes only the
platform repository.

## Repository

`martin.constantineau/dutiva-platform` (write): `apps/invest`,
`apps/invest-wear`, `core/dutiva-core`, the bindings and the shared
packages as needed.

## Read first

`docs/wiki/Invest-App.md`, `docs/wiki/Wear-OS.md`, `docs/wiki/Sync.md`,
`docs/wiki/Backend.md`, `docs/wiki/Testing.md`,
`docs/wiki/Build-and-Toolchain.md`; ADR-0008 (web apps), ADR-0013
(steadying, proposed), ADR-0015 (Tally on device and own models),
ADR-0017 (one shared look), ADR-0018 (one AI pattern), ADR-0027
(`invest.dutiva.ca/app`). The product's vocabulary: "portfolio", never
"book" (the tests enforce it).

## Where it stands

Today, Portfolio, Check-ups, Tally and Your plan are built over
`CorePort` with `FakeCore`. Live sync against Invest's project is not
verified (it waits on `invest-bot` with `record-cash`). The web build
runs the real core in Wasm, cross-origin isolated, in the preview; not
yet seen: the offline shell in control, installing, Safari, signed in.
The Android app link was not opened on an emulator (it ran out of
memory). Wear OS compiles; not yet run on an emulator.

## Work, one merge request each

1. **Preview on an Android emulator.** Build with
   `--dart-define=DUTIVA_PREVIEW=true`, arm64-v8a and x86_64. Walk every
   tab at phone size and in a resizable window (840 px and wider: two
   panes), keyboard and mouse only for the second pass, light and dark,
   English and French. Fix what is wrong; screenshots in the merge
   request. Note cold start and memory.
2. **The app link.** Open
   `https://invest.dutiva.ca/app#access_token=fake&refresh_token=fake`
   on the emulator (the command is in the wiki) and confirm the app
   takes it and refuses it as the core should. Record the
   `assetlinks.json` values needed as a founder action.
3. **The installed web app.** Build as the wiki says, serve with COOP
   and COEP, and check in Chrome: the offline shell in control after a
   reload with the network off, install and launch from the shelf, the
   theme colours, a laptop and a phone viewport. `dart run tool/check_pwa.dart`
   passes. Firefox and Safari if available; say which were not.
4. **Wear OS.** Run `:app:assembleDebug` and the app on a Wear OS
   emulator; the JVM check `:core-check:test` and the Swift check pass.
   Fix any string not coming from `dutiva_l10n` through
   `tool/gen_strings.dart`.
5. **Gaps found.** Anything the first four turned up, each with a test
   over the fake at phone and laptop, both languages, both themes.
6. **The wiki.** Replace every "not yet seen" the work settled with what
   was seen, where and when.

## Rules that bite here

- Balances, check-up statuses, goals' evaluations and every verdict come
  from the server; the app shows them. Money through `formatMoney`.
- Tally never runs a crisis turn on any model; the device keeps it.
- Informational tooling, not investment advice: no wording that advises.

## Done

Every check in the pre-commit gate passes; the app is seen on the
emulator and in Chrome as the steps describe; the Wear app runs on its
emulator; the wiki says what was seen.
