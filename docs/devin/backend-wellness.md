# Devin: Wellness's Supabase backend

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

Close the server work the native Wellness app waits on: push over APNs
and FCM in `portal-notify`, the memory vault's housekeeping scheduled,
`portal-voice`'s speak action, AI gateway spend caps, and a contract
audit of everything the core calls.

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

## Where it stands

`portal_memory_items` and `portal_memory_context` are live (2026-11-20);
`mira-chat` reads the vault. `portal_memory_housekeeping` is not
scheduled. Anyone may sign up; the cloud AI (Mira's server turns, the
server voice, embeddings, bot replies) is invite-only, decided on the
server. Safety is never invite-only and never paid for.

## Work, one merge request each

1. **Contract audit**: every `portal_*`, `community_*`, `member_standing`
   table and every function action the core calls, present or missing,
   with the file that serves it.
2. **Housekeeping scheduled**: `portal_memory_housekeeping` on `pg_cron`,
   expiring records past their expiry and drafts never confirmed, with a
   test. Provenance, scope, consent and expiry are kept on every record.
3. **`portal-notify` on APNs and FCM** (roadmap item 5): device tokens in
   their own table under RLS; a wake with fixed text only, never record
   content; web push kept until the native apps take over. Credentials
   as function secrets only; the founder sets them.
4. **`portal-voice` speak action**, as the avatar plan specifies:
   streaming parts, naming its voice, the safety replies never from a
   member's own provider. Nothing of a voice is stored (ADR-0003).
5. **Spend caps and cost telemetry** in the AI gateway; the invite check
   on every cloud AI route; a crisis turn never reaching a model.
6. **RLS enumeration test** across the community and notes tables: a
   blocked member, a muted member, a held post, a report.
7. **Founder actions** listed with commands.

## Rules that bite here

- Every community post goes through `community-submit` and gets the
  server's verdict; a crisis hold returns the support card.
- Wellness and HR are never joined; no carried memory reaches HR.

## Done

`supabase db reset`, function tests and RLS tests pass; the audit table
has no "missing"; founder actions listed.
