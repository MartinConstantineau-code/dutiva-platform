# ADR-0012: Mira on the member's own model; their words where they choose [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0047](../../adr/0047-ai-speech-autonomy.md), [ADR-0049](../../adr/0049-wellness.md).
**Date:** 2026-11-19
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Wellness: the core (`local.rs`), both bindings, the
app and its web app.
**Builds on:** [ADR-0011](0011-wellness-open-signup-ai-invite.md),
decision 4 (a member's own local model is allowed),
[ADR-0005](0005-local-first.md) (the `device` source of a turn).

## Current reading

ADR-0018 replaces the original local-only model choice with dutiva/device/own and the direct member-owned cloud-provider exception. The device-only conversation rule and choice of synced, device-only or member-owned backend remain separate decisions. The own-cloud route must be reconciled with ADR-0001's gateway direction; do not extend the exception. Turning off sync does not erase existing remote data.

The dated text below retains original rationale and decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

Sign-up is open and the cloud AI is invite-only (ADR-0011). The founder
asked that members can bring their own model, and keep their storage and
memory themselves if they prefer, with screens that look good: the
technical parts (addresses, tokens) out of the way for general use.

## Decision

1. **Original model choices: `dutiva` or `local` (superseded by ADR-0018).** The member chooses in
   "Mira & your data". With `local`, the core answers every one of
   Mira's calls itself (`local.rs`), so the app changes very little:
   - the conversations are kept in the encrypted vault (migration 13),
     never on Dutiva's server;
   - each turn goes from the core to the member's model through the
     `OpenAI` chat API (`/v1/chat/completions`; Ollama, LM Studio,
     llama.cpp and others speak it), with Mira's rules in the core
     (`LOCAL_PROMPT_EN`/`_FR`, the server prompt's hard lines,
     shortened for a small model), the last 24 turns, and only the
     memories the member lets Mira read;
   - the greeting comes from it too, and the weekly letter (written on
     the device from the last seven days it keeps, only what Mira may
     read, told as words, never scores; kept on the device); Mira's
     tools and her proposals stay the cloud's;
   - on a device the reply streams as the model writes it (its
     `<think>` working held back, Stop keeping what arrived); in the
     browser, whose core reads a response only whole, it arrives whole;
   - photos are refused (a small local model reads none).
2. **Safety comes first, as on the server.** The core checks the
   member's words and the thread's recent turns with the same crisis
   rule. A crisis turn never reaches the model: it gets the fixed reply
   (the server's `crisisLimitedReply` words, marked safety), and the
   app's 9-8-8 card shows as always. A model of the member's own isn't
   guarded by the server's output checks; the prompt carries the hard
   lines, and the setup screen says plainly whose model it is.
3. **Only a private address.** localhost, loopback, link-local, home
   networks (10/8, 172.16/12, 192.168/16, fc00::/7) and `.local` names
   (`private_endpoint`). A public address is refused, so no words go to
   a third party's cloud and members' own cloud keys stay out
   (ADR-0006, decision 6). An access token for the member's own server
   may be kept; it lives in the vault and is never shown again.
4. **Where the words are kept: `synced`, `device`, or the member's own
   server.**
   - `synced` (the default): as today.
   - `device`: the core's sync neither sends nor fetches the member's
     own records (check-ins, the guide, habits, the journal, the record,
     memories). Queued changes wait; turning sync back on sends them.
     What is already on Dutiva's server stays until the member deletes
     it (Your data).
   - **Their own server:** a Supabase project the member runs with
     Wellness's schema (the wellness repo's migrations and functions).
     The app opens its core against that server instead of Dutiva's,
     with a vault of its own (never mixed with Dutiva's), and the member
     signs in there. A "connect link" (`/app/?server=…&key=…`) fills the
     address and public key, so nobody types a key; the app always asks
     before using it. Only `https` servers.
5. **The screens hide the technical parts.** "Find it for me" tries the
   usual addresses (`LOCAL_MODEL_SUGGESTIONS`) and lists the models found;
   the address, token and key fields sit folded under "Advanced".

## Amendment (2026-11-22): a cloud provider, by the member's choice

[ADR-0018](0018-one-ai-pattern.md)'s amendment of the same day makes
the member's own model one mechanism for every Dutiva assistant: a model
at a private address, or a cloud provider at an `https` address with the
member's own key, as they choose. Mira is no longer private-only. What
stays: the key is typed by the member, kept in the vault, never synced
or shown again, and sent only to that address; the screen says plainly
that the provider receives what they type, under its terms; a crisis
turn never reaches the member's own model, and gets the fixed reply and
the help card; and those conversations stay in this vault.

## Consequences

- **The web app's policy widens:** its `connect-src` allows localhost
  and loopback over http (a member's model), and any `https:`/`wss:`
  origin (a member's own server), and it drops `upgrade-insecure-requests`
  for `/app`, which would have turned `http://localhost` into https. All
  of the app's own files still come from its own origin only.
- **Browsers:** a model app must allow the site's origin (Ollama:
  `OLLAMA_ORIGINS=https://wellness.dutiva.ca`); Chrome may also ask the
  member to allow local network access. The setup screen says so.
- **The export** carries the device's own copy of the member's records
  (`on_this_device`): with their words kept on this device it is their
  only backup. It reads every table page by page past the server's
  1,000-row ceiling, and says whether its last sync went through.
- **Switching server** closes the vault on the old one first (no sync,
  no held turn's retry, no Mira timer goes on against it).
- **Not built:** streaming in the browser; Mira's tools and proposals
  from a local model; a one-command kit for running Wellness's server
  yourself.
