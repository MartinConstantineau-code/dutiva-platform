# Core: `dutiva-core`

## Contents

- [Modules](#modules)
- [The `Core` API](#the-core-api)
- [Ledger views](#ledger-views)
- [Money](#money)
- [Errors](#errors)
- [Memory](#memory)
- [Check-ins](#check-ins)
- [Steadying](#steadying)
- [The portfolio](#the-portfolio)
- [The field guide](#the-field-guide)
- [Practices](#practices)
- [Habits and your days](#habits-and-your-days)
- [The journal, the letter and Your record](#the-journal-the-letter-and-your-record)
- [Your data](#your-data)
- [Gentle checks](#gentle-checks)
- [The community](#the-community)
- [Mira](#mira)
- [Mira's voice](#miras-voice)
- [Check-ups](#check-ups)
- [The Charter](#the-charter)
- [Writing the Charter](#writing-the-charter)
- [Headlines](#headlines)
- [Tally](#tally)
  - [One assistant on the device](#one-assistant-on-the-device)
- [Trades](#trades)
- [HR](#hr)
- [Press](#press)
- [Ops](#ops)
- [Sentinel](#sentinel)
- [Careers](#careers)
- [Library](#library)
- [The assistant's autonomy](#the-assistants-autonomy)
- [The preview book](#the-preview-book)

Back to [Home](Home.md). The one library behind every Dutiva app and
device (`core/dutiva-core`, Rust edition 2024, version 0.1.0).

Library's product facade records, Wellness's exact-shape assistant,
guidance, journey, community, notes, journal, habit, record and guide-check
records, HR's exact-shape analytics, compliance-score, action, model-route,
settings, Advisor, support, attachment, organization-close, calendar, candidate-assessment, document, signing, workflow, knowledge, schema-driven record and memory-fact records, Careers', Press', Sentinel's, Ops' and Invest's
exact-shape facade records,
the shared assistant-autonomy records, the local/own-assistant records,
the shared memory input and Invest's compiled Charter lines
live in the small data-only `core/dutiva-types`
crate (ADR-0031). `dutiva-core` re-exports them at the same paths, so
callers still use `dutiva_core::shelf::ShelfItem`,
`dutiva_core::shelf_own::OwnSite`, `dutiva_core::agent::AgentProposal`,
`dutiva_core::assistant::AssistantTurn`,
`dutiva_core::careers::CareersPosting`, `dutiva_core::press::PressDraft`,
`dutiva_core::sentinel::SentinelGate`, `dutiva_core::ops::OpsHelmReply`,
`dutiva_core::trades::NewTrade`, `dutiva_core::mira::MiraProposal`,
`dutiva_core::notes::NotesInbox`, `dutiva_core::days::DayCard` and
`dutiva_core::guide::GentleChecks`,
`dutiva_core::memory::NewMemory`, `dutiva_core::charter_draft::CompiledLine`,
`dutiva_core::hr_analytics::HrExpiries` and
`dutiva_core::hr_advisor::HrAdvisorThread`;
the crate carries no domain rules and no binding-generator dependency.

## Modules

| Module | Feature | What it owns |
|---|---|---|
| `lib.rs` | none | Re-exports, and `version()`: the crate version, shown in each app's settings. |
| `error.rs` | none | `CoreError` and `Result`. |
| `money.rs` | none | Parsing and formatting amounts. Pure; no database. |
| `agent.rs` | `agent` | How much the assistant may do, chosen by the person ([ADR-0034](../adr/0034-assistant-autonomy.md); store migrations 33, 34 and 59): the level (`off`, `suggest`, `prepare`; `suggest` until chosen) and the kinds allowed to act, in `meta`; every kind's ceiling (`read`, `organize`, `remind`, `draft` may act; `record`, `send`, `money` only prepare; `verdict` stays a suggestion); proposals in `agent_proposals` with their subject, sources, payload, expiry (7 days) and, once done, how to take them back; the log. What each product proposes lives with that product's rules (`shelf.rs`, `hr_agent.rs` and the modules below); this module holds the shared scheme and dispatches to them. See [The assistant's autonomy](#the-assistants-autonomy). |
| `store.rs` | `store` | The encrypted database, its schema and migrations, `meta` rows, `wipe`. See [Store and encryption](Store-and-Encryption.md). |
| `ledger.rs` | `store` | Accounts, entries, recording, totals, cancelling, and the outbox queries the sync uses; with `portfolio`, adding an account (at a broker or for practice, CAD or USD, no cash until a deposit) and renaming one, straight to the server. |
| `api.rs` | `sync` | `Core`, the object apps without a product facade hold; sign-in, ledger calls, `sync`. |
| `wellness_facade.rs` | `wellness` | Wellness’s owned product facade (ADR-0031): `WellnessCore` opens the product vault and exposes only account, sync, vault, memory, check-in, community, journey, guide, journal, record and journey-consent methods, including conflict-resolution primitives, plus Mira, voice, reminder, habit and shared assistant methods. Shared account/sync/vault/memory and assistant-autonomy methods use explicit shared-service delegates; check-in, community, journey, guide, journal, Mira, voice, reminder and habit rules implement `WellnessCoreRef` in their product modules. Both adapters and the Wellness app call the facade. |
| `wellness_work.rs` | Wellness granular features with `sync` | Wellness’s borrowing implementation context (ADR-0031): the narrow seam through which product rules use shared store, session, sync, memory/account and assistant services, without dereferencing the whole crate-private core. |
| `invest_facade.rs` | `invest` | Invest’s owned product facade (ADR-0031): `InvestCore` opens the product vault and exposes only account, sync, vault, memory, ledger, portfolio, checkups, trades, Charter, news, shared assistant and Tally methods. Portfolio/checkup/trade/Charter/news/Steady/Tally and cash-ledger rules use `InvestCoreRef`; shared account/sync/vault/memory/assistant still use `Core`; both adapters and the Invest app call the facade. Wellness’s facade no longer exposes that ledger. |
| `remote.rs` | `sync` | The `Remote` trait (what the core needs from a backend) and `Session`. |
| `row_sync.rs` | `trades` | Generic member-owned row replication: the ordered row outbox, write stamps, tombstone-aware server admission, and the stored refusals product UI can list and dismiss. Invest’s watchlist, recurring contributions and scenarios are its first tables. |
| `supabase.rs` | `sync` | `Remote` over Supabase, for Invest's project (`Supabase::new`) or Wellness's (`Supabase::wellness`). Every request goes through `http.rs`. |
| `snapshot.rs` | `sync` | The vault as bytes, for the browser (ADR-0008): `vault_snapshot` (the file at rest, still encrypted, every commit folded in), `vault_changes` (the connection's change count, so the app saves only when it moves) and `restore_vault_snapshot` (the bytes back before opening, never over a vault already there). On a device the same calls read and write the file; in the browser, `sqlite-wasm-rs`'s memory VFS. In the Flutter bridge only. |
| `http.rs` | `sync` | The core's one HTTP client (ADR-0008): `ureq` on a device, the page's synchronous `XMLHttpRequest` in a browser worker for ordinary product calls, and a bounded asynchronous Fetch worker for streamed product calls and member-selected inference, speech and Library storage endpoints (`own_transport_worker.js`, started before the core worker can block). Native product calls never follow redirects; credential-bearing member-selected endpoints also treat redirects as transport failures in the browser, using `redirect: error`, no browser credentials, no referrer, no cache, endpoint/header validation, a request identity, exact per-call browser cancellation tokens, size bounds and a timeout. Ordinary endpoints are bounded at 16 MiB; Library's S3 client alone uses 64 MiB because a worst-case 16 GiB item's chunk-id entropy cannot fit smaller. A transport failure is `Offline`; an error status is a response. |
| `host.rs` | any assistant feature or `shelf_own` | Which network addresses count as the member's own machine or home network, shared by their own model and Library's own server. Pure. |
| `preview.rs` | `preview` | `Core::open_preview()`: a seeded, always-offline book; `Core::open_wellness_preview()`: Wellness's seeded vault. |
| `offline.rs` | `sync` | `Offline`: a `Remote` whose every call is `Offline`, for the preview book and for a product with no project yet (Library's testing build). |
| `memory.rs` | `memory` (with `sync`) | The memory record: what the member keeps and lets the assistant read, its rules, versioned consent outbox, exact receipt reconciliation and the merge of server changes. Pull pages end only at an explicit empty page, with monotonic change-sequence evidence validated before application. See [Memory](#memory). |
| `ai.rs` | `ai` | The neural memory-embedding rung: `blink-multilingual-64m-int8-v1` through `model2vec-rs`, installed from verified shared-store bytes by the host, plus vector serialization and cosine comparison. Inference runs only on the device; vectors stay in the vault and never enter sync payloads. Without the model, retrieval falls back newest-first. See [Memory](#memory). |
| `guide.rs` | `guide` (with `sync`) | Its exact-shape line/version records are re-exported from `dutiva-types`. Wellness's field guide: the member's lines in nine sections, which sections Mira may read, the rules (kinds per section, day modes, the hard-day card), queued by revision. See [The field guide](#the-field-guide). |
| `practice.rs` | `practice` | Its exact-shape exercise-answer/path-enrollment records are re-exported from `dutiva-types`. Guided exercises and paths from the server's catalogues: runs started and finished, one active path at a time, a path finished when its last step is checked. Online only. See [Practices](#practices). |
| `community.rs` | `community` | Its exact-shape standing/topic records are re-exported from `dutiva-types`. The community: rooms, threads and replies under handles, every post through `community-submit` (the server decides it), reports. Online only. See [The community](#the-community). |
| `topics.rs` | `community` | The member's topics in the vault on the device — never sent (store migration 38): picks with their source (`member` or a confirmed Mira suggestion), the "not interested" list with undo, and For you ranked on the device from the server's pool (`for_you`) — topic overlap, recency and variety, never engagement; hard-topic and blocked-topic posts are never chosen; cap 30. |
| `moments.rs` | `community` + `journal` | Private moments woven into the feed on the device (ADR-0009, decision 3): today's check-in first until done, a day exactly 7, 30 or 365 back, milestones the member marked in Story (store migration 39 — they leave the device only when the member shares them as a post), Mira's line of the day, today's unticked small kindnesses (or, with none yet, the card that adds the first — it leaves once all are ticked and cleanly synchronized, while a device-held or refused habit/tick version keeps the card visible); the weaving keeps at most one moment every five posts and never two in a row; the "Private moments in my feed" switch (on by default) leaves only the check-in as a one-line link. `for_you_feed` is the feed the app renders. |
| `notes.rs` | `community` | Its exact-shape inbox/thread records are re-exported from `dutiva-types`. Private notes: the inbox (incoming requests, the member's own refused or expired ones, conversations, blocks), a thread, asking to write from a post, answering, sending, blocking, reporting. Member ids stay in the core. See [The community](#the-community). |
| `media.rs` | `photo` | Photos in the community: re-encoded to JPEG on the device (no metadata leaves it), uploaded to the private bucket, shown through hour-long signed links. Pulls in `image`. |
| `library.rs` | `practice` | The library's reads (`portal_knowledge`, member reads in the member's language, not retracted), their reading time, the theme an exercise sits under, and the Knowledge Centre's topics (`list_knowledge_topics`) with their sureness, differences and sources. |
| `live.rs` | `live` | Live updates: the server's Realtime channel (a WebSocket, tungstenite over rustls) for a room, a conversation or the member's notes. An event says only that something changed; the screen fetches again. Pulls in `tungstenite` on a device. In the browser (ADR-0008) an adapter drives the same rules over the page's socket: `LiveWatch::url`, `join`, `heartbeat` and `read`. See [The community](#the-community). |
| `own_voice.rs` | `voice` | Its exact-shape provider-settings record is re-exported from `dutiva-types`. Mira's voice and ears on the member's own provider ([ADR-0014](../adr/0014-wellness-own-voice.md)): any `OpenAI` audio API, `https` anywhere with the member's own key or `http` at a private address (`own_endpoint`); the key kept in the vault and never read back; two switches off until turned on; `own@1` reported as the service's voice; each sentence spoken by the provider with a lip track estimated from its words (`own_speech`); a phrase transcribed by it (`transcribe` routes there), as an upload or, refused, as JSON. See [Mira's voice](#miras-voice). |
| `model_api.rs` | any assistant feature | Talking to a person's own model, shared by the assistant (`assistant.rs`) and the own voice: which addresses are allowed (`private_endpoint`), a turn's crisis check with the thread's window (`turn_signal`), reading an `OpenAI` listing and stream, a reasoning model's working dropped. |
| `brain.rs` | any assistant's feature (`mira`, `tally`, `voice`, `careers_core`, `hr_workspace`, `press_workspace`, `ops_workspace`, `sentinel_workspace`) | Where every assistant thinks, in one place ([ADR-0018](../adr/0018-one-ai-pattern.md), amended 2026-11-28): each assistant's `BrainSlot` (its choice, and its own model's address, name and key in vault meta), the one rule (`pick_brain`: `device` or `own` as chosen; `dutiva` only while `CLOUD_AI` is on; otherwise `device`), and the `CLOUD_AI` switch, off since 2026-11-28, which `cloud_ai_on()` gives the apps (no network; "where it thinks" shows Dutiva's own choice off while it is off). Mira and Tally (`assistant.rs`), Ellis, Claire, Paige, Helm and Vigil read it through their own public functions. |
| `assistant.rs` | `mira` or `tally` | One assistant on this device for every product ([ADR-0018](../adr/0018-one-ai-pattern.md), amended 2026-11-22): where it thinks (`dutiva`, `device`, `own`; `assistant_brain`), the person's own model (`chat_base`: `https` anywhere with their own key, `http` at a private address with an optional token; the key in vault meta, never shown, sent only to that address, forgotten when it changes), building a turn after the crisis check (`assistant_turn`), calling an `own` model (`call_own`, streamed) or handing a `device` turn to the app, filing the reply (`assistant_answer`, proposals lifted out), the conversations kept in the vault (migration 22), and each product's `Persona` (its rules and context, fixed safety reply, proposal grammar). Its data records are re-exported from `dutiva-types`; `AssistantEvent` stays here because both adapters intentionally flatten it for streaming. See [One assistant on the device](#one-assistant-on-the-device). |
| `mira.rs` | `mira` | Its exact-shape proposal/message/page/thread records are re-exported from `dutiva-types`. Mira's conversation through Wellness's `mira-chat` edge function: the thread, pages of messages, a reply streamed as server-sent events, and the member's answers to her proposals. Online only, except on a mind other than Dutiva's, where every call answers from the vault: Mira's `Persona` (her rules `LOCAL_PROMPT_EN`/`_FR`, the server's fixed crisis reply), where her records are kept (`storage_mode`: `synced` or `device`, which the sync obeys) and `cloud_ai_access` (ADR-0011). See [Mira](#mira). |
| `voice.rs` | `voice` (with `mira`) | Mira's voice (ADR-0003): where to listen and where to speak (ADR-0004's `SpeakSource`, `speak_plan` and `line_source`; C1's `speak_route` is gone), a reply as said aloud and the sentences of a streaming reply (re-exported from `lipsync.rs`), a phrase as WAV, and `portal-voice` (its capabilities, a phrase to text, text to speech). See [Mira's voice](#miras-voice). |
| `call.rs` | `voice` | The voice call as a state machine, with no audio: events in, actions out (listen, send, speak each sentence, keep the screen on), and what the strip shows. See [Mira's voice](#miras-voice). |
| `lipsync.rs` | `lipsync` (in `voice`) | Mira's lips, ported from the prototype's `voice-engine.js` 1.0.0: speech tracks, mouth curves per rig channel, the caption revealed word by word, a guessed track and a learned pace for the device voice, and `LipsyncLine`, one line and its frame; a reply as said aloud (`spoken_text`), its sentences (`next_sentence`, `sentence_starts`) and where a speech part sits on its line (`place_part`). Pure: no audio, no clock. See [Mira's voice](#miras-voice). |
| `speech.rs` | `voice` | Exact speech (ADR-0004): voice ids (`june@1`) and recipes (`recipe_problems`, `pack_voice`: a recorded pack plays only with an approved recipe for its voice), `voices_match`, `SpeechPart` (one sentence: its track, 16-bit mono PCM, sample rate and voice), the WAV reader, and `SpeechStream`, the pull stream of parts read from `portal-voice`'s answer (NDJSON, defined in the module) or made on the device. Pure. See [Mira's voice](#miras-voice). |
| `pronounce.rs` | `lipsync` | How Mira says words, as data the core owns: `say_as`, respellings and a lexicon in IPA, in English and French, read from `src/data/pronunciation.json`; `tool/gen_pronunciation.dart` exports it for the server. Pure; no espeak-ng. |
| `safety.rs` | `safety` | Crisis detection on the member's words (ADR-0005): the server's `detectCrisis` ported as a pure rule — `crisis_signal`, `thread_crisis` (the thread window), `think_source` (a crisis turn is never a model's) — read from `src/data/crisis.json`; `tool/gen_crisis.dart` exports it for the server. Pure: safety never waits on the network. See [Mira](#mira). |
| `hr.rs` | `hr_rules` | Dutiva HR's statutory estimates ([ADR-0019](../adr/0019-hr-press-ops-sentinel-native.md)): Ontario's minimum notice of termination (ESA s. 57 bands, from 3 months) and termination pay in lieu (weeks times the salary over 52), and one week's overtime (ESA s. 22(1): over 44 hours at 1.5 times), in decimal, rounded to the cent half away from zero. Québec, Federal and any other code give `None`, never a guessed figure, until a qualified reviewer signs the HR repo's notice-bands review; the app then hedges and names the statute. Ported from the HR product's grounded table. Pure rules, no store: both adapters expose them as free functions (`hr_notice_weeks`, `hr_termination_pay`, `hr_overtime_pay`). |
| `hr_facade.rs` | `hr_workspace` | HR’s owned product facade (ADR-0031): `HrCore` opens the product vault and exposes only account, sync, vault, shared assistant-autonomy, organization, records, conflict-resolution, documents, hiring, analytics, compliance, export/delete, support and Ellis methods. Shared account/sync/vault/assistant-autonomy methods use `Core`; organization, records, conflict-resolution, documents, hiring, analytics, compliance, export/delete, support and Advisor rules implement `HrCoreRef` in the `hr*` modules. |
| `hr_access.rs` | `hr_rules` | Who may see and change what in an HR workspace ([ADR-0020](../adr/0020-hr-native-workspace.md)): `HrRole` (viewer to owner, the server's words), `HrModule` (HR's own modules, as `granted_modules` names them), `module_visible` (a consultant or viewer with a non-empty list sees only those modules) and `HrRole::writes` (owner and admin, as `is_org_admin`). The client's mirror of the HR project's row-level security; the server stays the authority. Pure. |
| `hr_actions.rs` | `hr_workspace` | Ellis's proposed actions (ADR-0020, decision 7), the web's agent layer for HR's own modules: `advisor-chat` may propose up to three (`proposedActions`); the core shows them only when the route allows actions (`actionsAllowed`), never on a crisis turn or in support mode, and only tools it runs (`tasks.list`, `tasks.create`, `tasks.complete`, `communications.list`, `communications.log`, `communications.mark_sent`, `documents.list`, `documents.templates`, `documents.pending_signatures`, `documents.approve`, `documents.send_for_signature`; any other is dropped). Each says whether this member's role may run it. Nothing runs on a proposal alone: once the member confirms, `hr_run_action` checks it again whole (the tool, only its declared params and each well formed, the role by the same rule the screens use, then the record it names, by exact name then by part) and writes it through the screens' own path (queued, or online to send a document). A proposal is never kept. What an agent must not do (sign, delete, send a message) has no tool. See [HR](#hr). |
| `hr_agent.rs` | `hr_workspace` + `agent` | HR's autonomy sweep (ADR-0034): the organization's own proposals for onboarding, renewals, policy reviews, performance reviews and overdue tasks; every apply checks the workspace again, and undo cancels untouched tasks or restores a due date. The shared proposal scheme stays in `agent.rs`. See [HR](#hr). |
| `hr_advisor.rs` | `hr_workspace` | Ellis, HR's assistant, on the one AI pattern ([ADR-0021](../adr/0021-hr-advisor-ai.md)): where it thinks on this device (`dutiva`, `device`, `own`), the member's own `OpenAI`-compatible model (`chat_base`, now shared in `model_api.rs`: `https` anywhere with their own key, `http` at a private address only), the crisis rule first on every place (a crisis turn reaches no model, is not sent, and gets HR's fixed reply and 988), `advisor-chat` for `dutiva` (the words, the conversation and the organization's id; the turn kept for offline reading), and conversations on `device` or `own` kept in the vault only (`local-…`, never synced). A local model sees Ellis's rules, the conversation and the words, no workspace record. See [HR](#hr). |
| `hr_attach.rs` | `hr_workspace` | Files attached to a message to Ellis (ADR-0020, decision 7), the web's `attachments.ts`: an image (PNG, JPEG, WebP, GIF, checked by its bytes) goes as a data URL; a document goes as its text, read here (a PDF's pages through `lopdf`, a Word file's paragraphs and an Excel file's first sheet from their zip through `miniz_oxide`, plain text as UTF-8 or Latin-1). The web's limits: four files, 5 MB an image, 10 MB a document, 18,000 characters each and 40,000 for the message's documents together (a later one cut to what is left). The core holds them until the message goes (`Core::hr_tray`, never stored); a crisis turn drops them, the crisis rule running first; on `device` and `own` a document is read inline and an image is refused (`image_dutiva_only`); the conversation keeps only a line naming each file. See [HR](#hr). |
| `application_status.rs` | `hr_workspace` or `careers_core` | An application's statuses and their rules (ADR-0026, decision 4), shared by HR's inbox and the candidate's list so both sides describe one application the same way: `application_status_choices` (the employer's; never `withdrawn`), `application_closed` (`hired`, `rejected`, `withdrawn`), `application_may_withdraw`. See [Careers](#careers). |
| `careers.rs` | `careers_core` | Dutiva Careers (ADR-0026): a candidate's own profile (with the résumé as text), their applications and the public job board, on HR's project in a vault of their own, cached and synced through a per-row revision outbox and server compare-and-write admission (store migration 24). The web portal's rules: a profile needs a name and an email, URLs are http(s), years of experience clamp to 0–60; an application answers an open posting once, with a résumé; only an application not yet closed is withdrawn, through the server admission RPC. Employer-side application movement uses compare-and-write admission rather than a direct patch. A compare-write refusal keeps the authoritative server row beside the conflicted local copy, hidden and device-local; explicit resolution either adopts that server copy or requeues the local facts as a new operation over the revision last read. The board's filters, facets, relevance sort and salary floor are the web board's, salaries decimal text. Applications, postings and export collections are read in ascending id keyset pages; only an empty page ends the read, and malformed or duplicated cursor evidence fails closed. An application made against either a posting id or its legacy slug closes duplicates both ways. Its exact-shape board records are re-exported from `dutiva-types`. See [Careers](#careers). |
| `careers_claire.rs` | `careers_core` | Claire, the search coach, on the one AI pattern (ADR-0018; ADR-0026, decision 8): `dutiva` (`candidate-ai`'s chat, a new conversation a new server thread), `device` (the app runs the model between `careers_claire_local_turn` and `careers_claire_local_answer`) or `own` (the candidate's model, their key in the vault). The crisis rule runs first on every place, over the words and the candidate's last turns: HR's fixed reply with 988, no model. A local model sees Claire's rules, the conversation and, only when the candidate turns it on, their headline, role, years, location and summary. Server conversations are read again by `careers_claire_refresh` and kept for offline reading; local ones stay in the vault. Claire's exact-shape records are re-exported from `dutiva-types`. See [Careers](#careers). |
| `careers_more.rs` | `careers_core` | The rest of a candidate's Careers (ADR-0026): the export (everything, as JSON), deleting the profile (online; its applications go with it), the four AI tools on `candidate-ai` (over the profile's résumé and a role), and the job-search agent: its settings (queued and admitted on `user_id`; autonomy, boards as `ats:slug`, bounds), the packages it prepared (read; a waiting one skipped or an externally unconfirmed one closed through compare-and-write admission, or a waiting one approved online), and a search now. Everything the agent decides is the server's; the exact-shape scan/tool records are re-exported from `dutiva-types`. See [Careers](#careers). |
| `careers_facade.rs` | `careers_core` | Careers’ owned product facade (ADR-0031): `CareersCore` opens the product vault and exposes only account, sync, vault, shared assistant, résumé, board, application, conflict-resolution, job-search-agent, Claire and export/delete methods. Product methods delegate to a crate-private borrowing `CareersCoreRef`; the rules themselves stay in the `careers*` modules. |
| `careers_resume.rs` | `resume` | A résumé read on the device: a PDF's or Word file's words (`doc_text`) or plain text, and the web's `resumeParser.ts` rules that find the name, email, phone, `LinkedIn`, site, location, headline, summary, current role and years of experience. `prefill_profile` fills only fields the candidate left empty; the résumé's text always comes from the file. `CareersResumeFields` is re-exported from `dutiva-types`. See [Careers](#careers). |
| `doc_text.rs` | `hr_workspace` or `resume` | A document's words: a PDF's pages (`lopdf`), a Word file's paragraphs and an Excel file's first sheet from their zip (`miniz_oxide`, each entry capped at 64 MB inflated), plain text as UTF-8 or Latin-1. Shared by `hr_attach` and `careers_resume`. |
| `hr_analytics.rs` | `hr_workspace` | HR's analytics (ADR-0020), offline from the device's copy, as the web's Analytics page computes them for HR's own modules: the score's last six months (the server's snapshots, then this month live) and its change; needs attention (dated open tasks, open cases, obligations without evidence, expired certifications, documents expired or due within 30 days; soonest first, five shown, all counted); headcount by jurisdiction and over six months; open cases by age; certifications and documents in expired, 30, 60 and 90-day buckets; probations ending within 30 days and whether a review task is open; who is on leave now; and turnover over 365 days in tenths of a percent, none without a termination date. The member's local day is passed in. See [HR](#hr). |
| `hr_calendar.rs` | `hr_workspace` | The calendar (ADR-0020), as the web's: the due dates of the organization's open cases (until resolved) and open tasks (until completed or cancelled), by day, from the device's copy; only what the member may open. Nothing of its own kept. See [HR](#hr). |
| `hr_care.rs` | `hr_workspace` | HR's export, support and Ellis's memory (ADR-0020): everything the member may read in the organization as one JSON document (`dutiva-hr-export@1`, the device's conversations and runs included, ADR-0018 decision 6); a support request through `create-support-ticket`, its reference back; and the memory facts (`hr_advisor_memory_facts`), inferred ones first, confirmed, corrected and forgotten by owners and admins with an audit line each (`hr_advisor_memory_audit`), never forgotten under legal hold. A fact is compare-written with its named mutable fields; a forgotten one leaves Ellis's view at once. See [HR](#hr). |
| `hr_close.rs` | `hr_workspace` | An organization's own deletion (ADR-0020, self-serve): its owner asks, typing its name; the server (HR repo, migration 0249) closes it at once to every member and purges it, files and rows, 30 days later unless an owner keeps it, refusing while a paid plan is live (`billing_active`) or a record is under legal hold (`legal_hold`); the server emails the organization's owners and admins at each step. The core checks the role and the name first, then reads the door again, so the closed organization leaves the member's list and the device. A member leaves an organization here too (`leave_organization`, migration 0251): their own membership goes, never the last owner's (`last_owner`). Online. See [HR](#hr). |
| `hr_compliance.rs` | `hr_workspace` | HR's tasks (`compliance_tasks`), policies (`hr_policies`), findings (`compliance_findings`) and obligations (`hr_obligations`), the score's monthly history (`compliance_score_snapshots`, read only) and the member's own notifications (`hr_workspace_notifications`, marked read through their RPCs), on `hr_work`'s records. Task, finding, policy and obligation writes are queued locally and admitted by `hr_row_sync_write` through server revision comparison; `hr_score` is HR's part of the compliance score (formula v5, the HR project's `scoring.ts`: the share done per component, findings weighted by severity, the average of the components that have anything rounded half up, held at 69 while a critical finding is open). See [HR](#hr). |
| `hr_documents.rs` | `hr_workspace` | HR's documents (ADR-0020, decision 8): the 50 bilingual templates as data (`data/hr_templates.json`, exported from the HR web app by `tool/hr_templates`), the engine ported from its `engine.ts` (a block's gate: jurisdiction, headcount, a collective agreement, a wizard answer; `{{merge}}` fields filled from the answers, a select's label and a date in long form in the document's language, and the computed `org`, `today`, `jurisdiction`, `statute`; a bilingual template's body in both languages then its signature once; how a template applies to the organization), generated documents with their first version frozen as the web app freezes them and their audit trail (documents compare-written; a version or audit entry is insert-only), approval and archiving, and sending for signature online through `send_hr_document_for_signature` (one server transaction: the locked document's current-version SHA-256, the envelope, the signers, the status and the audit entry, then `send-signing-invite`; the initial invite and its exact recipient/content provider key are reserved before the provider call, a completed recipient receipt is never sent again, recovery inside Resend's 24-hour idempotency window reuses that exact key, and an older or mismatched leftover reservation is unconfirmed rather than automatic permission to send a second initial invite), or voiding it. The library is free functions in both adapters. See [HR](#hr). |
| `hr_docx.rs` | `hr_workspace` | A document as a Word file (`.docx`), as the web's `buildWordDoc`: the title, the paragraphs in Georgia, the watermark block and the footer's identity line; the export's id in the core keywords, a custom property and an invisible run in the body (the web's zero-width tag). Written with no library: XML parts in a deflated zip (`miniz_oxide`) with CRC-32. |
| `hr_export.rs` | `hr_workspace` | HR's document exports (ADR-0020), as the web's export protection makes them: a signed document as a PDF drawn here (Helvetica in `WinAnsi`, Letter pages, the web's layout; each signer's name, date and drawn signature laid on white, then the completion record), every page footed with who exported it, when, from which workspace and the export's id, the id also in the file's keywords. The copy is stored (`hr-document-exports`), listed (`hr_document_exports`), the document marked exported and the export on its trail; owners and admins, online. A stored copy comes back as an hour's signed link; the completion record as text. Every export passes the device's velocity guard (12 in five minutes, 100 a day, over its own trail) and then the server's claim (`record-export`), whose refusal is final; an unreachable claim leaves it to the device, with an id minted here. `png` reads a signature and `miniz_oxide` compresses the streams. See [HR](#hr). |
| `hr_flows.rs` | `hr_workspace` | HR's guided workflows and knowledge (ADR-0020): the 12 flows, 8 guides and 8 knowledge articles as data (`data/hr_flows.json`, `data/hr_guides.json`, exported by `tool/hr_templates/export_content.mjs`), the flow engine ported from the web's `flowEngine.ts` (choices that branch or score, tasks, number inputs routed by a named rule, endings: outcome, formula, a scored result's band; progress against the longest route; back drops the answer that led on), runs kept on this device only (the web keeps none on its server), the two computed rules in decimal (Ontario's s. 57 notice floor by completed months; s. 64 severance as weekly wages times years and months over 12, capped at 26 weeks, to the cent), the guides with their lists grouped, and the law-change feed (`law_updates`: customer-facing changes in Ontario, Québec and Federal, read on sync). The library is free functions in both adapters. See [HR](#hr). |
| `hr_applications.rs` | `hr_workspace` | The applications inbox (ADR-0026, step 0): what candidates sent through the careers portal (`candidate_applications`) to the organization's postings. A sync reads them through their posting's organization (`hr_job_postings!inner`), with the applicant's name, email, headline and location (`candidate_profiles`), for anyone who may open Hiring. The server lets an organization change only the status, so that is the one change drafted, patched alone (`patch_fields`). The statuses and their rules: `withdrawn` is the candidate's, never the employer's, and a withdrawn application cannot move (`application_status_choices`); `hired`, `rejected` and `withdrawn` are closed (`application_closed`). The match score is the server's (rule 3). See [HR](#hr). |
| `hr_hiring.rs` | `hr_workspace` | A candidate's assessments (ADR-0020): the evidence screening, work sample, defense interview and five authenticity scores, as the web's candidate page shows them. The server's assessments of a person, so the device only reads them (rule 3); only owners and admins read them (`is_org_admin`), so a sync asks for nobody else and clears the copy of a member who is no longer an admin. The tables carry no organization column: a sync reads them through their candidate's (`hr_candidates!inner`). Free-form parts come as dotted `key: value` lines. See [HR](#hr). |
| `hr_sign.rs` | `hr_workspace` | HR's public signing page (ADR-0020): a counterparty opens the link in their invitation and signs with no Dutiva account, as the web's `/sign/<token>` does. The token (a UUID; anything else is never sent) is the only key: each call is one of the server's token-scoped functions (`*_by_token`), sent with the public key and no session (`Remote::public_rpc`). The package comes back drawn (the document's blocks, the signer's part, whose turn it is; other recipients are named in signing order with no email address). New and changed recipients may not reuse an order inside one envelope, so one order is one turn holder. A signature is the typed name and a PNG (drawn or typed), sent as a data URL with the consent's version. The server decides the link, the turn and what a signature completes; its IP rate-limit identity comes only from the platform-set Cloudflare address, never caller-influenced forwarding headers. Nothing is kept on the device. See [HR](#hr). |
| `hr_models.rs` | `hr_workspace` | Where Ellis runs on Dutiva (ADR-0020), the web's Settings, AI models: the server's model providers (`ai_model_providers`, OpenAI-compatible endpoints) and routes (`ai_model_routes`, one per `route_key`; `advisor-chat` resolves `advisor_chat` on every turn). The table is the whole platform's, so only Dutiva staff (`is_admin_user`) read or change it, and the core asks the server before every change (a refused change to these rows comes back as success with nothing changed). A provider's address is `https` (Dutiva's servers must reach it), its key only ever an edge-function secret's name; pointing a route keeps the rest of its configuration. Online; nothing kept. See [HR](#hr). |
| `hr_more.rs` | `hr_workspace` | The rest of HR's plain records, one schema per kind (ADR-0020): a person's notes (insert-only), leaves, onboarding tasks (completion stamped), performance reviews, expiring certifications and compensation; hiring's postings and candidates; wellbeing initiatives; the communications log. Each schema names its fields (words with a length, paragraphs, a date, a whole number, money, one of the server's words, a flag, lines for a `text[]`, a person), which are required, and whether the kind belongs to a person. The core checks every save against it — money through `money.rs`'s shared exact decimal conversion, never by stripping separators — keeps mutable kinds on `hr_work`'s compare-and-write outbox (insert-only notes keep the immutable-row path), and reads money as text (`col:col::text`), to the cent. The app draws one list and form from `hr_record_specs()`; labels stay in the catalogue, keyed `<kind>.<field>`. See [HR](#hr). |
| `hr_settings.rs` | `hr_workspace` | HR's settings (ADR-0020): the organization's profile, jurisdictions and modules (the `organizations` row read by its id, changed by owners and admins through compare-and-write admission of the fields a member may change, never the plan or its status), the team and its invitations (online, as the web: `org_member_directory`, an invitation row then `send-org-invite`, a membership's role or scope patched, a member removed), and billing (Stripe's checkout and portal addresses from `create-checkout-session` and `create-portal-session`, opened in the browser). Nobody changes their own membership here, and only an owner makes, changes or removes an owner. See [HR](#hr). |
| `hr_work.rs` | `hr_workspace` | HR's workspace (ADR-0020): the door (`hr_door`: claim waiting invitations, read the member's organizations; `hr_create_organization`: self-serve, or `Rejected("waitlist")` / `Rejected("capacity_reached")`), the active organization (kept in `meta`), and the organization's records cached on the device: people (`employees`), cases (`hr_cases`) and case notes (`hr_case_notes`). One row shape for every kind (`hr_records`, the server row as JSON, migration 23) with the per-row revision outbox; each sync reads the memberships, pushes the active organization's queued changes (mutable rows through `hr_row_sync_write` server revision admission, other rows by their kind-specific upsert or patch, the organization set by the core; insert-only rows reconcile a duplicate only after reading back the exact server row) and reads every kind the member may open. Collection replacement reads use ascending id keyset pages because PostgREST can cap one response below the requested page size; only an empty page ends the read, and malformed or duplicated UUID cursor evidence fails closed. A compare-write refusal keeps the authoritative server row beside the conflicted local copy, hidden, device-local and excluded from export; explicit resolution either adopts that server copy or requeues the local facts as a new operation over the revision last read. Writes need a writing role; reads follow the module scope. See [HR](#hr). |
| `press.rs` | `press_workspace` | Dutiva Press's desk ([ADR-0022](../adr/0022-press-native.md)): the door (claim invitations, read the organizations, create one self-serve, leave; the last owner stays), the desk's records cached on the device with the per-row revision outbox, server compare-and-write admission and explicit server-or-device conflict resolution (campaigns, content, releases, outlets, contacts, pitches, mentions; table `press_records`, migration 24), and the desk's rules: a campaign's moves, content scheduled only with a time and published only with the address a human gives, a release in the newsroom only by its own act with both languages, a pitch `sent` only when a human says so (and handed to mail as a `mailto:`), a mention's address unwrapped (`press_unwrap_url`) and kept once per organization, budgets exact. The editorial calendar and the Desk's counts come from stored rows. A record deleted here is queued like a save and leaves the server on the next sync. Its exact-shape calendar and desk-count records are re-exported from `dutiva-types`. See [Press](#press). |
| `press_desk.rs` | `press_workspace` | The rest of Press's desk on the same outbox: media lists and who is on them, tracked keywords (a rank moves only by a human's check), AI-answer prompts (a person's spot-check is marked `manual`), feeds (public addresses only, `press_public_url`), briefs and press-kit assets (the newsroom by its own act, bilingual text, a file for a logo or photo); deleting a record (what went out is kept); the review queue and the sweep's runs as last read; and the month's report, arithmetic over stored rows. Its exact-shape review, sweep and report records are re-exported from `dutiva-types`. See [Press](#press). |
| `press_paige.rs` | `press_workspace` | Paige, Press's assistant, on the one AI pattern ([ADR-0018](../adr/0018-one-ai-pattern.md), [ADR-0022](../adr/0022-press-native.md) decision 5): where she thinks (`dutiva`, `device`, `own`, this device's choice), the member's own model and key (kept in the vault, sent only there), the crisis rule before any model (Press's fixed reply and 988; nothing sent), a `dutiva` turn through `press-ai` (her desk action with an undo), a `device` or `own` turn that sees only the conversation and stays on this device; resolving the review queue (a newsroom proposal hands back the release for the person's own publish) and asking the sweep to run (`press-desk`). Paige's exact-shape records are re-exported from `dutiva-types`. See [Press](#press). |
| `press_ops.rs` | `press_workspace` | Paige's desk work beyond the conversation, through `press-ai`: prefills that write nothing (a content or release draft in both languages, a pasted link's details, a tone suggestion, the month's opening paragraph over the core's own numbers), proposals filed to the review queue (a pitch, a media list, an interview-prep or crisis brief, prompts to track), and files attached to a message (up to four images or `.txt`/`.md`/`.csv`; an image goes to Paige on `dutiva` only, text is inlined for a model here; a crisis message sends no file). Its exact-shape draft/link/attachment records are re-exported from `dutiva-types`. See [Press](#press). |
| `press_facade.rs` | `press_workspace` | Press’s owned product facade (ADR-0031): `PressCore` opens the product vault and exposes only account, sync, vault, shared assistant, desk, newsroom, review/sweep and Paige methods. Product methods delegate to a crate-private borrowing `PressCoreRef`; the rules themselves stay in the `press*` modules, and the Flutter adapter/app call the facade. |
| `ops.rs` | `ops_workspace` | Dutiva Ops ([ADR-0023](../adr/0023-ops-native.md)): the door (`ops_claim_invitations`, then `ops_memberships` carrying each organization ceiling, else `ops_create_org`; leaving keeps the last owner), the team and invitations (owners and admins, online: `ops_set_role`, `ops_remove_member`, `org_invites`), and reach as the server's helpers decide it (`can_reach_module`, `can_write_module`, `can_delete_module`: the floors, a consultant's granted modules, the access window, an entity and a party through finance or governance). A list returns nothing the member can't reach and a save refuses `not_allowed` before it is queued. The four modules' records on one outbox (table `ops_records`, migration 25, `on_server` telling an update from an insert), parents sent before children, mutable rows admitted by server-owned revision compare-and-write with durable exact retry receipts, delete tombstones and explicit conflict resolution (the authoritative row hidden on the device, a write reapplied as a new operation, a conflicted delete kept as delete intent), columns the server sets never sent, self-references sent after the rows exist (a deferred mutation stays queued until its second phase lands), a plan's activation waits for a refused step rather than half-landing, its reordered steps are parked first, and a queued parent delete hides rather than discards cascade descendants until admission and the following server read decide them; every collection read in ascending id keyset pages past PostgREST's response cap; only an empty page ends the read, and malformed or duplicated UUID cursor evidence fails closed; a `numeric` read as text. What the server writes (the team, notifications, workflow runs, the audit trail, Helm's proposals) read on every sync; money through `ops_money` and `ops_currency`; Home from stored rows. A closing organization (`closing`, `purge_after` from the door) reaches nothing, as an expired window doesn't (`OpsMembership::is_shut`). Its exact-shape team, invitation, audit/export/recent-item, record-reference and Helm-proposal records are re-exported from `dutiva-types`. See [Ops](#ops). |
| `ops_facade.rs` | `ops_workspace` | Ops’s owned product facade (ADR-0031): `OpsCore` opens the product vault and exposes only account, sync, vault, shared assistant, organization, records, conflict-resolution, relationships, work, finance, governance and Helm methods. Product methods delegate to a crate-private borrowing `OpsCoreRef`; the Flutter adapter/app call the facade. |
| `ops_relationships.rs` | `ops_workspace` | Ops's relationships: companies, contacts (a dedupe key made here: the lower-cased email, else the folded name and its company; one unmerged contact per key; a merge relinks activities and deletes nothing), opportunities (`lead → qualified → proposal → won | lost`, closed once with `closed_at`, a reason only when lost), activities, comms drafts (`draft ⇄ approved`, `dismissed`; `sent_recorded` only by a member's mark; handed to mail as a `mailto:`) and the comms log. See [Ops](#ops). |
| `ops_work.rs` | `ops_workspace` | Ops's work: tasks (`open → in_progress → done`, `blocked` and `cancelled` beside, overdue derived on read, a source both or neither, recurrence as an interval), plans (`draft ⇄ proposed`; activating is patched once, and the server derives each step's task in the activation transaction) and their ordered steps (unique places, renumbered on a move), workflows, the server's workflow runs, and the one approval path (pending, decided once by a manager or above who didn't ask). Its exact-shape workflow-run record is re-exported from `dutiva-types`. See [Ops](#ops). |
| `ops_records.rs` | `ops_workspace` | Ops's records: documents (`draft → active → archived`, active only with a version), immutable versions (the client proposes the next number offline, but the server serializes the number and files the version as its document's current one in the insert transaction; the text's SHA-256 as the content hash; no file storage yet), a duplicate as a warning, links from a document to any record (once), and knowledge entries (reviewed by a person). See [Ops](#ops). |
| `ops_finance.rs` | `ops_workspace` | Ops's finance, a record not a ledger: entities (no cycle), parties, accounts and their signed movements (in the account's currency; exact balances), holdings (an exact position), deals (`sourcing → … → closed | passed`, final), commitments (`called` the sum of the received calls, never typed) and capital calls (`scheduled → notified → received | cancelled`; never past `committed`), and the decision journal. Its exact-shape account-balance record is re-exported from `dutiva-types`. See [Ops](#ops). |
| `ops_governance.rs` | `ops_workspace` | Ops's governance, per entity: the minute book (`draft → final → archived`), decisions, officers (resigned not before appointed), shareholders (an exact count) and filings (`filed` only by a member's record, with the day; final). See [Ops](#ops). |
| `ops_helm.rs` | `ops_workspace` | Helm, Ops's assistant, on the one AI pattern ([ADR-0018](../adr/0018-one-ai-pattern.md), [ADR-0023](../adr/0023-ops-native.md) decision 5): where he thinks (`dutiva`, `device`, `own`, this device's choice), the member's own model and key (kept in the vault, sent only there), the crisis rule before any model (Ops's fixed reply, word for word the server's `crisis.ts`: 988, or 911 first for someone else; nothing sent or kept), a `dutiva` turn through `ops-ai` with up to four files (an image on `dutiva` only) and its actions typed (`draft`, `proposal`, `refused`), a `device` or `own` turn that sees Helm's rules, the conversation and the words, never a record, kept on this device; regenerate, undo, feedback, a conversation renamed, cleared or deleted; his proposals confirmed or dismissed through `ops-ai` (never a REST patch); the drafting operations (a comms draft with its `mailto:`, a document, a plan's steps, memories to keep, a summary over the server's counts; a model-authored comms draft, plan or document consumes a one-use service-filed capability, so a member cannot mint Helm's provenance); closing the organization (`ops_close_org`, `ops_cancel_close`) and deleting one's account (`delete-account`). Helm's exact-shape records are re-exported from `dutiva-types`. See [Ops](#ops). |
| `sentinel.rs` | `sentinel_workspace` | Dutiva Sentinel's estate ([ADR-0024](../adr/0024-sentinel-native.md)): the door (claim invitations, read the organizations through `sentinel_memberships` carrying each organization ceiling, create one self-serve, leave; the last owner stays), the estate cached on the device through complete ascending id keyset pages (replacement reads validate cursor evidence fail-closed) with the per-row revision outbox and server compare-and-write admission (table `sentinel_records`, keyed by kind, organization and id; migration file `0026_sentinel.sql`), and the estate's rules: an identifier's canonical form (`sentinel_canonical_identifier`, the dedupe key the server holds too), which addresses a probe may reach (`sentinel_address_public`: public unicast only), the probe gate (`sentinel_probe_gate`: a verified asset, within the asset's policy and the organization's ceiling, tier 2 only with declared ports and a current address proof), the triage a person may make (`sentinel_triage_allowed`: never `resolved`), a check's tier and scope, the severity ramp, posture bands and expiry windows. Only the columns a member may write leave the device; the server compares the row's base revision before admitting the mutation. See [Sentinel](#sentinel). |
| `sentinel_management.rs` | `sentinel_workspace` | Inert managed-protection contracts and policy simulation ([ADR-0037](../adr/0037-sentinel-managed-protection.md)): the protection capability catalogue (firewall, disk encryption, endpoint protection, patching, backup, certificate, DNS filtering, containment) and a policy's deterministic simulation. No transport, OS mutation, credential or execution API — a simulation match is not authority to execute. |
| `sentinel_management_lab.rs` | `sentinel_workspace` (tests only) | The deterministic, test-only managed-protection lifecycle behind ADR-0037: plan phases, refusals and recovery, with no real commands, keys, devices or external changes. |
| `sentinel_facade.rs` | `sentinel_workspace` | Sentinel’s owned product facade (ADR-0031): `SentinelCore` opens the product vault and exposes only account, sync, vault, shared assistant, estate, verification, managed enrollment control, findings, controls, review/sweep, team and Vigil methods. Product methods delegate to a crate-private borrowing `SentinelCoreRef`; the rules themselves stay in the `sentinel*` modules, and the Flutter adapter/app call the facade. |
| `sentinel_book.rs` | `sentinel_workspace` | Sentinel's book on that outbox: assets (canonical, once per kind; a probe policy widened only by an owner or admin), checks (only their kind's thresholds; a probing one turned on only by an owner or admin), watch items, attestations (90 days at most), a finding's triage, risk-accepts (an owner's or admin's, a year at most), control assessments; findings in triage order with their history, the intel stream with the estate's matches first, the compliance ledger, posture marks, runs, the probe log, imports, the review queue and what Watch shows; and the online acts (starting and checking a verification, running the checks, importing an nmap report, accepting a suggestion, the team and its invitations, the scan ceiling, deleting the organization, export). See [Sentinel](#sentinel). |
| `sentinel_vigil.rs` | `sentinel_workspace` | Vigil, Sentinel's assistant, on the one AI pattern ([ADR-0018](../adr/0018-one-ai-pattern.md), [ADR-0024](../adr/0024-sentinel-native.md) decision 5): where it thinks (`dutiva`, `device`, `own`, this device's choice), the member's own model and key (private or a cloud provider, kept in the vault, sent only there), the crisis rule before any model (the fixed reply and 988; nothing sent), a `dutiva` turn through `sentinel-ai` (its proposal filed to the review queue, never run), a `device` or `own` turn that sees only Vigil's rules and the conversation, kept on this device. See [Sentinel](#sentinel). |
| `sentinel_tests.rs` | `sentinel_workspace` (tests only) | Sentinel's core against a fake server: the door, the rules, what leaves the device (only member columns, the right verb per kind, deletes scoped to the organization) and what the server's rows become. |
| `shelf_crypt.rs` | `shelf` | Dutiva Library's file encryption ([ADR-0028](../adr/0028-library-native-app.md), decision 2), `shelf@1`: each item sealed on the device in 1 MiB XChaCha20-Poly1305 chunks under its own random file key, the file key sealed under the person's library key and bound to the item's id; each chunk's nonce and associated data bind the format, the item, its index, the chunk size and the file's length, so a moved or swapped chunk does not open; an empty file is one empty chunk. Pure functions: no store, no I/O, no key written anywhere. The `shelf` domain (`shelf.rs`) is built on it. |
| `shelf_key.rs` | `shelf` | Library's recovery and device-transfer codes ([ADR-0028](../adr/0028-library-native-app.md), decision 3): a versioned, grouped base32 recovery code carrying the library key with a four-byte checksum; a one-time hybrid X25519 + ML-KEM-768 invitation (`DLT1`) and a sealed reply (`DLT2`) whose XChaCha20-Poly1305 key is derived from both shared secrets, both X25519 public keys and the recipient's encapsulation key ([ADR-0039](../adr/0039-post-quantum-cryptography.md)), with both X25519 keys bound as associated data. Non-contributory public keys, substituted ML-KEM ciphertexts, version-1 downgrade codes and non-canonical code spellings are refused. Pure functions: no store and no server. |
| `shelf.rs` | `shelf` | Dutiva Library's shelf ([ADR-0028](../adr/0028-library-native-app.md), decisions 4 to 7; store migration 28): `LibraryCore::open` for the offline testing build or `open_hosted` for Library's own Supabase project with hosted sign-in plus ciphertext device registration/inventory, collection/item metadata sync, resumable object-upload sessions, and authenticated object download/repair primitives, the library key held in memory and checked against a sealed probe in `meta` (`wrong_key`); importing (the kind judged from the first 64 KiB, never the name; every chunk sealed in order; the words read and an image's 320 px thumbnail made at finish for files up to 64 MiB; the file key wrapped under the library key, bound to the item); a chunk's place in the item's file and opening it; an EPUB's chapters in spine order; items, kinds, sorts and their limits (16 GiB a file, titles and authors 200 characters, 20 tags of 40, notes 4,000, collection names 80); FTS5 search over title, tags, notes, author and the file's words, diacritics folded, prefixes matched; Recently deleted for 30 days (`shelf_sweep` and `shelf_delete_forever` return the ids whose files the app removes); collections; where each item was left off; usage. The app keeps only sealed bytes. See [Library](#library). |
| `shelf_seal.rs` | `shelf` | Library's shared small authenticated envelopes: random 24-byte nonce plus XChaCha20-Poly1305 ciphertext with context bound, used by hosted device-label ciphertext and member-hosted `own` records. Pure functions: no store or network. |
| `shelf_record.rs` | `shelf` | Library's shared sealed collection/item plaintext shapes and compression envelope, plus the store-backed item-record build/apply operations shared by person-hosted and Dutiva-hosted routes. Transport and ordering remain separate, while the record cryptography and storage rules stay shared. |
| `shelf_hosted.rs` | `shelf` | Dutiva-hosted collection metadata sync (store migration 60), object-upload sessions and commit intent (store migrations 61 and 63), hosted item metadata sync (store migration 62), object-cleanup evidence (store migrations 64 and 65), durable hosted rewrite operations (store migration 66), clean pulled-upload retirement (store migration 67), and authenticated object-download primitives: encrypted-vault dirty state, server-feed cursor and durable operation ids written before first network use; exact uncertain retry; server-admission-order pull of the mixed collection/item feed; conflict rebase under a replacement operation id; deterministic unique chunk declarations, presigned-object URL confinement, upload completion and idempotent manifest commit; collection-before-item dependency ordering; encrypted remove/erase item tombstones; serialized replacement/tombstone object-cleanup retry with batched exact status reads and per-item completion; hosted recompaction through rewrite-specific signed object generations with durable pre-network operation ids/ciphertext, exact lost-response recovery, terminal-operation rotation, and upload-manifest exclusion while a rewrite is pending. |
| `shelf_pack.rs` | `shelf` | `shelf@2`, the format ([ADR-0029](../adr/0029-shelf-compression-dedup.md); [spec](../specs/shelf-format.md)): `Keys::derive` (the dedup and chunk-key keys, BLAKE3 `derive_key` from the library key), `pack` over any `Read` (`FastCDC` 2020 at 16 / 64 / 256 KiB, chunk ids keyed with the dedup key, what the library `has` and what this item already sealed skipped, zstd level 3 kept when 2% smaller with every compressed chunk checked, the incompressible shortcut on the first 256 KiB, each chunk sealed under its own key with the id bound in), the sealed `Manifest` (chunks and lengths, the stored and original lengths, the original's BLAKE3) with `locate` by binary search, `open_chunk` (the id recomputed from the plaintext), `rebuild` (the original's length and hash checked) and `recompact` (level 19 when it saves 2%; the id unchanged). Pure functions: no store; `Packer` takes an item a slice at a time and cuts the same chunks as the whole stream. Used by the `shelf` domain for every new item. |
| `shelf_transform.rs` | `shelf` | `shelf@2`'s whole-file transforms ([ADR-0029](../adr/0029-shelf-compression-dedup.md), decision 4; [spec](../specs/shelf-format.md)): `from_jpeg` (a sequential JPEG repacked as JPEG XL with its reconstruction data) and `from_png` (a plain PNG's pixels as lossless JPEG XL), each kept only when it saves 2% and `jxl-oxide` gives back the original exactly; `original` (what a manifest's stored stream gives back, checked: the stream, the JPEG, or a fresh PNG of the same pixels). Encoding is libjxl's (`core/dutiva-jxl`, feature `shelf_jxl`, native builds); decoding is `jxl-oxide`'s, pure Rust, in every build. |
| `shelf_media.rs` | `shelf` | Streaming a kept MP4 in a browser ([ADR-0028](../adr/0028-library-native-app.md), decision 6) without changing it: reads the file's own index (`moov`: sample sizes, offsets, decoding times, composition offsets, keyframes, chunk runs) for its first video and first audio track, names their codecs (H.264 from `avcC`; AAC from `esds`, Opus, FLAC), and plans fragments of about 2 s on keyframes: an init segment (the `moov` with its tables emptied and an `mvex`), and per fragment a `moof` and an `mdat` header written here with the original file's byte ranges that follow them. A video it can't name (HEVC, AV1, VP9 in MP4) is not streamed. |
| `shelf_s3.rs` | `shelf_own` | An S3-compatible object store behind `S3` ([ADR-0028](../adr/0028-library-native-app.md), decision 14): the address checked (`https`, or `http` only at a private host — `localhost`, `127.0.0.1`, `::1`, `10.`, `192.168.`, `172.16`–`31` — `bad_address`, `not_private`, `empty_key`), SigV4 requests signed exactly as transported (path-style `/{bucket}/{key}`, canonical query order and the authority a URL serializer sends, with explicit default ports dropped; the region defaulting to `us-east-1` for MinIO and Garage), `get` (with a byte range for a `shelf@1` file), `put`, `delete`, `list` (prefix-paged by continuation token), and `check` (a one-key list — `no_bucket` on 404). Every transport failure is `Offline`; every refusal is `Rejected` with a stable code (`wrong_key` for 401/403, `not_found` for 404, `rate_limited` for 429, `no_space` for 507, `remote_<status>` for the rest). |
| `shelf_own.rs` | `shelf_own` | The `own` place ([ADR-0028](../adr/0028-library-native-app.md), decision 14; store migration 32): an S3-compatible server the person runs, its settings in `meta` (the secret in the encrypted store, never read back — `has_key` is all the app sees; `own_place_default` for new items). Sync is last-writer-wins on `updated_at` over sealed records under `{prefix}libraries/<library>/` (`<library>` is BLAKE3 of the library key): `items/<id>/rec-<stamp>` and `colls/<id>/rec-<stamp>` carry the sealed rows; `tomb-<stamp>` keys carry deletes (kept 30 days, a tomb winning a tie), mirrored per device in `shelf_own_items`/`shelf_own_tombs`. An item record is written only after every chunk its manifest names is present; a tomb is written before the records it replaces are removed, stamped strictly after the visible row it replaces even when another device's clock was ahead, and older remote state never rewrites a newer local row because mirror bookkeeping was lost. A copied or corrupt object fails the seal or its embedded id/stamp proof and is left unread without stopping unrelated objects. `shelf_own_uploads` names the `.chunk` files the server lacks (`shelf_chunks.remote`); `shelf_own_put` sends one under `chunks/` (`files/` holds a `shelf@1` item's `.shelf`); `shelf_fetch` reads a sealed piece from the server when the device doesn't hold it, for the app to validate and cache; the sweep requeues a referenced chunk missing from the mirror, removes remote chunks no manifest lists and tombs past 30 days. Records are compressed before sealing; item record version 2 carries sealed lengths beside the manifest rather than duplicating every chunk id, and version 1 remains readable. The server sees key names and ciphertext only — no Dutiva account is involved at any point. |
| `shelf_backup.rs` | `shelf_own` | Library's object-only point-in-time backup seam (`DLB1`; [spec](../specs/library-backup-format.md); store migration 82), currently crate-internal until app binding exposure: one consistent SQLCipher online-backup snapshot and its external-file inventory are captured under the same store lock; the snapshot is scrubbed of hosted session/device registration material, object-storage credentials and member-owned endpoint keys, with secure deletion and vacuum before publication; durable job rows make interrupted publication and cancellation exact; `.chunk` ciphertext and multipart `shelf@1` ciphertext are authenticated again from the objects read back before the sealed manifest is written last; backup parts are content-hashed BLAKE3 objects under the member-controlled `own` S3 root. This is backup/export evidence only, not interactive sync. Native only for now: browser backup refuses `not_supported` rather than publishing unscrubbed state. |
| `steady.rs` | `steady` (with `sync`) | Invest's steadying ([ADR-0013](../adr/0013-invest-steadying.md)): how the holder feels about money each day, whether Today asks, whether amounts are hidden, and the two settings. On this device only, never synced. See [Steadying](#steadying). |
| `tally.rs` | `tally` | Its exact-shape send result is re-exported from `dutiva-types`. Invest's Tally: the holder's conversations, their messages and the pending review inbox, read on every sync; a message goes through `crisis_signal` before it leaves the device and a crisis turn is never sent; a turn through `invest-ai` `chat` lands as the server filed it (its thread read again); reactions, undo, accepting (`accept-suggestion`) and dismissing proposals. Store migration 18. See [Tally](#tally). |
| `trades.rs` | `trades` | Its exact-shape stress/trade input and outcome records are re-exported from `dutiva-types`. Invest's trades: every order from draft to done with its fills, the watchlist, recurring contributions and saved "what if" scenarios, read whole on every sync; which group each order sits in, a draft ending soon, where it came from, its average price; drafts, approvals and cancels written straight to the server because they move verdict-bearing orders; the watchlist, recurring contributions and scenarios local-first through generic row replication; recording a trade, a past one, a dividend or a split through `invest-bot`, which settles the book and keeps the Charter's out-of-plan gate (D34); "what if prices moved?" replayed on the device's copy; the year's realized gains as the web's CSV. Store migration 17. See [Trades](#trades). |
| `charter.rs` | `charter` | Invest's Charter: every version with the server's read of it (`eval_state`) and the decision log, read on every sync; which version is in force and which risk edit waits (`activeCharter`, `waitingCharter`), drop mode (`stress`: the crossed drop line and the holder's words for it), the rules as the server last read them, the annual review, decisions due; signing a draft, confirming or withdrawing a waiting edit and answering a decision through `invest-bot`. Store migration 19. See [The Charter](#the-charter). |
| `news.rs` | `news` (with `charter`, `steady`) | Invest's headlines: the shared feed for what the holder holds and watches plus the general market, and their muted sources, read on every sync; the web's `newsDedupe` ported (one copy per canonical link, junk and muted sources dropped, same-day clusters with the free copy winning, a symbol recovered from a ticker or the company's name, the day sort), the hard-paywall list, and when Today hides them (an anxious day, drop mode). See [Headlines](#headlines). |
| `charter_draft.rs` | `charter` | Writing the Charter: the draft's body with the spec's defaults, each edit through its field's rule, the web's math, lint and clause compiler ported, what each answer becomes, and the draft's server-authoritative compare-write path (on the device at once, admitted after). Store migration 57 holds the server revision. See [Writing the Charter](#writing-the-charter). |
| `checkups.rs` | `checkups` | Its exact-shape reason, held-state, goal, topic and rule records are re-exported from `dutiva-types`. Invest's check-ups: each holding's reason and business checks, their answers, goals, topics, alerts not dismissed and the holder's alert rules with their runs, read whole on every sync; the web app's scheduling of each question (`checkResult`), which status to show (`shownThesisStatus`) and the reason behind it, as parts; answers, questions and alert triage written straight to the server, and the holder's own check-ups (with their structure and business checks), goals, topics and alert rules written to their tables; each check-up's history (`invest_thesis_events`) as the web merges it. Store migrations 16, 35 and 36. See [Check-ups](#check-ups). |
| `thesis_spec.rs` | `checkups` | Its exact-shape driver/check input records are re-exported from `dutiva-types`. A check-up's structure as the investment thesis principles ask for it (the web's `thesisSpec.ts`, D17): the kinds of bet with their usual normal drop and role, what a driver is about, how a check is measured, the drivers, normal drop, next review and check as the server keeps them, and the lint (`L1`…`L19`, ids and counts; the app says them) that makes a check-up Not ready. See [Check-ups](#check-ups). |
| `portfolio.rs` | `portfolio` | Its exact-shape trend/overnight records are re-exported from `dutiva-types`. Invest's portfolio: holdings, prices, exchange rates, the whole book's daily values, the market index's closes and the overnight insights, read whole on every sync and kept for offline reading; the book marked the web app's way (`markBook`), the trend and its changes in words. Store migration 15. See [The portfolio](#the-portfolio). |
| `calls.rs` | `portfolio` + `tally` | Invest's calls ([ADR-0036](../adr/0036-invest-calls.md)): the server's live stances, reasons, entry and exit levels, sizing and placement, benchmark marks, scorecard rows and research themes, read through `invest-ai` on every sync and kept for offline reading. The core stores and renders them; it never computes one. Store migration 37. Ideas remain in Tally's review inbox; asking for ideas and editing themes go through `invest-ai`. |
| `checkin.rs` | `checkin` (with `sync`) | Wellness's daily check-in: one per day, its rules, saves and day modes queued independently with durable operation UUIDs, and the merge of the server's recent days. Store migrations 3, 10, 11 and 54. See [Check-ins](#check-ins). |
| `habits.rs` | `habits` (with `sync`) | Its exact-shape habit record is re-exported from `dutiva-types`. Wellness's habits, "small kindnesses": added, ticked on a day, each with a low-battery version, archived on remove; saved on the device, queued by revision with durable operation UUIDs, synced (habits before ticks) and pulled for the last fortnight. Store migrations 6, 53, 72, 73 and 81. See [Habits and your days](#habits-and-your-days). |
| `days.rs` | `habits` (with `sync`) | Today's glance (the last seven days: check-ins, habits kept, mood and energy averages in tenths, this month's low-battery days) and "Your days" (earlier days with a check-in, a habit kept or a journal entry, and today for its entries, each entry on its captured member-local day), from the device. |
| `member_zone.rs` | `journal`, `trades` or `mira` | The device's IANA time zone and calendar conversions through `jiff`: today's member-local day for a new journal page, historical conversion of a legacy journal instant when no captured day exists, the zone Wellness carries with Mira context calls, and correct DST-aware year boundaries and fill years for Invest's realized-gains export. |
| `journal.rs` | `journal` (with `habits`, `mira`) | Its exact-shape Sunday-letter record is re-exported from `dutiva-types`. Wellness's journal (private pages, each shared with Mira only when the member says, indexed or withdrawn through `portal-embed` with the next push; every waiting revision carries a durable sync-operation UUID for server admission) and the Sunday letter (one per ISO week, written by Mira on the server on a Sunday). Store migrations 8 and 51. See [The journal, the letter and Your record](#the-journal-the-letter-and-your-record). |
| `account.rs` | `journal` | Your data: how many pages and record items Mira may read and stopping it all at once (on the device, withdrawn with the next sync), the journey master-consent switches synced under durable operation UUIDs, consent to services outside Canada (`cloud_ai_consent_at`, online), a copy of everything the member owns (the web's export plan, filtered by owner and read in complete deterministic keyset pages past any server row ceiling, plus device-only memories, the device's own copy of their records, `on_this_device`, and whether the last sync went through), and erasing the account through `portal-account`. See [Your data](#your-data). |
| `record.rs` | `journal` | Your record: conditions, medications, providers, treatments and events, each with its own switch for Mira; saved on the device, synced with a durable operation UUID, listed whole in the provider notes. Store migrations 8 and 52. |
| `reminders.rs` | `reminders` (with `journal`) | Reminders: the member's rhythm for one quiet daily push, as the web has it (`portal_notification_prefs`: check-in and habits switches, an `HH:MM` time, a weekday bitmask, a quiet week), where to reach a browser (`portal_push_subscriptions`: an `https` endpoint and its two keys), and where to reach a native device (`portal_device_tokens`: an `apns` or `fcm` token). The push carries no words; `portal-notify` sends only when something is still open. Online only; a malformed value is refused as `Rejected("invalid_reminder")` before anything is sent. |

## The `Core` API

Every app and both adapters hold one core object per product per device. Library, Careers, Press, Sentinel, Ops, Invest and Wellness use their owned product objects; HR’s adapters and app use `HrCore`; `Core` remains crate-private as an implementation seam. Product facades still use it for shared store, sync, account and assistant services; Careers’, Press’s, Sentinel’s, Ops’s, Invest’s, HR’s and Wellness’s product rules now sit on their borrowing implementation contexts. Public constructors and product methods are only on the product objects.

| Method | Does | Fails with |
|---|---|---|
| `open(db_path, key, remote)` | Opens or creates the encrypted database and binds a backend. | `StoreLocked`, `Store` |
| `open_supabase(db_path, key, url, anon_key)` | `open` against a Supabase project. | as `open` |
| `open_preview()` | The preview book (feature `preview`). | `Store` |
| `open_wellness(db_path, key, url, anon_key)` | `open` against Wellness's project: its own account and memory vault, no cash ledger (ADR-0002). A Wellness sync never asks for accounts or ledger rows. | as `open` |
| `open_wellness_preview()` | Wellness's preview vault: six sample memories in every state (kept, device-only, not readable by Mira, a plan with its review, one due for review, a Mira draft), no ledger, offline (features `preview` and `memory`). | `Store` |
| `open_hr(db_path, key, url, anon_key)` | `open` against Dutiva HR's project (ADR-0020): an organization's records, no cash ledger, no personal memory vault. Sign-up is open (self-serve). An HR sync reads the member's organizations and the active one's records. | as `open` |
| `open_press(db_path, key, url, anon_key)` | Opens Dutiva Press: its organizations and their desks; no cash ledger, no personal vault. | As `open` |
| `open_ops(db_path, key, url, anon_key)` | Opens Dutiva Ops: its organizations and their records; no cash ledger, no personal vault. | As `open` |
| `open_sentinel(db_path, key, url, anon_key)` | Opens Dutiva Sentinel: its organizations and their estates; no cash ledger, no personal vault. | As `open` |
| `request_code(email)` | Emails a one-time sign-in code or link, whichever the project's template carries (Invest's carries only the link; Wellness's and Library's the code). For Invest the link lands on the app's web surface: `redirect_to`, in the query string, names `/app`. Invest stays invite-only; the self-serve products create the account. | `Offline`, `Rejected` (`rate_limited`…) |
| `verify_code(email, code)` | Signs in. A different person signing in on this device starts from an empty database in products whose server copy can be restored; Library instead refuses `different_account` because its device/unsynced records may be the only copy. | `Rejected`, `Offline` |
| `accept_link(url)` | Signs in from the mailed link's landing URL: the fragment carries the session tokens, `GET /auth/v1/user` says who they belong to, then `adopt_session` keeps it like a code does. The web build passes its address when it opens carrying tokens, or the auth server's refusal. | `Rejected` (`link_expired` for a used or expired link, `bad_link` for no usable tokens or another refusal), `SignedOut`, `Offline` |
| `signed_in_email()` | The signed-in email, if any. Works offline. | `Store` |
| `sign_out()` | Erases everything the device holds for the member, unsynced entries included. | `Store` |
| `accounts()` | Active accounts, by name, with synced and projected balances and the pending count. | `Store` |
| `entries(account_id)` | One account's ledger, newest first: unconfirmed entries on top, then up to 500 synced ones. | `AccountNotFound`, `Store` |
| `record_cash(account_id, kind, amount, note)` | Queues a deposit or withdrawal; returns its `op_id`. | `InvalidAmount`, `Overdraft`, `AccountNotFound` |
| `cash_totals()` | Cash per currency across accounts, CAD first, then by code. | `Store` |
| `cancel_pending(op_id)` | Takes back an entry that has never left the device. | `AlreadySent` |
| `dismiss_rejected(op_id)` | Clears a refused entry after the member has seen why. | `Store` |
| `last_sync_at()` | RFC 3339 time of the last complete sync. | `Store` |
| `sync()` | Sends the cash queue, then product queues in order; then refreshes the cash ledger and pulls memory changes. For Wellness, it sends queued check-ins and pulls the recent days first, before the memory queue, so a memory failure never holds a check-in back. For Invest, it pushes replicated member rows before reading the trades again. Returns a `SyncReport { pushed, rejected, accounts, events }` (cash and row counts). | `SignedOut`, `Offline`, `Server` |
| `memories()` | Live memories, newest first, drafts included, lapsed ones left out. | `Store` |
| `memory(id)` | One live memory. | `MemoryNotFound` |
| `remember(new)` | Writes a memory the member typed, or carried in (`imported`); returns its id. Confirmed by being written. | `InvalidMemory` |
| `edit_memory(id, text, kind)` | Changes the words and kind. | `MemoryNotFound`, `InvalidMemory` |
| `carry_text(id)` | The words to carry to another Dutiva app: the text of a confirmed memory not kept on this device only, and nothing else ([Carrying memories](Carrying-Memories.md)). | `MemoryNotFound`, `InvalidMemory` (a draft, a device-only memory) |
| `keep_carried(text, kind, device_only)` | Keeps what the member carried in, after they read it: cleaned (`memory::carried_text`, both bindings: `carried_text`), a new memory, `imported`, confirmed, no provenance, no assistant consent. | `InvalidMemory` (empty, over 4,000 characters, an unknown kind) |
| `confirm_memory(id)` | Confirms a model draft, with assistant consent. | `MemoryNotFound` |
| `decline_memory(id)` | Deletes a draft. | `MemoryNotFound`, `InvalidMemory` |
| `set_memory_consent(id, allow)` | Lets the assistant read a confirmed, synced memory, or stops it. A positive call is also the explicit positive reconciliation act for a held or refused positive/content operation: it mints fresh versioned work instead of replaying the old intent. | `MemoryNotFound`, `InvalidMemory` |
| `retry_memory_sync(id)` | Retries held or refused synchronization after explicit review. It reconciles content and confirmation with assistant access off and requeues refused privacy operations under fresh durable identities; it never turns an old positive intent into a new grant. | `MemoryNotFound`, `InvalidMemory` |
| `revoke_all_memory_consent()` | Withdraws the assistant's access to every memory through one durable account-wide operation; local access is suppressed immediately, while remote completion waits for the server's receipt and pull. | `Store` |
| `set_memory_device_only(id, device_only)` | Moves a memory to this device only (with a new id) or back; returns its id. | `MemoryNotFound`, `InvalidMemory` |
| `forget_memory(id)` | Deletes a memory everywhere. | `MemoryNotFound` |
| `memories_due_for_review()` | Confirmed memories whose review date has passed. | `Store` |
| `answer_memory_review(id, still_true)` | Yes asks again in 90 days; no deletes it. | `MemoryNotFound` |
| `assistant_context(limit)` | What the assistant may read: confirmed, consented, synced, not lapsed or due for review; the newest `limit`. | `Store` |
| `checkin(day)` | The check-in for `day` (`YYYY-MM-DD`), if there is one (Wellness), including the independent content and day-mode refusal codes as transport state. Member-facing copy never shows the codes themselves. | `InvalidCheckin` |
| `recent_checkins()` | The device's recent check-ins (up to 84 — twelve weeks), newest day first. | `Store` |
| `set_day_mode(day, mode)` | Picks the day's mode (`full`, `steady`, `low`) or clears it (feature `guide`). Goes out on its own queue, without the day's words. | `InvalidCheckin` |
| `checkin_use_server_content(day)` / `checkin_keep_local_content(day)` | Reconciles one conflicted content group from the authoritative copy last read: accept the server copy device-locally, or rebase the exact local content as a new operation. The independent day-mode group is untouched; no member-facing resolution UX is decided by these primitives. | `InvalidCheckin` (missing, not conflicted, or server state unread) |
| `checkin_use_server_mode(day)` / `checkin_keep_local_mode(day)` | Reconciles one conflicted day-mode group the same way, including an authoritative cleared mode. The independent content group is untouched. | `InvalidCheckin` (missing, not conflicted, or server state unread) |
| `guide()` | The field guide: every live line by section and order, and the sections Mira may read. Each line carries whether its local version is waiting and the server’s durable refusal code when one exists; the raw code is transport evidence for the thin client, never member-facing copy. | `Store` |
| `add_guide_line(section, kind, body, mode)` | Adds a line; `kind` defaults to the section's first, `mode` (s4 only) to steady. Returns its id. | `InvalidGuide` |
| `edit_guide_line(id, body, kind)` | Changes the words and kind; new words re-affirm the line. | `InvalidGuide` |
| `affirm_guide_line(id)` | "Still true?": yes. | `InvalidGuide` |
| `remove_guide_line(id)` | Archives the line (never a hard delete). | `InvalidGuide` |
| `set_guide_line_provider(id, include)` | Puts an s9, s5 or s8 line in the provider notes, or takes it out. Synced with the line. | `InvalidGuide` |
| `provider_note(today, days)` | What the provider notes hold for the window (1 to 365 days): check-ins and averages, the member's notes verbatim, each habit's days kept, the guide lines ticked (s9, s5, s8), and everything on Your record by kind. The app writes the document. | `InvalidGuide` |
| `save_guide_version()` | Keeps the device's live lines as a version on the server (`portal_guide_versions`), as the web does once per editing session. | the online errors |
| `guide_versions()` | The earlier versions, newest first (50 at most), with their line counts. | the online errors |
| `restore_guide_version(id)` | Brings a version back: its lines return and the others archive, on the device's queue; the result is kept as a new version (`restore`). | `InvalidGuide`, the online errors |
| `set_guide_line_link(id, link_type, link_ref)` | Points a line at one thing (`practice`, `exercise`, `path`, `read`, `habit`, `record`, with its id or slug), or at nothing when both are `None`. Synced with the line. | `InvalidGuide` (half a link, an unknown kind, a line that is gone) |
| `pair_guide_line(id, sign_id)` | Pairs a move in s5 with the sign it answers, or unpairs it. | `InvalidGuide` (not a live move and a live sign in s5) |
| `guide_use_server_line(id)` | Accepts the authoritative line copy last read after a compare-write conflict, or drops the local line when that copy is archived or gone. Device-local reconciliation, not a network mutation. | `InvalidGuide` (missing, not conflicted, or server state unread) |
| `guide_keep_local_line(id)` | Deliberately reapplies the conflicted local line mutation over the authoritative revision last read, as a new operation. | `InvalidGuide` (missing, not conflicted, or no exact server base) |
| `set_guide_section_shared(section, shared)` | Lets Mira read a section, or stops her. Never `s6`. | `InvalidGuide` |
| `mira_greeting(lang)` | Mira's one-line greeting for the member arriving, or `None` (the app's own line then). Asked each time Today opens; nothing stored. | `InvalidMessage`, the online errors |
| `mira_checkin_reflection(mood, energy, sensory_load, note, lang)` | Mira's one short reflection on the check-in just saved (`mira-chat`, `kind: checkin_reflection`), in her own words — words, never numbers, never a score — or `None` (nothing shown then). Asked after a save, only when the check-in is "Mira may read"; nothing stored, no thread touched. A note that trips the device's crisis rule never leaves the device: `None`, and the app's support card answers instead. | `InvalidMessage`, the online errors |
| `keep_mira_exercise(message_id, index)` | Starts an exercise Mira suggested (a run `proposed_by: mira`) on the member's yes; the run and the exercise. | `InvalidMessage` |
| `keep_mira_path(message_id, index)` | Starts a path Mira suggested on the member's yes. | `InvalidMessage`, `InvalidPractice` |
| `exercises()` | The guided-exercise catalogue, in both languages. | the online errors |
| `start_exercise(exercise_id, proposed_by_mira)` | Starts a run (`accepted`); its id. | the online errors |
| `finish_exercise(run_id, answers, closing)` | Ends a run `done`, keeping each answered step with its note and the closing line, or nothing. | the online errors |
| `paths()` | The paths with their steps, and the member's enrolments (dropped ones left out). | the online errors |
| `start_path(path_id)` | Starts a path; one active at a time. | `InvalidPractice`, the online errors |
| `set_path_step(enrollment_id, position, done)` | Checks or unchecks a step of the active path; checking the last finishes it. | `InvalidPractice`, the online errors |
| `leave_path(enrollment_id)` | Leaves the active path. Nothing is lost or counted. | the online errors |
| `community_me()` | The member's handle, standing (tier, muted, suspended) and joined rooms. | the online errors |
| `community_pulse()` | Today's pulse: the public square's newest posts by people (five at most), posts published there this week (counted up to 500), and up to two joined rooms' newest post. Empty without a square. | the online errors |
| `hide_bots()` | Whether the house bot's posts are hidden ("Bot replies" off); kept on the device, brought in by `community_me`. | `Store` |
| `set_hide_bots(hidden)` | Hides or shows the house bot's posts: at once on the device, then on the account (`portal_members.community_hide_bots`). Room lists, threads and search leave them out while hidden. | `Store`, the online errors |
| `spaces()` | The rooms, in order. | the online errors |
| `set_space_joined(space_id, joined)` | Joins or leaves a room. | the online errors |
| `threads(space_id, before)` | A room's threads, pinned first then newest with an `id` tie-breaker, 30 at a time; `before` is the oldest visible thread's `published_at|id|pinned` cursor, with an empty `published_at` for an unpublished author-visible row. A legacy `published_at|id` cursor is treated as an unpinned boundary and a bare timestamp keeps timestamp-only semantics. Each is marked `mine` or not, with no author id. | `InvalidPost`, the online errors |
| `thread(post_id)` | A thread's first post and its replies, oldest first, read completely in backward composite created-at/id keyset pages. | `InvalidPost` |
| `create_handle(handle)` | Chooses the handle (checked here first, decided by the server). | `Rejected` (`handle_invalid:<reason>`, `handle_taken`) |
| `post(space_id, parent_id, body, media_path, audience)` | Posts or replies through `community-submit`, with a photo from `upload_photo` when given (a photo may stand without words); a top-level audience is `square` or `followers`; a reply inherits its root thread's audience and its owner, and only a member who may read that thread may reply; returns what the server decided (`published`, `held`, `rejected` with its reason, and `crisis`). | `InvalidPost`, `Rejected` (`rate_limited`, `muted`, `suspended`…) |
| `shared_checkins()` / `share_checkin(mood, line, lang)` / `mark_checkin_opened(id)` / `set_checkin_held(id, held)` / `take_down_checkin(id)` | Today's shared check-in row: fresh published circles read completely in backward composite created-at/id keyset pages, with hold evidence in bounded 100-id batches and the member's first; sharing goes through `community-submit` and its crisis/moderation lane, and one unreviewed through its day expires closed rather than publishing; opened rings stay on the device, Held is quiet, and the author can take a circle down. | `InvalidPost`, the online errors |
| `profile(handle)` / `set_handle_following(handle, following)` / `set_about(about)` | A handle's quiet profile — handle, moderated about line, shared milestones and posts read completely in backward composite published-at/id keyset pages, never counts, dates, trust or ids — plus quiet follow/unfollow by handle; the member's own about line goes through the moderated `set_about` submit action. | `InvalidPost`, the online errors |
| `search_room(space_id, query)` | Published posts in a room containing the words (two characters or more), newest first, 30 at most. | the online errors |
| `share_to_square(note)` | Shares a check-in's note to the public square (`source: record_share`); the server decides it like any post. | `InvalidPost` |
| `notes()` | The notes inbox: incoming pending requests, the member's own refused or expired ones, conversations newest first, blocks. The conversation list itself is read in complete newest-first `(created_at, id)` keyset pages; each conversation's preview is its true latest note, with server-capped short scan pages continued by keyset until every open thread is found or an empty page ends the scan. Blocked members are read in complete ascending `blocked_id` keyset pages. Note requests are read as complete sender-side and recipient-side `(created_at, id)` keyset scans and merged locally. | the online errors |
| `note_thread(thread_id, before)` | A thread's notes, 150 at a time, oldest first, with the other handle and whether they are blocked. `before` is the oldest visible note's `created_at|id` cursor; a legacy bare timestamp keeps timestamp-only semantics. Server-capped short pages continue by keyset. | `InvalidPost` |
| `request_note(post_id, body, media_path)` | Asks to write to a post's author (found by the core, never by the app). | `InvalidPost`, `Rejected` (`tier_gate`, `request_pending`, `unavailable`) |
| `respond_note(request_id, accept)` | Accepts (the new thread's id) or lets a request go, quietly. | the online errors |
| `send_note(thread_id, body, media_path)` | Sends a note; the server decides it. | `InvalidPost`, `Rejected` |
| `block_in_thread(thread_id)` | Blocks the other member in a thread. | the online errors |
| `unblock(key)` | Unblocks someone, by the inbox's opaque key. | the online errors |
| `report_note(message_id, reason, note)` | Reports a note. | `InvalidPost` |
| `upload_photo(bytes)` | Re-encodes a picked photo to JPEG (no metadata) and uploads it to `member/<id>/<new id>.jpg`; its path. | `InvalidPhoto` (`type`, `size`) |
| `photo_url(path)` | A signed link to a photo, good for an hour. | the online errors |
| `library_reads(lang)` | The library's reads in `en` or `fr`, by title. | `InvalidPractice` |
| `knowledge_topics()` | The Knowledge Centre's topics in the server's order (members see published ones; staff also see drafts, marked `draft`). | `InvalidPractice` |
| `knowledge_staff()` | Whether the member is staff, for the way to the review desk. | the online errors |
| `knowledge_review()` | The review desk (`list_knowledge_review`): source appraisals and topics, drafts and live, with both languages, the passages behind them and what is worth a look. The server refuses anyone who is not staff. | `InvalidPractice`, the online errors |
| `review_knowledge_item(kind, key, action, note)` | Decides an `appraisal` or a `topic`: `approve`, `publish`, `send_back` (a note required) or `retire`; the server holds the rules (a topic waits for its sources). | `InvalidPractice`, the online errors |
| `index_reviewed_knowledge()` | Makes what review let through findable by Mira, as the web's desk does after it loads and after each decision: counts what waits (`knowledge_index_pending`), embeds a batch (`portal-embed`, `knowledge_index`), up to five rounds while each helps; returns how many are left (more than none: the embedding model is down). | `InvalidPractice`, the online errors (`forbidden` for anyone not staff) |
| `edit_post(post_id, body)` | Changes the words of the member's own post; the server screens and decides again, as for a new post. | `InvalidPost`, `Rejected` (`not_editable`) |
| `appeal(kind, id, note)` | Asks a person to look again at the member's refused, removed, hidden or expired `post`, `note` or `request`, with an optional line (at most 280); one appeal per subject. | `InvalidPost`, `Rejected` (`not_appealable`, `already_appealed`) |
| `live_watch(topic, id)` | A live watch on `space` or `note_thread` (by id) or `member` (no id), ready to run: `LiveWatch::run(on_event)` connects, reports `Live`, `Changed` and finally `Ended`, and blocks until it ends, so each adapter runs it on its own thread. | `InvalidPost` (topic or id), `SignedOut`, `Offline` |
| `delete_post(post_id)` | Deletes one of the member's own posts. | the online errors |
| `report_post(post_id, reason, note)` | Reports a post (`harm`, `abuse`, `privacy`, `spam`, `other`; a note of at most 280). | `InvalidPost` |
| `topic_list()` | The server's fixed, moderated topic list, in order — the picker's choices. | the online errors |
| `topics()` | The member's topics, oldest first — in the vault on the device, never sent. | `Store` |
| `topic_blocks()` | The "not interested" keys. | `Store` |
| `add_topic(key, source)` | Picks a topic (`member` or `mira` — a suggestion they confirmed); picking a blocked key unblocks it. | `InvalidTopic` |
| `remove_topic(key)` | Takes a topic off. | `Store` |
| `block_topic(key)` | "Not interested in this topic" — out of For you on the device until undone. | `Store` |
| `unblock_topic(key)` | Undoes a "not interested". | `Store` |
| `for_you()` | The server's pool, ranked on the device: topic overlap, recency and variety; hard-topic and "not interested" posts never chosen; at most 30, each with its reason. | the online errors |
| `moments(today)` | Today's private moments, in priority order, drawn from the vault. Empty bar the check-in when the switch is off. | `Store` |
| `for_you_feed(today)` | For you, whole: the ranked posts with the private moments woven in; with the switch off, the check-in link then the posts. The feed the app renders. | the online errors |
| `following_feed(today)` | Following's first page: the pool in posting order, the muted filtered out, no moments — they live in For you only, so a moment never shows twice. The second tab the app renders. | the online errors |
| `following_feed_page(today, before)` | Following's next older page: thirty posts before the cursor, still posting order. `before` is the oldest visible post's `published_at|id` cursor; a legacy bare timestamp keeps timestamp-only semantics. One tap asks for one page; it never loads itself. | `InvalidPost`, the online errors |
| `private_moments_on()` | Whether "Private moments in my feed" is on (the default). | `Store` |
| `set_private_moments_on(on)` | Turns private moments in the feed on or off. | `Store` |
| `milestones()` | The milestones the member marked in Story, newest first. | `Store` |
| `mark_milestone(text, day)` | Marks a milestone: the member's words and the day they chose, kept in the vault. | `InvalidMemory` |
| `unmark_milestone(id)` | Takes a milestone mark off. | `Store` |
| `milestone_shared(id, post_id)` | Notes the milestone became a post — the member shared it themselves; it stops appearing as a moment. | `Store` |
| `set_post_held(post_id, held)` | Holds a post, or unholds it — the feed's one gesture. Quiet: no notification, no list of who. | the online errors |
| `set_post_saved(post_id, saved)` | Saves a post to the private shelf in Story, or takes it off. Nobody else ever reads the shelf. | the online errors |
| `saved_posts()` | The shelf: every saved post, with member-owned save rows read in complete ascending post-id keyset pages, opened/validated locally and then shown newest save first. Post, hold and save flags are read in bounded id batches so a server collection cap or request-path boundary cannot silently omit a row; malformed, duplicated, nonascending or wrongly keyed paging evidence fails closed. A post since removed or expired leaves the shelf quietly. | the online errors |
| `muted_handles()` | The handles the member muted — on the device only, like the topics. | `Store` |
| `set_handle_muted(handle, muted)` | Mutes a handle (quiet — they are never told), or unmutes it; muted handles leave every read. | `Store` |
| `set_handle_blocked(handle, blocked)` | Blocks or unblocks a handle quietly. The server resolves the handle and drops follows both ways; nobody is told. | the online errors |
| `request_note_to_handle(handle, body, media_path)` | Asks to write to a handle directly, from a profile or shared check-in; the server resolves the handle, applies the same tier, block, rate and moderation rules as a post-anchored request, and member ids stay off the client. | `InvalidPost`, `Rejected`, the online errors |
| `share_milestone(space_id, milestone_id, audience)` | Shares a vault milestone the member chose, as a dated milestone post to the square or followers; the vault copy is marked shared only when the server accepts it. | `InvalidMemory`, the online errors |
| `mira_thread()` | The member's newest conversation with Mira, or a new one. | `SignedOut`, `Offline`, `Server`, `InvalidMessage` |
| `mira_threads()` | The member's conversations, most recently active first, each with its own title (if any) and its newest message as one plain line. For server-held conversations, the conversation list itself is read in complete newest-first `(created_at, id)` keyset pages; server-capped short scan pages continue by keyset until every thread's latest message is found or an empty page ends the scan. | as `mira_thread` |
| `mira_new_thread()` | A new conversation; the old ones stay, and an empty newest one is reused. | as `mira_thread` |
| `delete_mira_thread(thread_id)` | Deletes a conversation and its messages. | `InvalidMessage`, as `mira_thread` |
| `mira_take_back(thread_id, message_id)` | Takes back one of the member's messages and everything after it (her reply, its proposals); returns its words for the composer. | `InvalidMessage` (not the member's), as `mira_thread` |
| `mira_feedback(message_id, signal)` | `helpful` or `unhelpful` on one of her replies; a second answer replaces the first. | `InvalidMessage`, as `mira_thread` |
| `mira_feedback_for(message_ids)` | The member's answers on these replies. | as `mira_thread` |
| `mira_messages(thread_id, before)` | A page of 50 messages, oldest first, with `has_more`; `before` is the oldest visible message's `created_at|id` cursor, while a legacy bare timestamp keeps timestamp-only semantics. Server-capped short pages continue by keyset. | as `mira_thread` |
| `mira_send(thread_id, message, lang, on_event)` | Sends the member's words and streams Mira's reply to `on_event` (false stops reading). True when complete, false when stopped. A failure after the member's message was stored deletes it again. | `InvalidMessage`, `Rejected`, `Server`, `Offline`, `SignedOut` |
| `mira_send_with_photos(thread_id, message, lang, photos, on_event)` | As `mira_send`, with one to three photos: re-encoded on the device (no metadata), at most 1,024 px, sent as JPEG data URLs with this turn only; the server keeps how many there were (`MiraMessage.image_count`), never the photos. The words may be empty. | `InvalidPhoto` (`type`, `size`, `count`), as `mira_send` |
| `rename_mira_thread(thread_id, title)` | The conversation's own title (80 at most); empty goes back to "Conversation". | `InvalidMessage`, as `mira_thread` |
| `keep_mira_proposal(message_id, index, device_only)` | Keeps a memory Mira proposed: `model_proposed`, confirmed now, with the message as provenance; on this device only or with Mira. | `InvalidMessage`, `InvalidMemory` |
| `keep_mira_guide_line(message_id, index, body)` | Adds a guide line Mira proposed, in the member's final words, as `mira_proposed`. Never in s6. | `InvalidMessage`, `InvalidGuide` |
| `decline_mira_proposal(message_id, index)` | Declines a proposal; nothing is written. | `InvalidMessage` |
| `save_checkin(day, mood, energy, note, sensory_load, mira_reads)` | Saves the day's check-in, replacing its mood, energy, sensory load, note and who may read it ("Mira may read" or "Just me") and keeping its day mode; returns it. Lands at once, syncs with the next `sync`. | `InvalidCheckin` |
| `steady(day)` | Today as the steadying rules see it (Invest): the day's feeling, `ask`, `amounts_hidden`, and the settings. | `InvalidCheckin` |
| `set_money_feeling(day, feeling)` | Records `settled`, `uneasy`, `anxious` or `skipped` for the day, replacing an earlier answer; returns the day. | `InvalidCheckin` |
| `show_amounts_today(day)` | "Show amounts anyway", for the rest of the day. | `InvalidCheckin` |
| `set_steady_settings(checkin_on, hide_amounts)` | The daily check-in on or off, and "Hide dollar amounts". | `InvalidCheckin` |
| `forget_money_feelings()` | Deletes every answer on this device; the settings stay. | `Store` |
| `portfolio()` | The book marked at the last prices the device read (Invest): the total, holdings and cash, what the holdings cost, every holding in fixed ticker order, and what has no price or no rate. | `Store` |
| `invest_calls()` | Invest's live calls and measured track record, with the research themes; empty where the server refuses the internal tier. | `Store` |
| `request_invest_ideas()` | Asks Tally to research ideas now; its answer lands in the review inbox after the next sync. | `Rejected` (`forbidden`, `cloud_off`, the server's own), online errors |
| `save_invest_idea_themes(themes)` | Replaces the themes Tally researches (one to eight, server-validated). | `Rejected` (`invalid_theme`, `forbidden`), online errors |
| `value_trend(days)` | The whole book's server-written daily values over the last `days` checks (2 to 400), the latest against the one before, the first against the last, and the market index over the same days. | `Store` |
| `overnight(lang)` | What changed overnight in `en` or `fr`: the daily check's new insights, at most five. | `Store` |
| `checkups(lang, now)` | Everything Check-ups shows in `en` or `fr` as of `now` (RFC 3339; empty for the clock): check-ups needing a look first, each with its shown status, reason and questions scheduled; goals, topics, alerts, rules; every holding by its check-up's state; the questions waiting. | `InvalidMessage` (another product, a bad language or time) |
| `charter(now)` | The Charter: `none`, `draft`, `unscanned` or the server's state; in `stress`, the drop and the crossed line with the holder's words; every drop line, the rules, the cooling-off, the annual review, a waiting risk edit, a draft to sign, the decision log (due first). | `InvalidMessage` (another product, a bad time) |
| `sign_charter(draft_id, name, reason)` | Signs the draft (`sign-charter`); a reason of twenty words once a Charter is in force. | `Rejected` (`draft_not_found`, `name_required`, `reason_required`, the server's own), online errors |
| `confirm_charter(id)`, `withdraw_charter(id)` | A risk edit signed under stress: confirmed once its wait is over, or dropped. | `Rejected` (`nothing_waiting`, `still_waiting`), online errors |
| `answer_decision(id, outcome, note)` | How a logged decision went: `as_expected`, `partly`, `not_as_expected`. | `Rejected` (`bad_outcome`, `decision_not_due`, `decision_answered`, `decision_not_found`), online errors |
| `charter_draft(now)` | The draft: its body (JSON), whether it has unsent edits, whether those edits conflict with the server's current draft state, what is left (errors first) and whether it is ready, each article's counts and what it becomes, and the figures under the fields. None without a draft. | `InvalidMessage`, `Store` |
| `start_charter_draft(now)` | Starts the draft through `invest_charter_draft_sync_write`, from the Charter in force or blank; an existing draft is returned. | online errors; `Rejected` (`sync_conflict`) |
| `edit_charter_draft(op, path, value, now)` | One edit on the device: `set`, `add`, `remove`, `up`, `down`, each field through its rule. | `Rejected` (`no_draft`, `unknown_field`, `unknown_list`, `unknown_edit`, `bad_number`, `bad_date`, `bad_time`, `bad_choice`) |
| `save_charter_draft()`, `discard_charter_draft()` | Compare-writes the unsent edits from the server revision they were made on; compare-deletes the draft. Exact uncertain retries use the durable operation id. | online errors; `Rejected` (`no_draft`, `sync_conflict`, `key_conflict`) |
| `accept_server_charter_draft()` | Reads the server's current Charter rows, replaces the device's server copies, then clears only this device's unsent working copy. It never discards that copy when the server read is uncertain, nor when a newer local edit arrived during the read. | online errors; `Store`; `Rejected` (`sync_conflict`) |
| `sign_charter_review(draft_id, name, reason, answers)` | Signs the draft as the annual review, every written test answered `held`, `failed` or `unclear`. | `Rejected` (`review_incomplete`, `name_required`, `reason_required`, the server's own), online errors |
| `tally_interview(thread_id, text, lang, article)` | A chat turn in interview mode on one article; Tally's clauses wait in the review inbox. | `Rejected` (`unknown_article`, `interview_on_server`, `no_draft`), `tally_send`'s |
| `news(symbol, now, expanded)` | Headlines for Today (`symbol` empty: about what the holder owns, else the general market; five at most; none on an anxious day or in drop mode, `hidden` says which) or one holding (five, twelve once `expanded`, its price stories apart), a day at a time in the holder's own day, with what is hidden behind the paywall and the muted sources. | `InvalidMessage` (another product, a bad time), `Store` |
| `mute_news_source(source)`, `unmute_news_source(source)` | Hides or shows a publisher's headlines (`invest_news_source_mutes`, owner RLS); lands on the device once the server has it. | `Rejected` (`source_required`), online errors |
| `set_show_paywalled(show)` | Shows hard-paywalled sources, on this device only. | `InvalidMessage`, `Store` |
| `tally(lang)`, `tally_messages(thread_id, lang)` | Tally's conversations (open first) and the review inbox; one conversation's messages oldest first, an answer in the holder's language with its proposals, warnings and whether it can be undone. | `InvalidMessage` (another product or language) |
| `tally_send(thread_id, text, lang)` | `crisis_signal` first: a crisis turn is never sent (`kind` `crisis`, no thread; `others` for harm to someone else). Otherwise where Tally thinks: `invest-ai` `chat`, then the thread is read again; or the holder's own model, kept on this device. A device model's turn is the app's (`device_brain`). A thread kept on this device stays there. Never sent again on its own. | `Rejected` (`empty_message`, `message_too_long`, `device_brain`, `thread_on_device`, `no_own_model`, `needs_key`, `own_model_unreachable`, `own_model_missing`, the server's own), online errors |
| `assistant_brain()`, `set_assistant_brain(brain)` | Where the product's assistant thinks on this device: `dutiva` (the default), `device` or `own`; never synced. | `Rejected` (`unknown_brain`, `no_own_model`), `InvalidMessage` (a product without one) |
| `own_model()`, `set_own_model(url, model, key)`, `clear_own_model(forget_talks)` | The person's own model: its address (`chat_base`), name, and their key or token, kept in the vault, never shown again, sent only to that address; a new address forgets the key. Forgetting it puts the assistant back on the product's server; the conversations kept here go too with `forget_talks`. | `Rejected` (`bad_address`, `not_private`), `InvalidMessage` (no model name) |
| `own_model_probe(url, key)` | The models an address serves (`GET {base}/models`, then Ollama's `/api/tags` at a private one). | `Rejected` (`needs_key`, the address's), `Offline` |
| `assistant_turn(thread_id, text, lang)`, `assistant_answer(thread_id, message_id, reply)`, `assistant_take_back(thread_id, message_id)` | A device model's turn: the crisis rule over the words and the thread's window first (`crisis`, no lines: the product's fixed reply filed, or nothing kept); else the words are filed and the lines are the assistant's rules, its context and the last turns. Then the whole reply is filed on this device only (thinking dropped, proposals lifted out), or the words are taken back when the model can't answer. | `Rejected` (`empty_message`, `message_too_long`, `thread_not_found`, `dutiva_brain`), `Server` (`local_empty`) |
| `assistant_own_send(thread_id, text, lang, on_event)` | A turn with the person's own model, streamed: `Turn` (the words filed; a crisis turn ends there, no model hears it), the reply's `Piece`s as the model writes them (its thinking held back), then `Done` with the reply as filed (proposals lifted then). Stopping files what had arrived and aborts the browser transport before completion where the endpoint is still streaming. Tally's screen streams through it; Mira's `mira_send` does the same with her events. | `Rejected` (`not_own_brain`, `assistant_turn`'s, `call_own`'s), `Server` |
| `assistant_ask(kind, lang, today)`, `assistant_asked(kind, lang, today, reply)` | A one-off ask for a device model (Mira's `greeting`, her Sunday `letter`): its lines, none when there is nothing to ask; then what it wrote, the letter kept as the week's. | `InvalidMessage` (an unknown ask, language or day) |
| `forget_assistant_thread(thread_id)` | Deletes a conversation kept on this device. | `Rejected` (`thread_not_found`) |
| `assistant_proposals(thread_id)`, `settle_assistant_proposal(message_id, index, keep)` | What a local model proposed with its replies (Tally's grammar: `REMEMBER:`/`RETENIR:` a fact, `WATCH:`/`SUIVRE:` a symbol; at most two, lifted out of the reply and checked), and the person's say: a kept fact becomes a memory they keep now (`keep_proposed_memory`, confirmed, synced); a kept symbol is only marked (the app adds it through the watchlist, which the server checks); dismissing applies nothing. | `Rejected` (`proposal_not_found`, `proposal_settled`), a memory's refusals |
| `tally_react(thread_id, message_id, event)`, `tally_undo(thread_id, message_id)` | `helpful`, `incorrect`, `unclear` or `risky`; `undo-chat-action` (the book is read again). | `Rejected` (`unknown_reaction`, `already_undone`, `message_not_found`), online errors |
| `accept_suggestion(id)`, `dismiss_suggestion(id)` | A proposal from the inbox: `accept-suggestion` (the book is read again), or dismissed. | `Rejected` (`suggestion_not_found`, the server's own), online errors |
| `tally_available()` | `model-status`: whether Tally can answer now. | online errors |
| `trades(now)` | Everything Trades shows as of `now` (RFC 3339; empty for the clock): orders waiting for the holder's OK, approved, done and closed, each with its name, origin, fills and average price, a draft ending soon, a cooling-off still running; the watchlist with last prices; recurring contributions; kept scenarios. | `InvalidMessage` (another product, a bad time) |
| `draft_trade(trade)` | Drafts a trade for the holder's OK (`invest_orders`, status `draft`); its id. A typed `,` or `.` decimal mark, the ticker upper-cased. | `Rejected` (`invalid_side`, `invalid_quantity`, `invalid_price`, `invalid_mode`, `invalid_order_type`, `limit_price_required`, `invalid_symbol`, `invalid_asset_class`, `account_not_found`), online errors |
| `approve_trade(id)`, `cancel_trade(id)` | Moves an open order to `queued` or `cancelled`; only an open one moves. | `Rejected` (`order_not_found`, `order_not_open`), online errors |
| `record_trade(id, record)` | "I made this trade" through `execute-order`, at the price got or the price asked. A `TradeOutcome`: `done` (the book is read again), `cooling` (the wait started), or what the Charter asks for (`needs_reason`, `reason_short`, `waiting`, `guardrail`, with its parts). | `Rejected` (`order_not_open`, `invalid_price`, the server's own), online errors |
| `record_past_trade(trade)` | A trade made elsewhere: filed as a draft (`import`), then `import-fill` on its day; a refused fill cancels the draft. | `Rejected` (as a draft, `invalid_date`, the server's own), online errors |
| `record_dividend(account_id, symbol, amount)`, `record_split(account_id, symbol, ratio)` | Through `record-dividend` (with an operation id) and `record-split`, on a holding the device has; the book is read again. | `InvalidAmount`; `Rejected` (`invalid_ratio`, `position_not_found`, the server's own), online errors |
| `watch(symbol, asset_class)`, `unwatch(id)` | The watchlist, local first and synced by row replication. | `Rejected` (`invalid_symbol`, `already_watched`), `SignedOut`, `Store` |
| `save_recurring(input)`, `delete_recurring(id)` | Adds or changes a recurring contribution, local first; a change without a new day never moves it, a new day re-anchors it. | `InvalidAmount`; `Rejected` (`invalid_cadence`, `invalid_date`, `account_not_found`, `recurring_not_found`), `SignedOut`, `Store` |
| `stress(shocks)` | The book under price or base-currency shocks, beside the book as it is, through the portfolio's own marking; nothing sent or kept. | `Rejected` (`invalid_shock`) |
| `save_scenario(name, shocks)`, `delete_scenario(id)` | Keeps or forgets a named "what if". | `Rejected` (`scenario_name`, `invalid_shock`), online errors |
| `realized_csv(now, zone)` | This year's realized gains on sales as the web's CSV, in the calendar year of `zone`: empty uses the device's current IANA zone, anything else must name an IANA zone — the member's explicit export-time choice, never stored. `now` supplies the instant; its numeric RFC 3339 offset does not override the export zone. The export reads one date-scoped server snapshot as one JSON array, never the limited local fill cache, except in the seeded preview. The server caps one export at 100,000 fills and refuses more as `realized_export_too_large`; the client keeps the same ceiling as defence in depth. A missing zone fails rather than silently exporting the wrong year. Rows with malformed decimal text, a nonpositive quantity, negative price/basis, missing or blank execution currency, a non-UTC or bare timestamp, or a gain the fixed-precision decimal type cannot represent fail closed as `bad_realized_fill` rather than writing a blank, unlabeled or wrong money cell. The CSV appends the fill's `currency`; no conversion is invented. | `InvalidMessage` (a bad time or unavailable zone), `Rejected` (`realized_export_too_large`), `Offline`, `SignedOut`, `Server` |
| `answer_check(thesis_id, check_id, answer)` | `yes`, `no` or `unsure` through `answer-check`; the server evaluates again and its status is kept. Never queued. A retry after a lost response is folded into the same server answer inside the correction window rather than duplicating history. | `Rejected` (`invalid_answer`, `check_not_found`, `thesis_not_found`), online errors |
| `add_check(thesis_id, question, bucket)` | A new question, `break` or `drift`, through `save-checks`. | `Rejected` (`check_question`, `check_bucket`, `check_max`), online errors |
| `remove_check(thesis_id, check_id, reason)` | Removes one; a reached one needs `reason`, kept in the check-up's history. | `Rejected` (`rewrite_reason_required`, `check_not_found`), online errors |
| `set_alert_status(id, status)` | An alert's triage: `new`, `acknowledged` or `dismissed`. | `Rejected("invalid_status")`, online errors |
| `reminder_prefs()` | The member's reminder settings, or the web's defaults (off, 19:30, every day). | online errors |
| `save_reminder_prefs(prefs)` | Saves them as the member's own row. | `Rejected("invalid_reminder")`, online errors |
| `save_push_endpoint(endpoint, p256dh, auth)` | Keeps where to reach this browser for reminders. | `Rejected("invalid_reminder")`, online errors |
| `drop_push_endpoint(endpoint)` | Forgets that address on the server. | online errors |
| `save_device_token(platform, token)` | Keeps a native device's push address (`apns`/`fcm`), saved again on rotation — the server fans the same fixed-text wake to it. | `Rejected("invalid_reminder")`, online errors |
| `drop_device_token(token)` | Forgets a native device's push address. | online errors |
| `habits(day)` | The member's habits in order, each ticked or not on the day, with independent habit-row and tick transport state: each row says whether that group is waiting/refused (`habit_pending_sync`/`tick_pending_sync`) and carries its durable transport code (`habit_sync_error`/`tick_sync_error`) for the thin client to translate, never render raw. `pending_sync` is their union. | `InvalidCheckin` |
| `add_habit(name)` | Adds a habit (1 to 200 characters); its id. | `InvalidCheckin` |
| `set_habit_done(id, day, done)` | Ticks a habit on a day, or unticks it. | `InvalidCheckin` |
| `set_habit_small_version(id, text)` | Its low-battery version (200 at most); empty clears it. | `InvalidCheckin` |
| `remove_habit(id)` | Archives it; its past days stay. | `InvalidCheckin` |
| `habit_use_server_row(id)` / `habit_keep_local_row(id)` | Reconciles one conflicted habit row from the authoritative copy last read: accept the server copy device-locally, or rebase the exact local mutation as a new operation. Accepting an authoritative archive keeps the row archived; keeping local never reopens a server-archived habit. These are technical primitives only, not member-facing resolution UX. | `InvalidCheckin` (missing, not conflicted, server state unread, or a forbidden reopen) |
| `habit_tick_use_server(id, day)` / `habit_tick_keep_local(id, day)` | Reconciles one conflicted day tick the same way, independently from the habit row. Ordinary rows/states are completely keyset-paged; targeted conflict-row/state reads supply exact evidence outside the 14-day tick pull without widening ordinary retention. | `InvalidCheckin` (missing, malformed day, not conflicted, or server state unread) |
| `glance(today)` | The seven days ending `today`: the week's moods, check-ins and habits kept, averages in tenths, this month's low-battery days and how many had something kept. | `InvalidCheckin` |
| `your_days(today, count, offset_minutes)` | "Your days", newest first: earlier days with a check-in, a habit kept or a journal entry, and today for its entries (today's check-in and habits have their own cards). An entry uses the member-local day captured when it was written. A legacy row without one is converted through the device's historical IANA calendar rules where available; `offset_minutes` east of UTC (at most 18 hours) is only the portable fallback, never a substitute for those rules. | `InvalidCheckin` |
| `journal_entries()` | The journal, newest first. | `Store` |
| `add_journal_entry(body)` | Writes a private page (trimmed, never empty, 20,000 characters at most); its id. | `InvalidCheckin` |
| `edit_journal_entry(id, body)` | Replaces its words; a shared page is indexed again. | `InvalidCheckin` |
| `share_journal_entry(id, shared)` | Lets Mira read a page, or takes that back (`shared_with_mira_at`); the next push asks `portal-embed` to index or withdraw it. | `InvalidCheckin` |
| `delete_journal_entry(id)` | Deletes a page: gone here at once, withdrawn and dropped on the server with the next sync. | `InvalidCheckin` |
| `sunday_letter(today, lang, write)` | This week's letter (the ISO week of the last Sunday): the one kept, or on a Sunday with `write`, one Mira writes now. `None` when there is none, and quietly when the server cannot be reached. | `InvalidCheckin` (a malformed day, an unknown language) |
| `record_items()` | Your record, newest first. Each row carries whether its local version is waiting and the server’s durable refusal code when one exists; the raw code is transport evidence for the thin client, never member-facing copy. | `Store` |
| `add_record_item(kind, title, note, occurred_on)` | Adds a fact (`condition`, `medication`, `provider`, `treatment`, `event`): a name of 300 characters at most, a note of 2,000, a date; Mira cannot read it until the member says so. | `InvalidCheckin` |
| `share_record_item(id, shared)` | Lets Mira read an item, or takes that back. | `InvalidCheckin` |
| `remove_record_item(id)` | Removes an item, here at once and on the server with the next sync. | `InvalidCheckin` |
| `record_use_server_row(id)` / `record_keep_local_row(id)` | Resolves one conflicted record item explicitly after a post-refusal pull: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. A conflicted deletion is reapplied as a deletion. | `InvalidCheckin` |
| `member_name()` | The name on the account (`portal_members.display_name`), for the provider notes; `None` when there is none. | the online errors |
| `shared_with_mira_count()` | How many journal pages, record items and check-ins Mira may read, as this device knows them — each gated by its journey switch. Memories are not counted; each has its own consent switch. | `Store` |
| `stop_sharing_everything()` | Stops Mira reading every page, item and check-in at once; how many there were. Lands here at once; each page is withdrawn from her index with the next sync. | `InvalidCheckin` (another product) |
| `journey_privacy()` | Which parts of the journey Mira may read (`mood_chart`, `milestones`, `journal`, `patterns`); every part open by default. | `Store` |
| `set_journey_privacy(part, allowed)` | Opens or closes one part's switch. Closing it takes back what she could read there — the check-ins are unindexed, the pages withdrawn, the events unshared, the patterns' consent taken back — and opening it shares the same things again, unasked; the per-entry choices are never rewritten. The switches themselves sync as consent state, so every device and the server's context assembly enforce the same state. An unknown part is refused. | `InvalidCheckin` |
| `journey_sync_error(part)` | The server refusal currently held for one journey-consent part, as transport state. Member-facing copy never shows the code itself. | `InvalidCheckin` (unknown part or another product) |
| `journey_use_server_part(part)` | Accepts the authoritative journey-consent choice last read after a compare-write conflict. Device-local reconciliation, not a network mutation; changing the effective switch applies the same privacy consequences as an explicit switch. | `InvalidCheckin` (unknown, missing, not conflicted, or server state unread) |
| `journey_keep_local_part(part)` | Deliberately reapplies the conflicted local journey-consent choice over the authoritative revision last read, as a new operation. | `InvalidCheckin` (unknown, missing, not conflicted, or server state unread) |
| `cloud_ai_consent()` | Whether Mira may use services outside Canada (`portal_members.cloud_ai_consent_at`); off by default. | `InvalidCheckin`, the online errors |
| `set_cloud_ai_consent(on)` | Gives or takes back that consent (a time, or none). | `InvalidCheckin`, the online errors |
| `export_data()` | Invest: syncs, then every table the web's export reads plus the member-owned rows it misses (`invest_check_answers`, `invest_thesis_events`, `invest_chat_attachments`' records, `invest_calls`, `invest_call_scores`, `invest_idea_themes`, `profiles`, `invest_access`, `invest_sync_tombstones`, `ai_usage_claims` and `ai_telemetry_events`), each by `user_id` and paged as below, and the money check-ins kept only on this device. Wellness: syncs, then a copy of everything the member owns as one JSON document: each table of the web's export plan, filtered by its owner column and read in complete keyset pages (`id` where the table has one, its owner-scoped key otherwise; only an empty page ends the read, so a lower server row cap cannot truncate the copy; a table the server lacks is empty), the device-only memories, the device's own copy of the member's records (`on_this_device`: check-ins, journal, record, habits, guide, letters, privacy switches and conversations with their own model; a blob as its size only), the only copy when they keep their words on this device, and `sync` (`complete`, or `incomplete:` and why). | `InvalidCheckin`, the online errors |
| `voice_caps()` | What Wellness's speech service can do (`portal-voice`, `status`): to text, and legacy plain-audio text-to-speech (feature `voice`). Exact generated speech is reported separately through `voice_server_voice`. | the online errors |
| `transcribe(pcm, sample_rate, lang)` | One phrase of 16-bit mono PCM (8 to 48 kHz, 60 s at most) to text through `portal-voice`, sent as WAV; nothing is stored. | `InvalidMessage`, `Server("voice_not_configured")`, the online errors |
| `own_voice()` | The member's own speech provider (ADR-0014), if one is kept: its address and host, whether a key is kept (never the key), the models, the voice's name and the two switches. | `InvalidMessage` |
| `set_own_voice(url, key, tts_model, voice, stt_model)` | Keeps it (`key` `None` keeps the kept one, empty forgets it); a new address forgets the old key and turns both switches off. | `Rejected` (`bad_address`, `not_private`), `InvalidMessage` |
| `set_own_voice_use(speak, listen)` | Her voice and her ears on it; a switch needs its model. | `Rejected` (`no_own_voice`, `no_model`) |
| `clear_own_voice()` | Forgets it, its key and both switches. | `InvalidMessage` |
| `voice_server_voice(lang)` | The voice the service speaks a call in: `own@1` while the member's provider speaks, otherwise the configured product-server voice for the language when `portal-voice` reports one. Empty when signed out, unconfigured or unsupported. | `InvalidMessage`, the online errors |
| `voice_permit(trusted_text_id, route, lang)` | Asks `mira-chat` for a one-use generated-speech permit. The request carries only the trusted text identity, route and language — never text, voice or a safety classification — and the answer is validated against the request. | `InvalidMessage`, `Rejected` (`voice_permit_refused` or the server's code), `Server`, the online errors |
| `synthesize_with_permit(text, lang, permit)` | Sends the exact trusted generated bytes, markdown included, with the permit id and server-chosen voice to `portal-voice`; the server checks the digest before applying the spoken-form/sentence pipeline. The route selects multipart streamed speech or compatibility audio. | `InvalidMessage`, `Rejected` (`voice_permit_refused` or the server's code), `Server`, the online errors |
| `synthesize_with_permit_stream(text, lang, permit, on_chunk)` | The same permitted answer as it arrives: each wire chunk reaches `on_chunk`; `false` stops reading and returns `false`, while `true` means the answer ended whole. The bindings use it to feed a `SpeechStream` progressively. | as `synthesize_with_permit` |
| `own_speech(text, lang)` | What Mira says in the member's voice: one (track, WAV) part per sentence, in order. | `Rejected` (`no_own_voice`, `own_voice_key`, `own_voice_limit`), `Offline`, `Server` |
| `synthesize(text, lang)` | Her words (as said aloud, 2,000 characters at most) to audio through `portal-voice`. Not played by the apps; superseded by streamed speech parts (`speech.rs`) and kept for compatibility. It carries no generated-speech permit, so the server's current authorization boundary refuses it rather than treating caller-supplied text as trusted. | `InvalidMessage`, `Server("voice_not_configured")` or the server's authorization refusal, the online errors |
| `delete_account()` | Invest: `invest-bot` `delete-account` with the vault-held `operationId` (attachment bytes first, one verified atomic row/account purge, then the post-commit storage sweep), then this device forgets everything. Wellness: `portal-account` with the same kind of operation id (media, one verified atomic row/account purge, then the post-commit media sweep); then this device forgets everything. If the session is already unrecoverable, the retry presents only the operation id, which can finish that server receipt but nothing else. On failure nothing here is forgotten. | `InvalidCheckin`, the online errors |

Both adapters expose exactly this list ([Bindings](Bindings.md)).

## Ledger views

The device never computes a server balance. It shows what the server
last confirmed and, separately, what is waiting. Accounts are read in complete ascending `(created_at, id)` keyset pages because one
`PostgREST` response can be capped; only an empty page ends the read,
and malformed or duplicated rows fail closed.

- **`AccountView`**: `id`, `name`, `kind` (`paper`, `live` or
  `external`), `currency`, `synced_balance` (the server's figure),
  `projected_balance` (synced plus pending, not rejected, entries) and
  `pending_count`. Only `status = 'active'` accounts are listed.
- **`EntryView`**: `id` (server id, or the `op_id` while unconfirmed),
  `kind` (`deposit`, `withdrawal` or `dividend`), `amount` (always
  positive), `currency`, `balance_after` (synced entries only), `note`,
  `created_at` (RFC 3339), `state` (`synced`, `pending` or `rejected`),
  `error` (the server's code, for a rejected entry) and `cancellable`
  (pending and never tried).
- **`CashTotal`**: `currency`, `synced`, `projected`, `pending_count` and
  `accounts`. Currencies are never added together; the device does no
  currency conversion.
- **`CashKind`**: `Deposit` or `Withdrawal`, the two moves a member
  records by hand. Dividends attach to a position and arrive from the
  server.

Rules the ledger enforces:

- A withdrawal larger than the **projected** balance is an `Overdraft`,
  so two pending withdrawals cannot together overdraw an account.
- Notes are trimmed, empty notes dropped, and long notes cut to 200
  characters.
- A rejected entry stops counting towards the projected balance and
  stays visible, with its reason, until dismissed.

## Money

`money.rs` is the single conversion path for amounts (`AGENTS.md`
rule 6). Amounts are `rust_decimal::Decimal` inside the core and decimal
strings everywhere else.

`parse_cash_amount` takes what a member types:

- **Positive, at most two decimals,** and at most 1,000,000,000 per entry
  (a bound on typing errors).
- **Thousands separators** `,` or a space (plain, no-break U+00A0 or
  narrow no-break U+202F), and a `$` sign, are ignored.
- **Decimal mark:** `.`, or `,` when it is the only comma and is
  followed by one or two digits. `"1 234,50"` and `"1,234.50"` are both
  1234.50. `"1,234"` is 1234.00.
- **Refused:** empty, zero, negative, a leading `+`, three decimals,
  exponents, and misplaced separators (`"1,23,4"`).

`parse_server_decimal` reads what the server sends (`numeric` cast to
text) exactly within the core's fixed-precision representation (a 96-bit
coefficient and at most 28 fractional places). Text outside that
representation is rejected, never rounded into a nearby number. Signed
member-typed decimals (prices, quantities, ratios, thresholds and
workspace money) follow the same exactness rule after their grouping and
decimal-mark validation. `to_wire` writes a plain decimal with at least
two places: storage and the wire use it.

## Errors

`CoreError` has one variant per situation a UI can act on. None carries
a secret, a token or row content.

| Variant | Means | What the app does |
|---|---|---|
| `InvalidAmount` | Not a positive amount with at most two decimals. | Says so under the field. |
| `Overdraft` | A withdrawal over the projected balance. | Says so under the field. |
| `AlreadySent` | The entry is being sent, a send was tried, or it synced. | Explains it can no longer be cancelled. |
| `AccountNotFound` | The account is not on this device. | Generic message. |
| `InvalidMemory` | A memory breaks the record's rules: blank or over 4,000 characters, an unknown kind, half a subject, a bad date, or a change its state does not allow (consent on a draft or a device-only memory). | Says so where it was typed. |
| `MemoryNotFound` | The memory is not on this device, or it was deleted. | Refreshes the list. |
| `InvalidCheckin` | A check-in breaks its rules: a malformed day, a mood, energy or sensory load outside 1 to 5, nothing said at all, or a product without check-ins (Invest). | The card offers Save only once something is said; otherwise "That didn't save". |
| `InvalidMessage` | A message to Mira that cannot be sent (empty, over 4,000 characters, an unknown language), a proposal that is not pending, or a product without Mira. | The composer offers Send only for words; otherwise Mira's "isn't reachable" line. |
| `InvalidGuide` | A field-guide change that breaks its rules: an unknown section, a kind the section does not take, blank or long words, a mode outside s4, sharing s6, a line that is gone, or a product without a guide. | The guide offers only what the core accepts. |
| `InvalidPractice` | An exercise or path change the rules refuse: a second active path, a step the path does not have, a path that is not active, or a product without them. | Generic message; the card shows what the server holds. |
| `InvalidPost` | A post or report the rules refuse before sending: empty or over 1,200 characters, an unknown report reason, a long note, a post that is gone, or a product without a community. | The composer offers Post only for words within the limit. |
| `InvalidTopic` | A topic key outside the fixed list, or a source that is not `member` or `mira`. | The picker only offers keys from the server's list. |
| `InvalidPhoto(code)` | A photo refused before it leaves the device: `type` (not JPEG, PNG or WebP) or `size` (over 5 MiB). | Says so under the composer, in the web's words. |
| `InvalidSpeech(code)` | Speech from an exact source refused (`speech.rs`): `wav` (not a WAV file, cut short, no samples, over a minute), `encoding` (not 16-bit PCM mono), `rate` (outside 8 to 48 kHz), `base64`, `part` (a stream line that is not a part), `order`, `voice` (not a voice id, or not the call's voice), `truncated` (a stream without its end), `recipe` (not a voice recipe). | The line finishes in captions; Wellness's words are "Her voice couldn't play". |
| `InvalidHr(code)` | An HR change its rules refuse (`hr_work.rs`, `hr_compliance.rs`, `hr_advisor.rs`, `hr_documents.rs`, `hr_flows.rs`, `hr_more.rs`, `hr_settings.rs`, `hr_care.rs`, `hr_analytics.rs`, `hr_export.rs`, `hr_sign.rs`, `hr_actions.rs`, `hr_attach.rs`, `hr_models.rs`, `hr_close.rs`): `blank_name`, `blank_title`, `blank_note`, `bad_email`, `bad_date`, `ends_before_start`, `bad_jurisdiction`, `bad_status`, `bad_case_type`, `bad_employment_type`, `bad_person`, `bad_manager`, `bad_category`, `bad_priority`, `bad_severity`, `no_template`, `missing_answers`, `bad_language`, `pending_sync`, `no_signers`, `no_flow`, `no_step`, `bad_answer`, `no_kind`, `bad_kind`, `not_conflicted`, `bad_number`, `bad_role`, `bad_module`, `bad_plan`, `not_yourself`, `legal_hold`, `not_signed`, `export_limit`, `bad_link`, `sign_limit`, `already_done`, `no_signature`, `unknown_tool`, `bad_param`, `already_sent`, `too_many_files`, `unsupported_file`, `file_too_large`, `empty_file`, `unreadable_file`, `too_much_text`, `image_dutiva_only`, `bad_address`, `bad_secret_name`, `bad_modality`, `blank_model`, `not_requested`, `too_late`, `wrong_name`, `already_requested`, `billing_active`, `last_owner`, `too_long`, `not_found`, `no_case`, `no_organization`, `not_a_member`, `not_allowed` (the role or scope does not write it), `not_hr` (another product). | Says so where it was typed; the app offers writes only to writing roles. |
| `InvalidCareers(code)` | A candidate's change the Careers rules refuse (`careers.rs`, `careers_resume.rs`): `blank_name`, `bad_email`, `bad_url`, `bad_work_authorization`, `too_long`, `no_profile`, `no_posting`, `posting_closed`, `already_applied`, `blank_resume`, `blank_job`, `not_found`, `application_closed`, `unsupported_file`, `file_too_large`, `unreadable_file`, `not_careers` (another product). | Says so where it was typed. |
| `InvalidShelf(code)` | A Library change its rules refuse (`shelf.rs`): `too_large`, `empty_file`, `no_import`, `out_of_order`, `incomplete`, `not_found`, `unreadable` (a chunk that does not open: changed, moved or another item's), `wrong_key`, `incompatible_devices` (hosted device ciphertext sealed under another library key, or a damaged registration row), `blank_title`, `too_long`, `too_many_tags`, `bad_kind`, `bad_sort`, `blank_name`, `name_taken`, `bad_label`, `device_conflict`, `device_not_registered`, `not_deleted`, `not_streamable` (not an MP4 whose codecs it names, or an index that isn't this file's), `no_stream` (no stream open), `bad_place` (not `device` or `own`), `not_own` (a piece fetched for an item not kept `own`), `bad_name` (not a chunk file the server keeps), `not_supported` (`synced`, or a `shelf@1` item for `own`), `not_library` (another product). | Says so where it happened (`LibraryRules.codes`); a stream that can't open plays the whole copy instead. |
| `InvalidPress(code)` | A Press change its rules refuse (`press.rs`): `blank_name`, `blank_title`, `blank_subject`, `too_long`, `bad_channel`, `bad_status`, `bad_kind`, `bad_market`, `bad_language`, `bad_sentiment`, `bad_amount`, `bad_date`, `ends_before_start`, `no_time`, `no_address`, `bad_url`, `bad_email`, `bad_role`, `already_member`, `bad_slug`, `slug_taken`, `duplicate`, `published`, `not_published`, `not_bilingual`, `no_contact`, `no_email`, `already_sent`, `not_sent`, `sent_kept`, `blank_keyword`, `blank_prompt`, `bad_position`, `bad_engine`, `bad_result`, `no_file`, `empty_file`, `file_too_large`, `unsupported_file`, `pending_sync`, `not_found`, `not_conflicted`, `no_organization`, `bad_organization`, `not_a_member`, `last_owner`, `wrong_name`, `organization_closing`, `already_closing`, `not_closing`, `too_late`, `not_signed_in`, `not_press` (another product). | Says so where it was typed. |
| `InvalidOps(code)` | An Ops change its rules refuse (`ops.rs` and its modules): `blank_name`, `blank_title`, `too_long`, `bad_kind`, `bad_type`, `bad_status`, `bad_stage`, `terminal_stage`, `bad_reason`, `bad_channel`, `bad_direction`, `bad_priority`, `bad_source`, `bad_recurrence`, `bad_position`, `bad_offset`, `no_steps`, `bad_subject`, `approval_needs_manager`, `approval_not_own`, `approval_decided`, `bad_folder`, `bad_tag`, `no_version`, `bad_entity`, `immutable`, `duplicate`, `bad_merge`, `bad_email`, `bad_member`, `bad_date`, `bad_amount`, `bad_currency`, `wrong_currency`, `currency_fixed`, `over_committed`, `bad_percent`, `bad_number`, `entity_cycle`, `already_filed`, `bad_role`, `bad_modules`, `bad_expiry`, `no_company`, `no_plan`, `no_entity`, `no_party`, `no_account`, `no_commitment`, `not_conflicted`, `not_allowed`, `not_found`, `no_organization`, `bad_organization`, `not_a_member`, `last_owner`, `not_signed_in`, `already_member`, `already_invited`, `bad_country`, `bad_locale`, `bad_value`, `workflow_paused`, `filing_status_by_sweep`, `wrong_name`, `already_closing`, `not_closing`, `too_late`, `bad_scope`, `not_ops` (another product). | Says so where it was typed. |
| `InvalidSentinel(code)` | A Sentinel change its rules refuse (`sentinel.rs`, `sentinel_book.rs`): `bad_kind`, `bad_identifier`, `identifier_fixed`, `kind_fixed`, `duplicate`, `bad_criticality`, `bad_stack`, `bad_policy`, `bad_port`, `too_many_ports`, `bad_tag`, `bad_cadence`, `bad_severity`, `bad_scope`, `bad_params`, `blank_title`, `blank_value`, `blank_reason`, `blank_name`, `too_long`, `bad_status`, `resolved`, `revoked`, `bad_expiry`, `bad_claim`, `no_subject`, `bad_framework`, `bad_method`, `verified`, `archived`, `no_challenge`, `empty_file`, `file_too_large`, `bad_format`, `bad_email`, `bad_role`, `bad_date`, `admin_only`, `not_allowed`, `name_mismatch`, `organization_deletion`, `not_requested`, `last_owner`, `not_found`, `no_organization`, `bad_organization`, `not_a_member`, `not_signed_in`, `bad_managed_status`, `managed_state_changed`, `not_sentinel` (another product). | Says so where it was typed. |
| `StoreLocked` | The key does not open the file, or it is not a Dutiva database. | Startup error. |
| `Store(code)` | Any other local database failure. | Startup or generic error. |
| `SignedOut` | No session, or it could not be renewed. | Back to sign-in; nothing is lost. |
| `Offline` | The server could not be reached. | Quiet banner; the queue stays. |
| `Rejected(code)` | The server refused with a stable code. | A sentence per code. |
| `Server(code)` | The server failed or answered oddly. | Retry later. |

A SQLite "not a database" error becomes `StoreLocked`; any other SQLite
error becomes `Store` with its message. A poisoned lock is recovered
(the panicking write's transaction rolled back, so the data is sound).

## Memory

`memory.rs` implements [the memory record spec](../specs/memory-record.md)
on the device. The table is migration 2 of the store
(`src/migrations/0002_memory.sql`), present in every build; only builds
with the `memory` feature use it. Both binding surfaces, the watch slice
included, carry `memory`.

- **A `MemoryView`** carries `id`, `kind`, `subject_kind`, `subject_ref`,
  `text`, `source` (`member_entered`, `model_proposed`, `imported`),
  `device_only`, `assistant_may_read`, `confirmed` (false for a draft),
  `review_at`, `expires_at`, `created_at` and `pending_sync`.
- **A `NewMemory`** is what `remember` takes: the text, kind, optional
  subject, `device_only`, `assistant_may_read`, optional review and expiry
  dates, and `imported` for a copy carried in from another Dutiva app
  ([ADR-0002](../adr/0002-identity-and-cross-domain-memory.md)), which
  arrives with no assistant consent.

The rules the core enforces, on top of the table's constraints:

- **Drafts:** the model proposes and the member confirms. A draft never
  reaches `assistant_context`, cannot be given consent, and confirming it
  sets consent in the same act.
- **Deletes:** the content is erased at once. A memory the server never
  saw is simply removed. Any other leaves a tombstone, which ends once
  the server has the delete.
- **Device-only memories** never queue anything and never reach the
  assistant's context. Moving a synced memory to the device gives it a
  new id, so the server's tombstone of the old one cannot remove it.
- **Review by kind:** a `plan` or `goal` written or confirmed without a
  review date gets one 90 days on; other kinds keep none unless set.
- **Server names:** the Supabase backend calls the product's own table and
  functions, `invest_memory_*` or `portal_memory_*`, by its domain.
- **Review and expiry:** a passed `review_at` takes a memory out of the
  assistant's context until the member answers "still true?". A passed
  `expires_at` hides it, and a lapsed device-only memory is deleted on
  the device, since no server will.

- **Carrying** (ADR-0002): only a confirmed memory not kept on this
  device only can be sent, as its words alone (`carry_text`); text shared
  into the app is cleaned for reading (`carried_text`) and kept only by
  `keep_carried`, which fixes the copy's rules whatever the app asks
  ([Carrying memories](Carrying-Memories.md)).

Sync follows the spec's section 6 ([Sync](Sync.md#memories)).

## Check-ins

`checkin.rs` keeps Wellness's daily check-in: how the member is
arriving, in their own words. The server's table is `portal_checkins`
in Wellness's project, one row per member per day.

- **The day is the member's own**, as the device's local calendar reads
  it (`YYYY-MM-DD`). The web decides the day the same way. The app
  passes it; the core checks it is a real date.
- **What a check-in holds:** mood, energy and sensory load, each 1 to 5
  and optional (the app shows words, never the number), a note,
  trimmed, where an empty note is no note, and who may read it —
  "Mira may read" or "Just me" (`mira_reads`), the member's per-entry
  choice, the same two states as a journal page or a record item.
  Something must be said: a mood, an energy, a sensory load, a note,
  or a day mode already picked for the day.
- **Saving replaces** mood, energy, sensory load, note and who may read
  it, as the web's Save does, so clearing a scale clears it on the
  server too. The day's mode has its own synchronization queue and is
  never touched.
- **Visibility governs Mira's access, not storage.** The note still
  syncs to `portal_checkins` either way; "Just me" means Mira sees none
  of that check-in — no reflection is requested for it, its embedding
  is withdrawn, and the server must keep the row out of her contexts
  (the Sunday letter included). "Mira may read" is the default, and
  what rows written before the choice read as.
- **Queued by revision.** Each save bumps the day's `revision` and
  carries a durable operation UUID; the sync sends the latest and records
  the revision the server confirmed. A save made while one is in flight
  stays queued, so the member's last words always reach the server, and
  a retried lost response cannot overwrite them.
- **A refusal** keeps the day on the device with the server's content
  code (`refused`) or independent day-mode code (`mode_refused`) and
  stops resending that version; saving again retries. Both codes are
  transport state, never member-facing copy.
- **The pull** takes the server's 84 newest days (twelve weeks, what the
  mood chart reads). A day the device holds
  (queued or refused) keeps the member's words and takes only the
  server's day mode; any other day is replaced, and days the server no
  longer has are removed.

## Steadying

`steady.rs` is Invest's side of [ADR-0013](../adr/0013-invest-steadying.md):
how the holder feels about money today, and what that changes on
Today. It changes only how a screen looks, never a rule, an alert, an
order or a verdict.

- **One answer a day**, the holder's own calendar day as the device
  reads it: `settled`, `uneasy`, `anxious`, or `skipped` (not asked
  again that day). A new answer replaces the old one.
- **The question asks** only while the daily check-in is on (the
  default) and the day has no answer.
- **Amounts are hidden** with "Hide dollar amounts" on, or on an
  `anxious` day, unless the holder chose "Show amounts anyway"; that
  choice holds for the rest of the day, whatever they answer again.
- **On this device only.** Nothing syncs; Wellness (or any other
  product) gets `InvalidCheckin`; `forget_money_feelings` deletes the
  answers on their own. The device keeps the last 84 days
  (`money_feelings`, migration 14; the settings are `meta` keys).

## The portfolio

`portfolio.rs` is phase 1 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync, after the
ledger, reads the portfolio whole through `Remote::fetch_portfolio` and
replaces the device's copy in one transaction (migration 15). A failed
read, or a number that is not a number, fails the sync and keeps the
last copy; sign-out wipes it with everything else. Wellness never asks.

What it reads ([Backend](Backend.md#what-the-core-calls-invest)): every
holding, the prices for the symbols held, every exchange rate, the last
400 whole-book daily values and closes of the market index (XEQT.TO),
and up to five new insights from the daily check. Holdings are read in
complete ascending `(created_at, id)` keyset pages because one `PostgREST`
response can be capped; only an empty page ends the read, and malformed
or duplicated rows fail closed. Prices for the symbols held are read in
bounded 32-symbol chunks; a chunk stays below the 1,000-row answer ceiling even when
manual and feed marks exist across asset classes, so no held mark is
silently absent.

The book is marked by the web app's rules (`markBook`, Invest repo
`src/data/bookkeeping.ts`), ported so every client agrees:

- **A holding's price** is its feed price, else the last price recorded
  on it, else what was paid; the holder's own mark (`manual`) wins over
  a feed's for the same instrument. `unpriced` lists the holdings
  valued at what was paid.
- **A feed price is in the feed's currency** (`fundamentals->>currency`),
  not the holding's.
- **One conversion path:** the stored rate, or the inverse of the
  opposite one; a zero, negative or malformed rate is no rate. With no
  rate there is no converted amount and **no total**: `unconverted`
  names the currency. The device never adds a guess.
- **The base currency** is the first active account's (CAD with none);
  archived accounts and their holdings are left out.
- **What was paid** is said only when every holding's cost converts.
  Each marked holding also carries its converted cost as `cost`, so a
  client can show cost basis without recomputing it.
- **Shares** are of the whole book, cash included; biggest first, and a
  holding with no value goes last.

The **daily value** (`invest_book_snapshots`, the whole book) and the
**overnight insights** (`invest_signals`, kind `insight`, status `new`)
are the server's verdicts, read as they are: the device never
recomputes them. `value_trend` says the latest value against the one
before (Today, D20) and the first against the last (D21), and the
market index from the trend's first day to its last, in words. Every
change is `up`, `down` or `flat` (under 0.05 %), with its size in
percent to one decimal, never signed. Money is rounded half away from
zero to two decimals, as the web does.

## The field guide

`guide.rs` keeps Wellness's field guide: the member's own notes on how
they work (Wellness `docs/FIELD_GUIDE.md`). The server's tables are
`portal_guide_lines` and `portal_guide_sections`.

- **Nine sections, fixed order,** each with its kinds of line
  (`section_kinds`, the default first): s1 note and reason, s2 reason,
  s3 and s5 sign and move, s4 move and note, s6 move, note and letter,
  s7 to s9 note. Both bindings expose `guide_section_kinds`, so apps
  offer only what the core accepts.
- **A line** is the member's words, trimmed, at most 4,000 characters.
  Only day-modes lines (s4) carry a mode, steady unless picked.
- **The hard-day card (s6)** is the member's alone: it can never be
  shared with Mira, and she never writes a line there.
- **Removing archives** a line, as the web does. New words re-affirm it;
  a line not affirmed for 120 days asks "Still true?".
- **Nothing is ever complete, due or missed.** There is no progress.
- **Links:** a line may point at one thing, a pause, an exercise, a
  path, a read, a habit or a record item: both a kind and a reference,
  or neither (half a link from the server reads as none). The app opens
  each one: a record item opens Your record at it.
- **Sign pairs:** in s5 a move may answer one sign. A pair to a sign that
  was removed reads as unpaired; the server sets it to null when the sign
  goes.
- **FG5** (`guide::suggest_link`, both bindings: `guide_suggest_link`):
  while a move is written, a habit whose name it names (three letters or
  more), else an exercise whose title it names (four or more), accents
  folded, else a pause it names ("breathe", "ground", "soften", in
  English or French), as the web.
- **Sync:** lines and section switches are queued by revision, like
  check-ins. Each waiting revision carries a durable operation UUID, so a
  retry after a lost response cannot apply an old line or consent revision
  over a later admission. A refusal is kept. The pull takes every live
  line, with its link and pair, and every switch; what the device holds
  stays.
- **The day's mode** (`set_day_mode`, in `checkin.rs`) goes out on its
  own queue (`mode_revision`): only `day` and `day_mode`, never the day's
  words, as the web's `setDayMode`. A mode alone is a check-in. Clearing
  it when nothing else was said removes the otherwise empty server row;
  the mode operation's durable receipt keeps a retried clear from
  deleting later content.

## Practices

`practice.rs` reads Wellness's catalogues (`portal_exercises`,
`portal_paths`, `portal_path_steps`) and writes the member's own rows
(`portal_exercise_runs`, `portal_path_enrollments`, owner RLS). Every
catalogue read is complete before use: exercises and paths are read in
UUID keyset pages, then sorted locally in catalogue order (category/id
for exercises, created-at/id for paths). Path steps are read as their own
UUID-keyset collection and attached by path, never through a capped
embedded resource; a malformed or duplicated page row fails closed rather
than presenting a partial catalogue.

- **Exercises:** the member chooses one, or keeps one Mira suggested. A
  run starts `accepted` and ends `done` with what they wrote: each
  answered step and its note, then the closing line, blank lines
  between (`compose_reflection`, the web's rule). Leaving records
  nothing more. A step invites writing for reflective kinds of exercise
  or when it asks a question (`Exercise::wants_writing`, sent to apps as
  `writing_en`/`writing_fr`).
- **Paths:** one active at a time. The client’s fresh read is only the
  polite pre-check: a partial unique server index on the member’s active
  enrolments is the verdict when two devices race. Enrolment history is
  read in keyset pages ordered by newest start and enrolment id until an
  empty page, because PostgREST can cap one response; a malformed or
  duplicated page row fails closed rather than presenting partial history.
  A step is checked when
  it happens through the server's atomic transition: the enrolment row is
  locked, the step validated, and the toggle merged into the server's
  current progress, so concurrent checks on two devices cannot overwrite
  one another. Checking the last finishes the path ("yours to revisit");
  only an active path changes. Progress only accumulates, and leaving is
  never a failure. The finish is dated by its finish: the
  read brings `finished_at` back (the finish write carries it when the
  last step is checked), so Story can name the moment; a finished path
  with no finish date names no moment.
- **The pauses** (breathe, ground, soften) are not here: the app holds
  them and never stores them.

## Habits and your days

`habits.rs` keeps the member's habits as the web's Today card has them
(`portal_habits`, `portal_habit_logs`): ticked or not on a day, with no
streaks and nothing missed. A habit may carry a low-battery version: on a
low-battery day it leads, and keeping it keeps the habit. Everything lands
on the device first; a sync sends habits, then ticks (a tick taken back
is a delete on the server), then pulls the live habits and the last
fortnight of ticks. Every waiting habit or tick revision carries a durable
operation UUID, so a retried lost response cannot undo a later archive or
untick. Habit rows and day ticks are independent synchronization groups:
`habits(day)` exposes each group's waiting/refused state separately as
transport metadata, while the combined `pending_sync` remains their union.
A completed habit whose tick is waiting or refused therefore stays visible
instead of disappearing with the completed-habits moment. Habits and ticks
use `InvalidCheckin` for their refusals, as the day's other entries do.

After a compare-write refusal, the next pull stores the authoritative habit
row or tick state in encrypted device-local copy fields. Those copies are
resolution evidence only: they are never extra habits or answers and are
never written back implicitly. Ordinary habit rows are read in keyset pages
ordered by id, and ordinary recent tick states in keyset pages ordered by
their composite habit/day key, because PostgREST can cap one response. The
conflicted habit is still read again by exact id, just as a conflicted tick
outside the ordinary fortnight is read by exact habit/day. Those targeted
reads do not widen ordinary retention. `habit_use_server_row` and
`habit_tick_use_server` reconcile to that
copy on the device without a network mutation; `habit_keep_local_row` and
`habit_tick_keep_local` either reconcile device-locally when the server
already has the same facts or mint a new operation over the authoritative
revision last read. Keeping an active local habit never reopens an
authoritative server archive. These methods are technical prerequisites only
and decide no member-facing resolution presentation.

`days.rs` reads the device for Today's glance and "Your days". It counts
only what was done; averages are tenths (34 is 3.4) and are shown behind
Details, never as a score. The low-battery line needs day modes.

## The journal, the letter and Your record

`journal.rs` keeps the member's private pages as the web's "Your days"
has them (`portal_journal_entries`). A page is private until the member
lets Mira read it; that consent is a time, cleared to take it back.
Sharing, unsharing, editing a shared page and deleting set the page's
`embed` flag, and its next push asks `portal-embed` to index or withdraw
it (best effort, as the web; the function checks the consent again).
Delete is final, as on the web. A sync sends what is queued, then pulls
every page; what the device still holds stays. "Your days" places a page on the
member-local calendar day captured when it was written (`local_day`, in
the device's IANA zone). Rows written before that contract keep `null`:
backfilling them from UTC would invent dates, so only they use historical
conversion through the device's IANA calendar rules where available; the
explicit fixed offset is only a portable fallback when no zone is available.

The Sunday letter (`portal_mira_letters`) is one per ISO week of the last
Sunday (`journal::letter_week_key`). With the letter on (a preference on
the device, as on the web), the first time the app opens on a Sunday Mira
writes it on the server (`mira-chat`, `kind: letter`) and the core keeps
it; the week after shows it on every device. A Sunday missed is not
caught up, and any failure is quiet. Whether the week is assembled on the
device for a local/own-model letter or in `mira-chat`'s server context, a
shared page is dated by its immutable captured `local_day`; only a legacy
`null` is converted through the applicable member IANA zone's historical
rules. The device's letter assembly keeps the SQL scan bounded: captured
days are compared directly, while legacy rows use a two-day-widened UTC
prefilter before exact conversion in Rust because no real zone offset moves
an instant by more than one calendar day. If no zone is available, the old
UTC prefix remains the non-throwing compatibility fallback.

`record.rs` keeps Your record (`portal_health_items`): five kinds, a
name, an optional note (the web's `detail.note`) and date. Its switch is
for Mira only; the provider notes list every item, by kind, because they
are the member's own document. Removing is final. Each waiting revision
carries a durable operation UUID, and the server's admission receipt makes
a retried lost response idempotent. Pages and items use `InvalidCheckin`
for their refusals, as the day's other entries do.

## Your data

`account.rs` is the web's "Your data" on You. The count is what this
device knows Mira may read. Stopping all sharing clears every page's
consent and every item's switch here at once; each page then goes out
with its `embed` flag, so the push withdraws it from Mira's index. A page
shared on another device since the last sync comes back with that sync
and is counted again, so the member sees it.

Consent to services outside Canada is online only, read and written on
`portal_members`, and the app never guesses it: unread, the switch
waits. The copy follows the web's `EXPORT_PLAN` table by table, filtering
each by its owner column(s) rather than trusting row-level security (read
policies also return other members' published posts). Every multi-row table
is read through deterministic keyset pages; an empty page is the only completion proof, and malformed or duplicated cursor evidence fails the copy rather than silently truncating it. Composite cursor values inside PostgREST `or`/`and` logic trees are quoted with ordinary single percent-encoding in the quotes: unquoted punctuation becomes logic syntax, while double encoding leaves typed values encoded instead of casting them.
It syncs first, so what was saved here is in it, and adds the memories kept
on this device only. Erasing is the server's; the device forgets only after
it worked.

## Gentle checks

`guide::gentle_checks(body, kind)` (both bindings: `guide_gentle_checks`)
runs the web's FG1, FG4 and FG7 on a field-guide line being written.
They are offers: each can be dismissed, none blocks saving.

- **FG1:** more than 20 words in a line that is not a note or a letter.
- **FG4:** grading words ("should", "lazy", "je devrais"…) with one
  kinder wording, the web's list in its order. The original is kept
  unless the member takes the rewrite.
- **FG7:** a diagnosis or a medicine named, which belongs in the
  member's record with its own sharing switch. The app offers to open
  Your record.
- **FG3:** a move that needs a good day to start (an hour, a workout,
  the whole house, two digits of minutes or kilometres). The app offers a
  low-battery version when the move is linked to a habit.

## The community

`community.rs` reads rooms and posts from the tables (RLS decides what a
member sees) and sends every post through Wellness's `community-submit`
edge function, as the web does.

- **The server decides every post:** published, held for review (shown
  to its author with its status), or not posted with its approved
  reason. The core never publishes; an answer it does not understand
  reads as held.
- **A crisis hold** comes back `crisis: true`. The app meets it with
  support (9-8-8, Mira), never a refusal. The server's mark decides a
  post; the core's own port of the detector (below, under Mira) marks a
  Mira turn before the network is asked.
- **Handles:** 3 to 24 characters, letters, numbers, spaces and `. _ -`,
  starting and ending with a letter, number or `_`; never a reserved word
  (`mira`, `dutiva`, `911`…), an email or a phone number. Checked here
  first; the server has the last word (`handle_taken`).
- **Posts** are 1 to 1,200 characters; report notes at most 280.
- **Search** sends the member's words in the request's query string, as
  the web does: the server has no search function. It is the one place
  member words go in a URL, and they are never stored.
- **Private notes** (`notes.rs`): only an established member may ask;
  a declined request stays quiet; who to write to is found from the post
  and who to block from the thread, so no member id reaches the app (an
  unblock key is the one opaque exception).
- **Photos** (`media.rs`): picked JPEG, PNG or WebP up to 5 MiB, always
  re-encoded before upload, so no location or device data leaves the
  device; the server holds every photo for a person first.
- **Edits and appeals:** an edit goes through `community-submit` like a
  new post and is decided again. A published post can be edited, and an
  expired hold can be edited and resubmitted; one waiting for a person,
  refused, hidden or removed cannot (`not_editable`). An appeal names its
  subject (a post, a note or a note request) and reaches the founder's
  review queue.
- **Live updates** (`live.rs`): three topics, as the web has them
  (`space:<id>` on `community_posts`, `note-thread:<id>` on
  `community_note_messages`, `member:<id>` on both note tables). An id is
  a plain identifier, never a filter; a malformed one is refused before
  the session is asked. The channel is private, joined with the member's
  token and kept alive every 25 s. A refusal, a close or a lost
  connection ends the watch; it never retries on its own, and the apps
  keep a 45 s poll while it is down. Checked against a local socket
  server in the tests; not yet against Wellness's Realtime.
- **Identity:** the member appears only by their handle. The core marks
  their own posts (`mine`) and drops every author id before a post
  leaves it. Nothing from the community reaches Mira.

## Mira

`mira.rs` reaches Mira through Wellness's `mira-chat` edge function, as
the web does. The server holds the conversation
(`portal_chat_threads`, `portal_chat_messages`), the model keys, the
safety guard and the crisis routing. One part of safety no longer
waits on it (ADR-0005, decision 3): `safety.rs` detects a crisis in
the member's words on the device, before the network is asked. Online,
the server's reply and its safety mark still win.

- **A message** is the member's words, trimmed, at most 4,000
  characters, in `en` or `fr`. No consent flag is sent. The device's
  current IANA zone goes with chat, greeting, check-in-reflection and
  letter calls only so the server interprets "today" on the member's
  present calendar through travel and DST; the stored profile zone is
  the compatibility fallback when a client cannot name one, and a
  malformed zone is refused rather than silently misdated.
- **The reply streams** as server-sent events (`data: <json>` lines):
  `member`, `delta`, `busy`, `restart`, `replace`, `done`, or `error`.
  `SseParser` reads them however the bytes arrive, even split inside a
  character. A stream that ends without `done` is a failure. A `delta`
  or `replace` may carry `"safety": true`, the server's mark of a
  safety reply (`MiraEvent::Delta`'s and `Replace`'s `safety`; only
  `true` counts, absent is false). Progressive `delta`s render and
  feed sentence-at-a-time device/platform speech: every model chat
  reply finishes with a `replace` carrying the exact persisted bytes,
  so trimming, guard and route-append decisions cannot drift between
  the wire and the trusted artifact. See
  [Safety replies](Voice.md#safety-replies-the-servers-mark).
- **A failed turn takes the member's message back** (the server stored
  it first), so trying again never asks twice. A stopped turn does not:
  the server keeps writing and saves the reply.
- **Proposals** are only proposals. A memory is written only when the
  member keeps it (`model_proposed`, confirmed now, with the message as
  provenance); a guide line only in the member's final words. The
  message's `meta` records the answer.
- **Sources** (`meta.sources`): the knowledge a knowledge-backed reply
  named, as `MiraSource`s on the message (slug, title, `member`,
  `corpus` or `topic`, and the corpus's `sourceLabel`/`sourceUrl` under
  the wire's camelCase). A member's message never carries them,
  whatever its meta holds; an entry of another kind, or with no slug or
  title, is dropped and the rest keep the reply's order.
- **A crisis turn never waits on the network** (`safety.rs`, feature
  `safety`, pure): `crisis_signal(text)` is the core's port of the
  server's `detectCrisis` — self-harm and harm-to-others, English and
  French — checked on the device before the words are sent. Every
  pattern tests the raw text and a normalized form (NFKC; zero-width
  characters and soft hyphens stripped; curly apostrophes
  straightened; leetspeak only inside tokens that also carry a letter,
  so `988` stays as it is; spaced single letters collapsed). The
  patterns are ECMAScript syntax; Rust's `regex` reads them after a
  documented character-class widening (the letter class comes from the
  data, counting accented letters as letters where JavaScript's `\w`
  would not), and the French right-boundary check is done in code —
  the same answers, case for case. `thread_crisis(recent)` marks the
  turn when a signal sits anywhere in the thread's last `window`
  messages (the data holds 4). `think_source(signal, device_ok,
  online)` is the seam a later device model enters through; a crisis
  turn is never a model's. Free functions in both adapters:
  `crisis_signal`, `crisis_window`, `thread_crisis`, `think_source`.
  `tool/gen_crisis.dart` writes `export/crisis.json` for the server —
  self-describing, with the contract cases answered by the Rust rule
  itself — and `--check` fails on a stale export.
- **An unsent crisis turn is held in the vault** (`mira_unsent`,
  `mira_unsent_photos`, migration 9; Wellness only): the app holds the
  turn with `mira_hold_unsent(thread, text, lang, photos, signal)`
  *before* the send is tried, so the member's words, their language,
  up to `MAX_PHOTOS` photos as blobs and the crisis flags survive a
  close, a force-stop and a restart in the encrypted store, beside
  everything else the vault keeps. One hold per thread (`thread_id`
  the key); a new hold replaces the old. Only a crisis turn is held —
  `mira_hold_unsent` refuses a signal that is none, and an ordinary
  failed send still goes back to the composer. `mira_unsent(thread)`
  reads it — the thread's, or the newest held one with none named —
  and the app reads it before any network call. `mira_retry_unsent`
  owns the resend: the thread's newest page is read first, and when
  its last member message is the held text written after `held_at` —
  a send whose response was lost — the hold clears instead of going
  twice; a sent or confirmed hold clears, a failed or stopped one
  stays. Past `UNSENT_MAX_AGE_SECS` (one day, the core's named limit)
  nothing goes by itself — `stale` on the read, `force` (the member's
  "Send now") the one way through. `mira_clear_unsent` forgets the
  hold: on the send landing, on the member's "Remove", and on the
  thread's own delete — and `Store::wipe` takes every hold with
  everything else on sign-out and on erasure. Holds never sync.
  Mira opened offline has no thread — the server names it — so a
  crisis turn then holds under `UNSENT_NO_THREAD` (the empty id), which
  hold, read, clear and retry all accept: the card never waits on a
  thread. `mira_thread` adopts it: once the server names the thread the
  hold moves onto it with its photos and its original `held_at` (the
  day limit counts from the writing), keeping the newer hold if the
  thread already had one; a retry on the empty id asks for the thread
  first, then goes on there.
- **Her greeting** (`mira_greeting`) is one guarded line for the member
  arriving, asked each time Today opens and never stored. She mentions
  only today's or yesterday's check-in, and is gentle after a heavy
  record: the server decides.
- **Her reflection on a saved check-in** (`mira_checkin_reflection`) is
  one guarded line beside the check-in after a save, from the saved
  check-in (mood, energy and sensory load as 1 to 5, the note in the
  member's words) — words, never numbers, never a score. Nothing is
  stored, no thread is touched, no memory is written; a failure leaves
  the save standing and the reflection absent. It is asked only when
  the check-in is "Mira may read": a "Just me" check-in asks for none,
  as requesting it would send the note against the member's choice. A
  note that trips the device's crisis rule never leaves the device: the
  core answers `None` and the app's support card answers instead.
- **Online only,** and Wellness only: the preview and Invest have no Mira.

## Mira's voice

`voice.rs` and `call.rs` hold the rules of [Mira's voice](Voice.md);
the apps only listen and speak.

- **The member's own provider** (`own_voice.rs`, ADR-0014). Its
  address uses the same authority rule as an own model: no embedded
  userinfo, empty host, invalid port or unbracketed IPv6 host. While its
  voice switch is on, `voice_caps` says the service speaks and
  `voice_server_voice` names `own@1`, so the plan and the player work
  unchanged; `own_speech` asks the provider for each sentence as 16-bit
  PCM (read at 24 kHz, the `OpenAI` audio API's rate) or a WAV, and
  estimates each one's lip track from its words. While its ears switch
  is on, `transcribe` sends the phrase there instead of `portal-voice`.
  It needs no Dutiva cloud AI (ADR-0011's invite list doesn't apply);
  a safety reply never plays in it (the plan's safety sources never
  list the service).

- **Where to listen** (`listen_route`): on the device, then Dutiva's
  service, then the platform's recognizer only with consent to services
  outside Canada, otherwise nowhere. C1's `speak_route` is gone (no app
  asked it once Wellness moved to the plan below), from the core and
  both bindings.
- **The speaking plan** (ADR-0004; Wellness asks it for every call). The
  app reports `SpeakFacts` for the call's language (the pack's voice,
  the voice `portal-voice` speaks now, a platform voice; the device
  engine's installed voice and its device check) and `speak_plan` gives the call's
  `SpeakPlan`: one voice, and ordered `SpeakSource`s by stable names
  (`recorded`, `local`, `server`, `platform`, `captions`). A call in
  June's voice is `recorded` (only when the pack is in the same voice,
  `voices_match`), `server`, `captions`: never the platform voice, so a
  line that fails finishes in captions. Without June it is `platform`,
  `captions`. `local` is chosen only when the device engine's voice is installed and the reported `local_voice_ok` check passes; a local call has no server fallback (two engines are two voices).
  `line_source(plan, caption, pack_keys, is_safety)` picks per line:
  `recorded` only when the line's key is in the pack; a safety reply
  plays from the recording in any call, else the platform voice reads
  it, else captions, never the server or a device engine. What makes a
  sentence a safety one is the server's mark, carried by the call
  (below). The pack's voice is reported only through `pack_voice`
  (`recipe_problems` empty: a recipe that parses, is sound and approved,
  and is for the pack's voice); no recipe, no pack.
- **Exact speech** (`speech.rs`): every exact source hands over
  `SpeechPart`s, one per sentence (index, voice, version 1 track, PCM,
  sample rate), so nothing downstream knows the source. `read_wav`
  takes 16-bit PCM mono at 8 to 48 kHz only. `SpeechStream` is fed
  `portal-voice`'s answer as it arrives (`push_bytes`, `push_line`) or
  parts made on the device (`push_wav`, `push_part`), ends with
  `finish`, and is pulled with `next_part`: parts must be in order from
  0 and in the stream's voice, and the first problem stops it (the parts
  before it still come out). `push_bytes` remembers how far it looked
  for a line break, so a long line in small chunks is scanned once. The
  wire format: one JSON object per line,
  `{"v":1,"index":0,"voice":"june@1","track":{...},"wav":"<base64>"}`
  per sentence, then `{"v":1,"end":true,"parts":n}`, or
  `{"v":1,"error":"<code>"}` instead of the rest. A voice is data:
  `VoiceId` (`june@1`) and `VoiceRecipe` (the clip's SHA-256, model and
  version, settings, seed, the listening result that approved it).
- **The track's optional keys**: `voice` and `timing` (`model` or
  `listened`; another kind reads as none) are read and kept; other
  unknown keys are ignored, so a version 1 track parses unchanged.
  `track_json` writes a track back.
- **What is said aloud** (`spoken_text`): the words, never the markdown.
  **Sentences** (`next_sentence`): one ends at `.`, `!`, `?` or `…`
  (with any closing marks) before a space, or at a line break. Both
  live in `lipsync.rs` (so a line can place its parts by them) and are
  re-exported from `voice`; `sentence_starts` gives where each sentence
  of a line starts, as `next_sentence` splits it.
- **The call** (`Call`): open mic or tap-to-talk; 2.2 s of quiet ends a
  phrase; one silent try is listened to again, the second parks the
  call; a reply has 75 s; tapping while she speaks interrupts her; mute
  cancels the phrase and taps wait until unmuted. A call may open with
  her greeting (`Greet`, state `greeting`, the video call's): the screen
  is kept awake at once, the mic stays closed until she has said it (or
  a tap cuts it short), and the call then begins in the mode chosen
  meanwhile. A reply the server marks a safety reply
  (`ReplyDelta { safety }`, from `MiraEvent`) is one from the mark on:
  every sentence said after it is `Speak { safety: true }`, which the
  app asks `line_source` about as a safety line; her greeting never is.
  Both adapters expose it as `VoiceCall`, with one method per event
  (`start`, `greet`, `reply_delta(turn, text, safety)`...) and a flat
  `CallAction` for each action (`safety` on `speak`).
- **Her lips** (`lipsync.rs`, `LipsyncLine`): one sentence, spoken by
  the device voice (`device(caption, lang, pace)`) or shown as captions
  only (`silent(caption, lang)`). The app gives the voice
  `spoken_form()` (written forms such as `9-8-8` said in words), passes
  on the voice's start, word boundaries and end with its own monotonic
  seconds, and reads a flat `LipsyncFrame` per drawn frame: the mouth
  (`open`, `wide`, `tuck`, `tongue`), `accent`, `level`, the caption
  characters spoken so far (UTF-16, never going back), and `started`,
  `sentences`, `ended`, `ok`. A device line is loading, its mouth at
  rest, until its voice starts (or is passed over after 1.4 s): only
  then does a frame report `started`. It ends with the voice's own end,
  or at the hard limit `dur * k * 1.3 + 1.5`; unlike the prototype it
  never ends on "nothing is being spoken", a signal the bindings do not
  carry. The device voice's pace is learned from lines that run their
  course (`learned_pace()`) and carried to the next line by the app, in
  memory only. An exact line (`exact(caption, lang)`) takes speech
  parts (`add_part(track, at, index)`, `at` on the heard clock: the
  part's scheduled start plus its `skew`; `index` the part's), then
  `set_complete()`, and draws with `frame_heard(heard)`, the player's
  heard position; it learns no pace. A part's track is placed on the
  line by `place_part`: a track of the whole caption (a recorded line)
  is fitted to its spacing; any other is its sentence's (the server
  sends one per sentence, its caption indices within it) and is moved
  to where sentence `index` starts (`sentence_starts`), so a line of two
  sentences, such as her greeting, reveals each on its own words.
  Both adapters expose it as `LipsyncLine`, one lock around the core's
  line.
- **Pronunciation** (`pronounce.rs`): `say_as`, respellings and the
  lexicon are the core's data in both languages
  (`src/data/pronunciation.json`); `tool/gen_pronunciation.dart`
  exports them for the server.
- **Free functions** in both adapters: `voice_listen_route`,
  `voice_speak_plan`, `voice_line_source`, `voices_match`,
  `voice_recipe_problems`, `voice_pack_voice`, `voice_spoken_text`,
  `lipsync_spoken_form`, `lipsync_line_key`; and the `SpeechStream`
  object.
- **Wellness only;** `portal-voice` answers 503 until its service is
  configured (`Server("voice_not_configured")`). Generated speech also
  requires the server-issued one-use permit described in
  [Mira's voice](Voice.md#generated-speech-authorization). The native
  permit path is `voice_permit` followed by `synthesize_with_permit`;
  the compatibility `synthesize` path sends no permit and fails closed.

## Check-ups

`checkups.rs` is phase 2 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync, after the
portfolio, reads the check-ups whole through `Remote::fetch_checkups`
and replaces the device's copy in one transaction (migration 16): every
check-up (`invest_theses`, with its structure since migration 36), up
to 2,000 answers, every goal, every topic, up to 50 alerts not dismissed,
every alert rule and their last 100 runs, and the last 500 entries of the
check-ups' history (`invest_thesis_events`). Check-ups, goals, topics
and alert rules are read in complete ascending `(created_at, id)` keyset
pages because one `PostgREST` response can be capped; only an empty page
ends the read, and malformed or duplicated rows fail closed. A
failed read keeps the last copy; sign-out wipes it. Wellness never asks.

Every verdict is the server's: a check-up's status, a goal's, an
alert's firing, a rule's run. What the core works out is what the web
app's screens work out from those rows, ported so every client says
the same thing:

- **When each question comes back** (`checkResult`, Invest repo
  `src/data/checks.ts`): a new one is due at once; after "yes" in a
  quarter (91 days, or its own cadence, 30 for a monthly figure);
  after "not sure" in 14 days; a question asked on results comes back
  the day after the next report; a dated one on its date. Answering
  again within a day is a correction, not a second reading.
- **Whether it was reached:** one "no" reaches it in its own bucket;
  "2 quarters in a row" needs two "no" at least 60 days apart; two
  "not sure" in a row reach it as an early warning.
- **What's left to finish** (`lintThesis`, in `thesis_spec.rs`): the
  kind of bet and role (`L1`), the reason's 60 to 120 words (`L2`, a
  suggestion), 2 to 4 things that must go right (`L3`), each linked to a
  check and each check to one of them (`L4`), each check's measure,
  level and source (`L5`), no price rules (`L6`), 1 to 3 deal-breakers
  and 2 to 5 early warnings (`L7`), a normal drop (`L8`), a milestone's
  date (`L9`), what it isn't betting on (`L13`), the next review ahead
  (`L18`, a suggestion)
  and numbers beside vague words (`L19`, a suggestion). Ids and counts
  only; the app says them.
- **What a check-up shows** (`shownThesisStatus`): a reached
  deal-breaker or warning it can explain; else `not_ready` ("Not
  ready") while the lint finds an error; else a warning with no reason
  to give reads `unscanned` ("Not checked yet"), and one never
  evaluated with questions reads `awaiting`. Today orders them broken,
  drifting, not ready, awaiting, not checked yet, on track.
- **The reason** (`thesisReason`), as parts the app words: questions
  waiting (an on-track check-up with one waiting says so, D15), the
  question reached and how it was answered, or the clean checks still
  needed to heal; a reached deal-breaker adds the day to decide by
  (14 days after it went off track).

Writes go straight to `invest-bot` and land on the device only once
it has answered: `answer-check` (its new status is kept),
`save-checks` for an added or removed question (the server refuses a
reached one's removal without a reason, `rewrite_reason_required`),
and an alert's triage by `PATCH` of `invest_signals.status`. None takes
an operation id on the server, so none is queued offline.

The holder's own rows go to their tables as the web app writes them,
under their row rules (`Remote::put_invest_row`, `delete_invest_row`),
and the row the server kept is what lands on the device:

- **A check-up** (`save_checkup`, `delete_checkup`): a new one for a
  holding (`invest_theses`; one per holding, `checkup_exists`), its
  reason (4,000 characters at most), role, kind of bet
  (`invalid_archetype`), up to 4 drivers (`drivers_max`; each 240
  characters, `driver_text`; a kept one keeps its id and its French
  while its words stay the same), the normal drop (two whole percents,
  low to high, `drawdown_range`), the next review (its kind and day; a
  results day the market gave stays the market's while it's unchanged)
  and what it isn't betting on (600 characters); or a change to them.
  The server's guard keeps every verdict, so a new one is `unscanned`
  until the daily check; a new reason clears its French. Changing one
  that is off track is a rewrite: without a reason the core refuses
  (`rewrite_reason_required`) before anything is sent, and the reason
  goes to `last_rewrite`, which the history trigger logs. Nothing
  changed sends nothing.
- **A business check with how it's measured** (`save_check`): a new
  one or a change, through `save-checks` as a question is: the
  question, deal-breaker or early warning, the driver it tests (one of
  the check-up's, `check_driver`), what it measures (120 characters),
  the direction, the level (an exact whole number stays numeric JSON so
  pre-decimal-text clients can still edit it; a fraction is exact decimal
  text; legacy JSON numbers still read) and its unit, how long it must
  last, where it's reported, and the
  holder's own words for it. A cleared field goes; a changed question
  or label drops its French. Loosening a reached one needs a reason
  (`rewrite_reason_required`).
- **The history** (`checkup_history`): a check-up's events newest
  first, as the web's `ThesisHistory` reads them: saves of the same
  fields on the same day of the holder's merged with their count, what
  each edit added, removed or changed in the checks and drivers (named
  in the reader's language), the reason of a rewrite, an answer and its
  question, a status's move, and which entries are marked.
- **A goal** (`save_goal`, `delete_goal`; `invest_goals`): a title (200
  characters), one of six measures, at least or at most a target typed
  either way and written exactly (whole numbers as numeric JSON, fractions
  as decimal text), and an optional deadline.
  New criteria set it back to `unscanned` until the daily check.
- **A topic** (`save_topic`, `review_topic`, `delete_topic`;
  `invest_scan_items`): its theme, its effect, the tickers it touches
  (none: the whole portfolio; 50 at most) and a note (200 characters).
  Saving or marking it counts as looking at it today.
- **An alert rule** (`save_rule`, `set_rule_enabled`, `delete_rule`;
  `invest_strategies`): a name, how often it runs, on or off, what it
  watches (`{watchlist, symbols}`) and one to six conditions, each the
  server's rule model (`src/data/rules.ts`): one of seven measures,
  `lt`, `gt` or `between`, a number typed either way (`5,5`, `−3`,
  `12 %`) and written exactly: an exact whole number stays numeric JSON so
  pre-decimal-text clients can still edit it, while a fraction is decimal
  text because binary floating point cannot represent every decimal. Legacy
  JSON numbers still read. A client that cannot represent a fractional text
  threshold must treat the rule as not editable rather than rewrite it.
  The alert says what it watches in at most 120 characters. A new condition is
  a `signal` of severity `alert`, so it reaches Alerts, with its own id
  (`withRuleId`); a changed one keeps its id, so it doesn't fire again.
  Watching nothing is refused (`rule_scope`), unless every condition is
  the book's cash. The view carries each rule's conditions and scope
  (store migration 35) and says whether the app can change them: a rule
  that also drafts orders (`order_proposal`) can only be turned on or
  off, or deleted (`rule_not_editable`).

## The Charter

`charter.rs` is phase 5 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync reads every
Charter version and up to 200 decisions whole through
`Remote::fetch_charters` (migration 19). Charter versions are read in
complete ascending `(created_at, id)` keyset pages because one response
can be capped, then restored to the API's version-descending order before
the replacement cache is written. The server's sweep writes
each signed Charter's state (`eval_state`) and its detail; the core
reads it as it is. Drop mode is that verdict: `stress` once the
portfolio has fallen past a drop line the holder set, with the fired
pre-commitment and the drop. The core finds the holder's words for
that line in the Charter's body, so Today can put them before any
number. What it works out itself is the web's: which version is in
force (`activeCharter`: the newest signed one not waiting), which risk
edit waits (`waitingCharter`) and whether its wait is over
(`waitOver`), and which decisions are due (`planAnswer`).

Writes go to `invest-bot` and land after a sync: `sign-charter` (a
draft written on the web or with Tally; a reason of twenty words once
a Charter is in force), `confirm-charter`, `withdraw-charter`,
`answer-decision`; a draft's unsent edits go out before signing.

## Writing the Charter

`charter_draft.rs` is phase 8 of the native Invest plan
([plan](../plans/invest-native.md)). It ports the Invest repo's
`charterTypes.ts` (the body), `charterRules.ts` (the blank body with
the spec's defaults, `normalizeBody`, the clause compiler),
`charterMath.ts` (runway, savings rate, required return by bisection,
funded ratio, the shortfall levers, the horizon glide, the rehearsal's
tolerance, capacity with its six factors, the binding profile and its
mismatches), `charterLint.ts` (CH1 to CH25 and the rehearsal, with the
same live context: what is invested, the whole portfolio, held
check-ups and logged overrides), `rulesPack.ts`, and the builder's
`compiled.ts`, whose lines come out as keys and values for the app to
word. The server stays the judge: `sign-charter` lints the draft again
against the live portfolio; the port is so the holder sees what it
will say.

A draft is the `invest_charters` row with `status = 'draft'` (one per
holder, owner RLS). Direct member writes are closed: admission is
`invest_charter_draft_sync_write`, which compares the server-owned
`sync_revision` the edit was made from, writes the row and a durable
operation receipt in one transaction, and returns the new revision. An
exact uncertain retry replays its receipt; the same operation id with
different facts is `key_conflict`, and a stale base is `sync_conflict`
rather than overwrite authority. `start_charter_draft` creates through
that RPC, from the Charter in force or blank; a draft written elsewhere
wins and is read. Each edit (`edit_charter_draft`: `set` a field by
path, `add` to or `remove` from one of eight lists, move a waterfall
step `up` or `down`) goes
through the field's own rule, as the web's article code applies it:
numbers read as decimals (`1 234,50`, `$500`) and converted once to the
body's legacy JSON number, with a decimal that representation cannot
round-trip refused rather than reshaped; empty meaning the field's default
or nothing,
cooling-off kept between 24 and 72 hours, the momentum window at 30
days at most (CH24), dependants whole, tier caps only positive, a
rehearsal answer stamping the day and the value it was shown with, a
new pre-commitment taking the next level and, first, the rehearsal's
words. An unknown path, list, choice, date or time is refused. Edits
land in the store at once and mark the draft unsent (meta
`charter.draft_dirty`) with a durable operation id (`charter.draft_op`);
the working copy is also written to meta `charter.unsent_draft` with its
id, body and base revision. The `charters` rows remain the server's copy:
the server can sign or discard the same draft row id, so one row cannot
represent both server truth and the member's unsent work.
`save_charter_draft` compare-writes the sidecar body, and a sync sends it
first; server rows are then replaced without overwriting the sidecar. The
revision kept with an unsent edit stays the revision it was made from
even when sync reads a newer server row, so the newer row is not silently
turned into overwrite authority. Signing sends it too.
`discard_charter_draft` compare-deletes it with its own durable operation
id, first reading the server when a conflict means the draft may already
be gone. A pre-cutover cached draft without a server revision fails
closed as `sync_conflict`; a stored body that doesn't read shows as CH0
and is never read as clean. A revision or lifecycle conflict preserves
the unsent sidecar. A save response that arrives after the device has read
newer server truth is stale and never rolls that truth back. The draft view
computes that conflict from the held base revision and the current
server-truth row, so it stays visible even when the failed write happened
inside a background sync. The app's
explicit **Use the server version** choice
calls `accept_server_charter_draft`, which reads the server before
replacing the server rows and clearing only this device's sidecar; it is
not a merge and does not reapply the discarded edits. Comparing or
reapplying those edits remains the unresolved conflict-resolution
workstream.

Signing the draft is a server compare-commit too. `invest-bot` re-lints
and computes the verdict, while the database owns the lifecycle commit. The
current client sends a stable operation id over the exact client-owned
mutation facts — the draft id, admitted body and base revision, signing
name, reason and review answers. `invest_charter_lifecycle_commit` takes
the same draft-lifecycle advisory lock, fails a stale, missing or altered
draft as `sync_conflict`, and commits the superseded prior version, signed
draft, review decision and durable receipt in one transaction. The edge
checks that receipt before first-time preconditions such as "the draft
exists", so the exact retry after a lost response returns the committed
response rather than a misleading `draft_not_found`.

Confirming, withdrawing and answering use the same receipted lifecycle
commit. Confirmation checks under the row lock that the version is still
signed, still a stress edit, still unconfirmed and past its wait; a
withdraw that won first is `nothing_waiting`, never a confirmed withdrawn
row. The commit also checks that the named prior version is exactly the one
signed version in force. Withdraw and decision answers are state-checked in
the database too, and their exact replays succeed after the waiting row or
unanswered-decision precondition is gone. Reusing an operation id with
different client-owned facts is `key_conflict`. Lifecycle receipts are
service-only, are not readable by members, and are included in account
erasure.

`Core::tally_interview` sends a chat turn with `mode: "interview"` and
the article (`a1` to `a10`): only on Dutiva's server, only with a
draft, the draft sent first so Tally reads what was typed.

Quiet hours keep the zone they were set in (A8.3): turning them on or
setting either hour stamps the device's IANA zone, read through `jiff`
(the system's on a device, `Intl`'s in the browser).
The draft view names the articles that differ from the Charter in force
(`changedArticles`), for the review's "what changes".

The annual review: `CharterView.review_due` follows the web's
`reviewDue` (from thirty days before the next review, which is a year
after the last one logged, else the Charter's own review day, else a
year after its last review or its signing), and `goals` carries the
server's goal reads. `sign_charter_review` signs the draft with every
written falsification test answered `held`, `failed` or `unclear`
(`review_incomplete` otherwise); the server sets the next review and
logs it.

## Headlines

`news.rs` is phase 7 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync, after the trades
(the watchlist says what to ask for), reads the shared `invest_market_news`
through `Remote::fetch_news`.
The core posts the held/watched symbol scope to the server-side `invest_market_news_latest` read (migration 0071) and keeps up to 100 headlines for those symbols plus the general rows (`symbol = ''`), newest first with the id breaking equal-time ties.
The scope goes in the RPC body rather than an `in(...)` request URL because a large scope otherwise makes the request line itself fail.
Muted sources are read in complete ascending `(created_at, source)` keyset pages because one response can be capped.
Sign-out wipes them.

Every rule that shapes a list is the web's, ported from the Invest
repo's `src/data/newsDedupe.ts` and `listNews`, and lives here: a
title's mojibake repaired; one copy per symbol and canonical link
(tracking parameters, `www.`, `http` and fragments don't count); junk
page titles dropped (`JUNK_HEADLINE`, kept in step with the server's
`_shared/news.ts`); a muted source matched after normalizing, so
"Reuters" also hides "Reuters Canada"; a publisher's sign-off trimmed
from the title when it repeats the source; a row with no symbol
recovering one from a ticker in parentheses or the company's name
(never a bare word); same-day stories clustered on shared words
(Jaccard 0.35, two words at least, against the cluster's first story),
the free copy winning over a hard-paywalled one and a symbol the holder
owns over one they don't; and within a day, stories about what the
holder owns first, template price churn last, then by kind (event,
news, analysis, price move, filing). A stored `news` kind is read again
from the title; stronger kinds stand. Only an `http` or `https` link is
handed to a screen.

Today shows five at most and never grows: stories filed under what the
holder owns, or the general market's when there are none. A holding's
list shows five, twelve once expanded, its price stories apart and its
own ticker left off. Steadying ([ADR-0013](../adr/0013-invest-steadying.md))
is the core's call too: on a day the holder answered `anxious`, or
while the Charter is in `stress`, Today's `news` is `hidden` and
carries no row; "Show amounts anyway" brings back amounts only. Hard-
paywalled sources hide unless the holder chose to see them, a setting
in the store's meta that never syncs.

Muting and unmuting write `invest_news_source_mutes` directly under
owner RLS, as the web does (an insert that ignores a duplicate, a
delete by source), and land on the device once the server answers;
nothing is queued offline. Tally's news digest is not built: D26 has it
switched off on the web too.

## Tally

`tally.rs` is phase 4 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync reads Tally
whole through `Remote::fetch_tally` and replaces the device's copy
(migration 18): the 50 most recent conversations, up to 600 of their
messages and up to 100 pending proposals. Sign-out wipes it.

Safety comes first. Every message goes through `crisis_signal` (the
core's crisis data, `safety.rs`) before it leaves the
device: a crisis turn is never sent, no model sees it, and the app
shows fixed words with the 9-8-8 and 911 route. The Invest repo's
`invest-ai` runs the same matcher over the same export
(`_shared/crisis.ts`, synced from `export/crisis.json`) and answers a
crisis turn that reaches it with the same words, filed with
`meta.crisis`, which the app shows with the same card.

Any other turn goes to `invest-ai` `chat` (a two-minute client, the
server allows a turn 100 s) and lands once the server answers: its
thread is read again in complete ascending `(created_at, id)` keyset
pages — one `PostgREST` response can be capped — so the device shows what
was filed. A failed
turn is never posted again on its own (it may have arrived); the
holder sends it again if the next sync doesn't show it. Proposals
never apply themselves: accepting goes through `invest-bot`
`accept-suggestion`, dismissing patches `agent_suggestions`, and the
book is read again after an accept or an undo. Attachments are sent
from the web app for now; what they propose shows in the inbox here.

### One assistant on the device

`assistant.rs` ([ADR-0018](../adr/0018-one-ai-pattern.md), amended
2026-11-22; ADR-0012 and ADR-0015 for the two products) is one module
for every product's assistant. The person chooses where it thinks, on
this device only (vault meta `assistant_brain`): the product's server, a
model on this device, or their own model.

- **Their own model** is any server that speaks the `OpenAI` chat API.
  `chat_base` takes a well-formed `https` authority anywhere (a cloud
  provider: OpenRouter, `OpenAI`, Gemini's `OpenAI`-compatible address)
  and `http` only at a private address (`private_endpoint`); userinfo,
  an empty host, an invalid port and an unbracketed IPv6 host are
  refused. An address with no path gets `/v1`. Their key (or a home
  server's token) is typed by them, kept in
  vault meta (`own_model_key`), never synced or returned (`has_key`
  only), and sent only in `Authorization` to that address. A new address
  forgets it. The core calls the model itself (`call_own`), streamed off
  the browser, with a three-minute client.
- **A model on this device** is the app's: the engines are
  `dutiva_device_ai`'s platform code (ADR-0005), never a server. The core
  builds the turn (`assistant_turn`) and files the reply
  (`assistant_answer`); `tally_send` and `mira_send` refuse with
  `device_brain` so a turn never goes elsewhere by mistake (a crisis
  turn needs no model, so Mira's is still answered).
- **Safety first.** `turn_signal` checks the words and the thread's
  recent turns (`crisis_window`; the person's words and any fixed reply
  already given): a crisis turn reaches no model. The product's
  `Persona` decides what it gets: Mira's fixed reply, filed with the
  words and shown with the 9-8-8 card; Tally has none, so nothing is kept
  and the app shows the card.
- **Kept here only.** These conversations live in `assistant_threads`
  and `assistant_messages` (migration 22, which moved Mira's migration-13
  and Tally's migration-20 tables in and renamed the stored choices;
  Wellness's `local` became `own`, or `device` where it was the phone's
  old model server). New ids start `local-`. Tally lists them with the
  server's (`on_device`); for Mira they are all her threads while she
  thinks here. They are never sent; reactions and undo are the server's
  and don't apply. Sign-out and erase wipe them; the export carries them
  (`on_this_device`: Tally's `tally_conversations`, Wellness's
  `assistant_threads` and `assistant_messages`). Back on the server, a
  device conversation reads but doesn't send (`thread_on_device`).
- **What each sees** is its `Persona`'s: Tally's rules
  (`TALLY_LOCAL_PROMPT_EN`/`_FR`: not advice, no live data, say when
  unsure), the portfolio's holdings with their shares and targets (no
  amounts), the Charter's read and the rules that need a look; Mira's
  rules (`LOCAL_PROMPT_EN`/`_FR`). Both see only the memories the person
  lets the assistant read.
- **Proposals.** Tally's prompt lets her end a reply with up to two
  lines: `REMEMBER:` a fact about the holder, or `WATCH:` a symbol
  (`RETENIR:`/`SUIVRE:` in French). `lift_proposals` takes them out of
  the reply, checks each (a sentence of up to 300 characters; a symbol
  the watchlist would take) and keeps them with the message (`open`,
  `kept`, `dismissed`). Nothing applies until the person says so; a
  trade is never proposed. Mira's grammar has none yet.

## Trades

`trades.rs` is phase 3 of the native Invest plan
([plan](../plans/invest-native.md)). Each Invest sync, after the
check-ups, reads the trades whole through `Remote::fetch_trades` and
replaces the device's copy in one transaction (migration 17): up to
500 orders and 2,000 fills, newest first, plus every watchlist,
recurring-contribution and saved-scenario row. The latter three are read
in complete ascending `(created_at, id)` keyset pages because one
`PostgREST` response can be capped; only an empty page ends the read, and
malformed or duplicated rows fail closed. Numbers are read as text; one that
doesn't parse keeps the last copy. A scenario shock percentage is written as
decimal text so binary floating point cannot reshape the member's input;
legacy JSON numbers are still accepted when reading older rows. Sign-out
wipes it.

Only the holder makes a trade, at their broker; every settlement is
the server's. Recording one (`execute-order`), a past one
(`import-fill`), a dividend and a split go to `invest-bot`, which moves
the positions and the cash, and the core then syncs to read the book
again. The Charter's out-of-plan gate (D34, A8.2 to A8.4) is the
server's too: a 409 `charter_*` answer comes back as a
`TradeOutcome` with the ways the trade is outside the plan, the rules
it goes past, the holder's own words and the fewest words a reason
takes (`reason_words` counts them as the server does). A reason starts
the cooling-off; recording after it ends logs the override there.

What the core works out is what the web's Trades page works out:
the group (`waiting`, `approved`, `done`, `closed`), a draft older
than seven days ending soon (`draftExpired`), where an order came from
(an alert, `import`, `rebalance → N%`, the holder's note), the quote's
currency from the feed (never guessed) and the average price of its
fills. "What if prices moved?" is the web's `replayStress` through the
portfolio's marking (`portfolio::Shocks`): a price shock moves every
matching holding, a base-currency shock divides the foreign ones and
foreign cash, a shock can wipe a value out but never flip its sign.
The deeper stress (alerts, check-ups and goals at those prices) is not
ported.

Drafts, approvals and cancels still go straight to the server because
they move a verdict-bearing order. The watchlist, recurring contributions
and scenarios use the generic row replication layer: the write lands in
the encrypted store and `row_outbox` in one transaction with a
client-generated id, and a sync pushes it before reading the trades
again. Conflicts are row-level last-writer-wins; the server wins ties.
Their verdict-bearing neighbors (orders, fills, settlements) stay
server-owned.

## HR

Dutiva HR's workspace ([ADR-0020](../adr/0020-hr-native-workspace.md)).
HR's records are an organization's, shared by its members under the HR
project's row-level security, so the core keeps the active
organization's records the member may read, not one person's.

| Method | Does | Fails with |
|---|---|---|
| `hr_door()` | Online, after sign-in: claims any invitation waiting for the email (`claim_org_invitations`), then reads the member's active, unexpired memberships with their organization's name. `NeedsOrganization` when there are none. An organization no longer among them (closed, or the member removed) leaves the device with its records and organization-scoped assistant proposals. | `SignedOut`, `Offline`, `Server`, `InvalidHr("not_hr")` |
| `hr_close_organization(confirm_name)` | Online, the active organization's owner only: asks to delete it, `confirm_name` its name as typed (case and surrounding spaces aside). It closes to every member at once and is purged in 30 days unless kept; the door as it now stands. | `InvalidHr` (`no_organization`, `not_allowed`, `wrong_name`, `already_requested`, `billing_active`, `legal_hold`); `Offline`, `SignedOut` |
| `hr_closing_organizations()` | Online: the organizations the signed-in person owns and asked to delete (`my_organization_deletions`), soonest purge first. | `Offline`, `SignedOut` |
| `hr_keep_organization(id)` | Online, before the purge: keeps it (it opens again to its members and becomes the active one); the door as it now stands. | `InvalidHr` (`not_allowed`, `not_requested`, `too_late`); `Offline`, `SignedOut` |
| `hr_leave_organization()` | Online: the member leaves the active organization (their own membership goes; its copy leaves the device); the door as it now stands. | `InvalidHr` (`no_organization`, `not_a_member`, `last_owner`); `Offline`, `SignedOut` |
| `hr_delete_account()` | Online: deletes the member's own HR/Careers account through `delete-personal-account`, then wipes this device. Organization-owned records stay with their organizations. | `InvalidHr` (`last_owner`, `not_hr`); `Offline`, `SignedOut`, `Rejected` |
| `hr_deadlines()` | Offline: the open cases' and tasks' due days (`kind`, `id`, `title`, `date`), soonest first. | — |
| `hr_create_organization(name, legal_name)` | Self-serve: `create_organization`, which returns the member's existing organization rather than a second one; the new one becomes active. | `InvalidHr("blank_name")`, `Rejected("waitlist")`, `Rejected("capacity_reached")` |
| `hr_memberships()` / `hr_active_membership()` | The organizations as last read; the active one is the one chosen, else the first. Offline. | `Store` |
| `set_hr_active_organization(id)` | Works in another of the member's organizations. | `InvalidHr("not_a_member")` |
| `hr_use_server_row(kind, id)` / `hr_keep_local_row(kind, id)` | Resolves one conflicted mutable record explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. | `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`) |
| `hr_people()` / `hr_save_person(person)` | The team by name; a new person (empty id) or a change, queued. Empty when the member's scope leaves People out. | `InvalidHr` (`blank_name`, `bad_email`, `bad_date`, `ends_before_start`, `bad_jurisdiction`, `bad_status`, `bad_employment_type`, `bad_manager`, `not_allowed`) |
| `hr_manager_choices(person_id)` | Who may manage a person (empty id for someone new), by name: anyone else still employed, never someone who reports to them directly or through others; the current manager stays listed once gone. A save with any other manager is `bad_manager`. | A store failure |
| `hr_cases()` / `hr_save_case(case)` | Open cases first by due date, resolved ones at the end; a new case or a change, queued. | `InvalidHr` (`blank_title`, `bad_case_type`, `bad_status`, `bad_person`, `not_allowed`) |
| `hr_case_notes(case_id)` / `hr_add_case_note(case_id, body)` | A case's notes, oldest first; a new note, queued, its author the signed-in member. | `InvalidHr` (`blank_note`, `no_case`, `not_allowed`) |

| `hr_tasks()` / `hr_save_task(task)` | Unfinished tasks first by due date, then the rest; a new task or a change, queued. Completing stamps `completed_at` once; reopening clears it. A task's `metadata` (what made it) survives an edit. Any workspace member who may open Compliance writes tasks (not a viewer or consultant). | `InvalidHr` (`blank_title`, `bad_category`, `bad_priority`, `bad_status`, `bad_date`, `too_long`, `not_allowed`) |
| `hr_policies()` / `hr_save_policy(policy)` | By name; owners and admins write. | `InvalidHr` (`blank_name`, `bad_status`, `bad_date`, `not_allowed`) |
| `hr_findings()` / `hr_save_finding(finding)` | Open first, most severe first; resolving or dismissing stamps `resolved_at`. Any workspace member writes (not a viewer or consultant). | `InvalidHr` (`blank_title`, `bad_severity`, `bad_status`, `too_long`, `not_allowed`) |
| `hr_obligations()` / `hr_save_obligation(o)` | By due date; owners and admins write. | `InvalidHr` (`blank_title`, `bad_status`, `bad_date`, `too_long`, `not_allowed`) |
| `hr_compliance_score()` | HR's score from the device's copy (`hr_score`). The server's monthly snapshot still blends the other modules until Ops and Sentinel take theirs, so the two can differ. | `Store` |
| `hr_score_history()` | The score by month as the server recorded it, newest first. | `Store` |
| `hr_notifications()` / `hr_mark_notifications_read(id)` | The member's own notifications, newest first; marking one (or all, with none) read is online, and the device's copy follows without queuing anything. | `Offline`, `SignedOut`, `Rejected`, `InvalidHr("not_found")` |

| `hr_advisor_brain()` / `set_hr_advisor_brain(b)` | Where Ellis thinks on this device; `own` needs a model kept. | `Rejected` (`unknown_brain`, `no_own_model`) |
| `hr_advisor_own_model()` / `set_hr_advisor_own_model(url, model, key)` / `clear_hr_advisor_own_model()` / `hr_advisor_own_probe(url, key)` | The member's own model: kept in the vault's meta, the key never shown, forgotten with a new address; the probe lists the models an address serves. | `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline` |
| `hr_advisor_threads()` / `hr_advisor_messages(id, lang)` | The member's conversations in the active organization, the server's and this device's, newest first, each by the name given it here or its first question; one conversation's messages, each reply with what it showed when it came (jurisdiction, legal basis, notes, professional review) and whether it stopped before it was finished (`cut_short`: the model's `finish_reason` of `length`, a reply past its limit, or one ending mid-sentence); a server reply synced from elsewhere reads the conversation's last response in `lang`. | `Rejected("thread_not_found")`, `InvalidLanguage` |
| `rename_hr_advisor_thread(id, title)` | Names a conversation on this device (80 characters at most); an empty title gives back the one from its first question. | `Rejected("thread_not_found", "title_too_long")` |
| `hr_advisor_send(thread, text, lang)` | The crisis rule, then `advisor-chat` (`dutiva`) or the own model (`own`); `use_device` when the app must run the model. The server's response mode, jurisdiction, legal basis, notes and proposed actions come back in the member's language. | `Rejected` (`empty_message`, `message_too_long`, `thread_not_found`, `use_device`, `rate_limited`, the server's codes such as `ai_usage_limit`), `Offline`, `SignedOut` |
| `hr_run_action(tool, params, lang, today)` | Runs a proposed action the member confirmed, checked again whole; what it touched, or what a read found (the first five and the count). `today` is the member's day, stamped on a message marked sent. | `InvalidHr` (`unknown_tool`, `bad_param`, `not_allowed`, `not_found`, `bad_status`, `already_sent`, `bad_email`, and the writes' own); `Offline` (sending a document) |
| `hr_advisor_attach(name, bytes)` | Reads a file into an attachment for the next message: what it is, its size, whether its text was cut. | `InvalidHr` (`too_many_files`, `unsupported_file`, `file_too_large`, `empty_file`, `unreadable_file`, `too_much_text`, `not_allowed`) |
| `hr_advisor_attachments()` / `hr_advisor_detach(id)` / `hr_advisor_clear_attachments()` | What is attached, removing one, removing all (leaving the conversation). The next send takes them: files alone are a message. | None |
| `hr_is_staff()` | Whether the signed-in person is Dutiva staff (`is_admin_user`), who manage where Ellis runs. | `Offline`, `SignedOut` |
| `hr_model_providers()` / `hr_model_routes()` | The providers by name, the routes by key. Staff only. | `InvalidHr` (`not_allowed`); `Offline` |
| `hr_register_model_provider(name, base_url, secret, accepts)` / `hr_assign_model_route(route, provider, model, accepts)` / `hr_set_model_provider_active(id, active)` | Registers a provider (its id), points a route at a provider and model, turns a provider on or off. Staff only, asked of the server first. | `InvalidHr` (`blank_name`, `too_long`, `bad_address`, `bad_secret_name`, `bad_modality`, `blank_model`, `not_found`, `not_allowed`); `Offline` |
| `hr_advisor_local_turn(thread, text, lang)` / `hr_advisor_local_answer(thread, text, reply)` | A device model's turn (the rules, up to 16 earlier turns, the words; `crisis` with the fixed reply and no lines) and its reply filed on this device. | `Rejected("thread_not_found")`, `Server("local_empty")` |
| `forget_hr_advisor_thread(id)` | Deletes a conversation: one kept on this device, here; a server one on the server first (online, the member's own row), then here; its name goes too. | `Rejected("thread_not_found")`, `Offline`, `SignedOut`, `Rejected(code)` the server's refusal |

| `hr_documents(lang)` / `hr_document(id, lang)` | The organization's documents (archived ones last); one with its current version drawn from its frozen content, its audit trail and its signers. | `InvalidHr("not_found")` |
| `hr_create_document(new)` | A document from a template: the record, version 1 (blocks and values frozen), the audit entry; queued. | `InvalidHr` (`no_template`, `missing_answers`, `bad_jurisdiction`, `bad_language`, `bad_person`, `not_allowed`) |
| `hr_approve_document(id)` / `hr_archive_document(id)` | Approves a draft; archives a document not out for signature. Queued, each with its audit entry. | `InvalidHr` (`bad_status`, `not_found`, `not_allowed`) |
| `hr_send_for_signature(id, signers, lang)` / `hr_void_signature(id)` | Online. An approved document on the server goes to its signers in order; voiding takes it back. | `InvalidHr` (`pending_sync`, `bad_status`, `no_signers`, `bad_email`), `Rejected` (`invite_failed`…), `Offline` |

| `hr_flow_start(slug, lang)` / `hr_flow_run(id, lang)` / `hr_flow_runs(lang)` | A workflow run on this device: where it stands (the step drawn, progress, the path so far, an ending's figures or score); the runs, newest first. | `InvalidHr` (`no_flow`, `not_found`) |
| `hr_flow_answer(id, answer, lang)` / `hr_flow_back(id, lang)` / `forget_hr_flow_run(id)` | Answers the step (a choice's id, a number as typed, nothing past a task); goes back; forgets. An answer that leads nowhere leaves the run where it is. | `InvalidHr("bad_answer")` |
| `hr_law_updates(lang)` | The watched laws' changes, newest first, with Dutiva's analysis in the member's language and whether a person has reviewed it; sync reads the filtered feed completely in ascending id keyset pages before the replacement cache is written. | `Store` |

| `hr_records(kind, person_id)` / `hr_save_record(kind, id, person_id, values)` | A schema-driven kind's records (one person's, when given), newest first by its date; a new record or a change, checked against the kind's schema and queued. | `InvalidHr` (`no_kind`, `missing_answers`, `too_long`, `bad_date`, `bad_number`, `bad_status`, `bad_email`, `bad_person`, `not_allowed`) |

| `hr_organization()` / `hr_save_organization(o)` | The organization's settings as last synced; a change queued (name, legal name, website, industry, jurisdictions, language, modules, review and reminder days). | `InvalidHr` (`blank_name`, `bad_jurisdiction`, `bad_language`, `bad_module`, `bad_number`, `not_allowed`) |
| `hr_team()` / `hr_invitations()` / `hr_invite(email, role, modules, until)` / `hr_revoke_invitation(id)` | Online. The team and who is invited; open invitations are read in complete ascending id keyset pages and then shown newest-first; an invitation (whether its email went comes back); withdrawing one. | `InvalidHr` (`bad_email`, `bad_role`, `bad_module`, `not_allowed`), `Offline`, `Rejected` |
| `hr_set_member_role(id, role)` / `hr_set_member_scope(id, modules, until)` / `hr_remove_member(id)` | Online changes to a membership. | `InvalidHr` (`not_yourself`, `not_allowed`, `bad_role`, `not_found`), `Offline`, `Rejected` |
| `hr_billing_checkout(plan, period)` / `hr_billing_portal()` | Online: Stripe's addresses, to open in the browser. The plan changes when Stripe tells the server. | `InvalidHr` (`bad_plan`, `not_allowed`), `Offline`, `Server("billing_no_url")` |

| `hr_export()` | Everything the member may read in the organization, as JSON. Offline. | `InvalidHr("no_organization")` |
| `hr_support_request(category, subject, description, lang)` | Online: a request to Dutiva; its reference. | `InvalidHr` (`bad_category`, `blank_title`, `blank_note`), `Offline`, `Rejected` |
| `hr_memory_facts(scope, entity, lang)` / `hr_confirm_memory(id)` / `hr_correct_memory(id, words)` / `hr_forget_memory(id)` | Ellis's facts; confirming one it inferred, correcting its words, forgetting it; queued, each with its audit line. | `InvalidHr` (`legal_hold`, `not_found`, `not_allowed`, `blank_note`) |
| `hr_analytics(today)` | Every analytics figure as of the member's local day (`YYYY-MM-DD`). Offline; a figure whose module the member may not open is empty. | `InvalidHr` (`no_organization`, `not_allowed`, `bad_date`) |
| `hr_applications()` / `hr_set_application_status(id, status)` | The applications to the organization's postings, newest first (offline; empty without Hiring); moving one to a status the employer may set, queued and admitted by server revision comparison at the next sync. `application_status_choices(status)` (free) lists the choices: none for a withdrawn one. | `InvalidHr` (`not_allowed`, `not_found`, `bad_status`, `application_withdrawn`) |
| `hr_candidate_assessment(candidate)` | A candidate's screening, work sample, latest interview and scores, each `None` until the server has it. Offline; empty for anyone but owners and admins. | A store failure |
| `hr_export_document_pdf(id, lang)` | A signed document as a watermarked PDF, its copy stored and listed, the document marked exported. Online; owners and admins. | `InvalidHr` (`not_signed`, `export_limit`, `not_allowed`, `not_found`); `Offline`, `Rejected` |
| `hr_export_document(id, lang, format)` | Any document's current version, signed or not, as a watermarked `pdf` or `docx` (the web's document studio), past the device's guard and the server's claim; not stored. Anyone who may read documents. | `InvalidHr` (`not_found`, `bad_param`, `export_limit`, `not_allowed`); `Offline` only for the claim |
| `hr_document_exports(id)` / `hr_stored_export_link(export, lang)` | A document's stored copies, newest first (offline); a signed link to one, good for an hour (online, after the guard and the claim). | `InvalidHr` (`not_found`, `export_limit`); `Offline` |
| `hr_completion_record(id, lang)` | A signed document's completion record as text, after the guard and the claim. | `InvalidHr` (`not_signed`, `export_limit`) |
| `hr_signing_package(token)` | What a signing link opens: the document drawn, the signer's part, whether they may sign now and whose turn it is otherwise. No session. | `InvalidHr` (`bad_link`, `sign_limit`); `Offline` |
| `hr_signing_viewed(token)` | Notes on the trail that the signer opened it; best effort. | As above |
| `hr_sign_by_token(token, signed_name, png)` / `hr_decline_by_token(token)` | Signs (whether the document is now signed by everyone) or declines. | `InvalidHr` (`blank_name`, `too_long`, `no_signature`, `already_done`, `bad_link`, `sign_limit`); `Offline` |

A change is saved over the row as last read, so a column the app does
not edit survives the round trip. Every record view carries its sync state: `pending` until the server
accepts the change, or the server's refusal code. A refused change stays
on the device with its code; the next edit clears the code and queues it
again. A pull replaces the organization's rows of each kind with the
server's, except those still held on the device. Writes need owner or
admin (`is_org_admin`); the server's RLS decides every write regardless.
Sign-out wipes the memberships and records with everything else.

## Press

Dutiva Press's desk ([ADR-0022](../adr/0022-press-native.md)),
`press_workspace`. Every member of an organization reads and writes its
book; the server's row security decides (`backends/press`, `0002_press`).
Internally, Press's crate-private implementation context borrows the shared
core but exposes only the shared store, session/model and organization
assistant-ceiling services and Press's remote; it never dereferences to the
whole core. A sync pushes the queued rows, then pulls each uncapped kind
past PostgREST's answer ceiling in keyset pages ordered by id; only an
empty page ends the read, and malformed or duplicated key evidence fails
closed rather than caching a partial desk.

| Call | What it does | Fails with |
| ---- | ------------ | ---------- |
| `press_door()` / `press_create_organization(name)` / `press_leave_organization()` | Online: claims waiting invitations and reads the memberships; creates the member's organization (they own it); leaves the active one. A membership gone takes its desk and organization-scoped assistant proposals off the device. | `InvalidPress` (`blank_name`, `too_long`, `last_owner`, `not_a_member`, `no_organization`); `Offline`, `SignedOut` |
| `press_memberships()` / `press_active_membership()` / `set_press_active_organization(id)` | Offline: the organizations as last read (a closing one still listed with its purge day), the one worked in, and choosing another. | `InvalidPress` (`not_a_member`, `not_press`) |
| `press_close_organization(confirm_name)` / `press_cancel_organization_close(id)` | Online. The active organization's owner closes it by typing its exact name; it opens to no member and leaves the public newsroom at once, writes and sync stop (`organization_closing`), local records stay readable for export, writes already queued are held for recovery, and the sweep purges it after 30 days. Before then an owner can keep it, whether or not it is active; cancellation lets the held writes sync. | `InvalidPress` (`wrong_name`, `already_closing`, `not_closing`, `too_late`, `not_allowed`, `no_organization`, `not_a_member`); `Offline`, `SignedOut` |
| `press_team()` / `press_invitations()` / `press_invite(email, role)` / `press_withdraw_invitation(id)` / `press_set_role(user, role)` / `press_remove_member(user)` | Online: the team's directory and waiting invitations, read in complete ascending id keyset pages and then shown oldest-first; owners and admins invite by email, withdraw, change roles or remove someone. The server's last-owner rule stands. | `InvalidPress` (`bad_email`, `bad_role`, `already_member`, `not_found`, `not_allowed`, `last_owner`, `no_organization`); `Offline`, `SignedOut` |
| `press_organization_website()` / `press_set_organization_website(url)` / `press_export()` / `press_delete_account()` | The organization's own website as last read, setting it (owners and admins), everything the member may read in the active organization as the device holds it (offline JSON; hidden sync/conflict metadata excluded), and erasing the member's own Press account online before this device forgets it. | `InvalidPress` (`bad_url`, `not_allowed`, `last_owner`, `no_organization`); `Offline`, `SignedOut` |
| `press_agent_ceiling()` / `press_set_agent_ceiling(caps)` | The active organization's assistant ceiling, as last synced, and replacing it (an admin's, online): only kinds lowered below their own ceilings are kept. What a kind turned off still waits on is withdrawn. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidPress` (`no_organization`, `not_allowed`) |
| `press_campaigns()` / `press_save_campaign(c)` | Newest first; saved offline and queued. A campaign moves `draft → active ⇄ paused → done`; a new one is `draft` or `active`; its budget is exact. | `InvalidPress` (`blank_name`, `bad_channel`, `bad_status`, `bad_amount`, `bad_date`, `ends_before_start`, `not_found`) |
| `press_content()` / `press_save_content(c)` | EN and FR side by side; `scheduled` needs a time, `published` the address a human gives (stamped then). | `InvalidPress` (`blank_title`, `bad_kind`, `bad_status`, `no_time`, `no_address`, `bad_url`) |
| `press_releases()` / `press_save_release(r)` / `press_publish_release(id)` / `press_unpublish_release(id)` | A release is `draft` or `scheduled` when saved; its address comes from the headline and is the organization's only one. The newsroom is its own act and needs both languages; taking it back makes it a draft. | `InvalidPress` (`blank_title`, `bad_status`, `no_time`, `bad_slug`, `slug_taken`, `published`, `not_published`, `not_bilingual`) |
| `press_outlets()` / `press_save_outlet(o)` / `press_contacts()` / `press_save_contact(c)` | The book, by name. | `InvalidPress` (`blank_name`, `bad_kind`, `bad_market`, `bad_language`, `bad_url`, `bad_email`) |
| `press_pitches()` / `press_save_pitch(p)` / `press_pitch_mailto(id, lang)` / `press_mark_pitch_sent(id, at)` / `press_pitch_outcome(id, outcome, note)` | A pitch's words and links; the `mailto:` that hands it to the member's own mail; `sent` when a human says so; an outcome only after. | `InvalidPress` (`blank_subject`, `no_contact`, `no_email`, `already_sent`, `not_sent`, `bad_status`) |
| `press_mentions()` / `press_save_mention(m)` | Coverage, newest first; its address unwrapped and kept once per organization; the human's tone is the mark. | `InvalidPress` (`blank_title`, `bad_url`, `duplicate`, `bad_sentiment`) |
| `press_calendar(from, to, lang)` / `press_desk_counts(today)` | The editorial calendar (campaign spans, scheduled content, release dates, pitch follow-ups) and the Desk's counts (prompts cited among them), from stored rows. | `InvalidPress` (`bad_date`) |
| `press_lists()` / `press_save_list(l)` / `press_list_members(list)` / `press_add_to_list(list, contact)` | Media lists by name; a contact is on a list once. | `InvalidPress` (`blank_name`, `duplicate`, `not_found`) |
| `press_keywords()` / `press_save_keyword(k)` / `press_check_keyword(id, position)` | Tracked keywords, once per desk whatever the case; a human's check moves the rank (1 to 100, or none) and the old one becomes the previous. | `InvalidPress` (`blank_keyword`, `duplicate`, `bad_url`, `bad_position`) |
| `press_geo_prompts()` / `press_save_geo_prompt(p)` / `press_check_geo_prompt(id, result, note)` | Prompts tracked in AI answers; a spot-check writes the result and note as `manual`. The sweep's own checks come from the server. | `InvalidPress` (`blank_prompt`, `duplicate`, `bad_engine`, `bad_result`) |
| `press_feeds()` / `press_save_feed(f)` | Feeds the sweep reads: public http(s) only, never a local, private or bare-IP host; once per desk. | `InvalidPress` (`bad_url`, `duplicate`) |
| `press_briefs()` / `press_save_brief(b)` | Interview prep, crisis language, coverage summaries, EN and FR. | `InvalidPress` (`blank_title`, `bad_kind`) |
| `press_assets()` / `press_save_asset(a)` / `press_upload_asset_file(id, bytes)` / `press_set_asset_visible(id, visible)` | The press kit. A file is uploaded online after the row has synced: the core checks its bytes (PNG, JPEG or WebP for a logo or photo, PDF for a fact sheet, 5 MB at most), the server stores it privately and links it to the row. Showing an asset in the newsroom is its own act: its text in both languages, a logo or photo its file; while shown it is not edited, re-uploaded or deleted. | `InvalidPress` (`blank_title`, `bad_kind`, `published`, `not_bilingual`, `no_file`, `empty_file`, `file_too_large`, `unsupported_file`, `pending_sync`, `organization_closing`); `Rejected` (the server's codes); `Offline` |
| `press_delete_record(kind, id)` | Deletes any desk record (offline, queued); a list takes its members. A release in the newsroom or a shown asset comes out first; a sent pitch is kept. | `InvalidPress` (`published`, `sent_kept`, `not_found`) |
| `press_use_server_row(kind, id)` / `press_keep_local_row(kind, id)` | Resolves one conflicted mutable desk row explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. A conflicted deletion is reapplied as a deletion. | `InvalidPress` (`bad_kind`, `not_conflicted`, `no_organization`) |
| `press_suggestions()` / `press_desk_runs()` | The review queue's pending proposals read completely in backward composite created-at/id keyset pages and the sweep's latest runs, as the last sync read them; never written here. | A store failure |
| `press_paige_brain()` / `set_press_paige_brain(b)` / `press_paige_own_model()` / `set_press_paige_own_model(url, model, key)` / `clear_press_paige_own_model()` / `press_paige_own_probe(url, key)` | Where Paige thinks on this device, and the member's own model (a private address, or a cloud provider with their own key). | `Rejected` (`unknown_brain`, `no_own_model`, `needs_key`); `chat_base`'s refusals |
| `press_paige_threads()` / `press_paige_messages(id)` / `press_paige_send(thread, text, lang, files)` / `press_paige_undo(thread, message)` | Conversations read offline; `dutiva` conversations come back from the server with sync, so a wipe or another device does not orphan them. No thread id starts a new server conversation; the legacy default stays `default`. A message goes where she thinks after the crisis rule (`crisis` comes back with the fixed reply, nothing sent); on `dutiva` her action and sources come back, and the action can be undone while the server allows. Attachment bytes are used for their turn, never kept. | `Rejected` (`empty_message`, `message_too_long`, `use_device`, `thread_not_found`, the server's codes such as `ai_usage_limit`, `no_route`, `not_undoable`); `Offline` |
| `press_paige_local_turn(thread, text, lang, files)` / `press_paige_local_answer(thread, text, reply, file_names)` / `forget_press_paige_thread(id)` | A turn for this device's model (her rules, the conversation, the words and any text files; never a desk record, never an image), its reply filed in a conversation kept here (`local-…`), and forgetting a conversation: a local one leaves the vault; a `dutiva` one is deleted or cleared on the server first, then leaves the vault. | `Rejected` (`thread_not_found`, `image_dutiva_only`, `attach_too_many`, `attach_too_large`, `attach_unsupported`); `Server("local_empty")`; `Offline` for a server conversation |
| `press_fetch_meta(url)` / `press_draft_content(kind, channel, title, notes)` / `press_write_release(angle, facts)` / `press_suggest_tone(title, source, mention)` / `press_month_summary(month, today, lang)` | Paige's prefills, online, writing nothing: a link's headline, source and date; a content draft; a release draft (dateline first, the organization's own boilerplate after); the machine's tone, shown apart from the person's mark; the month's opening paragraph, sent the core's numbers. | `InvalidPress` (`bad_url`, `bad_kind`, `blank_title`, `bad_language`, `bad_date`); `Rejected` (the server's codes); `Offline` |
| `press_propose_pitch(contact, angle, lang)` / `press_propose_media_list(story, list, name, lang)` / `press_propose_brief(kind, subject, contact)` / `press_propose_prompts(lang)` | Asks Paige for something consequential; it waits in the review queue for a person. | `InvalidPress` (`not_found`, `bad_kind`, `blank_title`, `bad_language`); `Rejected`; `Offline` |
| `press_resolve_suggestion(id, accept)` / `press_run_sweep(what)` | Online, through `press-ai` and `press-desk`: accept or dismiss a proposal (a release for the newsroom comes back by id, unchanged), or run `sync-feeds` / `check-prompts` now. | `Rejected` (the server's codes, `too_soon`); `InvalidPress` (`bad_kind`, `not_found`); `Offline` |
| `press_newsroom_url(lang, release)` / `press_newsroom_email()` / `press_set_newsroom_email(email)` | The public newsroom's address for the active organization in a language (`press.dutiva.ca/newsroom/<org>`, `/fr/salle-de-presse/<org>`), or a release's there once it is published; the press contact the newsroom shows, as the door last read it, and setting it (owners and admins, online). | `InvalidPress` (`bad_language`, `bad_email`, `not_allowed`, `not_found`) |
| `press_report(month, today)` | The month's report (`YYYY-MM`) over stored rows, in the reader's own days: coverage and its tone, the top three outlets, content published, campaigns by status, keywords up, down or flat, AI-answer checks by result and by who checked. | `InvalidPress` (`bad_date`) |

## Ops

Dutiva Ops ([ADR-0023](../adr/0023-ops-native.md)), `ops_workspace`.
The backend source is `backends/ops`; its migrations, RPCs and refusals
are the contract. Without the project's build settings, Ops is tested
over an in-memory fake, as Press is. Internally, Ops's crate-private
implementation context borrows the shared core but exposes only the shared
store, account/session/model and organization assistant-ceiling services
and Ops's remote; it never dereferences to the whole core.

**Reach** mirrors the server's helpers. Every role reads every module but
a consultant, who reads and drafts (inserts, updates) only in the modules
granted and never deletes. Relationships, work and records write at
`member` and delete at `manager`; finance and governance write at
`professional` and delete at `admin`; a viewer writes nothing. An entity
and a party are reached through finance or governance. Past
`access_expires_at` (any role but owner) the member reaches nothing: the
door still lists the membership, flagged, the sync physically erases the
organization's server-scoped copies (including writes still queued from
before expiry) and organization-scoped assistant proposals, and the member
may leave. A closing organization (`closing`, its `purge_after`)
reaches no member at all, the same way, until an owner keeps it. The audit trail is owners' and admins'. A list
returns nothing outside the member's reach (absent, not greyed); a save
or delete outside it is refused `not_allowed` before it is queued.
`OpsMembership` carries `modules_read`, `modules_written`,
`modules_deleted` and `manages`, so the app never reimplements them; and
`ops_record_kinds()` gives each kind of record its table, its modules,
whether a document links to it or an approval names it, and this
member's `reach` (`read`, `write`, `delete`), so the app keeps no list of
its own.

**The outbox** is Ops's per-row revision outbox (`ops_records`,
migration 25) with `on_server`: a row the server holds is updated, a
new one inserted, and a deletion is a first-class queued mutation. Every
mutable collaborative row (and the member's own notifications) is admitted
through `ops_row_sync_write`: the server owns `sync_revision`, compares the
base revision the device read, writes the row and its durable exact-facts
operation receipt in one transaction, and tombstones a deleted key. A stale
write is `sync_conflict`; a reused operation id with different facts is
`key_conflict`. The hidden operation UUID is minted once per deliberate
local mutation and stripped before the row body is sent. Immutable document
versions keep their narrower exact-row duplicate reconciliation. Parents go
before children. Columns the server sets are never sent (`created_by`,
`created_at`, `updated_at`; a commitment's `called`; an approval's
requester, decider and time; a plan's activation time; an activity,
draft, document version or decision journal entry's member attribution;
a comms log's writer; a task's source and recurrence lineage). References
to rows the same sync may only just send (a document's status, a plan's
activation, an entity's parent, a merged contact, a holding's deal) go in
a second compare-write pass. That mutation stays queued with the first
phase's server revision until the deferred phase lands, so a crash or lost
response retries both phases exactly. A held row's update keeps its nulls,
so a field cleared here is cleared there; approvals send only `status` and
`note`, notifications only `read_at`. A plan step's place is never patched:
a new step is inserted past every other, then each plan whose steps changed
is put in the device's order one step at a time through
`ops_move_plan_step`, so two never share a position. A refusal stays on its
row with its code in the core's words (`refusal_code`: a trigger's `P0001`
message where the core names the rule otherwise, `currency_in_use` as
`currency_fixed`, `back_to_draft` as `bad_status`; `23505` as `duplicate`,
`23503` as `not_found`, a CHECK as `bad_value`, row security as
`not_allowed`); an online act's refusal is the same `InvalidOps`. An export
taken here is sent to the trail on the next sync (`ops_record_export`, one
row each). A `numeric` is read as text (`value_text:value::text`), so no
float ever holds an amount; money is parsed and written through `ops_money`
(two places, 18 digits before them, the sign each column allows) beside
`ops_currency` (ISO 4217).

| Call | What it does | Fails with |
| ---- | ------------ | ---------- |
| `ops_door()` / `ops_create_organization(name)` / `ops_leave_organization()` | Online: claims waiting invitations, reads the memberships (the member's id, the organization's profile, role, modules, window, `expired`) and each team (`ops_team`); creates the member's organization (they own it); leaves the active one (an expired member may). A membership gone takes its records and organization-scoped assistant proposals off the device. | `InvalidOps` (`blank_name`, `too_long`, `not_signed_in`, `last_owner`, `not_a_member`, `no_organization`); `Offline`, `SignedOut` |
| `ops_memberships()` / `ops_active_membership()` / `set_ops_active_organization(id)` / `ops_my_member_id()` | Offline: the organizations as last read (`member_id`, `legal_name`, `country`, `default_locale`, `closing` and `purge_after` with the rest), the one worked in, choosing another, and the member's own id in it (what an assignee or an author names), from the door with no other read. Membership replacement physically enforces the current module scope: unreachable rows leave the device, cached server Helm threads/messages are filtered by their server-written provenance, a narrowed or already partial scope drops assistant evidence not known to belong to a still-reachable module, and the owner/admin audit trail leaves when team-management power does. Server row security hides a transcript row while any of its provenance modules is unreachable; the device filter covers copies already cached before that server evidence arrived. A queued write or delete in a still-readable module is held out of sync while that power is reduced; a held plan-step deletion holds that plan's sibling step writes, ordering and activation with it. | `InvalidOps` (`not_a_member`, `not_ops`) |
| `ops_agent_ceiling()` / `ops_set_agent_ceiling(caps)` | The active organization's assistant ceiling, as last synced, and replacing it (an admin's, online): only kinds lowered below their own ceilings are kept. What a kind turned off still waits on is withdrawn. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidOps` (`no_organization`, `not_allowed`) |
| `ops_update_organization(name, legal_name, country, default_locale)` | Online, owners and admins (`ops_update_org`): the organization's profile, a `None` keeping its field; the door is read again. | `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_country`, `bad_locale`) |
| `ops_team()` / `ops_set_display_name(name)` / `ops_set_role(user, role, modules, expires)` / `ops_remove_member(user)` | The team as last read, each with the address they sign in with and the name they give themselves; online, the member's own name (their `profiles` row, 120 characters); owners and admins set a role, a consultant's modules and the window together, or remove someone (the server keeps the last owner and an owner's rules). | `InvalidOps` (`not_allowed`, `too_long`, `bad_role`, `bad_modules`, `bad_expiry`, `not_found`, `last_owner`) |
| `ops_invite(email, role, modules, expires)` / `ops_invitation_mailto(email, role, lang)` / `ops_invitations()` / `ops_withdraw_invitation(id)` | Online, owners and admins: an invitation through `ops_invite` (any role but owner; its id; nothing sent); offline, the note for the inviter's own mail as a `mailto:`, written here in `lang` (the organization, the role, where to sign in, `OPS_SIGN_IN_URL` = `https://ops.dutiva.ca/app`, and with which address); the open ones, read in complete ascending id keyset pages and then shown newest-first; withdrawing one. | `InvalidOps` (`not_allowed`, `bad_email`, `bad_role`, `bad_modules`, `bad_expiry`, `already_member`, `already_invited`) |
| `ops_companies()` / `ops_save_company(c)` / `ops_contacts()` / `ops_save_contact(c)` / `ops_merge_contact(from, into)` | Companies and contacts by name; a contact's dedupe key made here, a duplicate refused; a merge points one at the other and moves its activities (a merged contact leaves the list, not the record). | `InvalidOps` (`blank_name`, `bad_kind`, `bad_email`, `duplicate`, `bad_merge`, `not_found`) |
| `ops_opportunities()` / `ops_save_opportunity(o)` | Newest first; a company required; open stages move freely, won and lost stay, `closed_at` stamped on closing, a reason only when lost; the value exact with its currency. | `InvalidOps` (`no_company`, `bad_stage`, `terminal_stage`, `bad_reason`, `bad_amount`, `bad_currency`, `bad_member`) |
| `ops_activities()` / `ops_save_activity(a)` / `ops_comms_log()` / `ops_save_comms_log(l)` | What happened and what was said, latest first; links stored here; the member the author when blank. | `InvalidOps` (`bad_kind`, `bad_channel`, `bad_direction`, `bad_date`, `not_found`) |
| `ops_comms_drafts()` / `ops_save_comms_draft(d)` / `ops_comms_mailto(id, lang)` / `ops_record_comms_sent(id, at)` | Drafts `draft ⇄ approved` or dismissed, each with its recipient (`to_address`, one address or blank); the `mailto:` that hands one to the member's own mail, to that recipient; `sent_recorded` only by the member's mark, final. Nothing transmits. | `InvalidOps` (`bad_status`, `terminal_stage`, `bad_email`) |
| `ops_tasks()` / `ops_save_task(t)` / `ops_set_task_status(id, status)` | Open tasks by due date, then the closed; `overdue` derived as of now; done and cancelled final; a source both or neither; recurrence `every` `day`, `week`, `month` or `year`, until a day. A bare day is its noon in UTC. | `InvalidOps` (`blank_title`, `bad_status`, `bad_priority`, `bad_source`, `bad_recurrence`, `bad_date`, `bad_member`) |
| `ops_plans()` / `ops_save_plan(p)` / `ops_activate_plan(id, start)` / `ops_plan_steps(plan)` / `ops_save_plan_step(s)` / `ops_move_plan_step(id, position)` | Plans `draft ⇄ proposed`, `active → completed`, archived final; activating is its own act (each step a task due `offset_days` after the start, sourced to the step); steps in unique places, renumbered here on a move (offline) and sent through `ops_move_plan_step`. | `InvalidOps` (`bad_status`, `no_steps`, `no_plan`, `bad_position`, `bad_offset`, `bad_date`) |
| `ops_workflows()` / `ops_save_workflow(w)` / `ops_workflow_runs()` / `ops_start_workflow(id, subject_type, subject_id)` | Workflows (steps in order, a recurrence, active or not); their runs as the server wrote them (with what one started by hand is about, and who started it), never written here; online, an active workflow fired by hand (`ops_start_workflow`, Work's write), about one linkable record or none: what waits is sent first, the server writes the run and an open task per step, which are read back; the run's id. | `InvalidOps` (`blank_title`, `bad_recurrence`, `not_allowed`, `not_found`, `workflow_paused`, `no_steps`, `bad_subject`) |
| `ops_approvals()` / `ops_request_approval(type, id, note)` / `ops_decide_approval(id, approve, note)` | Pending first; a request on one of the fifteen subject tables (a subject the member reaches must be stored here); a decision once, by a manager or above who didn't ask (the server stamps who and when). | `InvalidOps` (`bad_subject`, `approval_needs_manager`, `approval_not_own`, `approval_decided`, `not_found`) |
| `ops_documents()` / `ops_save_document(d)` / `ops_document_versions(doc)` / `ops_add_document_version(doc, path, content)` / `ops_document_duplicates(id)` | Documents, latest changed first; a version numbered after the last here, then renumbered by the server when another device minted one first, its path (blank: `<org>/<doc>/v<n>`), its text kept with it (`content`, 1 MiB at most) and the text's SHA-256 computed here; the server makes it current without changing the document's lifecycle, and a duplicate retry is accepted only after the arriving row matches apart from that server-owned renumbering; active needs one, nothing returns to draft; documents with the same hash (a warning). | `InvalidOps` (`bad_folder`, `bad_tag`, `bad_status`, `no_version`, `immutable`, `too_long`) |
| `ops_document_links()` / `ops_save_document_link(l)` / `ops_documents_for(type, id)` | Links from documents to records, each once; a record's documents by link. | `InvalidOps` (`bad_entity`, `duplicate`, `not_found`) |
| `ops_knowledge()` / `ops_save_knowledge(k)` / `ops_mark_knowledge_reviewed(id)` | SOPs, references and notes by title, EN and FR; reviewed by a person. | `InvalidOps` (`bad_kind`, `bad_status`, `bad_tag`) |
| `ops_entities()` / `ops_save_entity(e)` / `ops_parties()` / `ops_save_party(p)` | Entities (the holdings tree never cycles; a parent's share 0 to 100) and parties (a CRM company stored here when the member reaches relationships). | `InvalidOps` (`entity_cycle`, `bad_percent`, `bad_type`, `bad_email`) |
| `ops_accounts()` / `ops_save_account(a)` / `ops_movements()` / `ops_save_movement(m)` / `ops_account_balance(id)` / `ops_account_balances()` | Accounts and their signed movements, in the account's currency, booked today when blank; an account's currency fixed once it has movements; the exact sum of what was booked, for one account or every account the member reaches in one call (each with its currency). | `InvalidOps` (`no_entity`, `no_account`, `bad_amount`, `bad_currency`, `wrong_currency`, `currency_fixed`) |
| `ops_holdings()` / `ops_save_holding(h)` / `ops_deals()` / `ops_save_deal(d)` | Holdings (quantity to four places, cost and value exact, a currency, a day) and deals (open stages move freely, closed and passed stay). | `InvalidOps` (`bad_number`, `bad_amount`, `bad_stage`, `terminal_stage`) |
| `ops_commitments()` / `ops_save_commitment(c)` / `ops_capital_calls()` / `ops_save_capital_call(c)` | Commitments with `called` the exact sum of their received calls (never sent); calls in the commitment's currency, received dated and never past `committed`, cancelled final. | `InvalidOps` (`no_party`, `no_commitment`, `over_committed`, `wrong_currency`, `currency_fixed`, `bad_status`) |
| `ops_finance_decisions()` / `ops_save_finance_decision(d)` | The decision journal, latest first, in the member's words. | `InvalidOps` (`blank_title`, `not_found`) |
| `ops_gov_records()` / `ops_save_gov_record(r)` / `ops_gov_decisions()` / `ops_save_gov_decision(d)` | The minute book (`draft → final → archived`) and its decisions. | `InvalidOps` (`no_entity`, `bad_kind`, `bad_status`) |
| `ops_officers()` / `ops_save_officer(o)` / `ops_shareholders()` / `ops_save_shareholder(h)` | Directors and officers (serving first; resigned not before appointed) and shareholders (largest first, the count exact). | `InvalidOps` (`no_party`, `bad_role`, `ends_before_start`, `bad_number`, `bad_percent`) |
| `ops_filings()` / `ops_save_filing(f)` / `ops_mark_filing_filed(id, on)` / `ops_unfile_filing(id)` | Filings by due day, each with `display_status` derived as of today (never stored: `filed` once recorded, else `overdue` past its day, `due` within `FILING_DUE_DAYS` = 30, `upcoming` beyond) beside `status` as stored (the server's sweep moves it by date); a new one is `upcoming` or `filed` (on its day, today when blank), a held one keeps its status; `filed` by the member's record with the day; the mark taken back to `upcoming`. | `InvalidOps` (`bad_date`, `bad_status`, `already_filed`, `filing_status_by_sweep`) |
| `ops_notifications()` / `ops_mark_notification_read(id)` / `ops_audit_events()` / `ops_helm_proposals()` | What the server writes, as the last sync read it: the member's notifications (marked read here; cleared through `ops_delete_record`), the trail (owners and admins), Helm's proposals (each with `decided_at`, a failure's `error`, and `may_confirm` / `may_dismiss` for this member; settled through Helm, below). | A store failure |
| `ops_record_kinds()` / `ops_records_of(table)` / `ops_record_title(table, id)` | Offline, the rules' lists the app asks for: every kind of record (the team aside) with its table, modules, `linkable`, `approvable` and this member's `reach`; a table's stored records the member reaches, each with what a person would call it (a name, a subject, a party's name, an amount with its currency; a merged contact left out), by title; one record's title (an approval's subject). | `InvalidOps` (`bad_entity`) |
| `ops_export(lang)` / `ops_export_csv()` | Offline, the member takes their data: everything they reach in the active organization, from the device's copy (what waits to be sent included), as one JSON document (`dutiva-ops-export`, version 1: the profile, the member, the team, each module's records by table with money as exact decimal text beside its currency and dates as stored, their notifications, the trail for owners and admins; a note in `lang`), or as one CSV file per table that holds a record (`crm_companies.csv`, RFC 4180, `id` first; exported text that a spreadsheet would read as a formula carries its leading text marker, while numbers and the JSON export keep their exact characters). No other organization's rows, no key or token. Each export goes to the trail on the next sync. | `InvalidOps` (`no_organization`, `not_allowed` past the window) |
| `ops_delete_record(kind, id)` | Deletes a record (offline, queued) by its module's delete floor; rows the server cascades are hidden while the delete waits and leave once admission and the following server read confirm their removal; a version only with its document; what the server writes is not deleted. | `InvalidOps` (`not_allowed`, `immutable`, `not_found`) |
| `ops_use_server_row(kind, id)` / `ops_keep_local_row(kind, id)` | Resolves one conflicted mutable record explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. A conflicted deletion is reapplied as a deletion; if the server already deleted the row, a kept write is reinserted and a kept deletion resolves to that deletion. | `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`) |
| `ops_home(now)` | Home as of `now` (RFC 3339 with the member's offset): their tasks due that day and those late, approvals they may decide, open opportunities, the ten records changed last, filings due within 30 days or late, unread notifications. | `InvalidOps` (`bad_date`) |

**Helm** (`ops_helm.rs`) thinks where this device says. On `dutiva` every
call is one `POST` to `ops-ai` with the active organization's id (the role,
the tier and the member id are the server's, never the request's); its
refusal comes back as `Rejected` with the function's code. The crisis rule
reads the words and the conversation's last turns before any model: a
crisis turn gets Ops's fixed reply (lead, then 988, or 911 first when someone
else is in danger, then the after line, word for word the server's) and the
crisis card, and nothing is sent or kept; a crisis in a drafting brief
writes nothing either. A server conversation is cached here never-sent
(kind `helm_thread`, so it reads offline; signing out, an expired window or
a closing organization drops it); a `device` or `own` conversation lives
here only (`helm_local`, `local-…`), goes in the JSON export
(`helm_conversations`) and never to the server. A turn's actions come back
typed: a `draft` ran and waits (undoable while still as written), a
`proposal` is a commit filed in `helm_proposals` that runs only on a
person's confirm, a `refused` action carries the gate's code
(`unknown_tool`, `not_in_tier`, `bad_params`, `not_an_action`).

| Call | What it does | Fails with |
| ---- | ------------ | ---------- |
| `ops_helm_brain()` / `set_ops_helm_brain(b)` / `ops_helm_own_model()` / `set_ops_helm_own_model(url, model, key)` / `clear_ops_helm_own_model()` / `ops_helm_own_probe(url, key)` | Where Helm thinks on this device, and the member's own model (a private address, or a cloud provider with their own key, kept in the vault and sent only there; a new address forgets the key). | `Rejected` (`unknown_brain`, `no_own_model`, `needs_key`); `chat_base`'s refusals |
| `ops_helm_tools()` | Online (`tools`): the member's role, the tier the server derives from it (`viewer`, `member`, `governing`, `consultant`) and the tools the model is told of, each with its risk and module. | `Rejected`; `Offline` |
| `ops_helm_threads()` / `ops_helm_refresh_threads()` / `ops_helm_messages(id)` / `ops_helm_history(id)` | The conversations, newest first, offline; read again from the server (`chat_threads`; one gone leaves); a conversation's messages as kept (each proposal with its status as last read), or read again (`chat_history`, 120 turns). Server row security returns only transcript rows whose conservative module provenance the member still reaches; the cached copy preserves that provenance and applies the same boundary when membership evidence narrows. | `Rejected` (`thread_not_found`, the server's codes); `Offline` |
| `ops_helm_send(thread, text, lang, files)` | The crisis rule, then where he thinks: `dutiva` (`chat`, up to four files: an image png, jpeg, webp or gif up to 5 MB, a `.txt`, `.md` or `.csv` up to 20,000 characters, 40,000 in all; 4,000 characters of words) or `own` (text files inlined; called here). The reply, its outcomes, its sources (`read` with a count, `record` with a label) and what to ask next. | `Rejected` (`empty_message`, `message_too_long`, `use_device`, `thread_not_found`, `attach_too_many`, `attach_too_large`, `attach_too_much_text`, `attach_unsupported`, `image_dutiva_only`, `image_not_supported`, `ai_usage_limit`, `no_route`); `InvalidOps` (`bad_locale`, `not_allowed`); `Offline` |
| `ops_helm_local_turn(thread, text, lang, files)` / `ops_helm_local_answer(thread, text, reply, file_names)` | A turn for this device's model (Helm's rules, the conversation kept here, the words and any text files; never a record, never an image), and its reply filed in a conversation kept here. | `Rejected` (`thread_not_found`, `image_dutiva_only`); `Server("local_empty")` |
| `ops_helm_regenerate(thread, lang)` / `ops_helm_undo(thread, message)` / `ops_helm_feedback(thread, message, rating, reason)` | Online, a server conversation: the last answer asked again (the crisis rule first; the server names the exact visible pair it replaced, the cache swaps exactly that pair rather than borrowing a stale trailing question, and the stale one goes once the fresh one lands); a turn's drafts undone (how many); a rating `1`, `-1` (a reason up to 80 characters) or `0`. | `Rejected` (`thread_not_found`, `nothing_to_regenerate`, `not_undoable`, `not_found`, `bad_feedback`); `Server` (`bad_response`); `Offline` |
| `ops_helm_rename_thread(id, title)` / `ops_helm_clear_thread(id)` / `ops_helm_delete_thread(id)` | A conversation renamed (1 to 200 characters), cleared of its messages, or deleted: a server one online (`chat_thread_rename`, `chat_clear`, `chat_thread_delete`), one kept here at once (deleting it forgets it). | `Rejected` (`bad_title`, `thread_not_found`); `Offline` |
| `ops_helm_inbox()` / `ops_helm_confirm(id)` / `ops_helm_dismiss(id)` | The proposals waiting for a person (`proposed`), offline; online, through `ops-ai` only (a member's REST patch may only dismiss, so neither patches): confirming sends what waits first, the server checks the confirmer's tier again, runs the tool under their session, and the records are read back (`executed`, or `failed` with the database's code in the core's words); dismissing runs nothing. A viewer or a consultant confirms nothing and dismisses only their own. | `Rejected` (`not_in_tier`, `not_allowed`, `not_pending`, `not_found`, `bad_params`, `unknown_tool`, `not_a_commit`); `Offline` |
| `ops_helm_draft_comms(purpose, contact, to, channel, lang)` / `ops_helm_draft_document(title, brief, kind, folder, lang)` / `ops_helm_draft_plan(goal, title, lang)` | Online, each through its tool (the tier and row security decide as in a turn): a comms draft (origin `helm`) with the `mailto:` for the member's own mail, a `draft` document with its first version (of the kind the form gives, sent as `document_kind`: the request's own `kind` is the action), a `proposed` plan with its steps; each read back. Nothing transmits; activating a plan stays the person's act. | `Rejected` (`purpose_required`, `bad_to_address`, `bad_contact_id`, `unknown_contact`, `title_and_brief_required`, `bad_folder_path`, `goal_required`, `not_in_tier`); `InvalidOps` (`not_allowed`, `too_long`, `bad_locale`); `Offline` |
| `ops_helm_review_memories(thread, lang)` / `ops_helm_keep_memory(id)` / `ops_helm_forget_memory(id)` | Up to three memories Helm proposes from a server conversation, drafts until a person keeps one (its `confirmed_at`, the column a member may set) or forgets it. | `Rejected` (`not_in_tier` for a viewer, `thread_not_found`, `unknown_thread`); `InvalidOps` (`not_found`, `not_allowed`); `Offline` |
| `ops_helm_summary(scope, lang)` | Online (`summary`): `overview` or a module the member reads; the server counts within their reach (`stats`, money as decimal text per currency), a model only words the counts (`source` `model`), else the fixed line (`lines`). Writes nothing. | `InvalidOps` (`bad_scope`, `not_allowed`); `Rejected`; `Offline` |
| `ops_close_organization(confirm_name)` / `ops_cancel_close_organization()` | Online, the active organization's owner: closing it, its name typed (trimmed, any case; what waits is sent first), closes it at once to every member and purges it 30 days later; keeping it takes that back before `purge_after`. The door is read again. | `InvalidOps` (`not_allowed`, `wrong_name`, `already_closing`, `not_closing`, `too_late`); `Offline` |
| `ops_delete_account()` | Online (`delete-account` with the vault-held `operationId`, no organization named): the member's Helm conversations, memories and attachments, invitations carrying their address, memberships and profile, then the account; the organizations keep their records, one left with no member closes (its id listed). Then this device forgets everything, as signing out does. | `InvalidOps("last_owner")` while they are the only owner of an open organization with other members (the door is read again first, so `ops_delete_account_blockers()` names them as the server did); `Offline`, `Rejected` (nothing forgotten here) |
| `ops_delete_account_blockers()` | Offline: the member's organizations that keep the account, those they alone own while others still belong (open ones only), as the door last read each team: the server's `last_owner` rule, by name, for the app to say which. | `InvalidOps("not_ops")` |
## Sentinel

Dutiva Sentinel's estate ([ADR-0024](../adr/0024-sentinel-native.md)),
`sentinel_workspace`. Every member of an organization reads its estate;
what each role may write is the server's (`backends/sentinel`, `0002_sentinel`:
column grants and guard triggers), and the core says the same rules first.
The server writes every verdict: findings and their severities, `resolved`,
verification and address proofs, control evidence, posture marks, runs and
the probe log are read here, never written. Internally,
Sentinel's crate-private implementation context borrows the shared core but
exposes only the shared store, account/session/model and organization
assistant-ceiling services and Sentinel's remote; it never dereferences to
the whole core.

| Call | What it does | Refusals |
| --- | --- | --- |
| `sentinel_door()` / `sentinel_create_organization(name)` / `sentinel_leave_organization()` | Online: claims waiting invitations and reads the memberships (role, scan ceiling, a pending deletion); creates the member's organization (they own it); leaves the active one, its estate and organization-scoped assistant proposals off the device. | `InvalidSentinel` (`blank_name`, `too_long`, `last_owner`, `not_a_member`, `no_organization`); `Offline`, `SignedOut` |
| `sentinel_memberships()` / `sentinel_active_membership()` / `set_sentinel_active_organization(id)` | Offline: the organizations as last read, the one worked in, and choosing another. | `InvalidSentinel` (`not_a_member`, `not_sentinel`) |
| `sentinel_agent_ceiling()` / `sentinel_set_agent_ceiling(caps)` | The active organization's assistant ceiling, as last synced, and replacing it (an admin's, online): only kinds lowered below their own ceilings are kept. What a kind turned off still waits on is withdrawn. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidSentinel` (`no_organization`, `admin_only`) |
| `sentinel_assets(include_archived)` / `sentinel_asset(id)` / `sentinel_save_asset(a)` / `sentinel_archive_asset(id, archived)` / `sentinel_delete_asset(id)` | The register by kind then identifier. A new asset is unverified; its identifier canonical, once per kind, then fixed. Widening the probe policy or declaring an asset internal is an owner's or admin's (an internal asset's tier stays 0); deleting too. | `InvalidSentinel` (`bad_kind`, `bad_identifier`, `identifier_fixed`, `duplicate`, `bad_stack`, `bad_policy`, `bad_port`, `too_many_ports`, `admin_only`) |
| `sentinel_start_verification(asset, method)` / `sentinel_check_verification(asset)` / `sentinel_verifications(asset)` / `sentinel_address_proofs(asset)` | Online: the server mints the challenge (`dns_txt` for a domain, `file_challenge` for a host, service or deploy) and `sentinel-bot`'s `verify-asset` looks for it; only the server writes `verified` and the address proofs. | `InvalidSentinel` (`bad_method`, `verified`, `archived`, `no_challenge`) |
| `sentinel_managed_enrollment_status(asset)` / `sentinel_managed_invite(asset)` / `sentinel_managed_withdraw_invitation(asset, invitation)` / `sentinel_managed_revoke_enrollment(asset, enrollment)` / `sentinel_managed_offboard_asset(asset)` | Online, owner/admin only: reads one host/device's exact managed enrollment and invitation authority, mints a one-use invitation secret returned once, cancels an outstanding invitation, revokes an active enrollment, or terminally reduces managed authority and reconciles the server-archived asset locally. Offboarding is exact-retry safe: if reconciliation is lost after server acceptance, calling it again completes the same outcome. The status is validated fail-closed as exactly its reviewed eight fields, including terminal offboarding state; secrets and keys are never persisted. This is database authority state only, never device, network, uninstall, dispatch, rollback or execution proof. | `InvalidSentinel` (`admin_only`, `not_found`, `bad_managed_status`, `managed_state_changed`); sync or remote errors |
| `sentinel_managed_plan_page(asset, before_epoch, before_id, limit)` | Online, owner/admin only: reads one bounded newest-first keyset page (at most 20 rows) of exact managed-plan review evidence for a host or device. The core validates the exact ten-field page and 24-field row shapes, organization/asset/cursor/limit echoes, row ordering, lowercase parameter hex, SHA-256 digest binding and the exact host-firewall loopback-drop/rollback version, format and typed payload binding before returning typed records with the operation and distinct service/management ports. A review reservation is approval-linked evidence and must not exist without its approval. This is database evidence only, never command admission, dispatch, network delivery, device execution, rollback or connectivity proof. | `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`, `bad_managed_plan_page`); sync or remote errors |
| `sentinel_managed_approve_plan(plan, digest, expires_epoch)` / `sentinel_managed_withdraw_approval(plan)` | Online, owner/admin only: approval binds the exact reviewed plan id, lowercase SHA-256 parameter digest and deterministic immutable plan expiry, so a lost response can be retried exactly; withdrawal of the same immutable plan is exact-retry safe. Approval reconciliation is not fresh authority: admission/execution independently revalidate current state. These are database authority mutations/evidence only, never command admission/recall, dispatch, network delivery, device execution or rollback proof. | `InvalidSentinel` (`no_organization`, `admin_only`, `managed_state_changed`, `bad_managed_plan_page`); remote errors |
| `sentinel_managed_reserve_review(plan, digest)` | Online, owner/admin only: reserves the exact approved immutable plan for review using the server-authenticated caller as actor and the exact lowercase SHA-256 parameter digest. An exact retry reconciles the same reservation only while current authority remains admissible; it is not fresh authority. This is review evidence only, never command admission, dispatch, network delivery, device execution or rollback proof. | `InvalidSentinel` (`no_organization`, `admin_only`, `managed_state_changed`, `bad_managed_plan_page`); remote errors |
| `sentinel_managed_execution_status()` / `sentinel_managed_set_execution_paused(paused)` | Online, owner/admin only: reads the organization's exact emergency managed command-admission pause state and first pause timestamp, then confirms a pause or resume through the server mutation. The status shape is validated fail-closed, including exact organization echo and consistency between paused state and timestamp. Pause/resume mutation accepts only the server's boolean success result; a changed state maps to `managed_state_changed`. These are database authority state/mutations only, never device stop, rollback, network delivery, dispatch, execution or connectivity proof. | `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`, `managed_state_changed`, `bad_managed_status`); sync or remote errors |
| `sentinel_managed_audit_export_json()` | Online, owner/admin only: downloads the organization's managed-authority audit export from genesis in exact server pages of at most 100 rows. Every page and row has exactly its reviewed keys; the cursor, tenant, ordering, PostgreSQL `detail_text` object equivalence, microsecond timestamp, hash shape and every chain link are checked before any bytes are returned. The core recomputes each SHA-256 row hash from the canonical LF-delimited preimage and returns one JSON array containing the exact verified page objects. A malformed, foreign-tenant or tampered page fails closed; nothing is partially exported by the core. This is append-only database evidence only, never network delivery, device execution, connectivity, rollback or uninstall proof. | `InvalidSentinel` (`admin_only`, `bad_managed_audit_export`); sync or remote errors |
| `sentinel_checks()` / `sentinel_save_check(c)` / `sentinel_delete_check(id)` / `sentinel_check_targets(id)` / `sentinel_gate(asset, kind)` | Checks keep only their kind's thresholds (camelCase, as stored); the kind is fixed; a probing check (`http_surface`, `port_surface`) is turned on only by an owner or admin. What a check reaches now, and whether it may probe an asset and why not. | `InvalidSentinel` (`bad_kind`, `kind_fixed`, `blank_title`, `bad_cadence`, `bad_severity`, `bad_scope`, `bad_params`, `admin_only`) |
| `sentinel_findings()` / `sentinel_finding(id)` / `sentinel_finding_events(id)` / `sentinel_triage(id, status, note)` / `sentinel_triage_queue()` | Findings in triage order (reopened, new, acknowledged, dismissed, resolved; worst first); their history; a person acknowledges or dismisses with a note (a patch of those two columns), never resolves. | `InvalidSentinel` (`bad_status`, `resolved`) |
| `sentinel_accept_risk(finding, reason, expires_at)` / `sentinel_risk_accepts()` / `sentinel_revoke_risk_accept(id)` | An owner's or admin's reasoned acceptance, within 365 days, on a finding not resolved. Its locally minted id is the exact server admission operation: a lost response replays through `sentinel_admit_risk_accept` without a second row, altered reuse conflicts, and the trigger dismisses the finding in the same transaction; revoking is online. | `InvalidSentinel` (`admin_only`, `blank_reason`, `bad_expiry`, `resolved`, `revoked`) |
| `sentinel_watch_items()` / `sentinel_save_watch_item(w)` / `sentinel_delete_watch_item(id)` | The watch list: products, vendors and keywords, each value once per kind (a lookalike-domain watch waits for a source of newly seen names). | `InvalidSentinel` (`bad_kind`, `blank_value`, `duplicate`) |
| `sentinel_intel()` | The shared feed, the items the estate's open findings cite first (with the assets), then exploited ones, then the newest; a CVSS score as published, never through a float. | A store failure |
| `sentinel_controls(framework)` / `sentinel_assess_control(control, status, note)` / `sentinel_attestations()` / `sentinel_save_attestation(a)` / `sentinel_delete_attestation(id)` | The ledger with the organization's states (kept by control; an assessment is an owner's or admin's, sent without evidence); attestations, at most 90 days. | `InvalidSentinel` (`bad_framework`, `admin_only`, `bad_claim`, `no_subject`, `bad_expiry`) |
| `sentinel_posture_marks()` / `sentinel_sweep_runs()` / `sentinel_probe_runs(asset)` / `sentinel_imports()` / `sentinel_watch_summary(now)` | What the sweep wrote, as last read, and what Watch shows from it: the latest mark and the one before, open findings by severity, what changed in 24 hours, what lapses within 14 days, the review queue, assets not proven, and whether the heartbeat is late (no run in 26 hours). | `InvalidSentinel` (`bad_date`) |
| `sentinel_suggestions()` / `sentinel_dismiss_suggestion(id)` / `sentinel_accept_suggestion(id)` | The review queue; dismissing is queued, accepting goes through `sentinel-ai` (the server writes what was proposed). | `InvalidSentinel` (`not_found`) |
| `sentinel_run_checks()` / `sentinel_import_report(name, xml)` | Online, through `sentinel-bot`: a forced sweep of the organization (rate-limited); an nmap XML report the organization ran itself (5 MB at most), folded into findings through the same dedupe. | `InvalidSentinel` (`rate_limited`, `empty_file`, `file_too_large`, `bad_format`) |
| `sentinel_team()` / `sentinel_invites()` / `sentinel_invite(email, role)` / `sentinel_withdraw_invite(id)` / `sentinel_set_role(user, role)` / `sentinel_remove_member(user)` / `sentinel_set_scan_ceiling(tier)` / `sentinel_request_deletion(name)` / `sentinel_cancel_deletion()` | Online: the team with emails, open invitations read in complete ascending id keyset pages and then shown in creation order (an owner's or admin's), roles (only an owner names an owner; the last stays), the organization's probe ceiling, and deleting it 30 days on. While deletion is pending the estate stays readable for export, new work is refused (`organization_deletion`), writes already queued are held for recovery, and cancellation lets them sync. | `InvalidSentinel` (`admin_only`, `bad_email`, `bad_role`, `not_allowed`, `last_owner`, `name_mismatch`, `organization_deletion`, `not_requested`) |
| `sentinel_use_server_row(kind, id)` / `sentinel_keep_local_row(kind, id)` | Resolves one conflicted mutable estate row explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. A conflicted deletion is reapplied as a deletion. | `InvalidSentinel` (`bad_kind`, `not_conflicted`) |
| `sentinel_export_json()` | The organization's estate as this device holds it, as JSON (the shared feed and hidden sync/conflict evidence left out). | `InvalidSentinel` (`no_organization`) |
| `sentinel_memories()` / `sentinel_save_memory(m)` / `sentinel_delete_memory(id)` | What the member asked Vigil to remember in this organization (a preference, context, decision or exception, about an asset or the estate): their own only, synced with the server setting whose it is; it shapes Vigil's words and never hides a finding. | `InvalidSentinel` (`bad_kind`, `blank_value`, `not_found`) |
| `sentinel_delete_account()` | Online, through `sentinel-bot`'s `delete-account` with the vault-held `operationId`: the member's own account goes, then this device is wiped; each organization's estate stays. Refused for an organization's last owner. | `InvalidSentinel` (`last_owner`); `Offline` |
| `sentinel_vigil_brain()` / `set_sentinel_vigil_brain(b)` / `sentinel_vigil_own_model()` / `set_sentinel_vigil_own_model(url, model, key)` / `clear_sentinel_vigil_own_model()` / `sentinel_vigil_own_probe(url, key)` | Where Vigil thinks on this device, and the member's own model (a private address, or a cloud provider with their own key). | `Rejected` (`unknown_brain`, `no_own_model`, `needs_key`); `chat_base`'s refusals |
| `sentinel_vigil_threads()` / `sentinel_vigil_messages(id)` / `sentinel_vigil_send(thread, text, lang, files)` / `sentinel_vigil_local_turn(thread, text, lang, files)` / `sentinel_vigil_local_answer(thread, text, reply, file_names)` / `forget_sentinel_vigil_thread(id)` | Conversations read offline; a message goes where Vigil thinks after the crisis rule (a crisis turn returns the fixed reply and sends nothing); on `dutiva` its proposal waits in the review queue; a `device` turn is built here for the app's model and its answer filed in a conversation kept on this device. Up to four files ride a message (`SentinelAttachment`: images and `.txt`, `.md`, `.csv`, `.json`, `.xml`, `.log`): an image only to `dutiva`, text to any model as quoted data; a conversation keeps their names, never their bytes. | `Rejected` (`empty_message`, `message_too_long`, `use_device`, `thread_not_found`, `attach_too_many`, `attach_unsupported`, `attach_too_large`, `attach_too_much_text`, `image_dutiva_only`, the server's codes, `image_unsupported` among them); `InvalidSentinel` (`bad_language`) |

Both adapters also expose the pure rules as free functions:
`sentinel_canonical_identifier`, `sentinel_posture_band`,
`sentinel_check_tier`, `sentinel_triage_allowed` and
`sentinel_address_public`.

## Careers

Dutiva Careers (ADR-0026) is the candidate's side of Dutiva Web: HR's
project and HR's accounts, in a vault and a sign-in of its own
(`CareersCore::open`), apart from the HR app's even on one device. Its
records are the person's own, never an organization's. Internally,
Careers' crate-private implementation context borrows the shared core but
exposes only the shared store, session/model services and Careers' remote;
it never dereferences to the whole core.

| Method | Does | Fails with |
|---|---|---|
| `careers_profile()` / `careers_save_profile(profile)` | The candidate's profile as last read (`None` before the first save); saving it, queued, its id kept across saves. | `SignedOut`; `InvalidCareers` (`blank_name`, `bad_email`, `bad_url`, `bad_work_authorization`, `too_long`) |
| `careers_board(filter, today)` / `careers_board_facets(today)` / `careers_posting(id)` | The board as last read: the postings open on `today` (a closing day not past), filtered and sorted as the web board does; the filters' choices from what is open; one posting. Offline. | A store failure |
| `careers_applications()` | The candidate's applications, newest first, a draft first of all; each with its posting's title while it is on the board, and whether it may be withdrawn. | A store failure |
| `careers_apply(posting, cover_letter, resume, today)` | Applies to an open posting, once; an empty résumé sends the profile's. Queued; inserted at the next sync through an operation-identified server receipt, so a lost response retries exactly. | `InvalidCareers` (`no_profile`, `no_posting`, `posting_closed`, `already_applied`, `blank_resume`, `too_long`) |
| `careers_withdraw(id)` | Withdraws one not yet closed, queued; the server compares the row revision before admitting the status change. | `InvalidCareers` (`not_found`, `application_closed`) |
| `careers_export()` / `careers_delete_profile()` | Everything the candidate owns as one JSON file: after a best-effort sync, the server's profile, applications, discoveries, packages, settings and Claire conversations read page by page, plus device-only Claire conversations and whether local changes were still refused or unsent; deleting the profile and its applications (online), then this device's copy. | `InvalidCareers("no_profile")`; `Offline`, `SignedOut`, `Rejected` |
| `careers_delete_account()` | Online: deletes the candidate's own HR/Careers account through `delete-personal-account`, then wipes this device. Organization-owned records stay with their organizations. | `InvalidCareers` (`last_owner`, `not_careers`); `Offline`, `SignedOut`, `Rejected` |
| `careers_agent_settings()` / `careers_save_agent_settings(s)` | The agent's settings as last read (the web's defaults before the first save), with the candidate's consent to applications sent in their name (when, and the daily limit agreed to; read only); saving them, queued. `auto_submit` saves only while that consent stands and never above its limit: raising the limit asks again. | `InvalidCareers` (`bad_autonomy`, `bad_board`, `bad_number`, `too_long`, `consent_needed`) |
| `careers_consent_auto_submit(version, daily_cap)` / `careers_withdraw_auto_submit()` | The candidate agrees, in the consent words of `version` (`AUTO_SUBMIT_CONSENT_VERSION`, the app's `CareersAgent.consentVersion`), to applications sent in their name up to `daily_cap` a day: `auto_submit` on at that limit, the consent kept with the settings (queued; the server's check holds the same rule). Withdrawing goes back to `review` and clears it. Each noted in the assistant's log. | `InvalidCareers` (`bad_consent`, `bad_number`); `SignedOut` |
| `careers_agent_applications()` / `careers_agent_skip(id)` / `careers_agent_submit(id)` / `careers_agent_scan()` | The packages it prepared, newest first, read page by page; skipping exactly a waiting one (queued); approving exactly a waiting one (online: the server sends it or marks it for applying by hand); a search now (online, rate-limited by the server). | `InvalidCareers` (`not_found`, `application_closed`); `Offline`, `Rejected` |
| `careers_tool(tool, title, description, requirements, resume, lang)` | One of `tailor-resume`, `cover-letter`, `match-score`, `interview-prep` on `candidate-ai` (online), over the résumé given or the profile's. | `InvalidCareers` (`unknown_tool`, `blank_resume`, `blank_job`, `too_long`); `Rejected` (`daily_limit`) |
| `careers_claire_brain()` / `set_careers_claire_brain(b)` / `careers_claire_shares_profile()` / `set_careers_claire_shares_profile(on)` / `careers_claire_own_model()` / `set_careers_claire_own_model(url, model, key)` / `clear_careers_claire_own_model()` / `careers_claire_own_probe(url, key)` | Where Claire thinks on this device, whether a local model reads the profile, and the candidate's own model (`https`, or `http` at a private address). | `Rejected` (`unknown_brain`, `no_own_model`, `bad_address`, `not_private`, `needs_key`) |
| `careers_claire_threads()` / `careers_claire_messages(id)` / `careers_claire_refresh()` / `careers_claire_send(thread, text, lang)` / `careers_claire_local_turn(…)` / `careers_claire_local_answer(…)` / `forget_careers_claire_thread(id)` | Claire's conversations and a turn on her place; a crisis turn answered here with the fixed reply, sent nowhere. | `Rejected` (`empty_message`, `message_too_long`, `bad_language`, `thread_not_found`, `use_device`, `daily_limit`); `Offline` |
| `careers_read_resume(name, bytes)` / `careers_prefill_profile(profile, read)` | Free functions (feature `resume`): a PDF, Word or text file's words read into the profile's fields, on the device; the profile with them, filling only empty fields. | `InvalidCareers` (`unsupported_file`, `file_too_large`, `unreadable_file`) |

A sync reads the profile by the signed-in user, the applications by that
profile (a candidate who is also an organization member reads its
applicants too under RLS, so the filter keeps only their own), and every
posting from `public_job_postings` in ascending id keyset pages, salaries
cast to text. PostgREST can cap one response below the requested page size;
only an empty page ends the read, and malformed or duplicated cursor evidence
fails closed rather than replacing the board with partial history. Sign-out
wipes it all.

## Library

Dutiva Library ([ADR-0028](../adr/0028-library-native-app.md)) keeps a
person's own files, encrypted on the device. There is still no production
hosted project. `LibraryCore::open` opens the offline testing build;
`open_hosted` opens Library's Supabase shape with hosted sign-in, ciphertext
device registration/inventory/rename, collection/item metadata sync, and resumable
object upload/download primitives. A compile-time-configured app build exposes
that sign-in and device activation in Settings, but there is still no production
project or deployment. Every item is otherwise `device` unless the
person sets up their own S3-compatible server — the `own` place
(`shelf_own.rs`, decision 14;
store migration 32 adds `place` to `shelf_items`,
`shelf_own_items`/`shelf_own_tombs` for the mirror (migrations 44, 45 and 46 add the
forget's captured chunk list, repair pre-`own` collection stamps, and keep
an unsent forget queued), `remote` on
`shelf_chunks`), which keeps the same sealed records and chunks and
needs no Dutiva account. New items are `shelf@2` (`shelf_pack.rs`,
[ADR-0029](../adr/0029-shelf-compression-dedup.md)): content-defined
chunks compressed where it pays and kept once per library, listed in the
item's sealed manifest (store migration 29: `shelf_items.format` and
`manifest`, and `shelf_chunks`, the chunks this device holds). Items kept
as `shelf@1` (`shelf_crypt.rs`) are still read. In a build with libjxl
(feature `shelf_jxl`), a JPEG, or a PNG once the person has agreed, is
held whole until flushed and kept as JPEG XL when that is lossless and
smaller (`shelf_transform.rs`; store migration 30:
`shelf_items.transform`); `ShelfItem.transform` tells the app to read
it whole through `shelf_original`. The core holds the keys
and every rule; the app keeps the files it is handed by name
(`<chunk id>.chunk`, or `<item>.shelf` for a `shelf@1` item) and hands
their bytes back to be opened. A file key never leaves the core. The
library key leaves it only for the key ceremonies of decision 3: as the
person's recovery code, or after such a code is decoded or a device transfer
is accepted so the platform's key store can keep the same key. Library's
SQLCipher key is derived from the library key (`dutiva library store v1`);
the separate key passed to `LibraryCore::open` is a legacy fallback used to
migrate a vault written before derivation, after the library key proves
itself. An empty vault's adoption rekeys its store for the same reason.

Internally, Library's crate-private implementation context borrows the
shared core without dereferencing to all of it: the shelf rules name the
shared store access, the Library-backend check and the shelf state they
use. The shelf assistant proposal, action and undo rules sit on that
context rather than the monolithic `Core`.

The first object-only backup implementation (`shelf_backup.rs`) is also
crate-internal. It implements the `DLB1` publication, validation,
interruption, cancellation and validated restore-input retrieval against the
`own` S3-compatible object store, but no method in the public table below exposes
it yet; binding and application exposure is a later slice, so people cannot
mistake the primitive for released interactive sync or a finished backup UI.

Every method in this table is on `dutiva_core::LibraryCore`. The Flutter
adapter exposes it as `LibraryCore`; so does the UniFFI adapter for Kotlin
and Swift.

| Method | Does | Fails with |
|---|---|---|
| `shelf_recovery_code()` | The library key encoded as the person's recovery code (`DLR1`), grouped for print or a password manager. | `InvalidShelf` (`not_library`), `Store` |
| `shelf_recovery_key_bytes(code)` / `shelf_adopt_recovery_code(code)` | Decoding a recovery code for the platform key store, and adopting it in an entirely empty vault (no item, collection, membership, chunk, own item/tomb, hosted collection/item/upload/rewrite row, advanced hosted sync cursor or durable hosted device-registration evidence; not while an import, stream or object-only backup publication is open). Signing in alone does not count because auth/session ownership is not key-sealed. Import and backup publication starts are serialized against the key change so one cannot slip between the empty check and adoption. Adoption writes the key-check probe and rekeys the empty vault's SQLCipher store, but never rewraps anything another key made. | `InvalidShelf` (`bad_code`, `not_empty`, `busy`, `not_library`) |
| `shelf_transfer_begin()` | Starts receiving on an empty vault: a ten-minute, one-time hybrid X25519 + ML-KEM-768 invitation (`DLT1`) kept only in memory. | `InvalidShelf` (`not_empty`, `not_library`), `Store` |
| `shelf_transfer_offer(invitation)` | On the device already holding the library, wraps the library key for that invitation as a transfer code (`DLT2`). Neither code carries the key unwrapped; the app shows invitation and transfer checks for the person to compare because either copied code can be substituted. | `InvalidShelf` (`bad_code`, `bad_transfer`, `not_library`) |
| `shelf_transfer_accept(offer)` | Opens the transfer reply with the waiting invitation and adopts its key in the empty vault. A malformed or wrong reply does not consume the invitation; successful adoption does. | `InvalidShelf` (`bad_code`, `bad_transfer`, `no_transfer`, `not_empty`, `busy`, `not_library`) |
| `shelf_import_begin(file_name, size, head)` | Begins keeping a file: its kind and media type from `head` (the first 64 KiB), never the name; a new item id and file key. Returns how many 1 MiB slices to hand over. | `InvalidShelf` (`empty_file`, `too_large`) |
| `shelf_import_chunk(id, index, plain)` / `shelf_import_flush(id)` | Takes slice `index`, in order (its exact length), and returns the chunks new to the library as files to keep (`ShelfFile`: name and sealed bytes); a chunk the library holds, or this item already sealed, is listed, not sealed again. Flushing, once every slice is in, seals the last chunks and the manifest. | `InvalidShelf` (`no_import`, `out_of_order`, `too_large`, `incomplete`) |
| `shelf_import_finish(id)` / `shelf_import_cancel(id)` | Keeps the item once it is flushed and its files kept: for a file up to 64 MiB its words (PDF with its pages, Word, Excel, EPUB with its title and author, text, subtitles) go to the search index and an image's thumbnail is made; the file key is wrapped under the library key, the manifest sealed under the file key, and the new chunks recorded. Cancelling drops the import; the app removes what it wrote. | `InvalidShelf` (`no_import`, `incomplete`) |
| `shelf_pieces(id)` / `shelf_open_piece(id, index, sealed)` / `shelf_files()` | The pieces an item is made of, in order (`ShelfPiece`: the file, where in it, how many sealed bytes, how many it opens to); a piece opened from the bytes the app read (a `shelf@2` chunk's content checked against its name); every file the library keeps on this device, so the app removes what an unfinished import left. A changed, moved, another item's or another library's piece does not open. | `InvalidShelf` (`not_found`, `unreadable`) |
| `shelf_original(id, stored)` | A transformed item's file from its pieces opened end to end: the original JPEG, or a fresh PNG of the same pixels, checked against the manifest's length and hash; an untransformed item's stream, checked the same way; a `shelf@1` item's bytes as they are. | `InvalidShelf` (`not_found`, `unreadable`) |
| `shelf_settings()` / `shelf_set_png_pixels(agreed)` / `shelf_set_large_uploads_on_metered(allowed)` | Whether this build repacks images (`can_transform`: it has libjxl), whether the person agreed that a PNG may be kept as its pixels (off until they do; items already kept stay as they are), and whether hosted chunks for an item strictly over 100 MB may upload on a metered network from this device (off until they say so). | `Store` |
| `shelf_book_chapters(bytes)` | A whole EPUB's chapters in spine order: each one's first heading and its paragraphs, scripts and styles left out. | `InvalidShelf("unreadable")` |
| `shelf_items(filter)` / `shelf_item(id)` / `shelf_thumbnail(id)` | The shelf, Recently deleted left out: by kind, by collection, sorted `added` (the default), `title` or `opened`; one item, deleted or not, with its collections and when it is purged; its JPEG thumbnail. | `InvalidShelf` (`bad_kind`, `bad_sort`) |
| `shelf_update(id, edit)` | An item's title, tags (trimmed, duplicates dropped regardless of case), notes and author. | `InvalidShelf` (`not_found`, `blank_title`, `too_long`, `too_many_tags`) |
| `shelf_set_left_off(id, locator, fraction)` | Where it was left off: a place the viewer understands (`chapter:3`, `ms:90000`) and how far through, clamped to 0–1. | `InvalidShelf` (`not_found`, `too_long`) |
| `shelf_search(query)` | Items matching every word as a prefix, in title, tags, notes, author or the file's words, best first, each with the words around the match; Recently deleted left out. | `Store` |
| `shelf_delete(id)` / `shelf_restore(id)` / `shelf_deleted()` | Recently deleted: an item kept 30 days, back into its collections on restore. | `InvalidShelf` (`not_found`, `not_deleted`, `busy`) |
| `shelf_delete_forever(id)` / `shelf_sweep()` | Final: one item from Recently deleted, or everything there 30 days. Each removes the core rows first and returns the files the app removes: a `shelf@1` item's file, and the chunks no manifest lists any more (every manifest is on this device; an import under way keeps what it has listed). A manifest that doesn't open stops the removal. Final deletion and sweeping refuse while an object-only backup publication is active because that backup's point-in-time snapshot may still need the files. Because the rows are already gone, a remaining file is itself the durable cleanup signal: the app sweeps orphans on open and sync, retries a failed removal once immediately, never claims file deletion succeeded while bytes remain, and keeps the library openable with an honest Settings warning until cleanup completes. | `InvalidShelf` (`not_found`, `not_deleted`) |
| `shelf_collections()` / `shelf_save_collection(id, name)` / `shelf_delete_collection(id)` / `shelf_set_in_collection(item, collection, member)` | Collections of any kind, by name, each with how many items it holds; a name is 1 to 80 characters and unique regardless of case; deleting a collection keeps its items. | `InvalidShelf` (`blank_name`, `too_long`, `name_taken`, `not_found`) |
| `library_register_device(label)` / `library_device_registration()` | This vault's one stable hosted device id and encrypted label. Before a new durable identity is written, and again before an owed retry or completion is accepted, the account's existing device rows must open under this vault's library key; failure is `incompatible_devices`. The complete id/label/ciphertext is written atomically before first registration use and reused byte-for-byte after a lost answer; the separate durable `registered` marker is written only after the server's successful answer or an authenticated inventory row proving that registration, plus that compatibility proof, so presence of the ciphertext alone never counts as server evidence. A different registration label is `device_conflict`; changing it is the separate exact-retry rename operation. When a valid rename or same-key registration lands during that retry, the server conflict is re-proven through authenticated inventory for this device instead of blindly overwriting it. First-time ciphertext generation is serialized against key adoption until durable registration evidence exists; a key change already in progress is `busy`. | `SignedOut`, `InvalidShelf` (`bad_label`, `too_long`, `busy`, `device_conflict`, `incompatible_devices`, `unreadable`, `not_library`), `Offline`, `Rejected`, `Server` |
| `library_devices()` | The account's hosted device rows read under RLS in complete ascending device-id keyset pages, each ciphertext label opened and validated locally, then shown in registration order. A malformed, duplicated, nonascending or wrongly keyed row fails closed instead of being trusted. When this vault's own row carries an authenticated newer ciphertext, the local registration adopts it so a rename made by another key-holding device does not leave a stale label behind. | `SignedOut`, `InvalidShelf` (`unreadable`, `not_library`), `Offline`, `Rejected`, `Server` |
| `library_hosted_usage()` | The member's own hosted allowance, server-maintained deduplicated sealed-chunk-byte gauge, and separate sealed item/collection metadata-byte measurement read under RLS. Exactly one account row and one usage row are required; none or several fail closed as a bad server response. An expired access token is renewed once as in the other hosted reads. This is presentation evidence only and never authorizes upload admission; metadata bytes are not charged against the allowance by this field. | `SignedOut`, `InvalidShelf` (`not_library`), `Offline`, `Rejected`, `Server` (`bad_response`, HTTP failures), `Store` |
| `library_rename_device(device_id, label)` | Renames one active hosted device through ciphertext-only exact retry. The operation id, plaintext label and sealed label are durable before first network use; an uncertain effect is replayed byte-for-byte before a newer requested label may become a strictly later operation. Renaming this vault's own device updates its registration label/ciphertext and clears the operation in one encrypted-vault transaction. Device mutations are serialized in the vault. | `SignedOut`, `InvalidShelf` (`device_not_registered`, `busy`, `bad_label`, `too_long`, `invalid_device`, `unreadable`, `not_library`), `Offline`, `Rejected`, `Server` |
| `library_sign_out_summary()` / `library_sign_out()` | Safe Library sign-out: offline counts of items only on this device, in the person's own storage and chosen for Dutiva sync, plus distinct owed hosted sync/upload/rewrite/cleanup units; then revocation of only the current auth session with GoTrue's `scope=local`, preserving the encrypted vault, content, owner marker, device registration and owed sync work. An uncertain revocation leaves the session for retry; an access-token refusal is checked once through refresh before revocation is accepted, and an already absent server/local session is already signed out. It never uses the generic destructive wipe. | `InvalidShelf` (`not_library`), `Offline`, `Server`, `Store` |
| `library_erase_account()` | Self-serve hosted account erasure. The durable random operation id is written before first network use and reused exactly after an uncertain effect; the server deletes ciphertext objects, product rows and the Auth identity or honestly leaves post-commit cleanup server-owned. Only after that committed/accepted server state does the core wipe the vault, clear a waiting transfer secret, cached plaintext manifests, rewrite handoff state and the person-owned object client, and rekey the now-empty SQLCipher store to a fresh random library key using the same interrupted-adoption probe path. Hosted metadata/object/device work is serialized across the network operation and wipe so it cannot write rows back afterward. Object-only backup jobs are abandoned as local operational state; ciphertext backups in the person’s own storage are outside this hosted-erasure call. A pre-commit refusal, open import/stream (`busy`) or uncertain network effect forgets nothing. The app must persist the fresh key available through `shelf_recovery_code()` and remove the external sealed chunk files; `Rejected("delete_incomplete")` means post-commit server/device cleanup is incomplete, never uncertainty about whether erasure began. Other devices and ciphertext already in the person's own storage are not deleted by this call. | `SignedOut`, `InvalidShelf` (`busy`, `not_library`), `Offline`, `Rejected` (`delete_incomplete`, server refusals), `Server`, `Store` |
| `library_sync_metadata()` | One hosted metadata-sync pass over the mixed collection/item feed: pulls server-ordered ciphertext into clean local state, records newer server state beneath dirty local state without overwriting it, then pushes durably prepared exact-retry operations one at a time. Collections go before items because item records carry memberships; an item upsert waits for its committed object manifest, and one item waiting for those bytes is skipped only for that pass so unrelated items do not strand behind it. Recently deleted is carried in the item upsert, moving away is encrypted `remove` tomb state, and deleting for good is encrypted `erase` tomb state. `LibraryMetadataSync` counts pulled/pushed/conflicted writes. A remote same-name collection or an item naming an absent collection fails closed rather than inventing a resolution. | `SignedOut`, `InvalidShelf` (`device_not_registered`, `unreadable`, `name_taken`, `missing_collection`, `sync_conflict`, `not_library`), `Offline`, `Server` (`unsupported_sync_target`, `upload_incomplete`, `sync_incomplete`, bad responses) |
| `library_hosted_uploads()` / `library_hosted_complete_present(item, name)` / `library_hosted_put(item, name, bytes, unmetered)` / `library_hosted_commit_uploads()` | One hosted object-upload pass: durable per-item operation ids and byte-exact unique chunk declarations are prepared before first network use for locally dirty items or unfinished upload sessions; a clean item pulled from the feed is not re-admitted merely because this device received it. When the app holds a named sealed chunk, the core proves it opens to its keyed id before signing/uploading/completing it. When the app does not hold that ciphertext — commonly on a device that pulled an item another device already uploaded — `library_hosted_complete_present` asks the server ledger whether the object is already present and records completion only from that authoritative answer; it never certifies plaintext or ciphertext possession, and later download/use still authenticates the object under the library key. Expired or aborted manifests rotate only after the server's terminal answer; commit is idempotent. An empty returned chunk list means the manifest is ready to commit. The committed manifest id is the dependency a hosted item metadata upsert must name. ADR-0028's network rule is enforced in the core immediately before chunk signing/object network use: an item strictly over 100 decimal MB waits with `large_upload_waits` on a metered network until the person allows large uploads there, while unrelated small items continue. | `SignedOut`, `InvalidShelf` (`device_not_registered`, `bad_name`, `not_found`, `not_synced`, `not_supported`, `unreadable`, `large_upload_waits`), `Offline`, `Rejected` (server refusals), `Server` (bad responses/object HTTP failures) |
| `library_hosted_download(item, name)` / `library_hosted_downloaded(item, name, bytes)` | One hosted object-download step: the core signs a read for a chunk only when that chunk belongs to the local `synced` `shelf@2` item, confines the presigned URL to HTTPS or reviewed loopback/private HTTP, bounds the object read to the maximum sealed chunk, checks its exact signed length, and proves the ciphertext opens to its keyed id before the app writes it. After writing, the app reads the stored bytes back and the core proves them again before updating the local generation length used by later uploads. A substituted, truncated, oversized or non-authenticating object is refused. The Library app uses this primitive to repair a missing or damaged hosted cache file before opening it and to bring every piece home before moving a hosted item back to device storage. | `SignedOut`, `InvalidShelf` (`device_not_registered`, `bad_name`, `not_found`, `not_synced`, `not_supported`, `unreadable`), `Offline`, `Rejected` (server refusals), `Server` (bad responses/object HTTP failures) |
| `shelf_mp4_box(head)` / `shelf_stream_open(id, moov)` / `shelf_stream_fragment(id, index)` / `shelf_stream_close(id)` | Streaming an MP4 (`shelf_media.rs`): a top-level box's header from the bytes at its start, so the app walks the decrypted file to its index; opening a stream from the whole `moov` (the browser's MIME type with codecs, the init segment, the length and each fragment's start); a fragment's head and the item's byte ranges after it; closing. One stream is kept open; opening another replaces it, and an index over 64 MiB is refused rather than kept in memory. | `InvalidShelf` (`not_found`, `not_streamable`, `no_stream`) |
| `shelf_recompact_due(charging, unmetered, idle_secs)` / `shelf_recompact_chunk(name, sealed)` / `shelf_recompact_kept(name)` | Recompaction ([ADR-0029](../adr/0029-shelf-compression-dedup.md), step 4): the chunks to try now (at most 8, none unless the device is charging, on an unmetered network and idle 120 s, each chunk once); a chunk's checked replacement at zstd level 19 when that saves 2% (else none, and it isn't tried again), for the app to write over the file; the app's report that it did, after which the new size counts. A chunk referenced by a `synced` item waits until at least one clean admitted item gives the server a live reference; then the same facade uses the hosted rewrite path. Its replacement ciphertext and operation id are durable before first network use, so a crash or missing local file can hand back the exact bytes again; `shelf_recompact_kept` signs, PUTs and completes that rewrite generation before the local size is recorded. Object-upload preparation refuses chunks with a pending rewrite so byte-length declarations cannot certify the wrong generation. Object-only backup publication defers or refuses recompaction because its recorded ciphertext generations must not change underneath it. | `InvalidShelf` (`not_found`, `not_supported`, `unreadable`, `busy`) |
| `shelf_usage()` | How many items and bytes this device holds, how many are in Recently deleted, and what it stores for them after `shelf@2` (`stored`, sealed, every chunk once). | `Store` |
| `shelf_own()` / `shelf_own_set(url, bucket, prefix, region, key_id, secret, by_default)` / `shelf_own_clear()` | The person's own storage ([ADR-0028](../adr/0028-library-native-app.md), decision 14): its settings without the secret (`has_key` says one is kept), saved (`by_default` sends new imports to `own`) or forgotten — a new site clears the mirror so nothing of the old one is pushed. | `Rejected` (`bad_address`, `not_private`, `empty_key`) |
| `shelf_own_test()` | "Test the connection": signs a HEAD against the bucket — the refusals above, `no_bucket`, `wrong_key`, `Offline`. | `Rejected` (the `S3` contract), `Offline` |
| `shelf_own_uploads()` / `shelf_own_put(name, bytes)` | The `.chunk` files the server lacks (`shelf_chunks.remote` clear); the app reads each from its own copy and hands it back to put under `chunks/`; the core proves the bytes open under the chunk's name before certifying the mirror (`bad_name` for a name it doesn't keep, `unreadable` for bytes that do not prove it, `not_set` without a site). | `Rejected` (`not_set`, `bad_name`), `Offline` |
| `shelf_own_sync()` | One pass (`shelf_own.rs`): queued tombs pushed first, then records both ways by `updated_at` (the newer side wins, a tomb wins a tie), then, only when every newest pulled object read cleanly, the tomb-authorized sweep of remote chunks and tombs past 30 days. `OwnSync` counts pushed, pulled and removed. | `Rejected` (`not_set`, the `S3` contract), `Offline` |
| `shelf_fetch(id, index)` | A piece of an `own` item fetched still sealed from the person's server — its chunk object, or a range of its `.shelf` object — for the app to validate with `shelf_open_piece` and cache when this device doesn't hold it. | `InvalidShelf` (`not_found`, `not_own`), `Rejected`, `Offline` |
| `shelf_set_place(id, place)` | Where an item is kept: `device`, `own` or `synced` (`bad_place` otherwise). `own` needs a site (`not_set`); `own` and `synced` only take `shelf@2` items — a `shelf@1` item's single file has no remote chunk upload path (`not_supported`). Moving to `own` queues its chunks for the server; moving to `synced` queues hosted object upload, with hosted item metadata sync still separate. The app downloads every missing piece before moving back from either remote place. For `own`, the core then tells the server to forget the record; hosted metadata lifecycle remains separate. | `InvalidShelf` (`not_found`, `bad_place`, `not_supported`), `Rejected` (`not_set`) |

These methods are on `LibraryCore`, not the monolithic `Core`; a core opened for another product has no shelf surface. A `shelf@2` piece is a whole chunk
file (`ShelfPiece.length` 0), since recompaction changes a chunk's size;
a `shelf@1` piece is a range of the item's file. Store migration 31:
`shelf_chunks.packed`. Of `shelf@2`, the dictionaries per kind are not
built.

## The assistant's autonomy

[ADR-0034](../adr/0034-assistant-autonomy.md); `agent.rs`, feature
`agent`. The person chooses, per app (each product has its own vault),
how much its assistant may do. The core enforces it; no screen can run an
action the core would not.

| Method | What it does | Errors |
|---|---|---|
| `agent_settings()` | The level, whether the person has chosen (the first-use question is asked once), paused, the kinds allowed to act, the day's limit for each (25 unless set), and the kinds the organization lowers (`org_caps`). | — |
| `agent_set_level(level)` | `off`, `suggest` or `prepare`. Leaving `prepare` withdraws what is pending and has never been applied; a proposal whose application outcome is uncertain stays pending for explicit recovery. | `Rejected` (`unknown_level`) |
| `agent_set_paused(paused)` | Pausing stops runs and acting on its own; what is pending stays for the person. | — |
| `agent_set_act(kind, on)` / `agent_set_daily_max(max)` | Lets a kind run on its own (applied as soon as it is proposed, logged, undoable), and how many a day (at most 200). | `Rejected` (`unknown_kind`, `above_ceiling`, `org_ceiling`, `out_of_range`) |
| `agent_effective(kind)` | How far a kind may go now: the level, `act` where allowed, never above the kind's ceiling or the organization's, `suggest` at most while paused. | `Rejected` (`unknown_kind`) |
| `agent_run()` / `agent_ask()` | A run the person didn't ask for (only at `prepare`, not paused): expires what waited 7 days and was never applied, makes the proposals it finds, applies those whose kind may act within the day's limit. Asked ("Look now", at `suggest` or above): proposals only, nothing acts. A proposal declined, done or undone is never made again. | — |
| `agent_proposals()` / `agent_log(limit)` | What waits, oldest first; every decided proposal, newest first (`done` with `decided_by` `person` or `rule`, `declined`, `expired`, `withdrawn`, `undone`, `failed`), `undoable` while the change can still be taken back. | — |
| `agent_mute(id)` / `agent_unmute(action)` | "Fewer like this": declines the proposal and stops its kind (its action) on this device, even when asked; what else of it waits is withdrawn. `agent_settings().muted` lists each with the words of the one it was said on. Unmuting suggests that kind again; what was declined stays declined. | `Rejected` (`not_found`, `not_pending`) |
| `agent_set_weekly(day)` | The weekly look's day, 1 (Monday) to 7, or none: on that day the first run looks as "Look now" does (proposals only, origin `weekly`, at `suggest` too; not while paused or at `off`), then as usual; `weekly_last` and `weekly_found` say when and how many. | `Rejected` (`out_of_range`) |
| `agent_later(id, days)` | "Later": the pending proposal waits out of sight for `days` (3 when 0, at most 30), then comes back, with seven more days before it expires; it is not made again meanwhile and stays out of the log. A proposal whose application outcome is uncertain cannot be snoozed out of sight. | `Rejected` (`not_found`, `not_pending`, `execution_uncertain`, `out_of_range`) |
| `agent_approve(id)` / `agent_decline(id)` / `agent_undo(id)` | Approving applies it through the product's own rules, which check it again: a refusal is kept on the proposal (`failed`, with its code), never half done. Declining changes no domain record; where the product filed server authority for the proposal, the local refusal stands only after that authority is withdrawn or confirmed already withdrawn, so an uncertain execution is not hidden. Undo takes it back. | `Rejected` (`not_found`, `not_pending`, `not_done`, `cannot_undo`, `org_ceiling`); server-backed declines can also return the product's sign-in, network or server errors |

Each proposal also carries its `origin` (`look`, a look the person
didn't ask for; `asked`, "Look now"; `weekly`, the weekly look; `chat`,
offered in a conversation)
and `later_until` (store migration 34), for "Why this?" and "Later" on
the shared screens, which build "Why this?" from the proposal alone: how
it came, the day and how many records it was made from, why its kind
waits, and when it expires. Store migration 59 adds the durable
application-attempt marker: once approval starts, a nonterminal failure or
crash leaves the proposal pending and automatic expiry, withdrawal,
settlement-by-implication and Later must not hide it; explicit approval
retries exact recovery, and explicit decline must satisfy the product's
withdrawal boundary before it stands. A **grouped** proposal lists its `steps`
(each an action and its words, `AgentStep`), applied together by one
approval: HR's new person's first weeks (`hr.onboarding`, below) and
Press's follow-ups of one campaign (`press.follow_ups`).

Library's proposals, both `organize`: an exact copy (the same original
BLAKE3 hash, `shelf@2`) that holds nothing of its own (no tags, notes,
collection or place left off) is moved to Recently deleted, the one kept
being the one with the most of these, then the oldest; three or more items
by one author (case and spacing aside) with no collection of that name get
one.

HR's proposals (Ellis's, ADR-0034 step 4, amended: on the device)
are all `record`, a task or a due date the whole team sees, so none ever
runs alone. They come from the active organization's records on the
device, and only for a member who may write tasks: a certification or
document expiring within 30 days (or already) gets a `renewal` task due
that day (high within 7 days); a policy marked `needs_review` or
`missing`, or last reviewed longer ago than the organization's
`policy_review_days`, a `policy` task due in 14 days; a person's latest
review whose next date is within 14 days, a `review` task; an unfinished
task past its due date, a new date 7 days on; and a person who starts
within 14 days (or started in the last 7), active, with no unfinished task
in their name, their first weeks as one grouped proposal
(`hr.onboarding`): their first day prepared (the day before), the
policies gone over (a week in), a 30-day check-in and, with a probation
end date, its review, each an `onboarding` task (a date already past
becomes today). Approving writes the steps whose title no unfinished task
has; undo cancels the ones still untouched. A task's title is written in
the organization's `default_language` (`EN`, `FR`, or both), and none is
proposed while an unfinished task of that title exists. Approving writes
it through `hr_save_task` (queued like any edit); undo cancels a task not
yet touched, never deletes it, and puts a moved date back while the task
still has the new one.

Asked ("Look now"), any kind is proposed, a `verdict` too: its ceiling is
a suggestion the person asked for, so a `verdict` never appears unasked. A
refusal by the product's own rules (`Rejected`, `InvalidHr`,
`InvalidSentinel`, `InvalidCareers`, `InvalidShelf`) is kept on the
proposal as `failed`; offline or a store failure leaves it pending.
Declining lets the product do its part: Sentinel dismisses its review
queue's item, Careers skips the package.

Sentinel's (Vigil's, `sentinel_book.rs`): a risk-accept lapsing within 14
days, accepted again for 90 with the same reason (`verdict`, an owner's or
admin's; undone by revoking it); an attestation lapsing within 14 days
with no later one, attested again (`record`; undone by removing it); a
finding `new` or `reopened`, never triaged, for 7 days, acknowledged
(`verdict`); and each pending item of the server's review queue, by what
accepting it changes (a risk-accept `verdict`, a memory `record`, the
rest `record`), accepted online or dismissed.

Invest's (Tally's, `trades.rs`): a check-up's questions due, a decision
due to look back on (both `remind`: done is opening it), a draft older
than seven days, cancelled (`money`), and, with the Charter in breach on
a position above its limit, a draft sale back to the limit from the
account holding the most, whole units but for crypto, in the holder's
last order's mode (`money`; undone by cancelling the draft while it
waits). Nothing places a trade: the draft waits for the holder's OK and
their broker.

Careers' (Claire's, `careers_more.rs`): each package the server's agent
prepared that waits, sent online by the candidate's approval or skipped
(`send`). Applying on their behalf (`auto_submit`) runs on the server
only with their recorded consent (above); giving and withdrawing it are
noted in the log (`agent_note`).

Wellness's (Mira's, `journal.rs`), each finished by the member in the app
(approving only opens it), nothing sent: on a Sunday with no letter kept
and a week holding something Mira may read, the Sunday letter (`draft`);
in a week with two low-battery days (the day's mode `low`, or energy 2 or
less), a low-battery version for each habit without one, once per habit
(`organize`); with the check-in reminder on and no check-in on four of
the last seven days it rang, a time that suits better (`remind`; the
reminder is read from the server, so skipped quietly offline).

Ops's (Helm's, `ops_work.rs`): the member's own task past due (or one
assigned to no one), moved seven days on (`record`; undone by putting the
date back while the task still has the new one); and, for a manager or
above, an approval someone else asked for that has waited seven days
(`remind`: done is opening it; the decision stays the member's). Press's
(Paige's, `press_desk.rs`): a pitch `sent` whose follow-up day has come
(`remind`; two or more of one campaign are one grouped reminder,
`press.follow_ups`), a campaign `active` or `paused` past its end, marked done
(`record`), and each pending item of the review queue (`record`; accepted
online or dismissed, as on its own screen). Nothing is sent or published.
A memory from the review queue waits for the person's explicit approval;
accepted on the server, its id stays in the proposal's undo record, and
undoing asks `press-ai` to forget that memory (online, RLS-checked as the
member's own).

**The assistant's own proposals in a conversation** wait in the same
queue: what Tally or Mira offered in a conversation kept on this device
(`chat.keep_memory`, `record`; `chat.watch`, `organize`), and each change the
Ellis proposed in a conversation that the member may make
(`hr.advisor_action`, `record`; not at `off`). Settled from either side:
kept or confirmed on its card, it is done here too; approved here, it is
kept in the conversation (a memory is kept by the core; a ticker to
watch opens the app's form) or run through `hr_run_action`; declined
here, it is dismissed there. A conversation's proposal no longer open is
withdrawn.

**The organization's ceiling** (HR, ADR-0034 amended): an admin lowers a
kind for every member, `organizations.agent_ceiling` on the server
(`{"record": "off"}`; HR migration 0253), synced with the organization's
settings. The lowest of the person's level, the kind's own ceiling and
the organization's holds (`agent_effective`); a kind turned off is not
proposed, even when asked, what waits in it is withdrawn, and approving
one is refused (`org_ceiling`), as is letting a kind act that the
organization keeps below `act`. `agent_settings().org_caps` lists what it
lowers, for the settings screen to say so. Ops, Press and Sentinel carry the
same column in their backend migrations (`0007_organization_agent_ceiling` in
each backend tree).

| Method | What it does | Errors |
|---|---|---|
| `hr_agent_ceiling()` | The active organization's ceiling, as last synced: only the kinds it lowers, in kind order. None outside an organization. | — |
| `hr_set_agent_ceiling(caps)` | Replaces it (an admin's: `hr_writer` on the organization), queued with its settings; a level at or above the kind's own ceiling is dropped. What waits in a kind turned off is withdrawn at once. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidHr` (`no_organization`, `not_allowed`) |
| `ops_agent_ceiling()` / `press_agent_ceiling()` / `sentinel_agent_ceiling()` | The same for Helm, Paige and Vigil: the active organization's ceiling, as last synced. | — |
| `ops_set_agent_ceiling(caps)` / `press_set_agent_ceiling(caps)` / `sentinel_set_agent_ceiling(caps)` | The same for those products. An admin's change, patched to the organization row online; a level at or above the kind's own ceiling is dropped, and what waits in a kind turned off is withdrawn at once. | `Rejected` (`unknown_kind`, `unknown_level`); the product's `no_organization`, `not_allowed`/`admin_only` |

## The preview book

`Core::open_preview()` (feature `preview`) gives a self-contained book:
an encrypted **in-memory** store seeded with two CAD accounts, RRSP at
250.00 and TFSA at 1,000.00, with a short deposit history, a sample
portfolio (two ETFs in CAD, one in USD at a sample rate of 1.40, thirty
daily values ending at 11,628.00, the index over the same days and two
overnight insights), sample check-ups (one on track, one waiting for
its first answer, the bond fund without one; a goal, a topic, a rule
and an alert), sample trades (a draft from an alert, an approved
rebalance, one done sale at the Kiritimati/Pago Pago date-line boundary with
its fill, a watched fund and a monthly contribution), and a `Remote` whose
every call returns `Offline`. Every local rule runs for
real: recording, overdraft, pending, cancelling, totals. Nothing reaches
a network, and nothing persists after the process ends.

It is used by the Flutter app's preview build, the Wear OS client, the
Kotlin and Swift binding checks, and design previews.
