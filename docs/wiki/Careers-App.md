# Careers app

[Lire le survol en français (à réviser)](../fr/Careers-App.md)

## Overview

**Dutiva Carrières** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Careers, used by the code and existing app strings.

**Purpose.** Carrières is the job candidate’s app. Employers make hiring decisions.

**What you can do.** Sign up with an emailed code, create a profile, apply for jobs and request a copy or deletion of your information. See [what it shows](#what-it-shows).

**Your information and choices.** Careers uses HR’s account service but keeps its own app vault and sign-in. Claire can prepare applications; automatic sending is a separate job-search setting that needs explicit consent and a daily limit. An unconfirmed delivery is not automatically sent again. See [Claire’s suggestions](#claires-suggestions).

**Availability and limits.** The public job board and signed-in app have different roles. The app needs configured server settings, and native app-link credentials still require release setup. See [the web app](#the-web-app), [native clients](#android-and-ios) and [build and test modes](Testing.md#build-and-test-modes).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-Careers.md).

## More technical details

Back to [Home](Home.md). Dutiva Careers' Flutter app (`apps/careers`,
package `dutiva_careers`), the candidate's side of Dutiva Web
([ADR-0051](../adr/0051-hr-careers.md)): phone first, a rail on
wide windows, and the same app installed from the browser at
`careers.dutiva.ca/app` ([ADR-0043](../adr/0043-platform-public-surface.md)). Self-serve: a
candidate signs up with an emailed code, makes a profile, applies, and can
download or delete their data without talking to anyone.

It runs on HR's Supabase project and HR's accounts, in a vault and a
sign-in of its own (`CareersCore.openCareers`, its own key in the platform's
secure store, `careers.db`; never the HR app's). It reads and writes the
candidate's records through the core's `careers` and `resume` features
(`careers.rs`, `careers_more.rs`, `careers_claire.rs`,
`careers_resume.rs`; see [Core](Core-Careers.md#careers)). Every rule is the
core's, every verdict the server's, and the app shows the core's refusal
codes in words (`CareersRules.codes`). The public job board stays
crawlable HTML on the website; the app is the signed-in side.

## How it looks

A job board first, in the family's look (the founder's direction,
2026-11-24): it opens as Wellness opens its places, and is set as Wellness
is set. The mark (a briefcase) ringed in gold with the name in Lora and its
line in gold capitals, the light-or-dark switch and the way to the profile;
then the welcome as Wellness's Home banner (`Welcome`, built to its
replication spec without the painting, which is Wellness's own): a dusk
ground, navy in light and moss in dark, with a low gold light, the dateline
and its gold rule, "Good morning, Jane." and the gold italic "Find work that
fits.", the line under it on wide windows, and the thin gold frame. Then
Claire's corner on the warm panel (gold's soft fill); then the board,
ending in "That's everything for now" and the standing line that employers
make every decision. Cards are Wellness's soft cards (`softCard`: the
shared 16 px panel radius, a faint edge, a long low shadow, none under low
stimulation).
Places fade into each other (instant with reduced motion); Ctrl+1 to Ctrl+4
switch them (Alt in the browser); Back on another place's first screen
returns to the board.

The sign-in is drawn as Wellness's: a bar with the mark (on the web, the
way back to the job board), the light-or-dark switch and the language
switch, then one soft card with the mark's tile, the Lora title, the field
and the pill button ("Send code", then "Verify code" and "Use a different
email").

The palette, body type, controls, fields and shapes are the shared base
(ADR-0044). The theme is `careersTheme` (`app.dart`): HR's theme (Lora
titles) with Wellness's feature tokens alongside for the banner's colours
(`WellnessTokens.hero*`).

## What it shows

- **Opened from the web board**: a posting's Apply links to
  `/careers/portal/jobs/<id>/apply`, which redirects to
  `careers.dutiva.ca/app/jobs/<id>/apply` (`portalLink`); the app opens that
  posting and its apply form over the board, after signing in if needed.
  Android App Links and iOS Universal Links carry the same addresses into
  the installed app while it runs (`incoming_links.dart`); the hosted
  association files are deployed under `/.well-known`, with the release
  signing fingerprint and Apple team ID still placeholders until the
  release credentials are registered.
- **Sign-in with an emailed code or link**; a new email makes the account.
  The code request names `/app`, the emailed link's fragment is read once
  and removed from the address bar, and a refused or expired link is said
  on the sign-in card. A link that arrives while the app runs signs in
  only while signed out. There is no demo. Open in another window or tab,
  the browser says so and offers Use it here (`takeOverVault`).
- **Four destinations**: Browse jobs, Applications, Claire, Profile. A
  bottom bar on phones (the Cupertino tab bar on iOS), a navigation rail
  on wide windows; each tab keeps its own stack. Settings, the AI tools and
  the job-search agent open from Profile, and Settings from the bottom of
  the rail.
- **On a computer**: each place has an address and a tab title
  (`/app/applications`, Settings at `/app/settings`); the rail names its
  places beside their icons from 1280 px; Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). Claire's replies
  are drawn (lists, bold, links). `test/desktop_test.dart`.
- **The board**: the postings open today, as the core last read them, with
  search, filters (location, work arrangement, employer, department,
  salary floor) and sort, the core's rules. Salaries are money
  (`formatMoney`), never a bare figure. A posting shows the employer's
  words; Apply opens the apply form, or asks for the profile first.
- **Applying**: a cover letter (the profile's, or one the tools drafted),
  the résumé (the profile's unless changed here), then a review that names
  who receives it. Once per posting.
- **Applications**: newest first, each status in the words both sides use
  (`CareersBoard.status`, the same as HR's inbox) and its one colour. One
  opens to what was sent; while it is not closed it can be withdrawn, after
  a question.
- **Profile**: every field the server keeps. **Read my résumé from a
  file** reads a PDF, Word or text file on the device (the core's
  `careers_read_resume`) and fills only the fields left empty
  (`careers_prefill_profile`).
- **Claire**: her conversations (those kept on this device marked so, and
  forgettable), a conversation with up to three suggested next asks, and
  **Where Claire thinks** (`dutiva`, this device, or the candidate's own
  model, with the shared widgets of `dutiva_device_ai`), with whether a
  local model may read the profile (off by default). A crisis message
  reaches no model anywhere: the core's fixed reply and a card to call 988
  (911 when someone else is in danger).
- **The AI tools**: tailor the résumé, draft a cover letter, see the match,
  prepare for the interview, over a posting on the board, one applied to,
  or one pasted. Each is a draft; the match score says it is a working
  signal and a person decides. A drafted letter can go straight into an
  application.
- **The job-search agent**: on or off, the boards it watches
  (`greenhouse:name`, `lever:name`), roles, places, remote, the lowest
  match, the daily cap, and whether it waits for approval or applies on the
  candidate's behalf (said in those words when chosen). Run a search now;
  what it prepared, with approve and send, skip, or open the posting. A
  package being sent says so and cannot be sent or skipped again. If the
  employer board's answer is lost, the package says the outcome is uncertain,
  the agent does not send it again, and the candidate can close it after
  reading that warning. The log carries its channel, outcome time and failure.
  Required Greenhouse questions the truthful basics cannot answer are never
  invented: the package is marked for applying by hand.
- **Settings**: language, theme, sensory and access, download all their
  data as one JSON file (after a best-effort sync the server's rows, read
  page by page, plus conversations kept only on this device; cancelling
  the save says nothing was exported). On desktop Linux and macOS the file is
  created owner-only (`0600`) before bytes are written, atomically replaces
  the chosen copy, and failure is said in the app rather than thrown away
  silently. Delete the profile and its applications, delete
  the whole HR/Careers account (confirmed first, online; organization-
  owned HR records stay behind and the device is wiped), help offered by
  email and never required, and sign out.

## Claire's suggestions

[ADR-0047](../adr/0047-ai-speech-autonomy.md); the core's `agent.rs` and
`careers_more.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once the
candidate has a profile, the board asks once how much Claire should do.
At "Do the legwork for me" each package the job-search agent prepared
waits on the board as a suggestion: "Do it" sends it, "No, thanks" skips
it. Applying in the candidate's name is theirs to agree to on the agent's
page: choosing it shows the consent in its own words with their daily
limit, and nothing changes until "I agree"; the page then says when they
agreed and up to how many a day, with "Stop applying for me". A higher
limit asks again. The server's check holds the same rule. An unconfirmed package is not automatically retried: the [agent screen](../../apps/careers/lib/agent.dart) offers closure, not another send. The [app tests](../../apps/careers/test/app_test.dart) cover that state in English and French. Settings hold the level, pause,
Look now and "What Claire did". The `CorePort` calls are named
`assistant…`, since `agent…` is the job-search agent's.

## Files

| File | What it holds |
|---|---|
| `lib/main.dart` | Boot: preferences before the first frame, the key in the secure store, the web vault in the browser, `CareersCore.openCareers`, the emailed sign-in fragment. |
| `lib/app.dart` | `CareersApp`, `Prefs` (language, theme, access), the boot states, links arriving while the app runs, and the shared connectivity/foreground/periodic sync triggers. |
| `lib/incoming_links.dart`, `lib/sign_in_link*.dart` | Android/iOS app links and the web sign-in fragment. |
| `lib/workspace.dart` | `Workspace`: the stage, the profile and applications as the core holds them, coalesced sync with a quiet notice. |
| `lib/core_port.dart` | `CorePort` and `BridgeCore`: every call the screens make. |
| `lib/shell.dart` | The four destinations, a bar or a rail. |
| `lib/board.dart` | `BoardScreen`, `PostingScreen`, `ApplyScreen`, `salaryOf`. |
| `lib/applications.dart` | `ApplicationsScreen`, `ApplicationScreen` (withdraw); a compare-write conflict offers explicit server-copy or device-copy resolution. |
| `lib/profile.dart` | `ProfileScreen`, `ProfileForm` (the résumé read from a file); a profile sync conflict offers explicit server-copy or device-copy resolution. |
| `lib/claire.dart`, `lib/claire_settings.dart`, `lib/device_model.dart` | Claire, Where Claire thinks, the device's model. |
| `lib/tools.dart` | `ToolsScreen`: the four tools. |
| `lib/agent.dart` | `AgentScreen`: the agent's settings and log; applying in the candidate's name only after their consent, in its words, with their daily limit (ADR-0047), and stopped in one tap; compare-write conflicts offer explicit server-copy or device-copy resolution. |
| `lib/assistant.dart` | Claire's suggestions in Careers' words (`careersLook`) for the shared screens of `dutiva_assistant`: the question and the packages waiting on the board, the settings in Settings. |
| `lib/settings.dart` | `SettingsScreen`: preferences, the export, deleting the profile, deleting the account, help, signing out. |
| `lib/ui.dart` | The shared widgets, `failureWords`, `confirm`, haptics; `SyncLine` draws conflict resolution only when the row supplies both resolution callbacks. |
| `test/fake_core.dart`, `test/app_test.dart`, `test/workspace_test.dart` | The in-memory fake (a profile before applying, once per posting, a withdrawn one closed, the crisis rule before any model) and 44 app tests: the board's family opening (brand, welcome, Claire's corner, the end, the theme switch); the sign-in bar's language and theme switches; Ctrl+2 and back; web board and device links read (`portalLink`, `isCareersLink`); opened at Apply through signing in (French) or while the app runs; sign-in by code or link, a refused link, resend and six-digit verification; the board filtered, a posting, applying needing a profile and the résumé read from a file; applying once then withdrawing; Claire coaching and a crisis reaching no model (each at phone and laptop, English and French, light and dark); Claire on this device; the tools and the score's hedge; the tools asking for a résumé or a job's title and description, answered in the app's language; conflicted profile resolution in English and French, including confirmation cancellation; an invalid years entry refused; the agent (a bad board refused, a search run) on a laptop in dark; a queued package unable to send twice, with its outcome shown; an unconfirmed package telling the candidate the answer was lost, never offering another automatic send, and allowing them to close it in English and French; Claire's suggestions (asked once then a package sent by the tap, skipped in French and dark) and auto-apply on consent (asked in its words, refused then agreed, a higher limit asking again, stopped in one tap); settings (export, cancelling its save, delete, sign out); offline in French and dark. `workspace_test.dart` proves a sync asked during one follows it rather than being dropped. |

## The web app

`tool/deploy_web.sh --build careers` rebuilds the browser core, builds
the app with `--base-href /app/` and serves it at
`careers.dutiva.ca/app` from the one Vercel project
([ADR-0043](../adr/0043-platform-public-surface.md)), with the app
headers
(its own permissions policy, `noindex`, the page itself uncached).
`dutiva.ca/careers/portal/...` redirects there with its path, so a
posting's Apply link still opens at the posting (`portalLink` reads
`/app/jobs/<id>[/apply]`).
`tool/check_pwa.dart` keeps `apps/careers/web` an installable, offline web
app. Its `.well-known/assetlinks.json` and
`.well-known/apple-app-site-association` are routed by the one deploy for
native app links; both intentionally carry placeholders until the release
signing fingerprint and Apple team ID are known.

## Android and iOS

Android store ID: `ca.dutiva.careers`. Product mark: briefcase
(`tool/brand_icons.py careers`). See [shared native packaging](Architecture.md#shared-native-packaging)
for the common build, signing, backup, icon and launch-screen rules. A native Careers link is
read both when it cold-starts the app (`app_links`' initial link) and when it
arrives while the app is already running. See [shared background sync and suggestions](Sync.md#background-sync-and-suggestions)
for the settings and privacy rules. Product-specific evidence follows. Checked on an Android 17 emulator with a synthetic candidate:
the closed worker completed live server reads. No quiet word has been posted
there because the account had no awaiting application package.
