# ADR-0047 — AI execution, speech, models, autonomy and action authority

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0003, ADR-0004, ADR-0012, ADR-0014, ADR-0015, ADR-0016, ADR-0018, ADR-0030, ADR-0034, AI portions of ADR-0001, and product-specific assistant mechanics duplicated across product ADRs.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

The approved direction is that the app’s rules, not the AI model, control what an assistant can access and do. Depending on the product and its supported options, AI may run on the device, through an explicitly enabled Dutiva service or through an endpoint the person controls. Not all modes are available in all products. The detailed decision governs consent, safety, speech and action limits; it does not establish current availability.

The binding requirements follow. For current implementation, return to [Understanding Dutiva](../README.md).

## Decision

### 1. The core owns assistant rules

The portable core owns context assembly, memory permissions, conversation history, safety/crisis checks, filing, action proposals, autonomy enforcement, provider routing rules and audit records. Memory records carry provenance, scope, consent and expiry; a model-proposed memory remains a draft until the person confirms it unless a separately approved, narrow evidenced exception exists. Models and speech engines are replaceable runtimes or providers; they do not own product authority.

### 2. Three execution choices remain the shared pattern

Where a product enables an assistant, the person may choose among the supported execution modes:

- Dutiva-managed or product-hosted execution, when explicitly activated and justified;
- on-device execution, where capability and evidence permit;
- member-owned OpenAI-compatible endpoints or other explicitly supported endpoints.

Not every product must support every mode. Product records define which combinations are justified. Hosted AI remains off unless explicitly enabled under the applicable product and cost/operations decision.

### 3. Credentials and endpoints are tightly scoped

Dutiva provider credentials stay server-side. Member-owned keys remain vault-only, endpoint-bound, disclosed to the member and never synchronized to Dutiva. Endpoint use is explicit per assistant/product. Crisis/safety content must not be sent to external models or member-owned endpoints except through a separately approved safety design; fixed deterministic safety behavior happens before model execution.

### 4. Speech is device-first and member-initiated

Speech/listening is device-first where feasible. Audio is transient unless the member explicitly stores something through product behavior. Listening starts only through member initiation. The core owns routing and safety behavior, not the speech engine.

### 5. Voice-source contract

Voice behavior preserves the stable parts of the voice-source contract: exact voice identity, source ordering, one voice per call, exact speech-part contract, separation between core rules and runtimes, bilingual pronunciation behavior, and strict safety-voice source rules. Replaceable voice/model/runtime details are governed as implementation evidence rather than permanent architecture.

### 6. Member-owned speech is a narrow exception

Member-owned speech providers may be used only within explicit endpoint-bound vault-credential rules, clear provider disclosure and strict exclusions for safety voice/content. This narrow exception must not become general client-side provider-key storage.

### 7. Model files may be shared only as public pinned artifacts

Dutiva apps may share large public AI model files on the same device only when those files are public, pinned, content-addressed and hash-verified, with a minimal manifest. The shared store must never contain private data, credentials, preferences, telemetry, prompts, outputs or cross-product state.

### 8. On-device model architecture is durable; model versions are governed

On-device inference follows local runtime isolation, pinned downloads, integrity verification, memory/capability gates, token protection, unload/removal rules and unchanged core-owned prompt/history/safety behavior. Exact models, quantization, device thresholds and runtime packaging are replaceable implementation details.

### 9. Model change governance

Model/provider/runtime changes require pinned versions, golden evaluations, comparison against the prior approved version, canary or staged rollout where applicable, rollback and dated evidence. Silent model replacement is prohibited. Evaluations must measure task quality and safety behavior separately.

### 10. Assistant autonomy has explicit levels and ceilings

The four autonomy levels — off, suggest, prepare and act — remain the backbone. Action-kind ceilings constrain what may ever be automated. A model may propose; deterministic product/server/core authority decides and records. Money movement, external communication, security control changes, records visible to others and irreversible destructive actions receive the strictest treatment.

### 11. Proposal discipline

Prepared or autonomous actions use visible proposal queues, expiry, exact state, logs, undo where possible, quiet hours and deterministic enforcement. Retrying or batching must not create duplicate external effects. Unresolved exceptions — Press memory behavior, Library permanent deletion, Careers auto-apply, grouped proposals, organization ceilings and stale-access behavior — are not active blanket permissions; each requires explicit evidence or product-specific narrowing before use.

### 12. AI quality and safety are separate

Model quality may vary by provider/version. Safety, privacy, memory, credentials, action authority and audit enforcement remain deterministic and outside prompts. A stronger model never receives more authority merely because it is stronger. The operating rule is **model proposes, deterministic code disposes**: use a model only for open-ended natural language; anything that can be a rule, lookup, template or search remains deterministic.

Before adding a model-backed surface, it must pass five gates: genuinely open vocabulary, reproducibility/grounding plan, deterministic fail-safe behavior, authorization plus budget/logging controls, and evidence that deterministic implementation is insufficient.

## Boundaries and non-goals

- No model writes verdicts or executes authority directly.
- No cross-product assistant memory by default.
- No silent hosted-AI activation.
- No client-side storage of Dutiva provider credentials.
- No expansion of member-owned key exceptions beyond the recorded narrow mechanisms.
- No shared private cache or cross-product model-output store.
- No claim that on-device AI is universally available or sufficient.

## Evidence and activation gates

- Device/runtime capability gates must include memory, storage, thermal/performance and unsupported-device fallback evidence.
- Speech provider routing requires provider disclosure, credential isolation, safety-routing and fallback evidence.
- Model changes require golden evaluation/canary/rollback evidence before release.
- Autonomous or semi-autonomous actions require deterministic enforcement tests and product-specific threat evidence.
- Organization-facing assistant behavior requires tenant isolation and authorization evidence.

## Deferred or unresolved items

- Exact donor/consent/watermark/voice-release questions remain deferred until concrete evidence and legal/privacy review exist.
- Exact model/runtime choices are implementation decisions under model governance.
- Product-specific assistant identities and scope remain in product records.
- Hosted-AI activation remains a cost/operations/product decision, not assumed.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0001 | Inference/provider/open-question substance reconciled here. |
| ADR-0003 | Device-first/member-initiated/transient-audio/core-owned speech routing carried forward. |
| ADR-0004 | Stable voice-source contract carried forward; release/donor/watermark details deferred. |
| ADR-0012 | Member-owned endpoint, vault credential, crisis exclusion and storage-choice principles absorbed. |
| ADR-0014 | Narrow own-speech-provider mechanism carried forward. |
| ADR-0015 | Execution-choice mechanics absorbed into shared AI pattern. |
| ADR-0016 | On-device architecture carried forward with controlled model governance. |
| ADR-0018 | Shared AI execution backbone carried forward with amendments. |
| ADR-0030 | Public-model-only shared store exception carried forward substantially intact. |
| ADR-0034 | Autonomy/action-authority backbone carried forward with exceptions narrowed or deferred. |
