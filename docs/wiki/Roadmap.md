# Roadmap

Back to [Home](Home.md). The action items are those of
[ADR-0001](../adr/0001-native-platform.md); the ADR's Spike results
section records the measurements. This page says where each one stands.

## Done

| When | What |
|---|---|
| 2026-11 | June on the device: `core/dutiva-speech` behind `local-voice` — Pocket TTS `english_2026-10` (`xn-ptts` @ `7efa269`, `xn` 0.2.11), hash-checked app-private assets, `june-pocket@1`, safety refused before the model, English only, no clipped endings, v1 tracks on the written sentence; the device check and `local` in `speak_plan`; both bindings; `tool/pocket_voice` builds the asset set offline. The app half: `LocalVoice` wired through `MiraSpeaker` with the exact player and lips, real `cancel`, `tune` for the listening board, June's files installed debug-only by `tool/install_june.dart`, Wellness debug Android builds carrying `local-voice` (arm64 `+dotprod,+fp16`, x86-64-v2, 16 KB pages). Heard on an x86_64 emulator (≈0.06 audio-s per gen-s, ~1 GB resident — under real time, as the device check reports); a mid-range arm64 phone, the 18 M comparison and the listening test are open. |
| 2026-11-08 | The `dutiva-platform` repository, with ADR-0001 (item 1), and the Android build set up for Googlebook OS and Chromebooks (arm64-v8a and x86_64). |
| 2026-11-09 | The Rust core: the encrypted store (SQLCipher with libtomcrypt, no OpenSSL), money, the cash ledger, offline-first sync with Supabase. |
| 2026-11-09 | The Flutter Invest app over the core: sign-in, accounts, totals, recording, adaptive phone and laptop layouts, en/fr, light and dark. |
| 2026-11-09 | The Linux release build launches and creates its encrypted database. |
| 2026-11-09 | Cash per currency, month headers, cancelling an untried entry (race-safe against a running sync), settings for language and theme. |
| 2026-11-10 | The second binding surface (item 2a): UniFFI with the core called from Kotlin and Swift (6 tests each), and a Wear OS client built. |
| 2026-11-10 | Android on the Android 17 emulator (x86_64, 16 KB pages): the encrypted database and its Keystore-wrapped key checked on the device, and the preview build's flows. Two device-only bugs fixed. |
| 2026-11-10 | This wiki, and `tool/check_docs.dart`. |
| 2026-11-10 | The native pass (AGENTS.md rule 8): rounded native shapes (founder's decision), Portfolio and You as a bottom bar or Cupertino tab bar on phones and a rail on wide windows, adaptive dialogs, switches and segmented controls, predictive back, swipe to remove a memory, haptics, edge-to-edge system bars. 32 app tests. |
| 2026-11-10 | The Invest app's Memories screen: reviews, Tally's drafts, kept memories with their consent and device-only state, an undoable removal, revoke-all, in the web's words where it has them; 11 widget tests. On the emulator it showed three fixes: sheets clear of the navigation bar, selections in signal green (not blue), near-square floating buttons. |
| 2026-11-10 | The memory engine in `dutiva-core` (feature `memory`, now in both adapters): store migration 2, every rule of the spec, an outbox with ordered, idempotent ops, a cursor pull that keeps unsent changes, and the Supabase calls written against the Invest draft. 23 new Rust tests, two devices on one fake server included. |
| 2026-11-10 | Item 8: [ADR-0002](../adr/0002-identity-and-cross-domain-memory.md), accepted. One account per product, no server-side link between products, and memory crosses only as a member-carried copy through the share sheet; Wellness is never joined with Dutiva Web. Its binding rules are in this repo's `AGENTS.md`. |
| 2026-11-10 | Item 3: [the memory record spec](../specs/memory-record.md), with draft schemas for Invest and Wellness (table, invariants, RLS, consent functions, the context view, backfill and mirror triggers) and the device's store. The device draft is checked with SQLite; the Postgres drafts are not run. |
| 2026-11-10 | Item 4 for Invest: the design tokens in one JSON source generating Dart and Kotlin, with the brand's contrast floor tested; Invest's shared catalogue (common, statuses, error codes, vocabulary) and money rules ported into `dutiva_l10n`. The app now shows CA$ amounts, the standing disclaimer, the web's sign-in copy, "portfolio" for "book", near-square corners and the fixed status colours. |
| 2026-11-10 | The Invest web app takes the native shapes (D37): the four radius tokens in its `tokens.css`, and every button, field, panel and sheet moved onto them. |
| 2026-11-10 | Quick fixes: four error messages reworded out of retired words (web and native, now caught by both vocabulary tests); a failed sync shows as a chip; Invest web's phone lists no longer overflow in French; the Invest checkout keeps LF so `npm run check` passes on Windows. 34 app tests. |
| 2026-11-10 | ADR-0002's three questions answered: a carried memory shows no origin, only confirmed memories can be sent, and Dutiva Web never receives one. Its rules copied into Invest's and Wellness's `AGENTS.md`; the core test now checks what a carried copy sends to the server. 35 app tests. |
| 2026-11-10 | The memory spec's six questions answered (section 9). The core gives plans and goals a 90-day review and picks each product's server tables by domain; the Wellness draft refuses a Mira-proposed `pattern`. 52 core tests. |
| 2026-11-10 | Item 4 for Wellness: its tokens in `tokens/wellness.json` (the generator now emits one set per product, Invest's output unchanged), and its shared catalogue in `dutiva_l10n` (61 strings, the copy rule's banned words, sign-in errors). Contrast measured in both themes: two light pairs on `surface2` fall short in the web's own palette and are pinned as known gaps. |
| 2026-11-12 | Mira's face, release C1 ([plan](../plans/mira-avatar.md), [Mira's voice](Voice.md)): her lips in the core (`lipsync.rs`, feature `lipsync`, `LipsyncLine` in both bindings), the call's greeting phase (`greet`), `packages/dutiva_mira` (her figure, its rig and generated art, `tool/gen_mira.dart`), her palette (`mira.json`, a day and an evening room), word starts from Android's voice, and in Wellness her face on the call strip, her figure on Mira's tab and the video call. 191 core tests, 119 Wellness app tests, 188 `dutiva_mira` tests. Not yet committed or watched on a device. |
| 2026-11-12 | Mira's voice in Wellness, both releases ([ADR-0003](../adr/0003-voice-processing.md), [Mira's voice](Voice.md)): the core's routes, spoken text, sentences and `portal-voice` (`voice.rs`), the voice call machine (`call.rs`) in both bindings as `VoiceCall`, `packages/dutiva_voice` (Android's on-device recognizer and local voices, the microphone with a voice detector for Dutiva's service), dictation in the check-in, the journal and Mira's composer, Read aloud, voice replies, and the call (open mic or tap-to-talk, sentence by sentence, the screen kept on during calls only). 155 core tests, 94 Wellness app tests. Not yet checked on a device; iOS waits for a Mac. |
| 2026-11-13 | C2's review fixed ([ADR-0004](../adr/0004-voice-sources.md), amended; [Mira's voice](Voice.md)): a safety reply is known by the server's mark (`"safety": true` on `mira-chat`'s `delta` and `replace`), which the core parses and the call carries onto every later sentence of the reply, so `line_source` keeps it from June (recording, else the platform voice, else captions); the app's own key-matching plan is gone. A part's caption indices are its sentence's, placed on the line by `sentence_starts` (`place_part`, a two-sentence fixture). The pack's voice only with an approved recipe (`pack_voice`). A failed exact line ends unfinished, so the call's no-voice note shows. Android's player drains by its head and the known latency, and reports a heard time that never double-counts. `next_part` is async in the bridge; `push_bytes` scans each byte once; `lipsync_line_key` replaces the app's spacing rule; `speak_route` is gone. 227 core tests, 143 Wellness, 16 Kotlin, 16 Swift (not run). Server work required before June: `mira-chat` must send the mark. |
| 2026-11-12 | C2's app half ([ADR-0004](../adr/0004-voice-sources.md), [Mira's voice](Voice.md)): the PCM player in `dutiva_voice` (`DevicePlayer`, Android's `AudioTrack` in streaming mode, heard time from its timestamps), Wellness on `speak_plan` and `line_source` (recorded lines and June through the player with exact lips, the platform voice, captions; a line that fails finishes in captions; safety replies by the core's rule), the recorded pack's place and index (`apps/wellness/assets/voice/`, no line recorded yet), the pace learned from the platform voice alone. 138 Wellness app tests, 11 `dutiva_voice`. No app asks `speak_route` now. The server's speak action and the recordings are not built. |
| 2026-11-12 | C2's core half, June's exact speech path ([ADR-0004](../adr/0004-voice-sources.md), proposed; [Mira's voice](Voice.md)): `SpeakSource`, `speak_plan` and `line_source` with the safety rule; voices as data (`june@1`, recipes, `voices_match`); `SpeechPart`, a WAV reader and `SpeechStream`, the pull stream of `portal-voice`'s NDJSON wire format (defined in `speech.rs`, held to fixtures); the track's `voice` and `timing` keys; `LipsyncLine::exact`; pronunciation as core data with `tool/gen_pronunciation.dart`. Both bindings; 221 core tests, 16 Kotlin. The app, the PCM player and the server are not built. |
| 2026-11-11 | The French review list: `tool/fr_review.dart` lists every string whose French still needs a reviewer (793), with its English and the screens it shows on, as `docs/review/french.md` and `.csv`; `--check` keeps it current. |
| 2026-11-11 | The separate-accounts paragraph for Invest's and Wellness's privacy notices, drafted in both languages for legal review ([draft](../drafts/privacy-separate-accounts.md)); every bottom sheet in both apps opens above the tab bar. |
| 2026-11-11 | ADR-0002's carried memory, built: `carry_text`, `carried_text` and `keep_carried` in the core and both bindings, `packages/dutiva_carry` (the share sheet out, an Android share target in), `CarryText` in both languages, and each app's send sheet and "Keep this?" screen in its own look. A memory kept on this device only cannot be sent. Receiving on iOS waits for a share extension (a Mac). 135 core tests, 38 Invest and 84 Wellness app tests. |
| 2026-11-11 | Wellness: Your data on You (`account.rs`: what Mira may read and "Stop sharing everything", consent to services outside Canada, "Download my data" through the share sheet, "Delete account" through `portal-account`), "Discuss with Mira" on a past day, the review desk's re-indexing for Mira, and habits first in FG5. 134 core tests, 81 Wellness app tests. |
| 2026-11-11 | Wellness: the journal in Your days (`journal.rs`, store migration 8: private pages, shared with Mira one by one and indexed through `portal-embed`), the Sunday letter, Your record on You (`record.rs`) with its switch for Mira, record items in the provider notes with the member's name, and guide links to a record item. 130 core tests, 77 Wellness app tests. |
| 2026-11-11 | Wellness: habits on Today (`habits.rs`, store migration 6: small kindnesses ticked on the day, low-battery versions, offline-first), the glance and Your days (`days.rs`), Mira's photos (`mira_send_with_photos`, re-encoded on the device, sent with the turn only) and renaming, the guide's earlier versions and provider notes (migration 7), FG3 and habit links, and the Knowledge Centre's review desk for staff. 124 core tests, 72 Wellness app tests. |
| 2026-11-11 | Builds and brands: cargokit's Windows runner now exits with the build tool's code, so a failed Rust build fails the Android build instead of packaging the last library (both apps); the debug APK carries the core again. Wellness and Invest have their own launcher icons (adaptive, with a themed variant, from each web app's favicon; `tool/brand_icons.py` for the bitmaps) and launch screens in both themes, Android and iOS. The field guide's links and sign pairs: store migration 5, `set_guide_line_link`, `pair_guide_line`, FG5 (`guide::suggest_link`); a linked line opens its pause, exercise, path or read. 116 core tests, Kotlin and Swift 13 each, 65 Wellness app tests. |
| 2026-11-11 | Wellness on the Android emulator (release build, fake core), with what it showed fixed: stacked cards now keep a gap, Edit shows only where the core says a post can change (`editable`), Back on another tab returns to Today, the sent-request row and the topic title. Found and fixed: post queries never asked for `media_path`, so photos on posts could not show. Then the pieces not built yet: Today's pause tiles, "From the library" and the community pulse (`community_pulse`); Mira's conversations, edit and resend, and Helpful / Not helpful; Bot replies (`hide_bots`); the whole shelf; the guide's gentle checks (`guide::gentle_checks`). 113 core tests, Kotlin and Swift 13 each, 63 Wellness app tests. |
| 2026-11-11 | ADR-0002's rules in Dutiva Web's `AGENTS.md` (the HR repo), as in Invest's and Wellness's, with Dutiva Web's two of its own: it never receives a carried item, and Wellness is never joined with it; the sunset `/wellness` portal stays unrouted. |
| 2026-11-11 | Fonts: Newsreader (OFL) bundled in `dutiva_design` for Wellness's titles, one variable file with its weight and optical size set from the style, its licence on the app's licence page. Text and money stay in the platform's own font (the founder's decision): Inter and JetBrains Mono are the web's only. 22 design tests. |
| 2026-11-11 | Wellness: live updates (`live.rs`: the Realtime channel for a room, a conversation and the member's notes, the 45 s poll kept while it is down), editing a post and appeals (posts, notes, note requests), reporting a note, the library's pick for the time of day and the Knowledge Centre (areas, topics with how sure they are, where sources differ, their sources). Both apps: an opt-in sync while closed on Android (WorkManager, hourly, on a network), unverified on a device. 107 core tests, Kotlin 12 and Swift 12, 56 Wellness app tests. |
| 2026-11-11 | Wellness: room search, a room refreshing every 45 s while open, the 9-8-8 dial button on the support card, sharing a check-in to the square (opt-in each time), private notes (`notes.rs`: inbox, requests, threads, blocks, reports), photos (`media.rs`: re-encoded on the device, uploaded to the private bucket, reviewed first), and the library (`library.rs`: themes, reads with their sources, paired exercises, the pause row). Both apps: the app lock (Face ID, fingerprint or passcode, `local_auth`) and a sync every 15 minutes while open. 99 core tests; 50 Wellness and 36 Invest app tests. |
| 2026-11-11 | Wellness: Mira's greeting on Today, the pauses (breathe, ground, soften; never stored), guided practices and paths (`practice.rs`: runs and their reflections, one path at a time, finished when the last step is checked), and the community (`community.rs`: rooms, threads and replies under handles, every post through `community-submit` with the server's verdict, a crisis hold met with support, reports). A Community tab. 93 core tests, Kotlin and Swift 11 each, 40 Wellness app tests. |
| 2026-11-11 | Mira's conversation and the field guide, in Wellness. Mira: `mira.rs` (the `mira-chat` stream read as server-sent events, a failed turn taken back, proposals kept only on the member's word), a Mira tab, "Tell Mira instead" and "Build my guide with Mira". The field guide: `guide.rs` and store migration 4 (nine sections, the core's kinds per section, the hard-day card never shared or written by Mira, archive on remove, "Still true?" at 120 days), the day's mode on the check-in on its own queue, the hard-day card on Today, Mira's guide lines. 84 core tests, Kotlin and Swift 10 each, 31 Wellness app tests. |
| 2026-11-11 | Wellness's check-in on Today: `checkin.rs` in the core (one per day, the web's rules, saves queued by revision, a PostgREST upsert on `portal_checkins` and the 14 newest days pulled; store migration 3), `save_checkin`, `checkin` and `recent_checkins` in both bindings, and the web's card in its words (`WellnessToday`); a sync sends check-ins before memories. 66 core tests, Kotlin and Swift 8 each, 20 Wellness app tests. |
| 2026-11-11 | Item 4 is done: `tool/gen_tokens.dart` also writes Swift tokens for both products (plain Swift, SwiftUI colours where SwiftUI exists), with 6 Swift Testing tests against the JSON in `swift-check`, run on Linux with Swift 6.4.2. |
| 2026-11-11 | Native string resources (item 4): `tool/gen_strings.dart` writes Android `strings.xml` and an Apple String Catalog from `dutiva_l10n`. The Wear app's strings now come from the catalogue (`InvestLedger`, shared with the phone app); the account count is a plural on both. |
| 2026-11-10 | `apps/wellness`, the second app: its own store identity, account and encrypted vault (`Core::open_wellness`, a sync with no cash ledger, `open_wellness_preview`, in both bindings), `wellnessTheme`, invite-only sign-in, Today with the time-of-day welcome and ambient light, What Mira knows (proposals, "Still true?", kept, Forget, Teach Mira) and You. 16 app tests; 54 core; Kotlin and Swift 7 each. |

## In progress

- **The spike (item 2)** is done on Android and Linux except for the live
  sync to the Invest Supabase project and measurements on real hardware.
  iOS waits for a macOS runner.

## Next, needing nothing outside this repo

1. **Wellness on a device:** live updates against Wellness's Realtime,
   the app lock, and the Android sync while closed, each checked on a
   phone or emulator; iOS's BGTaskScheduler wiring with a Mac. The
   table, column and function names already match the real project
   ([Testing](Testing.md#names-against-a-real-project-without-an-account));
   a signed-in run (it writes to the member's account) is still to come.

## Waiting on something

| Item | Waiting on |
|---|---|
| Live sync against the Invest project | Supabase work, postponed: `invest-bot` with `record-cash` deployed, and a signed-in holder |
| Mira's face, C2 (June), and [ADR-0004](../adr/0004-voice-sources.md) (proposed 2026-11-12) | The core half and the app half are built (above), not yet heard on a device. Next: the listening test (underway; June's model not chosen), the founder accepting ADR-0004, the recordings (the greeting and her safety replies, both languages), and the Wellness repo's `portal-voice` speak action (streaming parts, naming its voice) and host ([plan](../plans/mira-avatar.md#ready-for-june-on-the-device)) |
| Item 5: APNs and FCM in `portal-notify` | Supabase work |
| Item 6: AI gateway spend caps and cost telemetry | Supabase work |
| Item 7: the Law 25 privacy impact assessment | A legal review |
| Separate accounts in each product's privacy notice (ADR-0002 item 5) | Legal review (item 6); the wording is drafted in both languages: [privacy-separate-accounts](../drafts/privacy-separate-accounts.md) |
| Applying the memory schemas | Supabase work and a run on a scratch schema (the spec's questions are answered) |
| iOS, watchOS and visionOS builds | A macOS machine or hosted runner |
| The Wear OS app on a watch or emulator | A machine with more free memory, or a real watch |
| Cold start and memory on real hardware | A real phone |

## Known gaps

- **Sync covers the cash ledger only.** The general row-level
  replication in ADR-0001 is not built ([Sync](Sync.md#not-built-yet)).
- **Background sync is Android-only and unverified.** The apps sync on
  start, after a change, on returning to the foreground, every 15 minutes
  while open, and on request; on Android the member may also turn on an
  hourly sync while closed, not yet run on a device. iOS has none yet
  ([Sync](Sync.md#not-built-yet)).
- **Self-authored French needs review before release:** 793 strings,
  listed with their English and screens in
  [docs/review/french.md](../review/french.md) (all of Wellness's
  catalogue, whose French is self-authored on the web too, Invest's
  native words and the shared carrying words). Invest's ported strings
  carry the web's authored French
  ([Internationalization](Internationalization.md)).
- **The Wellness app's sync is unverified:** its memory calls are written
  against the `portal_memory_items` draft, not applied yet.
