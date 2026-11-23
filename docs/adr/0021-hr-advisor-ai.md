# ADR-0021: HR's Advisor on the one AI pattern

**Status:** Accepted (2026-11-22). Built in step 3 of ADR-0020.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** the Advisor in `apps/hr` and `dutiva-core`'s HR domain.
**Builds on:** [ADR-0018](0018-one-ai-pattern.md) (one AI pattern; its
decision 10 asks each product to adopt it in an ADR of its own),
[ADR-0020](0020-hr-native-workspace.md) (HR's whole workspace, native).

## Context

- The HR web app's Advisor talks to `advisor-chat`, HR's server-side
  gateway: it authenticates, checks the organization, meters, grounds on
  HR guidance and the organization's memory facts under RLS, screens the
  reply's advice register, and returns a structured response it builds
  itself (route, jurisdiction, risk, legal basis, retrieval). Its
  transcripts live in `conversations`, the member's own rows.
- ADR-0018 gives every assistant three places to think (`dutiva`,
  `device`, `own`) and asks each product to name its assistant, its
  fixed safety reply, what the assistant may see, and whether an own
  cloud key is allowed.
- The founder's choices (2026-11-22): all three places; the server
  decides what `dutiva` sees, a local model gets only what the member
  types; a crisis turn gets a fixed reply and 988 on every model.

## Decision

1. **The assistant is "the Advisor"** (`Conseiller` in French), in HR
   only.
2. **All three places to think.** `dutiva` is `advisor-chat` and the
   default; `device` is the device's own model through
   `dutiva_device_ai`; `own` is the organization's or member's own
   `OpenAI`-compatible model: at a private address, or a cloud provider
   with their own key. The key is typed by the member, kept in the
   vault's meta, never synced, never shown again, sent only to that
   address, and forgotten when the address changes (ADR-0018,
   decision 5). The choice belongs to the device.
3. **What it may see.** On `dutiva`, what `advisor-chat` grounds on, as
   today, decided on the server under RLS; the app sends the member's
   words, the conversation and the organization's id, nothing else. On
   `device` and `own`, only the Advisor's rules, the conversation kept on
   the device and the member's words: no workspace record is put in the
   turn. The words say so on the settings screen.
4. **Safety before any model.** The core's crisis rule reads the
   member's words and the conversation's recent turns first, on every
   place, `dutiva` included: a crisis turn reaches no model and is not
   sent. It gets HR's fixed reply, in the member's language, and the 988
   card ("In crisis? In Canada, call or text 988…"; 911 first when
   someone else is in danger). The reply is the core's, never a model's.
5. **Local conversations stay on the device.** `device` and `own`
   conversations live in the vault, organization by organization; they
   are never sent to Dutiva and are wiped at sign-out. The server's
   conversations stay the member's own rows on the server.
6. **A local model proposes nothing that writes.** Its reply is words
   only. The server's proposed actions (`advisor_response`) run only
   after the member confirms, each through the server.
7. **Same hedges.** Every reply carries the standing disclaimer: HR
   workflow support and compliance-oriented guidance, not legal advice.
   The local prompt says the same, in English and French, and never
   assumes Ontario: an unknown jurisdiction is asked for.

## Consequences

- AGENTS.md rule 5's exception covers HR's Advisor on `device` and `own`
  from this ADR's acceptance.
- The organization's data never reaches a model the server cannot see
  through the app: a member who wants grounded answers uses `dutiva`.
