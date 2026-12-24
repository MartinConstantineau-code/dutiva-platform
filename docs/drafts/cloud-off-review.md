# Cloud-off review: server calls that still reach outside

2026-11-28 — Dutiva's cloud AI providers are switched off. This table is
only a review of the remaining server-side external calls named in the
launch round; it switches nothing on or off. “Member content” means words,
audio or records a member wrote or uploaded, not public legal pages.

| Service | When it runs | What leaves Dutiva | Where it goes | What breaks if it stops |
|---|---|---|---|---|
| Wellness moderation | Inline when a community post or note is submitted, and again in the moderation worker for queued or retried items. | The submitted text and, when present, parent-thread context. Those words can be member content. | In the current repo, the `mira_ambient` provider chain in `portal_ai_providers`; the old `MOD_MODEL_*` env pair is retired in code. With every provider disabled, no request is made. | Moderation model verdicts and bot prose become absent. The designed failure is closed, not open: content stays held for human review and bots stay quiet. If a live deployment still uses `MOD_MODEL_BASE_URL`, it is deployment drift and needs inspection before any decision. |
| Mira speech-to-text | Only when a signed-in Wellness member uses voice dictation through `portal-voice` `transcribe`. | The member's audio clip, its content type, language (`en` or `fr`) and the configured transcription model name. This is sensitive member content. | `MIRA_STT_URL` at `/audio/transcriptions`, using `MIRA_STT_KEY`; the exact processor depends on the configured endpoint. | Dictation is unavailable (`voice_not_configured` or an upstream error). Typed text and the keyboard's own dictation still work; Mira text chat is unaffected. |
| Mira web search and fetch | Only inside a Mira server turn if the model chooses the `web_search` or `web_fetch` tool. The tools are removed entirely unless the member has consented to cloud processing. | For search, a model-generated query capped at 400 characters; the contract says it must be generic and carry no member identifiers. For fetch, a URL from that turn's results or an allowlisted public-health host. Page results returned to the model are untrusted input. | `MIRA_SEARCH_URL` (default `https://ollama.com/api/web_search`) and `MIRA_SEARCH_FETCH_URL` (default `https://ollama.com/api/web_fetch`), authenticated by `MIRA_SEARCH_KEY`. Overrides must be HTTPS outside loopback-only validation and cannot carry URL credentials, a query string or a fragment. | Mira loses current-web lookup and page fetching. It can still answer from the member record and curated corpus, with search reported as unavailable; with cloud AI off, the server chat refuses before this point anyway. |
| HR law monitor | On the authorized scheduled sweep of public Canadian legislation pages; `HF_TOKEN` is used only for URL recovery after repeated failures and for summaries of detected public-page changes. A separate best-effort analysis path can use the `law_monitor` or `advisor_chat` model route. | Public law names, jurisdictions, page/fetch status, and snippets or factual descriptions of changes. No member or organization record is sent for this purpose. | `https://api-inference.huggingface.co/v1/chat/completions` with `HF_TOKEN` for recovery/summaries; the separate analysis path uses whichever configured provider the model route names. | The monitor still fetches public pages and records factual change/broken/redirect events without the token, but recovery suggestions and rich summaries stop; rows get generic summaries and null analysis rather than invented detail. |

## Decision boundary

This review does not approve any of these calls. Moderation and Mira's
speech/search paths can carry member content or member-derived queries;
the law monitor carries public legal material. Martin decides each one
separately after legal/privacy review and after the spend-cap gate lands.
