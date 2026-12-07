# ADR-0035: One opt-in Dutiva sign-in; product data does not consolidate

**Status:** Proposed (2026-11-28). Founder direction the same day:
Option C — central identity, product data separate — is the preferred
target. This remains a design draft for founder review. Nothing here
supersedes [ADR-0002](0002-identity-and-cross-domain-memory.md),
authorizes a shared account, or authorizes moving any product's data
until the founder accepts it and the legal/privacy gates in decision 7
are complete.
**Date:** 2026-11-28
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva product, its Supabase project, its auth
configuration, Press/Ops/Sentinel's launch preparation, and the future
Dutiva sign-in.
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(separate identities today; one opt-in sign-in is the amended long-term
direction), [ADR-0001](0001-native-platform.md) (separate native apps),
[ADR-0025](0025-one-marketing-site.md) (one site does not mean one account),
and [ADR-0033](0033-pricing.md) (no agent or bundle works across products
on the server under ADR-0002).

## Current reading

Proposed only: no production federation, database consolidation or relaxation of product separation is authorized. The accepted HR/Careers shared-account arrangement in ADR-0026 predates this draft and must be addressed explicitly in a successor decision. Pairwise identifiers, opt-in linking, erasure, legal review and synthetic rehearsals remain gates, not implementation authorization. Provider prices and rehearsal results are dated evidence. The existing separate Press/Ops/Sentinel backends are recorded by ADR-0031.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

ADR-0002 chose one account per product, in that product's own Supabase
project, with no shared session or server-side identity link. Its
2026-11-27 amendment kept those rules binding but set the long-term
direction: one opt-in Dutiva sign-in, designed under a superseding ADR.

Preparing Press, Ops and Sentinel exposed the cost side of the current
shape. Supabase bills by organization plan plus per-project compute. On
current published prices, in USD before tax and metered usage:

- one Pro organization is $25 a month and includes a $10 compute credit;
- one Micro project is about $10 a month;
- in a paid organization Nano is not cheaper than Micro;
- putting Press, Ops and Sentinel into the existing Pro organization as
  three separate projects brings that organization to about $55 a month
  with Wellness included, while `dutiva` and INVEST remain free projects;
- consolidating those three backends into one project would bring the
  same organization to about $35 a month. The direct saving is only
  about $20 a month;
- a fully consolidated six-product project could be cheaper still, but
  would concentrate every product's member data, availability, backups
  and breach impact in one place;
- a two-backend split — one business-product project and one
  personal-product project — could cost about $35 a month in one Pro
  organization once everything was migrated. Compared with six separate
  product projects in that organization (about $75 a month), the saving
  is about $40 a month. That saving comes with a large migration and a
  much larger breach/correlation boundary.

The founder asked whether multiple products could share one Supabase
project if it is well built. The crucial distinction is:

- **identity consolidation** — one way to prove who you are; and
- **data consolidation** — one database/project holding several products'
  records.

They are separable. Single sign-in does not require a shared product
database, and a shared product database is not required for single
sign-in.

Supabase now has two relevant capabilities, both needing proof before
use here:

1. A Supabase project can act as an OAuth 2.1/OIDC identity provider
   (the OAuth server feature, currently beta). Published examples put the
   same user UUID in `sub` across clients; pairwise subject identifiers
   are not documented.
2. A Supabase project can trust a custom OIDC provider as third-party
   auth. That path uses the provider token directly; it does not by
   itself create a different local subject per product. Third-party MAU
   is separately metered beyond plan quotas.

## Decision proposed

1. **Do not consolidate product data to save money.** A product's records
   stay in that product's own Supabase project. There is no shared schema,
   foreign data wrapper, replication, service key, telemetry id or staff
   query across products. This restates ADR-0002 rather than weakening it.
2. **Press, Ops and Sentinel launch as three backends.** The roughly
   $20/month saved by putting them in one project does not justify a new
   auth and data boundary during launch. Their creation can be delayed
   until deployment is ready because compute is billed hourly; timing is
   the safe cost lever.
3. **One sign-in is an identity layer, not a data merge.** The target is
   an opt-in Dutiva identity provider. A person may link a product
   account to it, sign in through it, or keep that product's local email
   one-time-code account forever with no feature loss.
4. **Products must not receive one stable cross-product subject.** Each
   product sees a different pairwise identifier, or a local account id
   that cannot be derived from another product's identifier. A product
   database must not store the central subject, an email hash, a device
   id or any other key that joins it to another product.
5. **The identity provider is the only place that may know the link
   graph.** It must store the minimum needed: the sign-in credential,
   the products the person chose to link, product-specific pairwise ids,
   audit times, and revocation state. It must not read product content,
   receive product telemetry, or expose a list of a person's products to
   any product.
6. **HR and Wellness stay special.** Wellness is never federated with
   the HR product. Whether HR participates in the first Dutiva sign-in
   rollout is an open founder/legal question below; it is not assumed.
   Personal and business products are never shown as one account graph.
7. **Nothing ships before the legal and privacy gate.** The superseding
   implementation needs a privacy impact assessment of the provider's
   link graph, legal review under Law 25/PIPEDA, updated bilingual
   privacy notices, a written breach/erasure model, and founder acceptance
   of this ADR or its successor.
8. **Provider choice is not yet settled.** Supabase's built-in OAuth/OIDC
   server is attractive operationally, but its documented stable `sub`
   does not satisfy decision 4 as written. It may be used only if a
   pairwise-subject mode, a standards-correct custom claim flow that
   products can enforce without seeing the central subject, or another
   audited mechanism is proven in a rehearsal. Otherwise evaluate an
   OIDC provider that supports pairwise subjects natively. Do not build
   custom cryptography or a bespoke token service.
9. **Local sign-in remains.** Email one-time codes inside each product
   stay available. Linking is explicit per product, reversible, and never
   silently merges accounts. If the identity provider is unavailable, an
   already-signed-in product session is unaffected; new federated sign-in
   may fail while local sign-in continues.
10. **Erasure stays product-scoped.** Deleting a product account deletes
    only that product's account and data. The identity provider deletes
    that product's link and pairwise id after the product confirms
    erasure. Deleting the whole Dutiva sign-in is a separate explicit act
    and never itself deletes product records unless the person is told
    and confirms each product consequence.

## Why shared product databases are rejected

A shared Supabase project has one Auth user pool. Even with separate
schemas and careful RLS, Press, Ops and Sentinel would share the same
account identity and session graph. Edge functions, cron jobs, logs,
backups, connection pools, service keys and project staff access would
sit in one blast radius. RLS can prevent many accidental reads, but it
cannot make the shared auth graph disappear.

That design can be made internally consistent only by redefining the
products as one product with modules, not by calling it three separate
products. Such a redefinition would need its own ADR, at minimum:

- one organization/workspace model the member expects to be shared;
- schema-per-module isolation and no cross-module queries except through
  explicitly reviewed, product-owned interfaces;
- separate export, erasure and audit behaviour per module, even where
  rows share an organization;
- legal/privacy review of the shared business graph;
- backup/restore and incident rules for one blast radius;
- proof that project-wide function secrets, logs and cron jobs do not
  weaken module isolation; and
- a migration plan that never mixes in Wellness, Invest, Careers or HR's
  personal/employment data without separate legal analysis.

This ADR does **not** approve that redefinition. It remains inferior for
launch because it saves only about $20/month while creating the hardest
part of the ecosystem before the privacy and product model is settled.

## Business-suite and personal-suite consolidation

The two-backend version of the idea separates the products by audience:

- **Business backend:** HR, Press, Ops and Sentinel, or a narrower
  operations suite of Press, Ops and Sentinel.
- **Personal backend:** Wellness, Invest, Careers and Library.

This is meaningfully better than one monolith because it limits the
blast radius and roughly matches how the products are sold. It is still
not one neutral infrastructure decision.

A **personal suite** is rejected. Wellness holds health-adjacent records,
Invest holds financial records, Careers holds job-search and employment
intentions, and Library can reveal private media, documents and reading.
Putting them behind one auth pool and one database creates exactly the
correlation graph ADR-0002 exists to prevent, even if every table has
correct RLS. A person may deliberately carry an item between products;
Dutiva should not hold one standing server-side map of those parts of
their life. Encryption would need a separate end-to-end design before it
could change this conclusion, because metadata and backups still matter.

A **business suite** is the only plausible consolidation. Press, Ops and
Sentinel all organize work around an organization's estate, reputation,
operations and risk. A member may reasonably expect one organization
workspace there, and a Business Suite bundle already points that way.
Even then, HR is different: its records concern employees as data
subjects, not only the customer organization, and it is already live.
The plausible first suite is therefore **Press + Ops + Sentinel only**,
with HR separate. That suite would have to be designed as one product
with modules, not three independent products quietly sharing a project.
The conditions are at least:

- one organization and membership model, visible as such to members;
- schema-per-module data separation, with no cross-module reads except
  through explicitly reviewed interfaces;
- module-level export, erasure, audit, plan and consent semantics that
  still work when one organization uses only one module;
- proof that shared edge-function secrets, logs, cron jobs, database
  roles and backups do not let one module act outside its declared reach;
- legal/privacy review of the shared business graph; and
- a migration/rollback plan written before the first real organization
  uses it.

This ADR does not approve that suite. It says only that business-suite
consolidation is a legitimate product-boundary question, while personal
suite consolidation is not. Cost alone does not justify either one.

## Options considered

| Option | Monthly shape, current prices | Privacy/security | Build cost | Assessment |
|---|---:|---|---|---|
| A. Separate auth and data everywhere (today) | Highest Supabase compute cost | Strongest isolation | None new | Correct for launch |
| B. Press/Ops/Sentinel share one business-suite project | Saves about $20 versus three new projects | Shared organization/auth graph; narrower blast radius than a monolith | High product redesign before launch | Plausible only as a deliberate suite ADR |
| C. Central identity, product data separate | Adds an identity service/project; product compute unchanged | Strong product isolation; provider holds a controlled link graph | High and aligned with long-term direction | **Preferred target** |
| D. One monolith project for all products | Cheapest Supabase compute | Weakest: correlation graph plus all content in one blast radius | Very high migration and assurance cost | Rejected |
| E. One business backend plus one personal backend | About $35/month after migration versus about $75 separate | Business side conceivable; personal side unacceptably correlates sensitive life domains | Very high migration and assurance cost | Personal half rejected; business half needs its own ADR |
| F. Self-host Supabase/Postgres components | Lower infrastructure bill possible | Security/operations burden moves to one developer | Very high ongoing cost | Rejected for launch |

## Proposed implementation order, if accepted

1. **Paper rehearsal first:** a small non-production identity-provider
   proof of pairwise subject issuance and product-side validation, with
   no member data.
2. **ADR acceptance and legal review:** complete decision 7 before any
   production auth configuration changes.
3. **New products first:** Press, Ops or Sentinel may rehearse linking
   only after their normal launch backends are stable. Existing live
   products are not migrated first.
4. **Opt-in linking:** each product gains "Use my Dutiva sign-in" in
   settings. The product shows exactly what linking does, in English and
   French, before any redirect.
5. **Personal products last:** Wellness and Invest come only after the
   business flow, erasure, incident response and provider audit are
   proven. Wellness never federates with HR.
6. **No feature may require linking.** A product works the same with its
   local account, apart from the convenience of using the shared sign-in.

A detailed cost/legal comparison lives in
[docs/drafts/identity-provider-comparison.md](../drafts/identity-provider-comparison.md).
Its short conclusion: no candidate is simultaneously cheapest,
Canada-only, managed and pairwise-correct today; the hard choice is
between strict Canadian control (Keycloak), managed cost/pairwise fit
(Microsoft, cross-border legal approval required), operational simplicity
(Supabase, pairwise relaxation required), and Ory as a technically strong
fallback with no documented Canada region. The synthetic account-link
lifecycle rehearsal is drafted in
[docs/drafts/adr0035-linking-rehearsal.md](../drafts/adr0035-linking-rehearsal.md).

## Provider candidates to rehearse

The next decision is not "which brand", but which candidate can prove the
privacy properties in a disposable rehearsal. Current published material
leaves three visible candidates:

| Candidate | Pairwise `sub` | Cost/operations | Initial assessment |
|---|---|---|---|
| Supabase OAuth/OIDC server | Still not documented; the current OIDC discovery/UserInfo flow exposes the Auth user id as `sub` | Operationally easiest and already in Supabase; standard scopes are limited and custom scopes are not yet available | Fails decision 4 unless pairwise support or a standards-correct mechanism is proven |
| Ory OAuth2/OpenID Connect | Documents public and pairwise subject identifier algorithms | Managed Production is listed at US$770/year; data-residency and multi-region guarantees appear in Enterprise/custom terms rather than the base plan | Leading protocol candidate, but Canada residency, Quebec/Law 25 terms and total cost remain unproven |
| Keycloak | Documents a salted SHA-256 pairwise subject mapper; a local synthetic rehearsal passed the pairwise, minimal-claim, discovery/JWKS and signing-key rotation checks below | Open source and controllable; managed Canada hosting exists, while production still needs high availability, patching, backups, monitoring and operational time | Leading strict-residency candidate on protocol fit, but managed cost/contracts and self-hosted operating cost remain unproven |

No provider is chosen here. The remaining rehearsal must prove:
OIDC discovery/JWKS compatibility with Supabase third-party auth,
Canadian data residency or an approved alternative, local sign-in
coexistence, an existing-email linking proof flow that never merges
accounts silently, unlinking, erasure, incident response, and the true
monthly cost at Dutiva's expected launch volume. Signing-key rotation
independently from pairwise-salt continuity is now proven only for local
Keycloak; any other candidate must prove the equivalent.

### Local Keycloak rehearsal evidence (2026-12-05)

`tool/rehearse_keycloak_pairwise.py` ran against a local `start-dev`
Keycloak container with a random synthetic realm and synthetic users
only. It created Invest/Wellness-like clients whose pairwise sectors
were derived from separate redirect hosts, removed the default profile,
email, roles and web-origin client scopes, and used direct grants only
to automate token issuance. No production project or member data was
used. All sixteen checks passed:

- the pairwise subject differed between the two product clients, stayed
  stable for repeated sign-ins to the same product, differed between two
  synthetic users, and was not the central Keycloak user UUID;
- the access token, ID token and UserInfo response carried the same
  pairwise subject;
- an `openid`-only token omitted email, display-name and username
  claims after the default identifying scopes were removed, and the
  granted scope was minimized to `openid`;
- OIDC discovery exposed issuer, token, UserInfo and JWKS endpoints,
  and RS256 ID/access-token signatures verified against the published
  keys;
- changing the pairwise salt changed the subject, while restoring the
  salt restored it; and
- rotating the RS256 signing key changed new tokens' key id, the old
  token still verified during the JWKS overlap, and the pairwise subject
  did not change.

One operational lesson: Keycloak validates an explicit
`sectorIdentifierUri` as a document containing redirect URIs. The
rehearsal therefore derived each sector from the client's redirect host,
matching the products' separate public hostnames. A production design
must preserve distinct product sectors; putting products under one
sector would defeat the pairwise boundary.

This evidence strengthens Keycloak's protocol fit only. It does not
prove Supabase third-party-auth acceptance, linking/unlinking, erasure,
incident response, Canadian residency, high availability, backups,
monitoring, contractual terms, or operating cost.

## Open questions for the founder/legal review

1. Is HR inside the first single-sign-in rollout, outside it permanently,
   or inside only for people who opt in after a plain explanation that
   their employer still receives no sign-in graph?
2. Which provider can issue pairwise subject identifiers while meeting
   Supabase's custom-OIDC requirements, data-residency needs and budget?
3. Is Supabase's OAuth server acceptable if pairwise subjects cannot be
   guaranteed, or does ADR-0002 condition 1 remain absolute?
4. Where does the provider run, who can access its database and logs,
   and how is that access audited?
5. What exactly happens when the same email has separate product accounts
   before linking: one at a time, proof per product, and no automatic
   merge?
6. What may the identity provider log for abuse prevention without
   becoming a product-usage analytics system?
7. Should a future Press/Ops/Sentinel "business suite" ever be treated
   as one product with modules? If yes, that is a separate product ADR,
   not an implication of this one.
8. If that suite is ever pursued, does HR remain permanently separate,
   join only after an employee-data legal review, or form a second
   business backend? The draft recommendation is permanent separation
   until a later ADR says otherwise.

## Consequences if accepted

**Easier**

- The launch architecture stays simple and compliant while the identity
  design is proven separately.
- Cost decisions are honest: separate backends cost more because they
  buy isolation; consolidation is not smuggled in as a schema detail.
- A member can keep products unlinked while the ecosystem still gains a
  path to one sign-in.

**Harder**

- Dutiva pays for separate product projects plus an identity provider.
- Account linking, erasure and provider availability become critical
  product surfaces.
- Every product auth flow, privacy notice and support runbook must know
  the difference between local and linked sign-in.

**Binding until this or a successor is accepted**

- ADR-0002's rules for code remain binding unchanged.
- No Press/Ops/Sentinel consolidation or shared-auth implementation may
  start from this draft alone.
- Any rehearsal uses synthetic accounts only and no production project
  with member data.
