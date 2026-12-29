# ADR-0011: Wellness sign-up is open; its cloud AI stays invite-only [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0049](../../adr/0049-wellness.md).
**Date:** 2026-11-19
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: its native app, its web app and its
server. Invest stays invite-only.
**Amends:** [ADR-0006](0006-who-pays.md), decisions 1 and 6, and
AGENTS.md rule 5 (a member's own local model).

## Current reading

Open Wellness signup does not grant hosted AI access; the server must fail closed on paid entitlements and safety stays universal. ADR-0018 records the later hosted-AI shutdown and permits member-owned models. ADR-0012 and ADR-0014 record the own-provider credential exceptions. Community participation and moderation retain ADR-0007's separate safety gates.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **Self-serve, every product** (AGENTS.md): a person can find the
  product, sign up and use it without anyone at Dutiva. Until now
  Wellness let in only the emails on its invite list: the sign-in
  asked the server for a code with `create_user: false`, and the
  database refused a member row to anyone not listed.
- **The AI costs money per use.** Mira's server turns, her greeting and
  weekly letter, the server voice, memory embeddings and the community
  bots' replies all call a paid model. The founder can't fund open use
  of them yet (ADR-0006, context).
- **Everything else is free per use:** the store, the check-in, the
  journal, the field guide, the library, the exercises, the community
  and its notes, June, and the safety features.

## Decision

1. **Anyone may sign up for Wellness.** The core asks for a code that
   makes the account (`create_user: true`, for Wellness only), and the
   database gives every new account its member row at once (a trigger
   on `auth.users`; the insert policy allows a member's own row).
2. **The cloud AI is invite-only for now.** The invite tables
   (`portal_invites`, `portal_invite_domains`) now say who may use it,
   not who may use the app. `mira_ai_access(uid)` is the one rule, on
   the server: an invited email or domain, staff, or a paid plan
   passes. Every AI function asks it and fails closed:
   - `mira-chat`: a chat turn without access gets Mira's fixed
     "invite-only for now" reply, with what still works, and no model
     call and no count; the greeting and the letter answer 403
     `mira_invite_only` (the app keeps its own line and shows no
     letter);
   - `portal-voice`: 403, and the app speaks and listens with the
     device's voice instead;
   - `portal-embed`: a member's words aren't indexed;
   - the community bots don't reply to that member's posts.
   The app shows what the server says and never decides it (rule 3).
3. **Safety is never invite-only** (ADR-0006, decision 2). Crisis
   detection runs on the device for everyone; a crisis turn without AI
   access gets the fixed crisis reply, the route line and the 9-8-8
   card, never the invite-only words. Community moderation stays on
   for every post: it is safety review, not a feature.
4. **A member's own local model is welcome.** A model the member runs
   themselves (on their device or their own network, such as Ollama or
   LM Studio) costs Dutiva nothing, needs no provider key and sends
   nothing to a third party, so it is allowed. This narrows ADR-0006,
   decision 6: members' own *cloud* keys stay out (the reasons there
   hold); a local endpoint is not a key. The rules when it is built:
   - only private addresses (localhost, the device, the home network);
   - no key field, so no provider key ever sits in a client (rule 5);
   - a crisis turn never goes to it: the core's `think_source` already
     puts the crisis card ahead of any model;
   - the member turns it on themselves and can turn it off.
   Building it is its own piece of work; this ADR only settles that it
   is allowed and how.

## Consequences

- **Order of rollout:** the server's gates go live before the app asks
  for open sign-up, so no uninvited account ever reaches a paid model.
- **Supabase Auth** must allow new users (Authentication, Sign In /
  Providers, "Allow new users to sign up"); with it off, a new email
  still gets `signup_disabled`.
- **Cost exposure** is bounded by the invite list, the daily allowance
  and the ceiling (ADR-0006) as before. Open sign-up adds rows, email
  sends and moderation calls, not model turns.
- **Later:** a paid plan (ADR-0006, decision 3) also grants access
  (`mira_plan = 'plus'` passes `mira_ai_access`), so invite-only can
  give way to paid access without a schema change.
