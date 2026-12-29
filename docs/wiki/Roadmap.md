# Roadmap

Back to [Home](Home.md). The action items are those of
[ADR-0001](../archive/adr/0001-native-platform.md); the spike-results section of
[the validation record](../validation/0001-native-platform-spike.md)
records the measurements. This page says where each one stands.

## Done

Completed implementation entries are historical evidence in
[the implementation log](../validation/implementation-log.md). They are not
current truth by themselves; use the wiki pages for how the platform works now.

## In progress

- **The spike (item 2)** is done on Android and Linux except for the live
  sync to the Invest Supabase project and measurements on real hardware.

## Next, needing nothing outside this repo

1. **Wellness on a device:** live updates against Wellness's Realtime,
   the app lock, and the Android sync while closed, each checked on a
   phone or emulator. The table, column and function names already match
   the real project
   ([Testing](Testing.md#names-against-a-real-project-without-an-account));
   a signed-in run (it writes to the member's account) is still to come.

## Waiting on something

| Item | Waiting on |
|---|---|
| Live sync against the Invest project | Confirming the current Invest migrations/functions are applied and deployed, then an invited signed-in holder; `record-cash` and the memory vault exist in `backends/invest` |
| Mira's face, C2 (June), and [ADR-0004](../archive/adr/0004-voice-sources.md) (proposed 2026-11-12) | The core, app and server speak-action pieces are built, not yet heard on a device; the listening test chose Pocket TTS. Next: the founder accepting ADR-0004, the recordings (the greeting and her safety replies, both languages), and the host/secrets for `portal-voice` ([plan](../plans/mira-avatar.md#ready-for-june-on-the-device)) |
| Native APNs/FCM delivery | The founder's Apple/Firebase server secrets, Android client Firebase dart-defines, iOS signing and live hardware verification; platform token registration and `portal-notify` implement both channels |
| Cloud AI spend-control activation | Live budget values, deployment verification and the legal/consent gate; cost telemetry and ceiling machinery exist in the backends |
| Item 7: the Law 25 privacy impact assessment | A legal review |
| Separate accounts in each product's privacy notice (ADR-0002 item 5) | Legal review (item 6); the wording is drafted in both languages: [privacy-separate-accounts](../drafts/privacy-separate-accounts.md) |
| Invest memory-vault rollout | Confirming/apply migrations `0030`–`0034` on the live project, then a signed-in native sync; Wellness's schema is live |
| iOS signing and a device run; watchOS and visionOS builds | An Apple account, physical hardware or a hosted runner |
| The Wear OS app on a watch or emulator | A machine with more free memory, or a real watch |
| Cold start and memory on real hardware | A real phone |

## Known gaps

- **Generic row-level replication is not built.** Sync is still
  feature-specific: cash, memories and several Wellness records have
  offline-first paths, while many product writes remain online-only
  ([Sync](Sync.md#not-built-yet)).
- **Background sync is Android-only.** The apps sync on start, after a
  change, on returning to the foreground, every 15 minutes while open, and
  on request; on Android the member may also turn on an hourly sync while
  closed, checked for live reads on an Android 17 emulator but not physical
  hardware. iOS has the wiring but no observed closed task yet
  ([Sync](Sync.md#not-built-yet)).
- **Self-authored French needs review before release:** 793 strings,
  listed with their English and screens in
  [docs/review/french.md](../review/french.md) (all of Wellness's
  catalogue, whose French is self-authored on the web too, Invest's
  native words and the shared carrying words). Invest's ported strings
  carry the web's authored French
  ([Internationalization](Internationalization.md)).
- **Mira and the memory vault:** `portal_memory_items` is live on
  Wellness's project (2026-11-20), mirrored from `portal_mira_memories`.
  `mira-chat` reads the vault's `portal_memory_context` (live
  2026-11-20, with migration `20261120000001`), so a memory kept in the
  native app is expected to be in her context. The housekeeping job was
  scheduled by the migration applied 2026-11-28. Not yet watched end to
  end with a real member's turn.

