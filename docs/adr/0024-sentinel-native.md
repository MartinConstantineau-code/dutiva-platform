# ADR-0024: Dutiva Sentinel, native and self-serve, with Vigil

**Status:** Accepted (2026-11-23). Steps 1–5 built on 2026-11-23 over an
in-memory fake, as Press and Ops are: the backend tested on a local
Postgres and in Deno, the core and both bindings, `apps/sentinel` with
Vigil. Its Supabase project waits on a paid Supabase plan (the free
plan's two projects are HR's and Invest's); step 6 is that project, live.
**Date:** 2026-11-23
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Sentinel: `apps/sentinel`, `dutiva-core`'s
Sentinel domain, and its backend in `dutiva-canada/cyber-security`.
**Builds on:** [ADR-0019](0019-hr-press-ops-sentinel-native.md)
(Sentinel on the native platform, its own repo and project, no demo, the
shared look), [ADR-0018](0018-one-ai-pattern.md) (one AI pattern; its
decision 10 asks each product to adopt it),
[ADR-0022](0022-press-native.md) and [ADR-0023](0023-ops-native.md)
(Press and Ops, the pattern Sentinel follows),
[ADR-0008](0008-web-apps.md) (the web app at parity).

## Current reading

The Sentinel backend is live per ADR-0031. Asset verification, server-enforced probe authorization, auditability and tenant isolation remain product-specific requirements. [ADR-0037](0037-sentinel-managed-protection.md) supersedes the blanket no-remediation rule for a future separately authorized managed protection path, including bounded automated enforcement; current probing and existing Vigil tools remain read-only outside Sentinel. ADR-0034's action ceilings govern Vigil; no generic assistant permission may bypass the domain gate or write verdicts. Own-cloud routing is an open platform-policy reconciliation. Deferred provider connections and other features remain deferred.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical. Its no-remediation wording describes the original implementation, not a permanent product limit under ADR-0037.

## Context

- Sentinel's repo (`dutiva-canada/cyber-security`) holds a spec set
  (2026-10-31) and no code. The specs plan a React + Vite site with its
  own "watchtower" design, invite-only access (`sentinel_access` rows
  inserted by hand, a `@dutiva.ca` self-grant trigger, a seeded Dutiva
  organization), a Vercel cron for the sweep, seven surfaces, and an
  assistant that shares the product's name and thinks only on a
  Dutiva-operated model.
- Its domain is a security posture tool: an organization registers what
  it owns, proves it owns it, and a scheduled sweep runs declared,
  deterministic checks (DNS, certificates, HTTP headers, open ports,
  vulnerabilities in the declared stack) that write findings, control
  states and a daily posture score. It detects and drafts; it never
  remediates, and an active probe runs only against a verified asset,
  inside a declared policy, with every attempt audited.
- Since then: ADR-0019 put Sentinel on the native platform in the shared
  look; the founder's direction (2026-11-17, AGENTS.md) made every
  product self-serve, business-to-business included; Press and Ops set
  the pattern.
- The founder's choices (2026-11-23): the assistant is **Vigil**; Vigil
  follows ADR-0018 in full, an own cloud model with the member's own key
  included; v1 includes port scans, under the stricter proof in
  decision 6; provider connections (GitLab, GitHub, Vercel, Supabase) and
  breach watch wait for a later ADR.

## Decision

1. **Self-serve for any organization.** Anyone signs in with an email
   code, creates their organization (they are its owner), invites their
   team, registers and verifies what the organization owns, works,
   exports and leaves, without Dutiva. The door is Ops's: claim waiting
   invitations, read the memberships, or create the organization
   (`organizations`, `organization_members` with `owner`, `admin`,
   `member`, `org_invites`). `sentinel_access`, the `@dutiva.ca`
   trigger and the seeded Dutiva organization are dropped: Dutiva's own
   estate is one organization among others. Every estate row keys
   `organization_id` under membership RLS; cross-organization reads do
   not exist; the intel feed and the control catalogue are the only
   shared tables (members read, the service role writes).
2. **The specs hold where the platform doesn't override them.** Their
   domain stands: the check model and its kinds, the probe tiers and the
   gate, the sweep's passes, the finding lifecycle (`resolved` is
   written only by a passing check), the severity rules and the posture
   formula, the compliance ledger, the review queue, real data only, and
   "informational tooling: a clean board means nothing detected, never
   you are safe". What changes: the client is a Flutter app on
   `dutiva-core`; the look is ADR-0017's shared base (`BRAND.md`'s
   watchtower retires; Sentinel keeps its name and mark); the sweep is
   scheduled by `pg_cron` in its own project calling `sentinel-bot`, as
   Press's.
3. **Five destinations, Vigil at the top of every page.** A phone's bar
   holds five (AGENTS.md rule 8): **Watch** (today's mark, what changed,
   the triage queue, the review inbox, the sweep's heartbeat),
   **Estate** (assets, verification, probe policies, checks, watch
   items), **Findings** (the board, evidence, history, risk-accepts),
   **Intel** (matched advisories first, then the feed) and **Standing**
   (the posture curve and its components, the compliance ledger,
   attestations). Vigil opens from a button at the top of every page, as
   Paige and Helm do; Settings (the specs' You: language, theme, the
   team, the organization's scan ceiling, export, leave, delete) opens
   from Watch.
4. **Rules in the core.** The identifier's canonical form and the asset
   dedupe it keys, the probe gate (a tier is allowed only on a verified
   asset, at most `min(asset policy, organization ceiling)`, and tier 2
   only on proven addresses), the finding lifecycle and who may move it
   (a person acknowledges, dismisses or accepts a risk; never resolves),
   the expiry windows (a challenge 48 hours, an address proof 30 days, an
   attestation 90 days, a risk-accept at most 365 days), the severity
   ramp and posture bands as labels for the server's numbers, and who
   may write what live in `dutiva-core` (`sentinel_workspace`). The
   server stays the authority: it writes every finding, severity,
   control state and posture mark, and RLS and triggers refuse the rest.
   The organization's estate is cached on the device with the per-row
   revision outbox, as HR's, Press's and Ops's are; signing out wipes it.
   Who may: any member registers assets, starts a verification, writes
   checks (a probing one arrives disabled), triages, adds watch items and
   records attestations; owners and admins set the organization's scan
   ceiling and an asset's probe policy, enable a probing check, accept a
   risk and assess a control.
5. **Vigil adopts ADR-0018.** Vigil is "Vigil" in both languages. Vigil
   thinks on `dutiva` (`sentinel-ai`, which grounds on the organization's
   estate under RLS and the member's own memories; its provider chain is
   data in `ai_model_routes`, seeded with a Dutiva-operated model first),
   `device` or `own` (the member's own model, private or a cloud provider
   with their own key, kept in the vault and sent only to that model; the
   screen says plainly that a cloud provider receives what they send). A
   local model sees Vigil's rules, the conversation and the words, no
   estate record. A crisis turn never reaches a model: it gets
   Sentinel's fixed safety reply and the crisis card from the core's
   crisis data. The specs' grammar holds: drafts (checks, remediation
   plans, watch items, control notes, risk-accepts, memories) land in the
   review queue for a person; commit-tier actions render a confirm;
   `request_probe` takes an asset, never a target, and goes through the
   same gate as the sweep; what must not run (remediation on the world, a
   free-form target, a severity or `resolved` write) is never a tool.
6. **Probing, read-only and proven.** Tier 0 is passive (DNS answers,
   certificate transparency, the feeds). Tier 1 is what a browser does (a
   TLS handshake, a GET of the asset's own address and of declared
   paths), on a verified asset. Tier 2 is a TCP connect-scan of only the
   asset policy's declared ports (at most 64), with no payload sent (a
   banner the service volunteers is read, 256 bytes at most). Because a
   domain's DNS can point at someone else's machine, tier 2 needs more
   than a verified name: each address is proven by the asset's file
   challenge fetched directly from that address, the proof lasts 30
   days, and a scan contacts only addresses that are both proven and
   what the name resolves to at run time. Every probe refuses private,
   loopback, link-local, shared, multicast and reserved addresses, so
   nothing reaches Dutiva's own network or a cloud's metadata service;
   internal assets are recorded and evaluated from data and imports,
   never probed. One tier-2 probe per asset per hour, and a daily ceiling
   per organization. Every attempt, refused ones included, writes a
   `sentinel_probe_runs` row. Tier 3 (credentialed) is not built.
7. **Deferred, each to its own ADR:** provider connections and what
   depends on them (`estate_drift`, `provider_signal`, discovered-asset
   suggestions); breach watch, and with it the specs' personal register
   (an email asset does nothing without it); reputation feeds; the
   device token channel (`report-device`). Until then v1's sources are
   what members register, verify and attest, imported scan reports (nmap
   XML) the organization ran itself, and the free public feeds (NVD,
   CISA KEV, GitHub advisories). Email and webhook notices stay
   unscheduled; v1 notifies in the app.
8. **Mobile first, and a web app**, as every app (AGENTS.md rules 7 and
   8; ADR-0008).

## Build order

1. This ADR; Sentinel's specs aligned to it in
   `dutiva-canada/cyber-security`.
2. The backend there: the shared schema, the domain's tables, the
   control catalogue's seed, self-serve, RLS, the lockdown, tested on a
   local Postgres with an enumeration of what anon and each role reach;
   applied once the project exists.
3. The core: domain `sentinel`, `Core::open_sentinel`, the door, the
   estate and its sync, the rules of decision 4; both bindings.
4. `apps/sentinel`: the shell and the five destinations over a
   `CorePort` and an in-memory fake, phone and laptop, EN and FR, light
   and dark; the web shell.
5. Vigil (decision 5), the sweep (`sentinel-bot`) and the probe
   (`sentinel-probe`, decision 6).
6. Hardening; the project, live.

## Consequences

- Sentinel is reachable by anyone, so its RLS and the probe gate carry
  the weight the invite list used to: a test enumerates what each role
  and a stranger can reach, and the gate refuses an unproven address in
  code, not in a prompt.
- Self-serve probing makes Dutiva's server the one sending packets; the
  address proof, the private-address refusal, the rate limits and the
  audit trail are what keep it from being aimed at someone else.
- A member's own cloud model can see what they paste into Vigil; the
  estate itself goes only to `dutiva`, never to a local model.
- Until Sentinel's project exists, the app is tested only over a fake;
  going live is one step once the plan allows it.
