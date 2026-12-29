# ADR-0005: Local-first — offline is whole, and Mira thinks on the device first [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0045](../../adr/0045-local-first-storage-backend.md).
**Date:** 2026-11-14
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app; first Dutiva Wellness (Mira). Invest
takes the offline rule (decision 1) as it stands.
**Builds on:** [ADR-0001](0001-native-platform.md) (the core is the
product), [ADR-0004](0004-voice-sources.md) (the voice's source plan,
whose shape decision 4 reuses for thinking).
**Touches the Wellness repo:** `mira-chat`'s provider chain and the
fact sheet's "self-hosted first" (`docs/CANONICAL_FACTS.md`); those
changes land there, under this decision.

## Current reading

Proposed: accepted [ADR-0001](0001-native-platform.md) and [ADR-0018](0018-one-ai-pattern.md) govern authorized inference locations; [ADR-0018](0018-one-ai-pattern.md) records hosted AI operationally off. Offline means local reads, eligible local actions and explicit degraded states for server-only capabilities, not parity with live network data. Crisis detection must remain independent of network or model availability. Managed Canadian inference and embedding proposals below do not override accepted consent or local-memory embedding requirements. Resolve consent and distinguish public knowledge-corpus indexing from private memory retrieval before changing either.

The dated text below preserves the original rationale and decision history; explicitly superseded statements are not independent requirements.

## Context

The founder's goals, 2026-11-14:
- free or low cost;
- the most useful performance;
- no dependency on the founder's own hardware unless it's truly
  needed;
- in the long run, high-quality, fast software that runs on modest
  hardware and on the device, with little battery drain;
- as self-contained as possible, so the app still works through a
  widespread outage.

What Wellness depends on today:

- **On the device, already:** the core is offline-first. Check-ins,
  habits, the field guide, memories and the record live in the
  encrypted store, and writes queue in the outbox until `sync()` sends
  them. June speaks on the device ([ADR-0004](0004-voice-sources.md)).
- **Supabase, the product's project:** sign-in, sync, the community,
  the library and the Knowledge Centre, photos, and the functions
  behind Mira.
- **The founder's own machine.** Mira's model (`dutiva-mira:style-v1`)
  and the knowledge search's embeddings (`nomic-embed-text`) run on an
  Ollama machine behind `judge.dutiva.ca`. It's the only live rung of
  `mira-chat`'s provider chain. When it's off, `mira-chat` answers
  `mira_unavailable` and the knowledge search stops; the embeddings
  have no other rung. The cloud rungs (OpenRouter, Puter) are staged
  but off, and they serve only members who allow services outside
  Canada.
  - **Uptime:** a home machine that sleeps, restarts or loses its
    connection takes Mira down for every member.
  - **Privacy:** every member's message to Mira passes through that
    machine. The privacy notice and the privacy review would have to
    describe it; a managed host in Canada is easier to defend.
  - **Invest** appears to use the same self-hosted setup for its AI
    function (`invest-ai`, not checked in detail).
  - **A server June** (Chatterbox, ADR-0004) would need a GPU host too,
    which is another fixed machine. It stays a separate, later decision
    under ADR-0004.
- **Safety is decided on the server.** Crisis detection on the
  member's words (`detectCrisis`), the guard on her replies and the
  `"safety": true` mark all run in `mira-chat`. The core reads the mark;
  it detects nothing itself.

Researched on 2026-11-14, to be confirmed on the providers' own pages
before any choice:
- AWS Bedrock offers Claude Haiku 5.5 through a Canada-only
  cross-Region profile (`ca-central-1` and `ca-west-1`). It also offers
  Titan Text Embeddings V2 and Cohere Embed Multilingual in
  `ca-central-1`.
  Amazon's own models run in `ca-central-1` too: candidates for the
  cheap light-turn model, prices and quality to be checked. Claude's
  other Bedrock profiles (US, Global) can leave Canada.
- Azure OpenAI keeps data in Canada only with "Regional Standard"
  deployments in Canada East, and few models are offered that way.
- Google's Vertex AI has Montréal and Toronto regions, but whether
  current Gemini models are processed in Canada couldn't be confirmed.
- Cohere, a Canadian company, is hosted in Canada through Bell and SAP,
  aimed at large customers and sold through sales. Its open-weight
  Command A+ could also run on a server Dutiva rents.
- Supabase's built-in embedding model (`gte-small`) runs inside
  Supabase itself. It's English-focused, and its availability in
  Supabase's Canada region wasn't confirmed.
- A GPU server in Canada costs about CA$0.78 to 1.54 an hour, about
  CA$570 to 1,150 a month always on.
- Pay-per-use estimate (corrected 2026-11-14): Claude Haiku 5.5 through
  Bedrock's Canada profile costs US$0.11 per million input tokens and
  US$0.55 per million output tokens. That's 1.1 times the global price,
  as seeded in Wellness's `portal_ai_prices` from AWS's `ca-central-1`
  price file. Prompts over 100K tokens cost five times more; Mira's
  don't come close.
  - A deep turn, assumed at about 3,000 input and 300 output tokens,
    costs about US$0.0005, a twentieth of a cent.
  - That's about US$15 a month at 1,000 deep turns a day, against
    CA$570 to 1,150 for a GPU server that never sleeps.
  - The first draft of this ADR used the previous Haiku's price (about
    US$1.10 and US$5.50) and overstated the cost about tenfold.
- No service is free, hosted in Canada and fit for sensitive health
  data. Free tiers are hosted elsewhere, and many keep or train on what
  they receive.

Recent phones carry their own language models: Gemini Nano on Android
through AICore, and Apple's Foundation Models on iOS. They need no
download, cost nothing per turn, keep everything on the device, and
are tuned for power. Only recent devices have them.

## Decision

1. **Offline is whole; online makes it better.** An outage of any kind
   never leaves a member stranded:
   - **What stays:** everything the device holds keeps working, writes
     queue and sync later, and the app says so calmly, in both
     languages ("Offline: your changes will sync when you're back").
   - **Every feature states its offline behaviour** in its design: what
     works, what waits, and what it says. The app never shows a raw
     error.
   - **The community:** what the device already holds stays readable.
     New posts and notes wait in the queue, with a clear line saying
     they'll go out when the app is back online.
   - **The voice:** June and the platform voice work offline. A call
     planned on the server's voice takes the plan's next source
     (ADR-0004), and captions always remain.
   - **Tested like the other dimensions:** widget tests drive each
     screen over the fake core with the network cut, beside phone and
     laptop sizes, English and French, light and dark.
2. **The server is optional, piece by piece.** Each thing that needs a
   server names why:
   - **the community:** it's shared between members;
   - **backup, and sync between devices:** it's off the device by
     nature;
   - **the textbook knowledge:** its licences keep the text on the
     server;
   - **Mira's deep turns, and Mira on devices without a model:** until
     the device can do them.

   Anything else that comes to need a server amends this list.
3. **Safety never depends on the network or on a model.** Crisis
   detection on the member's words moves into the core, as a pure rule
   tested in Rust, with bilingual data the server's `detectCrisis` is
   checked against:
   - a generator with `--check` exports the data, the way pronunciation
     is exported, so the device and the server can't drift;
   - on a crisis turn, the device shows the fixed safety replies and the
     9-8-8 card with its dial button, offline included. Calls and texts
     go over the phone network, not the internet. When the phone can't
     place a call, the card also shows 911;
   - the server's checks still run whenever it's reachable, and the
     server's mark still wins (ADR-0004, amendment of 2026-11-13);
   - a crisis turn never goes to a generative model on the device.
4. **Where Mira thinks is a core rule, like where she speaks.** A
   `ThinkSource` plan, in the shape of ADR-0004's `SpeakSource`, with
   stable names in both bindings:
   1. **`device`:** the platform's own model, or later Dutiva's own small
      model, when the device qualifies (facts reported, the core
      decides, as `local_voice_ok` does);
   2. **`server`:** `mira-chat` and its provider chain;
   3. **`offline`:** no model is reachable. Mira says plainly that she
      can't connect now, and offers what works offline: the hard-day
      card, a pause, a read, the field guide. She never claims to have
      looked something up.

   The core decides per turn:
   - a crisis turn follows decision 3;
   - a turn that needs the textbook knowledge goes to `server`, else
     `offline`;
   - a light turn may stay on `device`.

   Platform models sit in platform plugins, never in `dutiva-core`
   (AGENTS.md rule 2). Dutiva's own model would sit in a crate behind a
   feature, as `dutiva-speech` does. The guard on her replies moves into
   the core as rules, so a device reply is checked by the same rules the
   server applies.
5. **Dutiva's own knowledge ships with the app.**
   - Dutiva's authored reads and the published Knowledge Centre topics
     are Dutiva's words. They ship in the app and update with it, or
     come as an optional pack through the store's delivery, like June's
     (ADR-0004, amendment of 2026-11-14).
   - The textbook corpus stays on the server.
   - Writing more topics from the sources moves more of what Mira knows
     onto the device. The licences' legal review applies first: many
     are non-commercial.
6. **On the server, pay per use, in Canada, with no fixed machine.** The
   provider chain changes, in the Wellness repo:
   - **Rung 1:** a managed model hosted in Canada, billed per use, with
     no member consent needed, since it stays in Canada.
   - **Cheapest first:** light turns go to the cheapest model that
     passes the golden cases; deep and knowledge turns go to a stronger
     one. The candidate is Claude Haiku 5.5 through Bedrock's Canada
     profile.
   - **Embeddings in Canada.** The candidate is Cohere Embed
     Multilingual, for French. It means one full re-embedding, and the
     vector column changes size.
   - **Cost cuts:** prompt caching for the fixed instructions, trimmed
     history and context, and a cost logged per turn.
   - **The founder's machine** becomes an optional rung, then goes.
     `style-v1` stays only if the golden cases show the instructions
     alone fall clearly short; then it runs on a rented server in
     Canada, the one case where a fixed machine is worth paying for.
7. **In phases.**
   - **Phase 1, now:** decisions 1, 3 and 6, and decision 5's shipping
     of the authored reads.
   - **Phase 2:** `ThinkSource` with `device` on platform models, for
     light turns.
   - **Phase 3:** Dutiva's own small model, quantized, delivered like
     June, with speed, memory, battery and heat measured on real
     devices, and the golden cases as the quality bar.

## Options considered

### Option A: Everything on the server, on managed hosting (no device thinking)

- **Pros:** the smallest change; one model to test.
- **Cons:** an outage silences Mira; every turn costs money; it
  doesn't move toward the device.

### Option B: Everything on the device now

- **Pros:** no server cost; it works fully offline.
- **Cons:**
  - phone-sized models are weaker for hard conversations;
  - the textbook licences forbid shipping the corpus;
  - the safety guard isn't yet portable;
  - only recent devices have a model;
  - it adds gigabytes beside June.

### Option C: Local-first, in phases (chosen)

- **Pros:**
  - the app is whole offline from Phase 1;
  - safety moves onto the device first, which makes it more robust,
    not less;
  - cost falls as more turns run on the device;
  - each phase is measured before the next.
- **Cons:**
  - two places Mira thinks, kept the same by core rules and the golden
    cases;
  - crisis detection and the guard become core data and rules, checked
    against the server;
  - more offline testing.

### Option D: Stay on the founder's machine

- **Pros:** free; it keeps `style-v1`; nothing changes.
- **Cons:**
  - one home machine is a single point of failure for every member;
  - every member's message passes through it;
  - the embeddings have no other rung.

## Consequences

- **Wellness repo:** the provider chain gains Canadian managed rungs and
  per-turn cost logging; the embeddings move, with a full re-embed; the
  fact sheet's "self-hosted first" becomes "hosted in Canada; on the
  device where it can be". That's a facts change, so the founder signs
  it off.
- **The core:**
  - gains crisis detection as data and rules, with a generator and
    `--check`;
  - later gains `ThinkSource`, its plan and the guard's rules, in both
    bindings.
- **The apps:** an offline indicator; every screen states and tests its
  offline behaviour; Mira's offline message and offers, as bilingual
  `Msg`s.
- **Privacy:** a managed provider is a processor for Wellness: a
  privacy review and its contract terms come before the switch. A
  device turn sends nothing.
- **Cost:** no fixed server in Phase 1. Spend scales with use: about a
  twentieth of a cent a deep turn at Haiku 5.5's Canada price. The
  cost logging gives the real figure.

## Rules for code (binding once accepted)

- Every feature works, waits or explains itself offline. None shows a
  raw network error. Each screen has an offline widget test.
- Safety never needs the network: crisis detection, the fixed replies
  and the help card are core rules and data, tested in Rust.
- Where Mira thinks is a core rule returning a `ThinkSource`; apps
  report facts and never choose.
- A crisis turn never reaches a generative model on the device.
- Textbook corpus text never ships in an app.
- No provider keys in any client (AGENTS.md rule 5). A platform model
  on the device needs none.

## Open questions

1. **An account-optional mode:** everything on the device with no
   sign-in, and an account only for backup, other devices and the
   community. It changes sign-in, invitations and erasure. ADR-0002
   still holds: one account per product.
2. Which managed provider and models, after the golden cases and a
   price check on the providers' own pages.
3. Whether `style-v1` earns a rented server.
4. The cost ceiling per month, and what happens when it's reached (the
   light-turn model only, then `offline`).
5. Which devices qualify for `device` thinking, and the facts that
   decide it.
6. The legal review of writing topics from non-commercial sources.

## Action items

1. Add decision 1's rule to AGENTS.md's architecture rules once this
   is accepted.
2. Invest: check `invest-ai`'s provider chain. If it also runs on the
   founder's machine, it takes the same Phase 1 move.
3. Wellness repo: a Canadian managed rung, cost logging and the
   embedding move, behind the golden cases. The founder's machine stays
   as a rung until the new one passes.
4. Core: crisis detection as data and rules, its generator and
   `--check`, both bindings; the offline help card in the app.
5. Apps: the offline indicator, Mira's offline message, the authored
   reads shipped in the app, and offline widget tests for every screen.
6. Phase 2 design: `ThinkSource`, the device facts, the guard as core
   rules, and the platform plugins for Gemini Nano and Apple's
   Foundation Models.
