# Roadmap

Back to [Home](Home.md) or [Understanding Dutiva](../README.md). This page is the shared platform follow-up guide. It retains open checks from the original platform work; the [dated spike record](../validation/0001-native-platform-spike.md) preserves the original measurements. The [current platform decision](../adr/0043-platform-public-surface.md) controls direction, not the historical numbered action list.

## How to read this roadmap

This page tracks the platform action items from its original architecture decision, not every product's complete roadmap. Completed implementation records show what was observed at their dates. The [active plans](../plans/README.md) cover current planned work, while each [product page](../README.md#our-products) describes its own implementation and limitations. A plan is not a release.

## More technical details

## Done

Completed implementation entries are historical evidence in
[the implementation log](../validation/implementation-log.md). They are not
current truth by themselves; use the wiki pages for how the platform works now.

## In progress

- **Platform verification:** the original Android and Linux spike is historical evidence. Remaining live Invest write/sync and physical-device checks are listed below; do not treat later emulator reads as full live write or physical-device proof.
- For implementation and research tracks, use the [working plans](../plans/README.md). For approved direction not yet adopted, use [architecture adoption](../architecture/adoption.md).

## Next, needing nothing outside this repo

Local and emulator checks can continue without a new product decision. For Santé, consult [running Wellness](Wellness-App-Running.md), [the sync verification gaps](Sync.md#not-built-yet) and [testing](Testing.md). Background reads have already been observed on an Android emulator; signed-in memory turns, any remaining Realtime/app-lock checks and physical-device behavior require their own evidence. A signed-in live write needs the appropriate authorization and account.

## Waiting on something

| Item | Waiting on |
|---|---|
| Live sync against the Invest project | Confirming the current Invest migrations/functions are applied and deployed, then an invited signed-in holder; `record-cash` and the memory vault exist in `backends/invest` |
| Mira's face and C2 (June) voice implementation | The core, app and server speak-action pieces are built, not yet heard on a device; the listening test chose Pocket TTS. Next: donor/privacy review, recordings (greeting and safety replies in both languages), release eligibility and device verification. Local June was selected; a June voice server is not approved for deployment ([current voice behavior](Voice.md), [dated plan](../plans/mira-avatar.md#ready-for-june-on-the-device)) |
| Native APNs/FCM delivery | The founder's Apple/Firebase server secrets, Android client Firebase dart-defines, iOS signing and live hardware verification; platform token registration and `portal-notify` implement both channels |
| Cloud AI spend-control activation | Live budget values, deployment verification and the legal/consent gate; cost telemetry and ceiling machinery exist in the backends |
| Law 25 privacy impact assessment | Legal review; see [privacy review inputs](../drafts/README.md#privacy-review-inputs) |
| Product account boundaries in privacy notices (ADR-0046) | Legal review of [the bilingual draft and its exceptions](../drafts/privacy-separate-accounts.md) |
| Invest memory-vault rollout | Confirming/apply migrations `0030`–`0034` on the live project, then a signed-in native sync; Wellness's schema is live |
| iOS signing and a device run; watchOS and visionOS builds | An Apple account, physical hardware or a hosted runner |
| The Wear OS app on a watch or emulator | A machine with more free memory, or a real watch |
| Cold start and memory on real hardware | A real phone |

## Known gaps

- **Single-repository web cutover:** `dutiva-platform` is now the only maintained source. The preview assembly no longer fetches or builds retired repositories. The combined production deploy is blocked in both the shell entry point and CI until missing public functions are replaced or explicitly retired, then tested in a staged deployment. Required inventory: Personnel signing links (native signing exists; verify legacy EN/FR link routing, token scope and completion), workspace auth confirmation, public job-posting deep links, demo retirement/replacement; Santé staff moderation and public/legal routes; Investissement public/legal routes and native app-link verification files. Verify language, noindex, redirects, CSP, product-specific origins, service-worker retirement, cron and anonymous/authenticated smoke, with a known-good rollback. Do not publish draft legal wording, weaken authorization or assume historical public URLs have already been withdrawn. Existing production remains unchanged. [Preview build and release rules](Build-and-Toolchain.md#setting-up-a-machine).

- **Synchronization:** generic replication is partly built. Background work has Android emulator evidence; iOS scheduling is implemented but no closed task has been observed. Physical-device checks remain open. [Sync](Sync.md#not-built-yet) owns the exact scope, settings and remaining verification.
- **Self-authored French needs review before release.** The
  [generated French review list](../review/french.md) is the source for the
  current count, English/French pairs and screen coverage; see
  [Internationalization](Internationalization.md) for how to update it.
  Do not copy the changing count into the roadmap.
- **Mira and the memory vault:** signed-in end-to-end verification of consented memory use remains open; see [current memory rollout evidence and limitations](Memory-and-AI.md#what-exists-today). A saved memory is not automatically eligible for assistant access.

