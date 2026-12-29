# ADR-0022: Dutiva Press, native and self-serve, with Paige [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0052](../../adr/0052-press.md).
**Date:** 2026-11-23
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Press: `apps/press`, `dutiva-core`'s Press domain,
and its backend in `backends/press` (the historical `dutiva-canada/pr`
spec repository named below is not the deployed backend source).
**Builds on:** [ADR-0019](0019-hr-press-ops-sentinel-native.md) (Press
on the native platform, its own repo and project, no demo, the shared
look), [ADR-0018](0018-one-ai-pattern.md) (one AI pattern; its
decision 10 asks each product to adopt it),
[ADR-0020](0020-hr-native-workspace.md) (HR, the pattern Press
follows), [ADR-0008](0008-web-apps.md) (the web app at parity).

## Current reading

The Press backend is live per ADR-0031; serverless stand-ins are retired. ADR-0034 governs autonomy and preserves the human publishing boundary. Low-risk records visible to other organization members cannot act alone under its record ceiling; reversible personal organization and the explicitly recorded memory exception are narrower. The own-cloud route remains subject to the ADR-0001 reconciliation. The newsroom is distinct from the signed-in app; verify its current deployment against ADR-0027.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- Press's repo (`dutiva-canada/pr`) holds a spec set (2026-10-31) and
  no code. The specs plan a React + Vite site with its own palette, an
  invite-only desk for Dutiva's own communications team (`press_access`
  grants, a staff auto-grant trigger), a Vercel cron for the sweep, and
  leave the assistant's name, the tagline and the design direction open.
- Since then: ADR-0019 put Press on the native platform in the shared
  look; the founder's direction (2026-11-17, AGENTS.md) made every
  product self-serve, business-to-business included.
- The founder's choices (2026-11-23): Press is self-serve for any
  organization; it gets its own Supabase project; the assistant is
  Paige.

## Decision

1. **Self-serve for any organization.** Anyone signs in with an email
   code, creates their organization's desk (they are its owner),
   invites their team, works, exports and leaves, without Dutiva. The
   specs' org seam is the tenancy from day one: every desk row keys
   `org_id`, membership is `press_access` (`owner`, `admin`,
   `member`), and Dutiva's own desk is one organization among others.
   The staff auto-grant trigger and the seeded `Dutiva` org are
   dropped; the door is HR's (claim waiting invitations, read the
   memberships, or create the organization). Organization deletion and
   leaving follow HR's (owner-typed name, 30 days to keep it; the last
   owner stays).
2. **The specs hold where the platform doesn't override them.** Their
   domain stands: the six surfaces (Desk, Plan, Studio, Media, Signal,
   Paige), the tables and their RLS (ported per `DATA_MODEL.md`), the
   lifecycles, "the desk records; humans publish", bilingual content as
   `_en`/`_fr` pairs, provenance never blended, real data only. What
   changes: the client is a Flutter app on `dutiva-core` (not React);
   the look is ADR-0017's shared base (BRAND.md's directions retire;
   Press keeps its name and mark); the sweep is scheduled by `pg_cron`
   in its own project calling `press-desk` (no Vercel cron); and the
   tagline stays open.
3. **Rules in the core.** The lifecycles and who may move them
   (campaigns `draft → active → paused → done`; content and releases;
   a pitch's `sent` and outcome as human marks; a release reaching the
   newsroom only on its own confirmed act), mention dedupe (the URL
   unwrapped, per organization), the editorial calendar's synthesis,
   the period report's derivation, and budgets in fixed-precision
   decimal (`budget_cad`) live in `dutiva-core` (`press_workspace`).
   The server stays the authority on every write (RLS).
4. **An organization's desk, cached on the device**, as HR's
   (ADR-0020, decision 4): the records the member may read in the
   encrypted store, drafts sent through the per-row revision outbox,
   refusals back on the row, signing out wipes them.
5. **Paige adopts ADR-0018.** She is "Paige" in both languages. She
   thinks on `dutiva` (`press-ai`, which grounds on the organization's
   desk rows under RLS and the member's own memories), `device` or
   `own` (the member's own model, with their own key allowed, kept in
   the vault and sent only to that model); a local model sees Paige's
   rules, the conversation and the words, no desk record. A crisis turn
   never reaches a model: it gets Press's fixed safety reply and the
   crisis card from the core's crisis data. Her writes follow the
   specs' hybrid model: low-risk desk records with undo, consequential
   ones (`media-list`, `prep-brief`, `crisis-draft`, `prompts`,
   `newsroom-publish`) filed to the review queue for a human. She never
   sends, posts or publishes.

   *Amended 2026-11-23:* Paige opens from a button at the top of every
   page, not a sixth tab: a phone's bottom bar holds five destinations
   (AGENTS.md rule 8), and an assistant one tap away from any page is a
   pattern people know. The five surfaces keep the bar; the review
   inbox and the sweep's heartbeat sit on the Desk.

6. **The newsroom stays the one public surface, and is not the app.**
   Published releases and visible press-kit assets render as plain,
   indexable HTML (EN `/newsroom`, FR `/fr/salle-de-presse`) from the
   project's anon reads, not from the Flutter app, so search engines
   and link previews read it. Its host and renderer are settled when it
   is built (step 6).

   *Settled 2026-11-23 (step 6):* each organization has its own
   newsroom at `press.dutiva.ca/newsroom/<organization>` and
   `/newsroom/<organization>/<release>`, in French at
   `/fr/salle-de-presse/…`. It is plain HTML rendered on request by a
   small Vercel deployment from Press's repo, which reads only through
   two anonymous database functions that return an organization's
   published releases and shown kit items (an unknown and an
   unpublished address answer the same 404). Its one contact line is
   the organization's press email, set by its owners and admins in the
   app. It goes live with Press's Supabase project.

7. **Mobile first, and a web app**, as every app (AGENTS.md rules 7 and
   8; ADR-0008): phone first, widened; an installable, offline web app
   at parity.

## Build order

1. This ADR; Press's specs aligned to it in `dutiva-canada/pr`.
2. The backend in `dutiva-canada/pr`: `0001_shared`, `0002_press`
   (the specs' tables, org-scoped, self-serve), tested on a local
   Postgres; applied once the project exists.
3. The core: domain `press`, `Core::open_press`, the door, the desk's
   records and their sync, the rules of decision 3; both bindings.
4. `apps/press`: the shell and the six surfaces over a `CorePort` and an
   in-memory fake, phone and laptop, EN and FR, light and dark.
5. Paige (decision 5) and the sweep (`press-desk`).
6. The newsroom (decision 6); hardening; the project, live.

## Consequences

- A third product on the platform's record engine: what Press needs
  from the core beyond HR's is the lifecycles and the report, not a new
  sync.
- Press's specs stop being the only contract: where they and this ADR
  disagree, this ADR wins, and the specs are corrected to match.
- A paid Supabase plan is needed before Press goes live.
