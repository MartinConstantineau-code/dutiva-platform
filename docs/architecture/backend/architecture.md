# Backend target architecture

**Status:** active explanatory target architecture (reconciled 2026-12-29)
**Authority:** [ADR-0045](../../adr/0045-local-first-storage-backend.md), [ADR-0046](../../adr/0046-identity-privacy-security.md), [ADR-0048](../../adr/0048-pricing-cost.md) and the product ADRs control. This is not operational or decision truth.
**Package:** [Backend architecture index](README.md)
**Migration:** [Supabase migration plan](../../plans/supabase-migration.md)
**Related:** [Integrated platform target](../target.md) · [Library pilot](../../plans/library-pilot.md) · [Historical migration audit](supabase-migration-audit.md)

This is the direction for services outside the device. Dutiva aims to use small, product-specific services for real shared needs rather than depend on one provider. See [the current services](../../wiki/Backend.md) for implementation status.

## More technical details

## Contents

- [1. Architecture in one paragraph](#1-architecture-in-one-paragraph)
- [2. Trust zones](#2-trust-zones)
- [3. Authority model](#3-authority-model)
- [4. Backend capabilities](#4-backend-capabilities)
- [5. Bring-your-own-cloud profiles](#5-bring-your-own-cloud-profiles)
- [6. Synchronization contract](#6-synchronization-contract)
- [7. Identity and sign-in](#7-identity-and-sign-in)
- [8. Data classification](#8-data-classification)
- [9. Product fit](#9-product-fit)
- [10. Engineering rules](#10-engineering-rules)
- [11. Verification architecture](#11-verification-architecture)
- [12. Non-goals](#12-non-goals)
- [13. Decisions still needed](#13-decisions-still-needed)

This document explains the accepted backend direction: independent products,
encrypted personal vaults, a portable Rust rulebook and replaceable backend
capabilities. It is the reading entry point for the backend target, not
another set of decisions. The [backend wiki](../../wiki/Backend.md) records
current implementation, including Supabase compatibility projects and local
portable preparation. [ADR-0045](../../adr/0045-local-first-storage-backend.md)
supersedes archived ADR-0040; earlier audit recommendations are historical.

## 1. Architecture in one paragraph

The encrypted product vault on the member's device is the center. The Rust
core owns domain rules, local storage, extraction, memory, inference routing,
outbox ordering, conflict evidence and synchronization semantics. Backend
services are replaceable capability providers: encrypted object storage,
sync transport, identity, verdict/control plane, public distribution,
notifications, billing and multi-user coordination. Members or organizations
may bring those capabilities under their own cloud where the capability
permits it. Dutiva-managed databases are small, constrained coordination
services used only where a managed neutral control plane is genuinely
required. [ADR-0048](../../adr/0048-pricing-cost.md) governs infrastructure
cost: paid services are optional, replaceable convenience choices. Supabase
is one compatibility/managed adapter, not the platform's architecture.
PostgreSQL serves genuinely shared state and durable jobs; new small control
planes default to Go, with Rust for protocol-critical reuse and existing
TypeScript retained where migration is unjustified (ADR-0045).

## 2. Trust zones

```text
┌────────────────────────────────────────────────────────────────┐
│ Device / browser vault                                         │
│ plaintext private data · encrypted local vault · local search  │
│ extraction · memory · outbox · crisis rules · device inference │
└───────────────┬────────────────────────────────────────────────┘
                │ versioned protocol; ciphertext by default
┌───────────────▼────────────────────────────────────────────────┐
│ Sync and storage plane                                         │
│ member-owned cloud · organization-controlled cloud · optional  │
│ Dutiva-managed convenience adapter                             │
│ operation envelopes · receipts · revisions · tombstones        │
└───────────────┬────────────────────────────────────────────────┘
                │ only when the capability requires it
┌───────────────▼────────────────────────────────────────────────┐
│ Control plane                                                  │
│ managed or organization-operated                               │
│ multi-user state · verdicts · audit · entitlement · abuse caps │
└────────────────────────────────────────────────────────────────┘
```

The important boundary is not "cloud versus no cloud". It is **who can read,
who can order, and who can decide**. These planes are logical capability
boundaries, not a mandatory network chain; local-only products may omit both
remote planes. An organizational workflow may use its control plane directly.

## 3. Authority model

| Authority | Meaning | May be held by | Must not do |
|---|---|---|---|
| Content authority | What plaintext says and means | The local vault/core, under the member's control | A ciphertext host is not authorized to read or decide plaintext meaning |
| Ordering authority | Which opaque write is admitted first and which revision it receives | A protocol-correct sync service | Ordering is not evidence of truth, legality, balance or consent |
| Verdict authority | Who may commit an authoritative shared or external outcome: settlement, compliance, findings, entitlements, execution results | A reviewed control plane operated by the responsible organization or Dutiva | A client or ordinary sync transport must not write these verdicts |

The distinction in ADR-0045 preserves server authority over consequential
shared/external outcomes without making a server necessary to calculate or
commit private local records. A deterministic personal ledger may calculate
its own balance; a regulated or shared settlement remains a control-plane
verdict. Ordering and receipts cannot certify the truth of encrypted content.
Every shared capability names its authority and its failure/degraded behavior.

## 4. Backend capabilities

| Capability | Default target | Managed database permitted? | Notes |
|---|---|---|---|
| Personal records and memory | Local vault; optional encrypted sync | Only ciphertext metadata if hosted sync is offered | Plaintext is never required for storage or sync |
| Search, extraction, embeddings | Device | No | Server cannot search ciphertext it cannot read |
| Inference | Device first; member-owned endpoint by choice | Minimal gateway state only if explicitly activated | Hosted AI remains operationally off under ADR-0047 |
| Object/blob storage | Member-owned S3-compatible storage or local files | Optional managed encrypted-object ledger | Provider stores ciphertext only |
| Multi-device sync | Member-controlled sync endpoint where possible | Small ordering/receipt service may be managed | Exact retry and revision semantics are mandatory |
| Backup/restore | Export file, member storage, encrypted object storage | Optional ciphertext backup metadata | Recovery keys/codes never arrive unwrapped |
| Identity/session | Accountless where feasible; product-local otherwise | Minimal account index may be managed | No cross-product identity graph by default |
| Verdicts and audit | Organization-controlled where the organization owns the workflow; Dutiva-managed when Dutiva is the neutral authority | Yes, within reviewed limits | The verdict authority must be explicit per product |
| Billing/entitlement | Store/Stripe verification plus product-local entitlement state | Yes, narrowly | Device/own-cloud usage is not metered as Dutiva cost |
| Community/shared social state | Managed or federated coordination service | Yes, because several writers share one state | Public/shared content is a separate data class from private records |
| Public distribution | Static/public content service or object storage | Usually no database requirement | Public pages should not depend on private backend availability |
| Notifications | Fixed-text wake signals only | Minimal token registry if push is offered | Products may omit push rather than centralize content |

## 5. Bring-your-own-cloud profiles

These are deployment profiles, not vendor commitments.

### Profile A: encrypted object storage

For large ciphertext artifacts: Library chunks, encrypted backups, sealed
exports and content-addressed media.

- S3-compatible API is the first portable shape because Library already
  uses it for member-owned storage under the direction consolidated in ADR-0055.
- Objects are encrypted before upload; object names avoid plaintext titles,
  filenames, notes and search terms.
- Credentials live in the product vault and are endpoint-bound.
- Signed URLs, when used, are short-lived and never handed to a redirect
  target.
- Object storage alone is not a transactional sync database. Multi-device
  writes need either Profile B or a managed ordering service.

### Profile B: member/organization-controlled sync endpoint

For multi-device synchronization of encrypted operation envelopes.

- HTTPS for network-reachable member endpoints. Plaintext HTTP is limited to
  loopback local/test fixtures; a private-network plaintext binding may exist
  only behind TLS termination as deployment-internal upstream, never as the
  client-visible credential-bearing endpoint.
- Implements the same versioned operation/revision/receipt/tombstone
  protocol as every other sync adapter.
- May be a small service beside object storage, a NAS application, a home
  server, a cloud VM, or an organization-operated endpoint.
- The member/organization operates availability, backup and patching; the
  product must say so plainly.

### Profile C: organization-controlled control plane

For business products where the organization is entitled to own the audit
and operational record.

- The organization controls deployment, backup, access and retention.
- Dutiva ships a supported versioned control-plane package or configuration;
  no customer-specific fork.
- Dutiva-managed support access is explicit, time-bounded and logged where
  legally permissible.
- Employee/member rights, export and erasure workflows remain product
  requirements even when the organization operates the control plane.

### Profile D: Dutiva-managed constrained coordination

For features that need Dutiva-operated neutrality or abuse control.

- Uses the smallest managed service that satisfies the capability.
- Follows [ADR-0048](../../adr/0048-pricing-cost.md): documented quota and cost ceilings, a viable zero-cost product configuration, and an explicit choice before substituting paid convenience.
- Stores the minimum plaintext metadata, or ciphertext-only envelopes where
  possible.
- Has a documented degradation path when quota/cost is reached.
- Has an export and retirement path; no provider tier is a moat.

## 6. Synchronization contract

The portable sync contract keeps the invariants already proven in the current
backend while removing Supabase-specific assumptions:

1. **Local write first.** The local row and its outbox operation commit in
   one encrypted-store transaction before any network use.
2. **Durable operation identity.** The operation id is generated before the
   first network call and survives crashes.
3. **Exact retry.** The same canonical operation and durable identity never
   apply twice. Return the recorded outcome when authorized; revocation,
   rate limits or other protocol refusal boundaries may prevent retrieval,
   not justify creating a replacement operation.
4. **Altered identity fails closed.** Reusing an operation id with different
   bound facts is a stable conflict. Use the product's specified refusal
   code (for example, `key_conflict` in existing compatibility surfaces and
   `operation_conflict` in DLS1).
5. **Server/admission ordering.** A sync service assigns ordering evidence;
   device clocks are never authority.
6. **Compare-write where shared mutable rows exist.** Stale base revisions
   are conflicts, never silent overwrites.
7. **Tombstones.** Deletes propagate as content-minimized deletion evidence.
8. **Bounded envelopes.** Request and response bodies have transport byte
   ceilings before parsing.
9. **Stable refusal codes.** Retriable uncertainty, conflicts, validation
   refusal and rate limiting remain distinguishable.
10. **No redirect laundering.** Credentialed or content-bearing calls refuse
    redirects.
11. **Content ciphertext.** The transport does not need plaintext personal
    content to order or replicate it. Plaintext domain invariants are validated
    in the core before sealing; the service validates only envelope shape,
    authority and accounting metadata.
12. **Failure honesty.** A lost response is uncertainty, not permission to
    repeat a consequential act or claim success.

A Supabase implementation of these rules is an adapter. A member-controlled
implementation is another adapter. Product rules consume the applicable
versioned contract, not the adapter. Each data class needs a deterministic
conflict strategy, a user-visible unresolved state where needed, and a
retention/resynchronization policy for stale or long-offline devices.

## 7. Identity and sign-in

Accountless local use becomes the baseline wherever the product can provide
value without shared state. Sign-in is then a capability choice:

- **member/organization-controlled identity** where they operate the backend;
- **product-local managed identity** where hosted sync or a managed control
  plane needs one;
- **no standing central cross-product identity target**; any future
  product-specific identity capability must satisfy ADR-0046's pairwise
  identifier and no-data-consolidation safeguards and must never appear as a
  hidden consequence of backend consolidation.

Product-local identity data remains minimized: credential/authentication
state, authorization role, audit times and recovery state. It must not become
a product analytics graph.

## 8. Data classification

| Class | Examples | Backend rule |
|---|---|---|
| Private plaintext | Journal, memories, assistant conversations, HR employee notes, files, titles, extracted text | Never sent unless the specific feature requires and discloses it; otherwise ciphertext/local only |
| Private ciphertext | Library chunks, encrypted backups, sealed sync payloads | May be stored on member-owned or managed object storage |
| Sync metadata | Operation ids, revisions, sizes, timestamps, tombstone markers | Minimized; retention explicitly decided |
| Organization operational data | tasks, workflows, compliance records, findings | Control-plane access according to product role; encryption/confidentiality reviewed per product |
| Public/shared content | community posts, public newsroom pages, job postings | Separate consent/data class; not mixed with private records |
| Credentials/keys | member cloud keys, provider keys, device keys | Vault-only or server-secret-only; never synced or logged |
| Telemetry | cost/token counts, availability metrics | Content-free and product-scoped; no cross-product stable identifier |

## 9. Product fit

| Product | First target shape | Hard backend questions |
|---|---|---|
| Library | Approved backup-first local vault + encrypted object storage + portable PostgreSQL/DLP1 endpoint | Credential custody, recovery/revocation, metadata/retention, provider and integration evidence |
| Wellness | Local vault + device/own inference + optional encrypted sync | Community, listeners/moderation, push, paid hosted convenience |
| Invest | Local vault + deterministic local evaluation + encrypted sync | Market-data distribution, audit/verdict requirements, portfolio shared state if any |
| Careers | Local profile/applications where possible + organization/job-board control plane | Employer-facing application state, external application agent, anti-abuse |
| HR | Organization control plane or managed control plane | Employee data rights, legal audit, organization deployment model |
| Press | Organization control plane/local drafts + public distribution | Shared newsroom workflow, public publishing, abuse control |
| Ops | Organization control plane/local records | Multi-user finance/governance verdicts and audit |
| Sentinel | Local/organization-controlled security estate data where possible | Managed scanning authority, evidence integrity, abuse prevention, customer deployment |
| Économie (consolidation target) | Local exact-money ledger + encrypted logical backup/restore; slice one has no server or sync | Later provider/sync needs require separate evidence |
| Intelligence (consolidation target) | Separate local-first assistant and memory vault; device/own execution under ADR-0047 | Migration, autonomy, consent and provider evidence; no hidden hosted dependency |

The two consolidation targets follow [ADR-0056](../../adr/0056-product-consolidation.md);
they do not imply the imported implementations already conform. The table is
not migration order or a commitment that every product can reach the same endpoint. Business products may remain control-plane-centric while
still becoming backend-neutral and less Supabase-dependent.

## 10. Engineering rules

1. Product domain rules stay in the Rust core; adapters transport and
   authenticate but do not invent rules.
2. Backend-neutral interfaces live beside the core's `Remote` abstraction;
   Supabase details stay inside the Supabase adapter.
3. Every backend capability declares whether it is local, member-owned,
   organization-controlled or Dutiva-managed.
4. Every feature states its offline, accountless, own-cloud and managed-cloud
   behavior in both languages.
5. The core never stores member-owned cloud credentials in plaintext outside
   the vault, never syncs them and never sends them to another endpoint.
6. No hidden fallback to Dutiva infrastructure. A fallback is a separate
   visible choice.
7. Managed services are replaceable and follow ADR-0048. A provider tier is
   an operational configuration, not a privacy or availability guarantee.
8. Every adapter for a given protocol passes its applicable shared
   conformance suite, including crash recovery, exact retry, corruption,
   conflict, tombstone, erasure and redirect tests.
9. Export and local deletion work without backend availability. Remote
   erasure is exact-retried and honestly reported when incomplete.
10. Push notifications carry wake signals or fixed text only.
11. Public content distribution must not require access to private sync or
    control-plane databases.
12. Documentation, privacy notices and store disclosures must distinguish
    local, own-cloud, organization-controlled and Dutiva-managed processing.

## 11. Verification architecture

The conformance suite is the migration's safety rail:

- **protocol golden tests:** canonical operation envelopes, fingerprints,
  error codes and version negotiation;
- **adapter contract tests:** exact retry, altered-operation conflict,
  admission ordering, tombstones, bounded bodies and redirect refusal;
- **ordering-host adversarial drills:** withheld operations, rolled-back
  revision evidence and forked device views are tested against the
  profile's explicit threat model, with detected failures, fail-closed
  behavior and unresolved detection limits recorded separately;
- **crash drills:** operation id written but network never attempted,
  request sent but response lost, response received but local acknowledgement
  crashed, partial object upload, interrupted rewrite;
- **security tests:** wrong key/ciphertext failure, endpoint substitution,
  redirect substitution, token leakage in logs/URLs, cross-product namespace
  isolation;
- **data-rights tests:** export completeness, local wipe, remote erasure,
  receipt finish after sign-out, member/organization boundary;
- **operational tests:** quota and budget ceiling simulation, managed-service
  outage, member endpoint outage, version skew and rollback; recovery/service
  objectives are product-specific.

ADR-0046 owns the key-lifecycle, threat and browser-vault boundaries; test
real native/browser recovery, credential revocation and supported fallback.
Each product’s protocol and threat evidence must state detection limits and
recovery behavior rather than claiming a malicious host can always be
detected. [Library conformance](library-sync-conformance.md) records the
scope and limits of current disposable endpoint evidence.

No adapter is production-capable because it compiles; it is capable because
it passes the shared evidence suite and the product's own domain gates.

## 12. Non-goals

- Building a custom database, cryptography scheme or identity protocol.
- Treating object storage as a transactional database.
- Moving all products off Supabase on one date.
- Consolidating products into one cheaper backend.
- Claiming that member-owned cloud is automatically safer; the member or
  organization operates it and carries that availability/security burden.
- Removing managed services where they are the honest way to provide
  multi-user coordination or a neutral verdict.

## 13. Decisions still needed

The first full bring-your-own-cloud profile is settled by
[ADR-0055](../../adr/0055-library.md#8-first-portable-backend-pilot): Library
backup/restore first, then immutable encrypted objects plus a small portable
PostgreSQL sync endpoint with DLP1 pairing. The protocol and its conformance
suite exist; local evidence does not prove production readiness.

Do not reopen those decisions. Use the [Library pilot plan](../../plans/library-pilot.md)
for outstanding credential-custody, metadata, retention, provider and
integration work, and the [migration plan](../../plans/supabase-migration.md)
for later capability/product sequencing. Product-specific control-plane
authority, plaintext exceptions and recovery/service objectives must be
established before their activation. Details and evidence belong to the
respective contract, plan or validation record, not duplicated here.
