# Transitional app audit — KindBudget, Nova and standalone GenAI

**Status:** draft research input, 2026-12-29; not approved product scope or implementation authorization  
**Next review:** before relying on it for implementation decisions beyond the Économie slice-one plan  
**Scope:** static architecture/migration audit of `apps/kindbudget`, `apps/nova` and `apps/genai` at `main` after the ADR/documentation migration.  
**Method:** source, README, manifest, dependency and selected implementation review. No production service, live Firebase/Drive/Gemini behavior, real-device rendering or full build validation was exercised.

## Verdict

**Start with Dutiva Économie, but only as a narrow vertical slice.** Do not attempt a whole-app KindBudget rewrite first. The safest first slice is the exact-money budgeting ledger: encrypted local storage, backup/restore, product isolation, shared design/l10n and a thin Flutter client over a Rust core. Leave AI coach, cloud sync, Google/Firebase continuity, receipt/media capture and provider integrations out of the first slice.

Post-audit founder review broadened the approved slice-one scope to include the seven optional member-facing input/export/platform conveniences described in the Économie plan. This audit remains the sequencing rationale and risk analysis; the plan’s amended scope and batch gates govern implementation review.

**Do not start with Intelligence as the first implementation migration.** Nova contains more product breadth, but its current server/sync/model-action architecture is much further from ADR-0045/0046/0047 and would force several hard platform decisions at once. Intelligence should be the second major migration track after the Économie slice proves the common local-first migration pattern.

**Do not migrate standalone GenAI as a product.** Treat it as reference/prototype code for local inference, encrypted backup and Android implementation details only. ADR-0056 already rules out a separate shipping GenAI product.

**AI remains central across the ecosystem.** This recommendation is not a retreat from AI. ADR-0047 makes assistant behavior, memory, provider governance and deterministic action authority cross-cutting platform concerns. The sequencing recommendation only means the first migration slice should prove the data/core/client migration pattern before the highest-risk assistant-authority migration; AI-capable product slices should follow once those shared primitives are designed correctly.

## Comparative scorecard

| Dimension | KindBudget → Économie | Nova → Intelligence | Standalone GenAI |
|---|---|---|---|
| Product boundary | Clear: budgeting/personal finance | Broad and still undefined: general assistant | Redundant prototype, not a product |
| Target-architecture alignment | **Medium-high conceptually**, low structurally | **Low-medium** | Low-medium as reference code |
| Local encrypted storage | SQLCipher Room document store; strong documented invariants | SQLCipher Room local persistence | SQLCipher Room local persistence in ported draft stack |
| Sync direction | Strong encrypted `dosync/1` object-sync design, but Kotlin/Drive-specific | Plaintext JSON server sync; not acceptable as target | Plaintext Firestore conversation sync; not acceptable as target |
| Managed-backend dependence | Firebase Auth/Firestore/Firebase AI plus optional Google Drive | Express/Gemini server; less managed-database lock-in but noncompliant server design | Firebase Auth/Firestore plus client-packaged Gemini key path |
| AI/action authority | Some deterministic validation/confirmation around coach actions, but not platform core enforcement | Model/server tools directly produce memory/actions/routines; no ADR-0047-grade deterministic authority | Thin model wrapper; no meaningful authority model |
| Exact money discipline | Strongest asset: integer cents/basis points, exact migration and broad behavior tests | Not applicable | Not applicable |
| Bilingual/accessibility readiness | Best of the three: Android `values-fr-rCA` exists and calm design docs are explicit | Primarily English implementation; no shared `{en,fr}` catalogue | Primarily English implementation; no shared `{en,fr}` catalogue |
| Platform coverage | Android-only useful implementation | Web/PWA plus Android, but wrong structural stack | Android implementation plus copied inference runtime assets only |
| Automated evidence | **Strongest:** 42 unit-test files, 6 Android-test files, broad domain/repository/sync coverage | 3 unit-test files, 2 Android-test files | 5 unit-test files, 3 Android-test files |
| Migration complexity | **High**, but decomposable | **Very high**, because product scope and core authority are unresolved | Low to discard as product; moderate to mine capabilities |
| Recommended role | Primary migration input for Économie | Primary product/UX reference for Intelligence | Reference/prototype only |

Approximate source size, excluding generated/build directories: KindBudget has about 68.8k lines of Kotlin; Nova has about 10.8k lines of TypeScript/TSX plus 10.6k lines of Kotlin; standalone GenAI has about 4.0k lines of Kotlin. These are directional size indicators, not complexity measurements.

## KindBudget audit

### Strengths worth preserving

1. **The local-first ownership model is directionally strong.** A fresh install can use a device-local owner; Google sign-in is not required; cloud sign-out does not erase local access; owners are not silently merged (`apps/kindbudget/docs/local-first-architecture.md`, lines 3-22).
2. **The local system of record is close to the target concepts.** It uses SQLCipher-backed local documents, a durable same-transaction mutation outbox, processed-operation markers, conflict evidence and sync state rather than live database-file synchronization (`local-first-architecture.md`, lines 24-42).
3. **Exact money is unusually well disciplined.** Current payloads use integer cents and basis points, with conversion confined to input/display/prompt/CSV/legacy boundaries and fail-closed migration for fractional cents (`local-first-architecture.md`, lines 44-56).
4. **The encrypted object-sync design is a valuable reference.** `dosync/1` uses immutable encrypted operation batches, exact operation IDs, atomic groups, device registration, revocation, conflict preservation and snapshot compaction over user-owned object storage (`local-first-architecture.md`, lines 58 onwards).
5. **The domain behavior evidence is comparatively deep.** Tests cover exact budget transfer atomicity, transaction lifecycle, cash-account balances, recurring rules, reversals, undo/redo, idempotency, reset behavior, local/Firestore contract equivalence and payday/forecast semantics (`local-first-architecture.md`, lines 297-314).
6. **The calm/neurodivergent product direction fits Dutiva.** The product is already intentionally low-stimulation and has Canadian French resources.

### Non-compliant or risky parts

1. **It is structurally the wrong architecture.** Domain rules, repositories, sync and AI orchestration are Kotlin/Android implementation, not `dutiva-core`; the UI is Compose rather than a thin Flutter client using shared platform packages.
2. **Firestore remains a plaintext managed-database path.** `KindBudgetRepository` reads and writes user financial records directly through Firestore (`apps/kindbudget/app/src/main/java/com/example/data/KindBudgetRepository.kt`). Even with user-scoped rules, this is not ciphertext-or-nothing and cannot become the target sync architecture.
3. **Firebase AI and Google services are deeply embedded.** Hundreds of Kotlin references touch Firebase/Google paths; the migration must not expand or copy this dependence.
4. **The product surface is broad.** Canadian tax/planning, registered accounts, payday workflows, forecasts, goals/debts, coach, receipt/media extraction, Smart Drop, widgets, reminders and accessibility behavior are all intertwined. A whole-product first migration would be too large.
5. **AI money handling needs careful boundary treatment.** Structured model output uses numeric dollar fields before deterministic validation/conversion. This may be acceptable as a model boundary, but it is not evidence that the core money invariant is satisfied; exact integer conversion must remain outside the model.
6. **Browser support is absent.** The useful implementation is Android-only, while the target expects browser/app adaptivity.

### Migration meaning

KindBudget is the best input because its **domain invariants are close** even though its implementation stack is wrong. The correct migration is selective extraction and evidence-preserving porting, not mechanical Kotlin reuse.

Recommended first slice:

1. exact-money accounts, categories, transactions, recurring rules and transfer atomicity;
2. encrypted local structured storage in the platform core;
3. export/encrypted backup restore before cloud sync;
4. bilingual calm Flutter shell;
5. no AI coach, no Firestore, no Google sign-in, no bank/provider integration and no cross-device sync in slice one.

## Nova audit

### Strengths worth preserving

1. **Broad assistant product exploration is valuable.** Nova covers chat, memory, documents/RAG, voice, reminders/routines/briefings, notifications, widgets, local inference, local servers, cloud fallback, web/PWA and Android.
2. **On-device/local-first inference direction is real implementation experience.** LiteRT-LM, public model download, encrypted local persistence, explicit backup/restore and local vision handling are useful references.
3. **Server-side Dutiva-managed Gemini credentials are better than client-packaged credentials.** The web/server path keeps `GEMINI_API_KEY` in the server environment.
4. **The dual web/Android exploration exposes real product requirements.** Even if React/Express/Compose are not the target stack, the feature inventory is valuable.

### Non-compliant or risky parts

1. **The sync server is not acceptable target architecture.** `apps/nova/server.ts` derives the user namespace directly from the unauthenticated `x-nova-user` header (lines 532-535), stores per-user JSON files as plaintext (lines 538-552), and exposes pull/push endpoints that read/write those plaintext snapshots (lines 675-695). A copied sync code may act as a practical bearer secret, but that does not make the payload encrypted, paired, cryptographic or server-safe.
2. **Automation data is server-plaintext.** Reminders, routines, briefings, wellbeing/mood state, memories and document content can be stored server-side in plaintext JSON.
3. **Model-action authority is incompatible with ADR-0047.** Server-side model tools can directly produce memory/actions/reminders/routines and client actions; there is no core-owned deterministic proposal queue, hard action ceilings or evidence-gated approval model.
4. **Conflict semantics are not the target exact protocol.** Server merge behavior is snapshot/union/last-updated oriented rather than exact operation IDs, durable outbox, payload binding and atomic commits.
5. **The implementation stack is structurally wrong.** React/Express/TypeScript plus Kotlin/Compose does not become compliant merely because it is portable; target architecture requires Rust core rules and thin Flutter/native clients.
6. **The scope is too broad for a first migration.** Chat, memory, voice, vision, documents, reminders, routines, notifications, local/remote inference, web/Android, widgets and automation each carry separate safety and evidence requirements.
7. **Bilingual behavior is not platform-grade.** There is no shared `{en,fr}` catalogue or evidence of complete bilingual coverage.

### Migration meaning

Nova is a rich **reference implementation**, not a safe base to evolve incrementally into Intelligence. The correct migration will reuse product knowledge and selected local-inference/backup techniques while replacing sync, memory, action authority, identity/pairing and server responsibilities.

Intelligence should wait until a small Économie migration has proven the common platform pattern, unless you explicitly choose to prioritize the harder assistant-authority platform first.

## Standalone GenAI audit

### Strengths worth preserving

1. **Small, readable reference surface.** It is much easier to understand than Nova.
2. **Useful local-inference reference.** Its `OnDeviceEngine.kt` and Nova's are approximately 96.4% line-similar, and the two apps carry byte-identical LiteRT/WebGPU binary artifacts. This is duplication to consolidate, not two independent implementation truths.
3. **Encrypted local backup/restore reference.** The ported draft stack includes SQLCipher and passphrase-based encrypted backup behavior.
4. **Clear evidence of what not to ship.** It demonstrates the smallest assistant wrapper and therefore clarifies why Intelligence needs stronger memory/action/product boundaries.

### Non-compliant or risky parts

1. **Client-packaged Gemini key path is explicitly wrong for Dutiva-managed inference.** `GeminiService.kt` reads `GEMINI_API_KEY` from `BuildConfig` (lines 29-52). Dutiva-managed provider credentials must stay server-side under ADR-0047.
2. **Firestore conversation sync is plaintext.** `CloudSync.kt` writes conversation titles and message text directly into Firestore (lines 52-84) and pulls them back in plaintext (lines 87-110).
3. **No meaningful assistant authority model.** It is a chat/inference wrapper, not an ADR-0047 assistant product.
4. **Not a shipping product.** ADR-0056 already decides this.
5. **Duplicated large binaries.** Nova and GenAI each carry the same four WebGPU WASM artifacts and same `litertlm.aar`; together this is roughly 50 MB of duplicated preservation weight, not necessarily correct platform distribution.

### Migration meaning

Use GenAI only as a reference for inference/download/backup details. Do not invest in migrating its product shell, Firebase sync or client-key behavior.

## Cross-cutting findings

1. **None of the three is close to compliant as-is.** All are useful inputs, but none should be treated as a base application to rebrand.
2. **KindBudget is closest at the data/concurrency invariant level**, despite being large and Firebase-heavy.
3. **Nova is closest at the assistant feature-discovery level**, but farthest at the safety/server-authority level.
4. **GenAI is mostly redundant with Nova.** Its unique value is simplicity and reference clarity, not a separate migration path.
5. **Documentation needs a small truth correction.** `docs/wiki/Imported-personal-apps.md` still says the KindBudget and GenAI draft pull requests “were not merged by this transfer” and frames them as future work, while later validation and Git history show their consolidated draft stacks were ported into `main`. That wiki page should be corrected before implementation planning relies on it.
6. **Large binary distribution needs a later decision.** The duplicated WASM/AAR artifacts are preserved inputs, not approval to distribute them this way in platform products.

## Recommended migration order

### 1. Économie vertical slice first

Scope: exact-money ledger, encrypted local store, backup/restore, bilingual/calm Flutter shell, product isolation, no cloud/AI/provider integration.

Why first:

- narrowest meaningful product boundary;
- strongest existing exact-money and local-first evidence;
- tests and domain invariants can be ported incrementally;
- avoids making assistant autonomy the first platform-critical migration problem.

### 2. Intelligence second

Scope to define only after Économie slice one: chat/memory/local inference/proposal authority/pairing/sync boundaries.

Why second:

- requires ADR-0047-grade deterministic authority infrastructure;
- Nova’s server/sync model must be replaced rather than adapted;
- product scope is still too broad and overlaps memory/assistant behavior in other products.

### 3. GenAI never as a standalone migration

Use it as reference code only; archive or freeze it once the useful inference/backup knowledge is captured.

## Immediate next decision

Recommended next artifact: **an exact Économie slice-one migration plan**, including source extraction inventory, Rust core boundary, data model, validation gates, explicit exclusions and rollback/evidence requirements.

Before or alongside that plan, apply the small wiki correction about the already-ported draft stacks so current implementation truth is not stale.
