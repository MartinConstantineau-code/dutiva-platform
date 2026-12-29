# Tally on the device and on the holder's own model

**Status:** implemented_in_part in the repository with runtime verification
mixed (2026-12-26). Phases 1–3 are recorded as built; browser WebGPU evidence
is recorded below, while Android-phone, Apple and Chrome built-in model
runtime verification remains open.
**Next review:** Before claiming Android-phone, Apple or Chrome built-in model runtime support or changing model execution authority.

The plan for [ADR-0047](../adr/0047-ai-speech-autonomy.md).
Each phase lands whole: core, both bindings, the app, tests, the wiki.

## How to read this plan

This plan lets a holder choose where Tally thinks, including compatible device models and the holder’s own model. A model’s proposal is not permission to carry out a consequential action. Read [the AI decision](../adr/0047-ai-speech-autonomy.md) and [current app reference](../wiki/Invest-App.md) before interpreting dated phase notes.

## More technical details

## Phase 1: the holder's own model (done, 2026-11-21)

- The core: `tally_local.rs` (since 2026-11-22 folded into `assistant.rs`, ADR-0047) (where Tally thinks, the holder's own model
  and key, the turn for a device model and its reply filed, conversations
  in the vault, migration 20) and `model_api.rs` (the address rules and
  stream reading, shared with Mira and the own voice).
- Both bindings carry the calls; `tally_send` takes the language.
- The app: "Where Tally thinks" (`tally_model_screen.dart`, since 2026-11-22 the shared screen in `tally_thinks.dart`), the
  conversations kept on the device, the `TallyDeviceEngine` seam with no
  engine yet.

## Phase 2: models on the device (built, 2026-11-21)

- **Android:** Gemini Nano through ML Kit's GenAI Prompt API where the
  phone has it (its API is still beta: pin the version, say so in the
  wiki), otherwise Gemma through LiteRT-LM, downloaded on the holder's
  say (its size first, Wi-Fi suggested), kept in app-private storage
  and removable.
- **iOS and macOS:** Apple Foundation Models (iOS/macOS 26, Apple
  Intelligence devices), otherwise Gemma through LiteRT-LM.
- **The browser:** Gemma on WebGPU, its files served from Dutiva's own
  origin (the CSP allows no other script source).
- Each engine is a platform plugin in the app (an in-repo package),
  never in the core. Third-party Flutter wrappers were looked at on
  2026-11-21: the Gemma one was discontinued and renamed, and the Apple
  ones are early; write thin plugins over the platforms' own APIs.
- **Open decision:** where Gemma's weights come from. Hugging Face's
  Gemma repositories need a signed-in, licence-accepted download; Dutiva
  hosting them (with Gemma's terms notice) needs storage and bandwidth.

## Phase 3: proposals from a local turn (built, 2026-11-21)

- The prompt asks for proposals in Tally's action grammar at the end of
  a reply; the core parses and keeps them with the message.
- The holder sends one to the review inbox: a new server action checks
  it as `invest-ai` checks its own (symbols, the Charter's gates) and
  files it as an `agent_suggestions` row; accepting stays the server's.

## How phases 2 and 3 landed

- `packages/dutiva_device_ai`: Android (ML Kit `genai-prompt`
  1.0.0-beta5 for Gemini Nano; LiteRT-LM 0.19.1 for Gemma, CPU), iOS
  (Foundation Models; Gemma not yet), the browser (`web/device_ai.js`:
  Chrome's Prompt API; Gemma on WebGPU, first through MediaPipe
  `tasks-genai` 0.10.30, since 2026-11-22 through LiteRT-LM for the web in
  the worker Wellness uses, installed by `tool/fetch_web_gemma.sh`). The app's minimum
  Android is 8.0 (API 26), as ML Kit's Prompt API needs.
- Gemma 4 E2B comes from `litert-community/gemma-4-E2B-it-litert-lm`
  (Apache-2.0, not gated): `gemma-4-E2B-it.litertlm` on a phone,
  `gemma-4-E2B-it-gpu.litertlm` in a browser. The holder may add their
  own Hugging Face token; a mirror can stand in (`--dart-define
  GEMMA_MIRROR=…`). Dutiva hosting it needs storage that takes a 2.6 GB
  file (Supabase's plan caps a file at 50 MB).
- Phase 3 needed no new server action: a kept fact is the core's own
  memory record; a kept symbol goes through the existing watchlist call.
- **Verified (2026-11-22):** Gemma 4 E2B in a Chromium browser on
  WebGPU, under the site's isolation headers: the 2.3 GB download (about
  four minutes, kept in 64 MB pieces), loading, an answer in Gemma's
  chat format that used the portfolio's numbers and ended with a
  `REMEMBER:` proposal, and removing it. The Android plugin compiles
  against ML Kit `genai-prompt` 1.0.0-beta5 and LiteRT-LM 0.19.1.
- **Not verified yet:** Gemini Nano and Gemma running on an Android
  phone (the build machine's disk was full, so no APK reached the
  emulator; Gemini Nano also needs a phone with AICore), Apple
  Foundation Models (no Mac here to build iOS), Chrome's built-in model
  (not in this machine's browser).
