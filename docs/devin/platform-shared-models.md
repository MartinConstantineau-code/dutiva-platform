# Devin: one copy of each model per device (ADR-0030)

Paste after `shared-rules.md`. ADR-0030 is accepted (2026-11-25).

---

## Task

Build ADR-0030: a shared, content-addressed store for public model files
so a model downloaded by one Dutiva app is used by the others without a
second download, on Android, the web, Linux and Windows (iOS and macOS
when a Mac runner is available). Nothing touches a server except the
new static origin `models.dutiva.ca`, which you prepare and the founder
deploys.

## Repository

`martin.constantineau/dutiva-platform` (write): `packages/dutiva_device_ai`
(Dart, the Android plugin in Kotlin, the web side), the web ear and
voice loaders, every app with an assistant (Wellness, Invest, HR,
Careers), `deploy/`, `site/` or the Vercel config for the new origin,
the privacy notices' drafts, the wiki.

## Read first

ADR-0030 in full, ADR-0018 (with its amendments), ADR-0016, ADR-0002
(decision 5), ADR-0008, ADR-0027; `docs/wiki/Memory-and-AI.md`,
`Voice.md`, `Build-and-Toolchain.md`, `Testing.md`;
`packages/dutiva_device_ai` in full, especially `GemmaFile.kt` (today's
pinned download and SHA-256 check) and `device_ai_web.dart`.

## Work, one merge request each

1. **The store's rules** in `dutiva_device_ai`: content addressing by
   SHA-256, the manifest (name, revision, size, the apps that list it),
   the pinned list as the only way in, the per-load hash check (or a
   verified marker valid only while size and mtime are unchanged), the
   off switch, and removal only when no installed app lists a file.
   Unit tests, including that an unpinned or corrupted file is refused
   and the app falls back to its own download.
2. **Android:** a `ContentProvider` in the package, exported read-only
   behind a `signature`-level permission declared once for all Dutiva
   apps; discovery of the installed Dutiva apps that hold a file;
   `GemmaFile.kt` checks the shared store before downloading and
   becomes a holder after downloading. Prove it with two Dutiva apps on
   one emulator: download Gemma in Wellness, open Invest's assistant,
   no download, same SHA-256, model loads. Also: uninstall the holder,
   and the other app downloads on the person's yes.
3. **The web:** `models.dutiva.ca` as a static origin with its OPFS
   store, a tiny page loaded in a hidden same-site frame, and a
   handshake that streams the bytes to the app's worker as a
   transferable stream with the hash checked before load; the same for
   the ear models. Headers so only `*.dutiva.ca` origins can frame it.
   Seen in Chrome with two app subdomains: download in one, no download
   in the other. Prepare the deploy; the founder deploys.
4. **Linux and Windows:** the per-user folders ADR-0030 names, with the
   same manifest and checks. Seen on Linux (WSL) and Windows.
5. **The screens:** the "Share downloaded models with my other Dutiva
   apps" switch on each app's "Where [assistant] thinks" screen, on by
   default, with its line in English and French; the model shown once
   with "also used by [app]" and the removal sentence from decision 6.
   Widget tests at phone and laptop, EN and FR, light and dark.
6. **iOS and macOS** (only with a Mac runner): the App Group
   `group.ca.dutiva.models`, used for the store only. Otherwise list it
   under founder actions with the exact entitlements.
7. **Docs:** the privacy notices' line (draft, both languages, in
   `docs/drafts/`), `Memory-and-AI.md`, Roadmap, Home; ADR-0030's status
   updated with what was built and seen.

## Rules that bite here

- Only pinned public model files ever enter the store. No conversation,
  key, token, preference, account or telemetry, in any form.
- Every app checks the hash before it loads a shared file. A failure is
  silent to the person and means a normal download on their yes.
- Each app's own store, keychain and sessions stay in its own container.
- Nothing is downloaded without the person's yes; Wi-Fi first.

## Done

The gate passes; two apps share one model on an Android emulator and in
Chrome, and on Linux and Windows; the screens are tested; ADR-0030's
status line says what was seen.
