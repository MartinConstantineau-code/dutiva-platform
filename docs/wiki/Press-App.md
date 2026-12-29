# Press app

[Lire le survol en français (à réviser)](../fr/Press-App.md)

## Overview

**Dutiva Communication** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Press, used by the code and existing app strings.

**Purpose.** Communication helps an organization manage communications and media work.

**What you can do.** Plan work, prepare content, manage media contacts and track coverage. The app records communications and opens external tools where needed; it does not send, post or publish on your behalf. See [what it shows](#what-it-shows).

**Your information and choices.** Press has its own backend. Paige is its assistant; see [her suggestions](#paiges-suggestions-on-the-device).

**Availability and limits.** A build without its server settings shows a configuration error. Tests can use a simulated core, which is not a usable service. See [build and test modes](Testing.md#build-and-test-modes).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-Press.md).

## More technical details

Back to [Home](Home.md). Dutiva Press's Flutter app (`apps/press`,
package `dutiva_press`), the native Press product of
[ADR-0052](../adr/0052-press.md): phone first, a rail on wide
windows, and the same app installed from the browser
([ADR-0043](../adr/0043-platform-public-surface.md)). Self-serve for any organization.
It reads and writes the desk through the core's `press_workspace`
feature (`press.rs` and `press_desk.rs`); every rule is the core's, and the app shows its
refusal codes in words (`PressRules.codes`).

Its backend (its own Supabase project) lives in `backends/press`. The app requires its server settings to open. Without them it shows a configuration error; the in-memory fake is injected by tests (`apps/press/test/fake_core.dart`), not a fallback for an ordinary build. See [build and test modes](Testing.md#build-and-test-modes).

## What it shows

- **Sign-in with an emailed code**, then **the door**: a member in no
  organization names one and opens its desk (`press_create_organization`).
  Waiting invitations are claimed at the door. There is no demo. Open
  in another window or tab, the browser says so and offers Use it here
  (`takeOverVault`).
- **Five destinations**: Desk, Plan, Studio, Media, Signal. A bottom bar
  on phones (the Cupertino tab bar on iOS), a navigation rail on wide
  windows; each tab keeps its own stack. **Paige** opens from the button
  at the top of every page (ADR-0052), in the
  tab's own stack.
- **On a computer**: each place has an address and a tab title
  (`/app/plan`, Settings at `/app/settings`); the rail carries the mark at the
  top and Settings at the bottom, and names its places beside their icons
  from 1280 px; Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). Paige's replies are drawn (lists, bold, links). `test/desktop_test.dart`.
- **Desk**: the core's counts as of today (`press_desk_counts`), what is
  coming up in the next two weeks (the calendar), the latest coverage.
  Its counts include AI answers citing the organization. Before the
  first records it says what is missing instead of a card of zeros.
  Under the counts, **this month so far** (coverage, content published),
  from the core's report. A **noticed** line says what Paige would point
  out (the latest coverage reading negative, a campaign ending within the
  week, an AI answer citing the organization, feeds never read), worked
  out on the device with no model.
  The **review inbox** lists Paige's proposals waiting for a person
  (accept or dismiss, online); accepting a release for the newsroom
  only opens it for the person's own publish. **The sweep** card says
  when it last ran and what it found, and asks it to read feeds or check
  prompts now (`too_soon` says it just ran). Hide counts drops the numbers; focus mode keeps only what is
  coming up. Settings open from its corner.
- **Plan**: campaigns (name, channel, status, objective, budget, dates)
  and the calendar a month at a time, the core's synthesis of stored
  dates; each item opens its record, where its dates change.
- **Studio**: content and releases, each in English and French.
  Publishing a release to the public newsroom is its own act, asked for
  in a dialog; the core refuses it without both languages
  (`not_bilingual`), and refuses edits while it is in the newsroom
  (`published`). Taking it out returns it to a draft. What is on screen
  is saved before the publish, so a refused publish keeps the same
  release. The **press kit** (boilerplate, fact sheets, logos, photos)
  reaches the newsroom the same way, its own act asked for in words,
  with its text in both languages; while shown it is neither edited nor
  deleted. A logo, photo or fact sheet's file is picked in its form; the
  item is saved and synced first, then the core checks the bytes and the
  server stores the file privately. The public newsroom draws a logo or
  photo, and links a fact sheet's PDF, only through `press-file` while
  the row is visible; the core refuses to show a logo or photo without
  its file (`no_file`). **Briefs** (interview
  prep, crisis language, coverage summaries) are written EN and FR.
- **Media**: pitches, contacts, **lists** and outlets. A list is a named
  segment; a contact is on it once, and comes off it one tap at a time. A pitch opens in the
  person's own mail (the core writes the `mailto:` link,
  `press_pitch_mailto`; Press never sends), is marked sent by the
  person, then gets its outcome and a note.
- **Signal**: coverage the desk logs (headline, where, link, date,
  tone); **search** keywords whose rank a person checks (the change in
  words: up, down, no change, not in the first 100); **AI answers**,
  prompts with a person's spot-checks marked apart from the sweep's,
  under a standing hedge that one answer is one reading; **feeds** the
  sweep reads (public addresses only); and **the month's report**, the
  core's arithmetic over what the desk recorded, any month with data,
  with Paige's opening paragraph on request (her words, the desk's
  numbers) and Copy as Markdown.
- **Paige in the forms** (online; a sparkle marks each): coverage fills
  from its pasted link and gets a tone suggestion the person can take;
  content and releases are drafted into the form in both languages and
  saved only by the person; a pitch to a contact, who on the desk suits
  a list's story, an interview-prep or crisis brief, and prompts to
  track are asked for and wait in the review queue. When she cannot
  help, a snackbar says so; a newer note replaces an older one.
- **Paige**: her conversations (a new `dutiva` conversation is its own
  server thread; a `device` or `own` one is marked as kept on this
  device; forgetting asks first and removes it here and on the server)
  and a conversation: her reply, what
  she did on the desk with an undo while the server allows, the desk
  records she stood on, and suggestions to ask next. A `dutiva`
  conversation comes back with sync after a wipe or on another device.
  Files attach to a message (images and text files, up to four; a model
  on this device reads text only, said plainly); their bytes are used
  for that turn and not kept. Legacy server attachment rows are read-only
  for members, and any future server-written storage key is scoped to its
  organization, member and attachment. A crisis message
  reaches no model anywhere: the core's fixed reply in a card with 988
  (and 911 when someone else is in danger). **Where Paige thinks** is
  Ellis's screen (HR) in Press's words: `dutiva`, this device's model
  (the platform's own, or Gemma downloaded on the person's say, its size
  first) or their own model with "Find it for me" and the address, model
  and key under Advanced. The turn on this device is built by the core
  and run by `dutiva_device_ai` (`device_model.dart`).
- **Your newsroom** (in Settings): the organization's public address
  in the reader's language with Open, and its press contact email
  (owners and admins set it; others read it). A release in the
  newsroom offers "Open it in the newsroom". The newsroom itself is
  rendered by `backends/press/newsroom` (ADR-0052); its
  stored press-kit files are served by the public, row-checked
  `press-file` function, never by a public storage bucket.
- **Settings**: switch organization; the organization's own website,
  whose domain tells an AI answer's citation from a bare mention; the
  **team** and invitations (every member reads the team; owners and
  admins invite by email, withdraw an invitation, change a role or
  remove someone, with the server's last-owner rule); how far Paige may
  go for everyone here for owners and admins (`press_agent_ceiling`,
  `remind`, `record` and `organize`); sync now; leave (refused for the
  only owner, said why); **close the organization** as its owner by
  typing its exact name, after which it opens to no member and leaves
  the public newsroom at once, its local records stay readable for
  export but writes and sync stop, and the
  sweep purges its rows and stored files after 30 days unless an owner
  keeps it first; sign out (which erases the device's copy);
  **export** everything the member may read in the active organization
  as one JSON copy of the device's records, created owner-only (`0600`)
  on desktop Linux and macOS before bytes are written and atomically replacing
  the chosen copy, with save failure said in the app; **delete the Press account**
  online after a plain warning, with the device wiped only after the
  server succeeds; help by email at support@dutiva.ca, offered but never
  required; language, theme, and the shared sensory and access settings.
  The export is the device's copy (sync first); it carries no
  key or token. Attachment bytes are never kept, so there are none to
  export. An organization left with no member through account deletion
  closes for the same 30-day purge.

Every record opens with a Delete action that asks first; what went out
stays (a release or kit item in the newsroom, a sent pitch), and the
core's reason shows in a snackbar. When the server refuses a row because
both sides changed it, the row says so and offers two confirmed choices:
use Dutiva's version, or try this device's change again. Trying a
conflicted deletion again deletes the row again; it does not turn the
delete into a field update.

Every date is picked from the platform's calendar (`DateField`), kept
as `YYYY-MM-DD`, the form the core reads. Each record says when it waits to sync, or the server's refusal. The
standing line on the Desk and Studio: Press keeps the desk's record and
never sends, posts or publishes for anyone.

## Paige's suggestions on the device

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `assistant.dart`
over the shared screens of `dutiva_assistant`, the core's `agent.rs` and
`press_desk.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once the
desk has a record, the Desk asks once how much Paige should do (not in
focus). At "Do the legwork for me" she prepares there: a follow-up whose
day has come (Do it opens the pitch), marking a campaign past its end
done, and the review queue's items (accepted or dismissed as on their own
screen). Nothing is sent or published. Two or more follow-ups of one
campaign are one suggestion, each pitch listed under it. "Why this?" and
"Later" are on each. Settings holds the level, what Paige looks at, a
switch to let her keep the review queue's memories without asking (a
kept memory can be taken back from the log while it is on the server),
pause, Look now and the log.

## Web

`apps/press/web` is HR's shell with Press's names: an installable,
offline web app, the vault `press`, and no share target (its memories are
not carried between products yet, so `tool/check_pwa.dart` lists it with
HR under no carry).
Its colours are the shared base's (`tokens/dutiva.json`).

## Tests

`apps/press/test/app_test.dart` drives the whole app over the fake at
phone and laptop sizes, in English and French, light and dark: the
shell, signing in and the door, the desk's counts, campaigns and the
calendar, publishing a release, a pitch from mail to outcome, logging
coverage, lists, the press kit and briefs, keyword and AI-answer checks,
feeds, deleting, both confirmed sync-conflict resolutions in English
and French, the month's report, Paige (Dutiva with undo, the
crisis card, this device's model seeing only the conversation, no model,
offline), the review inbox and the sweep, and settings (leaving and the
last owner, signing out, the team's invitation and withdrawal, the
organization website, the export saved through its swapped-out saver,
account deletion confirmed and refused for a last owner, organization
closing by typed name and keeping it before the purge). The device's
model is a fake (`FakeDeviceModels`). The mail app is swapped out (`media.openLink`).

## Android and iOS

Android store ID: `ca.dutiva.press`. Product mark: page
(`tool/brand_icons.py press`). See [shared native packaging](Architecture.md#shared-native-packaging)
for the common build, signing, backup, icon and launch-screen rules. See [shared background sync and suggestions](Sync.md#background-sync-and-suggestions)
for the settings and privacy rules. Product-specific evidence follows. Press's backend project is live; a server-backed closed
look still needs an end-to-end signed-in device run.
