# Devin: Dutiva Wellness (phone, laptop, web)

Paste after `shared-rules.md`.

---

## Task

Verify Wellness on an Android emulator and as its live web app, against
its preview vault first and then, read-only, against the names of its
real project; and close what that turns up. Backend work is
`backend-wellness.md`.

## Repository

`martin.constantineau/dutiva-platform` (write): `apps/wellness`,
`core/dutiva-core`, `packages/dutiva_voice`, `packages/dutiva_mira`,
`packages/dutiva_carry`, `packages/dutiva_web`, the bindings as needed.

## Read first

`docs/wiki/Wellness-App.md`, `docs/wiki/Voice.md`,
`docs/wiki/Carrying-Memories.md`, `docs/wiki/Memory-and-AI.md`,
`docs/wiki/Testing.md` (names against a real project without an
account); ADR-0003, ADR-0005, ADR-0007, ADR-0008, ADR-0010, ADR-0011,
ADR-0012, ADR-0014, ADR-0016, ADR-0018; the specs
`docs/specs/wellness-four-places.md` and `docs/specs/wellness-social-feed.md`.

## Where it stands

The four places (Home, Talk, Story, You), Mira, the guide, the community
and the vault are built. The web app is live at
`wellness.dutiva.ca/app`. Roadmap item 1 is open: live updates against
Wellness's Realtime, the app lock, and Android's sync while closed, each
on a phone or emulator. The share target's `POST` path is not yet seen
in a browser. iOS background tasks wait for a Mac.

## Work, one merge request each

1. **Preview on an Android emulator.** `DUTIVA_PREVIEW`, every place at
   phone size and in a laptop window, keyboard only for one pass, both
   themes and languages. The crisis check in every composer reaches no
   model and shows 9-8-8 with no network. Screenshots.
2. **App lock and background sync.** Turn the lock on, background the
   app, return; the hourly sync while closed scheduled and run (WorkManager
   inspection is enough). Record what was seen.
3. **Realtime, read-only.** Using the testing page's method (names
   against a real project, no account), confirm the channel names and
   filters the core subscribes to exist. No write to the project.
4. **The web app.** Serve the build locally with COOP and COEP: the
   offline shell, install, and the share target's `POST ./?share-target`
   taken once by `CarryInbox` and the cache emptied. `tool/check_pwa.dart`
   passes.
5. **Gaps found**, each with its test over the fake at both sizes, both
   languages, both themes.
6. **The wiki** updated with what was seen.

## Rules that bite here

- Safety never needs the network and is never paid for or invite-only.
- A model-proposed memory stays a draft until the member confirms it;
  only a confirmed memory has a share action.
- No public counts. Nothing of a member's voice is stored.
- June's engine never reaches a release, Wear or Invest build
  (`tool/check_voice_builds.dart`).

## Done

Pre-commit gate passes, including the `local-voice` checks if any voice
code moved; the steps above are seen and written in the wiki.
