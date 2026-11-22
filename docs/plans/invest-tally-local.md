# Tally on the device and on the holder's own model

The plan for [ADR-0015](../adr/0015-invest-tally-own-and-device-models.md).
Each phase lands whole: core, both bindings, the app, tests, the wiki.

## Phase 1: the holder's own model (done, 2026-11-21)

- The core: `tally_local.rs` (where Tally thinks, the holder's own model
  and key, the turn for a device model and its reply filed, conversations
  in the vault, migration 20) and `model_api.rs` (the address rules and
  stream reading, shared with Mira and the own voice).
- Both bindings carry the calls; `tally_send` takes the language.
- The app: "Where Tally thinks" (`tally_model_screen.dart`), the
  conversations kept on the device, the `TallyDeviceEngine` seam with no
  engine yet.

## Phase 2: models on the device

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

## Phase 3: proposals from a local turn

- The prompt asks for proposals in Tally's action grammar at the end of
  a reply; the core parses and keeps them with the message.
- The holder sends one to the review inbox: a new server action checks
  it as `invest-ai` checks its own (symbols, the Charter's gates) and
  files it as an `agent_suggestions` row; accepting stays the server's.
