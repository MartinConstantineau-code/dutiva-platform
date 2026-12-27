# Devin: Wellness's Supabase backend

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

Verify and finish Wellness's live backend rollout for the native app. The
memory vault, housekeeping, APNs/FCM send paths, streaming `portal-voice`
parts implementation and AI cost-control machinery now exist. Do not redo
them merely because the older prompt listed them. The remaining work is
live evidence, native end-to-end verification, founder-configured secrets,
and any mismatch fixes.

## Repositories

- `dutiva-canada/wellness` (write): migrations, `mira-chat`,
  `community-submit`, `portal-embed`, `portal-voice`, `portal-notify`,
  `docs/CANONICAL_FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): the contract, in the core's
  Wellness modules (`mira.rs`, `checkin.rs`, `guide.rs`, `memory.rs`,
  `community.rs`, `notes.rs`, `media.rs`, `library.rs`, `practice.rs`,
  `journal.rs`, `habits.rs`, `voice.rs`, `live.rs` and others the grep
  finds); `docs/wiki/Wellness-App.md`, `docs/wiki/Voice.md`,
  `docs/wiki/Memory-and-AI.md`, `docs/plans/mira-avatar.md`; ADR-0003,
  ADR-0004, ADR-0005, ADR-0006, ADR-0011, ADR-0012, ADR-0014.

## Where it stands (2026-12-06)

- `portal_memory_items` and `portal_memory_context` are live since
  2026-11-20; `mira-chat` reads the vault.
- Migrations `20261124000000_portal_memory_housekeeping_cron` and
  `20261124000001_portal_device_tokens` were applied 2026-11-28; the
  memory housekeeping cron exists and device tokens are owner-scoped.
- `portal-notify` implements fixed-text web push, APNs and FCM, pruning
  dead endpoints/tokens. The platform apps implement token registration;
  native channels remain inactive until the founder sets `APNS_*`/`FCM_*`
  secrets, supplies Android's client Firebase configuration, completes
  iOS signing and verifies a live wake on hardware.
- `portal-voice` implements `action: "speak"` with `format: "parts"` as
  an NDJSON stream of exact speech parts, bounded by sentence/total
  deadlines and a one-voice rule. It still needs the production
  voice-engine host and secrets.
- The AI provider chain includes consent-gated rungs, OpenRouter
  `provider.data_collection: "deny"` routing preferences, telemetry
  without bodies, priced cost estimates, usage allowances and monthly
  ceiling machinery. Cloud provider rows remain disabled and Dutiva cloud
  AI is off under ADR-0018.
- A memory kept in the native app reaching Mira in a real member turn has
  not been watched end to end.

## Work, one merge request each

1. **Contract audit refresh.** Compare every `portal_*`, `community_*`
   and `member_standing` table plus every function action the core calls
   with the backend implementation. Produce one table: call, implemented,
   live-verified, missing or mismatch, and the serving file. Fix real
   mismatches only.
2. **Native memory end-to-end evidence.** With a founder-approved test
   member, keep a memory in the native app, verify sync into
   `portal_memory_items`, verify it appears in `portal_memory_context`
   only when confirmed/consented/unexpired, then watch one Mira turn.
   Test edit, consent withdrawal and tombstone propagation. Clean up
   synthetic rows.
3. **Housekeeping verification.** Prove expired rows and stale drafts are
   tombstoned by `portal_memory_housekeeping` on local/scratch first;
   then record the live cron's next successful outcome without exposing
   member content.
4. **Push activation checklist.** Verify token insertion/deletion RLS,
   fixed-text payloads, dead-token pruning and web-push regression.
   Native token collection is implemented in the platform; this backend
   session verifies the server contract, lists the exact `APNS_*`/`FCM_*`
   founder secrets and records live-send evidence once they exist.
5. **Voice activation checklist.** Test `format=parts` against a fake
   engine: sentence splitting, stream order, exact captions, voice id,
   refusal codes, deadlines and safety behaviour. List the founder's
   voice-host secrets. Do not choose or enable June's production engine
   without the founder's production-engine decision.
6. **Cloud re-enable preparation only after the legal/consent gate.**
   Confirm prices, allowance/ceiling values, unreadable-spend refusals,
   eval results for the candidate route, consent copy naming the
   aggregator, and rollback. Do not enable a provider row in this
   session.
7. **RLS enumeration and founder actions.** Keep the enumeration test
   current across memory, device tokens, community and notes; list exact
   deployment, secret and verification commands for the founder.

## Rules that bite here

- Every community post goes through `community-submit` and gets the
  server's verdict; a crisis hold returns the support card.
- Safety is never invite-only and never paid for; a crisis turn never
  reaches a model.
- Wellness and HR are never joined; no carried memory reaches HR.
- Push and voice wires carry fixed or member-initiated content only as
  their ADRs permit; secrets stay in function env, never in clients.

## Done

`supabase db reset`, function tests and RLS tests pass; the audit table
has no unexplained "missing"; rollout evidence distinguishes implemented,
deployed and live-verified; founder actions are listed exactly.
