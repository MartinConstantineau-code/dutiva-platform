# Notices

Third-party code and model licences for the parts that ship in the
apps. Each product's app also renders its own About or Licences screen.

## Voice model

Voice model: Pocket TTS by Kyutai, CC BY 4.0,
<https://huggingface.co/kyutai/pocket-tts>; converted for on-device use.

The shipped weights come from
`kyutai/pocket-tts-without-voice-cloning` (the same model with the
voice-cloning encoder zeroed), `english_2026-10` at revision
`a7056f505a4a8ca72d8b5fb1440071d6f1a35739`. The donor clip is CC0
(`kyutai/tts-voices`, `voice-donations/3973_enhanced.wav` at
`323332d33f997de8394f24a193e1a76df720e01a`). CC BY 4.0 forbids added
restrictions: the weights ship unencrypted in app-private storage.

## Code

| Piece | Licence | Used for |
|---|---|---|
| `ptts` (`gabrieldemarmiesse/xn-ptts`, rev `7efa26973f81bba42cf2ace8da2c1eb9b605d54d`) | MIT OR Apache-2.0 | The Pocket TTS runtime in `core/dutiva-speech` |
| `xn` 0.2.11 | MIT OR Apache-2.0 | The tensor/nn library `ptts` runs on |
| `hf-hub` 1.0 | Apache-2.0 | The offline voice tool's gated download (never in the app; the engine builds `ptts` without `hub`, so nothing downloads at run time) |

`xn`'s `kai` feature is not enabled: it pulls in Apache-2.0-only
KleidiAI code. If it is ever enabled, add KleidiAI here.
