# ADR-0021: HR's Ellis on the one AI pattern [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0051](../../adr/0051-hr-careers.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** the Advisor in `apps/hr` and `dutiva-core`'s HR domain.
**Builds on:** [ADR-0018](0018-one-ai-pattern.md) (one AI pattern; its
decision 10 asks each product to adopt it in an ADR of its own),
[ADR-0020](0020-hr-native-workspace.md) (HR's whole workspace, native).

## Current reading

Ellis is the current public name in both languages; Hart and Advisor are historical names or stable internal identifiers. ADR-0018 governs hosted AI operational availability, ADR-0031 the product facade, and ADR-0034 autonomy. Device/own conversations receive no automatic workspace-record context, and local model replies cannot propose writes; deterministic core suggestions and server proposals are distinct. Do not loosen these boundaries through a shared assistant implementation.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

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

1. **The assistant is Ellis**, in both languages, in HR only. The former
   names Advisor and Hart are retained only as historical names or stable
   internal identifiers. See the amendments at the end.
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

## Amendment (2026-11-30): Hart, and one way to converse

The founder named HR's assistant **Hart** after the Advisor audit
(2026-11-30), in the pattern of the other apps' assistants. The name is
the same in French ("Demandez à Hart", "Où Hart réfléchit"). Hart is
"she" / "elle", as her portrait shows ("Hart est une assistante IA";
the local prompt: "Vous êtes Hart, l’assistante de Dutiva RH").

- **What changed.** Every string the person sees (the rail, the tab,
  the page titles, "Ask Hart", "Where Hart thinks"), the local prompt
  ("You are Hart, the assistant inside Dutiva HR…" / "Vous êtes Hart,
  l’assistant de Dutiva RH…"), the site's assistants page and HR's
  product pages. The app's addresses moved to `/hart`, `/hart/<id>`,
  `/hart/new`, `/hart/device` and `/hart/estimates`; an old `/advisor`
  link still lands.
- **What did not.** Internal identifiers keep their names: the module
  `advisor` (the server's), `advisor-chat`, the `conversations` table,
  the core's `hr_advisor_*` calls. The site's legal texts name Hart too
  (the founder, 2026-11-30); "Conseiller juridique" (legal counsel)
  stays.
- **One way to converse, in every app.** The audit's findings became
  shared pieces in `dutiva_assistant` that every assistant draws, and
  `tool/check_assistant.dart` checks it: Enter sends on a computer
  (Shift+Enter adds a line; a phone's return key adds a line); a
  conversation opens at its newest message and a new reply shows from
  its start; an answer is as wide as the pane allows, up to a
  comfortable line; Copy under each answer copies plain text; and an
  answer that stopped before it was finished says so, with Continue to
  ask for the rest.
- **HR's conversations.** The core keeps what each reply showed
  (jurisdiction, legal basis, notes, professional review) and whether it
  stopped too soon (the server's `finish_reason`, a model's
  `finish_reason`/`done_reason`, or a reply ending mid-sentence). A
  conversation is renamed on the device (80 characters at most; empty
  gives back its first question) and deleted for good: a server one on
  the server first, online, then here. On a computer the conversation
  sits beside the list with its own title, menu and close; past ten
  conversations, a box finds one. An empty conversation offers what to
  ask, from the workspace (an overdue task, the policies an employer
  this size needs, notice in its province). A model on the device shows
  its words as they come. "Dutiva" in "Where Hart thinks" shows off
  while Dutiva's cloud AI is off.

## Amendment (2026-12-06): Ellis replaces Hart

The founder renamed HR's assistant **Ellis**. The assistant, portrait and
persona are otherwise the same one formerly named Hart; the name is the
same in French.

- **What changed.** Every current string the person sees (the rail, the
  tab, page titles, "Ask Ellis", "Where Ellis thinks"), the local prompt,
  the site's assistants page and HR's product, help, pricing and legal
  pages. The app's addresses moved to `/ellis`, `/ellis/<id>`,
  `/ellis/new`, `/ellis/device` and `/ellis/estimates`; old `/hart` and
  `/advisor` links still land. The site's Hart help-page addresses
  redirect to their Ellis addresses.
- **What did not.** Internal identifiers keep their names where changing
  them would churn the API or server contract: `advisor-chat`, the
  `conversations` table, the core's `hr_advisor_*` calls and the HR access
  module. "Conseiller juridique" (legal counsel) stays.
