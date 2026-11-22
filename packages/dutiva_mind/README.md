# dutiva_mind

Mira's mind on the member's own phone
([ADR-0015](../../docs/adr/0015-wellness-mind-on-the-phone.md)): Gemma 4
E2B, downloaded once from a pinned Hugging Face revision and checked by
SHA-256, run on the phone by Google's LiteRT-LM, and answering the core's
local-model calls (`GET /v1/models`, `POST /v1/chat/completions`) on
`127.0.0.1` behind a token. The core needs no change: it treats the phone
as a member's own model server (ADR-0012), crisis rule and all.

Android only. Elsewhere every call answers `unsupported`.
