# External-processor and consent mapping for the privacy review

**Status:** draft for the founder's legal/privacy review (ADR-0001, open
question 2: the Quebec Law 25 privacy-impact and legal review of cloud
inference and cross-border processing). This document is the review input:
every external processor and cross-border data flow in the platform today,
the consent artifact that governs it, where enforcement lives, and the
validation evidence behind each claim. Nothing here is activated or
authorized by this document; the staged cloud providers stay disabled until
the review is done and the founder flips them on.
**Next review:** before external cloud inference/processing is activated or presented as approved.

Sources: ADR-0001 (open questions), ADR-0005 (proposed rungs), ADR-0006,
ADR-0011, ADR-0012, ADR-0014, ADR-0018, the wellness provider-chain
migrations (`20261101000000_puter_cloud_rung.sql`,
`20261114000000_bedrock_kind.sql`), `20261207000000_portal_memory_consent_v2.sql`,
`20261208000000_portal_voice_permits.sql`, and the validation corpus named
per row.

## 1. What leaves the member's device at all

| # | Flow | Data | Destination | Consent artifact | Enforcement | Evidence |
|---|------|------|-------------|------------------|-------------|----------|
| 1 | Product sync | The member's own product rows (memories confirmed for sync, journal, habits, portfolio rows) | The product's own Supabase project (hosted database; see §3 infrastructure) | Account creation + per-product terms; sync is the service itself | Row-level security, owner-only reads | validations 0097–0099, 0174–0183 |
| 2 | Assistant context (Wellness) | Only memories the member both confirmed and consented to assistant use of | `mira-chat` edge function, then the route's provider rung | Per-memory `assistant_consent_at`, versioned by consent epoch/revision | Server reads `portal_memory_context` (consented rows only); positive authorization moves only through operation-identified, epoch- and revision-checked RPCs; legacy unversioned positive paths fail closed | `memory_consent_cutover_verify.sql`, validation 0220, rehearsal in `memory_consent_cutover_rehearsal.py` |
| 3 | Generated server speech (June, platform voice) | The exact reply text's SHA-256 digest and routing metadata — never text or audio at rest | `portal-voice` edge function | One-use voice permit bound to the consent epoch; `stale_consent` after any withdrawal | Permits are service-role-only, carry no text/audio, expire, single-use, safety-verdict-bound | `20261208000000_portal_voice_permits.sql` |
| 4 | Member-owned speech (her voice / her ears) | What Mira says and what the member says aloud | The member's OWN provider endpoint (self-hosted or cloud under the member's own account and key) | Explicit bilingual disclosure before the switches turn on: "goes to {host}, under your account there. Dutiva doesn't see it, and that provider's terms apply." (ADR-0014 decision 3) | The core only speaks OpenAI-audio API shape; `http` allowed only at private addresses; key is vault-only, endpoint-bound, never synced | ADR-0014; `own_voice.rs`; validation 0025 speech-stream boundaries |
| 5 | Member-owned models/endpoints | The member's prompts where the member pointed the product | The member's own endpoint (ADR-0012/ADR-0018) | Member's own configuration act | Vault-only, endpoint-bound keys; never synced | ADR-0018 |
| 6 | Library shelf sync | Objects sealed client-side in XChaCha20-Poly1305 chunks | Library's own Supabase project storage | Account creation | Server stores ciphertext; keys never leave the device except member-carried device transfer | validations 0049–0090, 0148–0151 |
| 7 | Web push notifications | Push payload through the browser vendor's push service | Member-supplied push endpoint (browser vendor) | Browser/OS-level push permission | Endpoint validated before any use (validation 0026) | validation 0026 |
| 8 | Invest market data | No member data: public symbols/queries only | Public market-data endpoints (§2.B) | None needed — nothing personal leaves | Outbound request/response limits | validations 0016–0024, 0046 |
| 9 | Erasure | Deletion of that product's account and data only | — | Self-serve erasure | Atomic erasure RPCs with receipts | validations 0084–0086, 0102–0103 |

## 2. External processors by relationship

### A. Dutiva-operated cloud inference — STAGED, DISABLED, pending this review

| Provider | Data it would receive | Region/boundary | Current state | Activation precondition (recorded) |
|----------|----------------------|-----------------|---------------|-----------------------------------|
| AWS Bedrock (`ca-central-1`/`ca-west-1` only; Canada-geo profile ids required) | Assistant prompts incl. consented memory context | Canada-only regions enforced in the row guard; a non-Canada row is treated exactly like foreign cloud — consent-gated, member-facing routes only | `enabled = false` in the migration itself | "The founder flips rows on only after ADR-0005 is accepted, the provider privacy review is done, and a live eval passes with real credentials" (`20261114000000_bedrock_kind.sql`) |
| Puter (`api.puter.com`) — qwen/deepseek rows | Assistant prompts incl. consented memory context | Cross-border (US-controlled service) | Provider rows land DISABLED; `resolveProviders` skips them outright | Puter credit + ops update + a member-facing opt-in flag ("today 'consent' means an internal @dutiva.ca account… members stay on the box until a member-facing opt-in flag exists", `20261101000000_puter_cloud_rung.sql`) |
| OpenRouter rows in the provider chain | Assistant prompts | Cross-border | Staged, disabled | Same review; endpoint validation evidence in validations 0044–0047 |

The self-hosted box (the founder's own hardware) is not an external
processor; it is the default rung every consent-less member stays on.

### B. Public-data retrieval — no personal data leaves

Yahoo Finance chart/quote endpoints, CoinGecko simple price, SEC EDGAR
(`data.sec.gov`, `www.sec.gov`), GlobeNewswire RSS, Google News RSS, Brave
Search. These receive only public symbols and search queries generated from
them, never member identity or portfolio content. Evidence: validations
0016–0024 (response limits), 0046 (Invest provider endpoints), 0020
(market web response limits).

### C. The member's own direct relationships — not Dutiva processors

The member's own speech provider, model endpoint, cloud storage, and their
browser vendor's push service are contracts between the member and that
third party. Dutiva never holds, supplies or pays for them (ADR-0014
decision 2). The review should confirm the disclosure text is sufficient
for the member to understand this distinction — the exact strings are the
`Msg` pairs referenced by ADR-0014 decision 3 and the own-voice setup
screens.

### D. Infrastructure processors (hosting, not content)

Supabase (per-product hosted database/auth/project isolation — validations
0140–0141), Vercel (static web hosting of the installed web apps), AWS
only as the Bedrock staging above. No cross-project query, replication or
shared service key exists (`check_backend_project_isolation.py`,
validation 0141).

## 3. The consent machinery the review is evaluating

1. **Per-memory granularity.** A memory carries provenance, scope, consent
   and expiry; a model-proposed memory stays a draft until the member
   confirms it; the assistant never reads a draft (database constraint
   `portal_memory_no_consent_on_draft`).
2. **Versioned positive authorization.** Grants/moves of positive consent
   require operation-identified, epoch- and revision-checked RPCs;
   withdrawals stay available on legacy paths because they can only reduce
   access. Legacy unversioned positive paths fail closed
   (`20261207000000_portal_memory_consent_v2.sql`; concurrency races in
   `memory_consent_v2_race_a/b.sql`).
3. **Consent epoch invalidation.** Withdrawal bumps the epoch; voice
   permits and cached authorization keyed to the old epoch go stale
   (`stale_consent`).
4. **Cutover preservation.** Pre-v2 rows keep the positive consent they
   already had (founder-approved: they were already in Mira's context) and
   gain unique change sequences — verified exact in
   `memory_consent_cutover_verify.sql` and rehearsed end-to-end in
   `memory_consent_cutover_rehearsal.py` against the full production
   migration chain.
5. **Speech.** Crisis replies never play in a generated voice; speech
   input can reach the member's chosen recognizer before text-based crisis
   detection, and that limitation is disclosed (ADR-0014 current reading).
   Server-side generated speech never persists text or audio — digests
   only.
6. **Erasure.** Per-product, atomic, receipted; nothing crosses products
   (ADR-0002; validations 0084–0086, 0102–0103, 0140–0141).

## 4. The exact questions for the reviewer/founder

1. **Law 25/PIPEDA posture for staged cloud inference:** is the planned
   member-facing opt-in (per-route consent flag) sufficient for
   cross-border processing of assistant prompts that include consented
   memory context, or is Canada-only Bedrock the only acceptable cloud
   rung? ADR-0005's proposed consent exemption for Canada-only inference
   needs a legal answer, not an engineering one.
2. **Corpus embedding scope** (ADR-0001 open question 2): may the
   knowledge corpus (non-member content) be embedded through a cloud
   provider, or only through Canadian/self-hosted inference?
3. **Disclosure sufficiency:** are the recorded bilingual disclosure
   strings (own-voice setup, memory consent UX, speech limitation) an
   adequate basis for meaningful consent under Law 25's plain-language
   requirement?
4. **The ADR-0001 reconciliation item:** the pre-existing direct
   own-cloud and platform-cloud speech exceptions vs. the external
   gateway direction — confirm they remain authorized as documented or
   narrow them.
5. **Puter:** confirm or strike the Puter rung entirely; if kept, the
   member-facing opt-in flag is a precondition either way.

Engineering can implement any answer to 1–4; they are documented here
rather than invented. Production activation of any staged provider also
requires the founder's separate go — nothing in this document activates
anything.
