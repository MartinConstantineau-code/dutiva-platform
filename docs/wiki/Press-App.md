# Press app

Back to [Home](Home.md). Dutiva Press's Flutter app (`apps/press`,
package `dutiva_press`), the native Press product of
[ADR-0022](../adr/0022-press-native.md): phone first, a rail on wide
windows, and the same app installed from the browser
([ADR-0008](../adr/0008-web-apps.md)). Self-serve for any organization.
It reads and writes the desk through the core's `press_workspace`
feature (`press.rs`); every rule is the core's, and the app shows its
refusal codes in words (`PressRules.codes`).

Its backend (its own Supabase project) lives in the PR repo. Until that
project exists, the app is built and tested over the in-memory fake
(`apps/press/test/fake_core.dart`); a build with no server set says so.

## What it shows

- **Sign-in with an emailed code**, then **the door**: a member in no
  organization names one and opens its desk (`press_create_organization`).
  Waiting invitations are claimed at the door. There is no demo. Open
  in another window or tab, the browser says so and offers Use it here
  (`takeOverVault`).
- **Five destinations**: Desk, Plan, Studio, Media, Signal. A bottom bar
  on phones (the Cupertino tab bar on iOS), a navigation rail on wide
  windows; each tab keeps its own stack. Paige joins later.
- **Desk**: the core's counts as of today (`press_desk_counts`), what is
  coming up in the next two weeks (the calendar), the latest coverage.
  Before the first records it says what is missing instead of a card of
  zeros. Hide counts drops the numbers; focus mode keeps only what is
  coming up. Settings open from its corner.
- **Plan**: campaigns (name, channel, status, objective, budget, dates)
  and the calendar a month at a time, the core's synthesis of stored
  dates; dates change in their own records.
- **Studio**: content and releases, each in English and French.
  Publishing a release to the public newsroom is its own act, asked for
  in a dialog; the core refuses it without both languages
  (`not_bilingual`), and refuses edits while it is in the newsroom
  (`published`). Taking it out returns it to a draft. What is on screen
  is saved before the publish, so a refused publish keeps the same
  release.
- **Media**: pitches, contacts and outlets. A pitch opens in the
  person's own mail (the core writes the `mailto:` link,
  `press_pitch_mailto`; Press never sends), is marked sent by the
  person, then gets its outcome and a note.
- **Signal**: coverage the desk logs (headline, where, link, date,
  tone). The sweep that finds coverage comes later.
- **Settings**: switch organization, sync now, leave (refused for the
  only owner, said why), sign out (which erases the device's copy),
  language, theme, and the shared sensory and access settings.

Every date is picked from the platform's calendar (`DateField`), kept
as `YYYY-MM-DD`, the form the core reads. Each record says when it waits to sync, or the server's refusal. The
standing line on the Desk and Studio: Press keeps the desk's record and
never sends, posts or publishes for anyone.

## Web

`apps/press/web` is HR's shell with Press's names: an installable,
offline web app, the vault `press`, and no share target (Press keeps no
memory yet, so `tool/check_pwa.dart` lists it with HR under no carry).
Its colours are the shared base's (`tokens/dutiva.json`).

## Tests

`apps/press/test/app_test.dart` drives the whole app over the fake at
phone and laptop sizes, in English and French, light and dark: the
shell, signing in and the door, the desk's counts, campaigns and the
calendar, publishing a release, a pitch from mail to outcome, logging
coverage, and settings. The mail app is swapped out (`media.openLink`).
