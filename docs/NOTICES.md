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
| `tokenizers` 0.23.2 | Apache-2.0 | The checkpoint's `tokenizer.json` (`ptts`'s `hf` feature) |
| `esaxx-rs` 0.1.10 | Apache-2.0 | SentencePiece pieces, under `tokenizers` |
| `spm_precompiled` 0.1.4 | Apache-2.0 | The tokenizer's embedded unigram data, under `tokenizers` |
| `ureq` 3.5 + `rustls` 0.23 + `ring` | MIT OR Apache-2.0 / Apache-2.0 OR ISC OR MIT / ISC-style | An HTTP client `tokenizers` links for `from_pretrained` — never called; the tokenizer loads from a checked file |
| `safetensors` 0.7 | Apache-2.0 | Weights and the voice state on disk |
| `sha2` 0.10 | MIT OR Apache-2.0 | The asset hash check |
| `ebur128` 0.1.11 | MIT | Loudness normalization inside `ptts` |
| `hf-hub` 1.0 | Apache-2.0 | The offline voice tool's gated download — the tool is its own workspace and never ships in an app; `ptts` is built without `hub`, so nothing downloads at run time |

`xn`'s `kai` feature is not enabled: it pulls in Apache-2.0-only
KleidiAI code. If it is ever enabled, add KleidiAI here.
