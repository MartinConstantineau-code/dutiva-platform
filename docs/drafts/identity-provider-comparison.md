# Draft: Dutiva sign-in provider cost and legal comparison

**Status:** draft for the founder and legal review, 2026-11-28.
**For:** [ADR-0035](../adr/0035-sign-in-and-consolidation.md), Option C —
central identity, product data separate.
**Not legal advice.** This is an engineering and procurement comparison.
Law 25/PIPEDA conclusions, cross-border transfer risk, privacy notices
and the final data-residency rule need qualified legal review before any
production auth change.

## Scope and assumptions

Compared here: Supabase's OAuth/OIDC server, Microsoft Entra External ID,
Ory Network/Ory self-hosted, Keycloak self-hosted, and managed Keycloak.
Auth0 and AWS Cognito are not carried forward: the documentation reviewed
does not establish true pairwise subject identifiers per product client, so
they fail the same privacy screen as Supabase's current OAuth server until
proof says otherwise.


Neon and Turso answer different questions:

- **Neon** now has Managed Better Auth and an OAuth/OIDC provider plugin,
  so it is a real identity-provider candidate in principle. Better Auth
  has merged opt-in pairwise subject identifiers. Neon's documented AWS
  regions do not include Canada, so it fails the strict Canada-residency
  screen even though the technical auth fit is promising. It also does not
  replace Supabase Auth/PostgREST/Storage/Edge Functions in the product
  backends.
- **Turso** is a database service, not a human customer identity provider.
  It has a Canada region, but its AgentID/OIDC work is for AI agents, not
  member sign-in. It therefore cannot be the central Dutiva sign-in
  provider. Using it for product data would be a major database/platform
  migration away from PostgreSQL/Supabase services, not a cost-only swap.

Prices are the providers' published list prices checked 2026-11-28, in
USD unless marked otherwise, before tax, exchange-rate movement, metered
usage and any negotiated terms. They are not quotes. The cost examples
assume Dutiva already has one Supabase Pro organization and fewer than
1,000 linked monthly active users at launch.

Two Supabase integration paths must not be confused:

1. **Custom OAuth/OIDC provider in each product's Supabase Auth** — the
   product project performs the OIDC flow, creates/uses its own local
   Supabase Auth user and session, and its existing `auth.users`-keyed
   RLS shape can remain. This is the preferred integration shape.
2. **Third-party-auth JWT trust** — the product project trusts the
   provider's JWT directly. Supabase then requires a `role` claim, `sub`
   becomes the identity used by policies, and text identifiers/RLS need a
   much larger rewrite. This comparison does not recommend that path.

## Short verdict

| Provider | Pairwise subject | Canada residency today | Indicative launch cost | Verdict |
|---|---|---|---:|---|
| **Supabase OAuth server** | **No documented support** — examples use the same user UUID in `sub` | **Yes**, in `ca-central-1` | about **$10/month** incremental for one Micro identity project in the existing Pro org | Cheapest and operationally simplest, but fails ADR-0035 decision 4 unless the founder explicitly relaxes pairwise after legal review |
| **Microsoft Entra External ID** | **Yes** — Microsoft documents `sub` as pairwise per application; `oid` remains tenant-wide and must not be used as the product identifier | **Not guaranteed Canada-only** — Go-Local exclusive residency is documented only for Australia and Japan; a Canadian tenant selection does not prove Canada-only storage | **$0/month core for the first 50,000 MAU**; overage must be verified in the Azure calculator | Best managed cost/privacy fit if cross-border processing is legally acceptable |
| **Ory Network** | **Yes** — documented public/pairwise subject identifier algorithms | **No Canada region documented** — current regions are EU, Japan, US East and US West; operational data is globally replicated | **$770/year** base Production plan (about **$64/month**) plus any applicable usage terms | Strong technical fit, weak residency and cost fit |
| **Keycloak self-hosted** | **Yes** — documented salted SHA-256 pairwise subject mapper | **Yes, if Dutiva deploys it that way** — compute, database, backups, logs and email must all stay in Canada | planning estimate **US$60–150/month** for a minimally resilient production setup, plus operational time; a single-node rehearsal can be **US$10–25/month** | Best strict-Canada/privacy fit, highest operational responsibility |
| **Managed Keycloak** | **Yes** — same Keycloak capability | **Possibly** — providers advertise cloud/region choice, but Canada-only storage, support access and subprocessors must be contractual | Cloud-IAM's published Starter comparison is **€99/month** for up to 250 users; alternatives around **$149/month** | Lower operational burden, high fixed cost, contracts need review |

## Neon and Turso assessment

**Neon as central identity:** technically credible but residency-blocked
for Dutiva's strict Canadian posture. Managed Better Auth stores users and
sessions in the Neon database and can act as an OAuth 2.1/OIDC provider.
Better Auth now has opt-in pairwise subjects using a server-side HMAC key
and per-client `subject_type: "pairwise"` registration. However, Neon's
documented AWS regions are Virginia, Ohio, Oregon, Frankfurt, London,
Singapore, Sydney and São Paulo — no Canada region. If cross-border
identity processing ever becomes acceptable, Neon deserves a synthetic
rehearsal beside Microsoft; until then it cannot satisfy the strict screen.
It is included in auth pricing up to 60,000 MAU per project on Free and
1 million MAU on paid plans, but Postgres compute/storage still apply and
the exact small-production total needs a Neon quote/calculator pass.

**Turso as central identity:** not applicable. Turso Cloud has a Canada
region (`aws-ca-central-1`) and low entry pricing, but it is a database
platform. Its OIDC-related AgentID is explicitly for AI agents approving
sign-ins with keys and inboxes, not a human member identity provider with
Dutiva-controlled enrollment, recovery, consent, unlinking and erasure
flows. Turso can consume external auth-provider JWTs; it does not replace
the provider.

**Neon or Turso as product backends:** out of scope for the sign-in ADR
and not a cheap substitution. The existing backends use Supabase Auth,
`auth.users`-keyed RLS, PostgREST, Storage, edge functions, Vault, pg_cron
and pg_net. Neon is PostgreSQL-compatible but would still require replacing
those Supabase services. Turso is SQLite-first (with experimental Postgres
compatibility) and would require a much larger migration plus replacement
scheduling/auth/API layers. Neither should be considered as a cost-only
alternative during launch preparation.

## Cost detail

### Baseline launch cost, fewer than 1,000 linked MAU

| Provider | Fixed platform cost | Usage cost at this scale | Operational cost | Total practical monthly cost |
|---|---:|---:|---:|---:|
| Supabase OAuth server | one Micro project, about $10 | $0 within Supabase Pro's 100,000 MAU quota | low — same Supabase operating model | **about $10** |
| Microsoft Entra External ID | $0 for first 50,000 MAU | $0 for core sign-in at this scale; SMS and premium add-ons excluded | low/medium — Azure tenant, subscription and application management are new | **about $0** before Azure/supporter overhead |
| Ory Network Production | $770/year, about $64/month | confirm exact metered terms before purchase | low | **at least about $64** |
| Keycloak self-hosted, production-shaped | no licence fee | infrastructure only | high — patching, backups, monitoring, incident response, upgrade rehearsal | **about US$60–150 plus your time** |
| Managed Keycloak | €99/month and up for entry production plans | user/plan dependent | medium/low | **about €99+** |

### Scaling notes

- **Supabase:** Pro includes 100,000 Supabase Auth MAU and 100,000
  third-party MAU per month, then lists $0.00325 per additional MAU. A
  linked sign-in may count activity in both the identity project and the
  product project; confirm how Supabase bills that duplication before
  relying on the estimate.
- **Microsoft:** the first 50,000 External ID MAU are free. The public
  pages consulted did not expose a stable overage number outside the
  pricing calculator, so no overage figure is asserted here. SMS,
  machine-to-machine, Go-Local and governance add-ons are separate.
- **Ory:** Production is a yearly base plan. Confirm current usage
  meters, included seats/MAU, support and whether the required OAuth2
  features are all in that plan before purchase.
- **Keycloak:** software cost is zero, but identity is critical
  infrastructure. The honest cost includes database backups, restore
  rehearsals, monitoring, security patching, Keycloak upgrades, incident
  response and at least two failure domains once members depend on it.

## Legal and privacy comparison

### The data the provider holds

Every central provider creates a link graph: this person chose to link
these Dutiva products. Even without product content, that graph is
personal information and can be sensitive because it reveals use of a
wellness, financial, career or business product. The provider also holds
sign-in credentials or identifiers, email address, authentication times,
IP/device/security logs, consent/linking state and erasure state.

The design must minimize this graph:

- store no product content in the identity provider;
- issue or store pairwise product identifiers, never one shared product
  subject where that requirement stands;
- do not use the provider for product analytics;
- keep security logs only as long as needed;
- document who at Dutiva can query the graph and why;
- test product unlinking, whole-identity deletion and per-product erasure.

### Quebec Law 25 / cross-border processing

Quebec's private-sector act does not simply say "all data must stay in
Canada". Before personal information is communicated outside Quebec, or
an outside provider is entrusted to collect/use/keep it for Dutiva, the
enterprise must conduct a privacy impact assessment considering at least:

1. sensitivity;
2. purpose;
3. protection measures, including contractual measures; and
4. the legal framework where the information is processed.

The transfer must be governed by a written agreement informed by that
assessment. Dutiva remains responsible for the information. If Dutiva's
own product promise is stricter — "data stays in Canada" — then a
provider that cannot contractually meet that promise is not acceptable
without changing the promise and notices, regardless of whether Law 25
could permit a transfer.

### Provider-specific legal notes

**Supabase**

- Positive: existing processor relationship; projects can be created in
  `ca-central-1`; Auth and database infrastructure can stay in the same
  Canadian region.
- Negative: OAuth server is beta; documented examples expose the same
  user UUID in `sub` to every client. Product projects using it as a
  custom OIDC provider may keep local random Supabase user IDs for RLS,
  but the provider subject can still exist in each project's auth
  identity metadata. That fails the strict reading of "no two products
  ever see the same subject id".
- Legal question: whether the local random IDs are enough in practice,
  or whether storing the central subject inside each product's auth schema
  is itself the correlation ADR-0002 rejects.

**Microsoft Entra External ID**

- Positive: Microsoft explicitly documents pairwise `sub` per application;
  mature OIDC service; first 50,000 MAU free; enterprise contracts, DPAs
  and audit material are readily available.
- Negative: the pairwise `sub` does not hide Microsoft's own tenant-wide
  `oid`; products must never use or store `oid`. Canada-only residency is
  not guaranteed by the evidence found. Go-Local exclusive residency is
  documented only for Australia and Japan. A Canada tenant selection may
  still mean North American scale-unit processing.
- Legal question: whether processing in the United States/other North
  American Azure regions is acceptable after a section-17-style privacy
  impact assessment, and whether Microsoft support/access and service
  telemetry are adequately controlled.

**Ory Network**

- Positive: first-class documented pairwise subject identifiers; strong
  OIDC/OAuth focus; data-processing agreement and regional personal-data
  homing documentation exist.
- Negative: no Canada region documented. Personal-data regions currently
  listed are EU, Japan, US East and US West. Operational data is globally
  replicated even when personal data is regionally homed, so counsel must
  determine exactly where linking/session/log records fall. Enterprise
  multi-region/residency options are custom-priced.
- Legal question: whether operational but identifying/token-related data
  replicated globally receives adequate protection and can honestly fit
  Dutiva's Canadian-residency posture.

**Keycloak self-hosted in Canada**

- Positive: documented pairwise subject mapper; no identity data needs to
  leave Dutiva-controlled Canadian infrastructure; no external CIAM
  processor beyond hosting/email/subprocessors chosen by Dutiva; easiest
  to keep the link graph out of a third-party analytics or support system.
- Negative: Dutiva becomes responsible for all security and availability
  controls: patching, CVE response, backups, restore tests, monitoring,
  rate limiting, admin access, key rotation, incident response and
  disaster recovery. A cheap single VPS is not a well-built production
  identity provider.
- Legal question: less about transfer, more about whether Dutiva's own
  safeguards are adequate for the sensitivity of the link graph.

**Managed Keycloak**

- Positive: Keycloak pairwise support plus professional patching,
  backups, monitoring and high availability. Some providers advertise a
  choice of cloud and region.
- Negative: entry production pricing is high for Dutiva's current scale.
  Region choice alone is not enough: the contract must pin Canada-only
  database/backups/logs, support access locations, subprocessors, breach
  notice, audit rights and export/deletion. A free/entry tier with no SLA
  is not enough for launch.

## Security and architecture fit

| Requirement | Supabase | Microsoft | Ory | Keycloak |
|---|---|---|---|---|
| OIDC discovery/JWKS for Supabase custom OIDC | Yes | Yes | Yes | Yes |
| Pairwise `sub` per product client | Not documented | Yes | Yes | Yes |
| Existing product RLS shape can remain | Yes, through Supabase custom-provider sign-in | Yes, same | Yes, same | Yes, same |
| Stable central subject hidden from product databases | No clear guarantee | Yes if only pairwise `sub` is accepted and `oid` is discarded/not requested | Yes if pairwise is enforced per client | Yes if configured per client |
| Email one-time-code/local product sign-in can coexist | Yes | Yes | Yes | Yes |
| Operational maturity of IdP feature | Beta | Mature | Mature | Mature, if operated properly |
| Availability burden | Supabase managed | Microsoft managed | Ory managed | Dutiva or the managed Keycloak provider |
| Lock-in | Moderate; beta feature | High contract/platform gravity, standard OIDC exit | Moderate; open-source lineage | Lowest; open standards/self-hosted export |

A mandatory negative control for every candidate: configure two fake
products, sign in as the same synthetic person, and prove the two product
projects receive different identifiers and cannot derive one from the
other. Also inspect every token and auth identity row for `oid`, email,
central `sub` or another reusable correlation key.

## Recommendation

There is no provider that is simultaneously cheapest, Canada-only,
managed, and pairwise-correct today.

1. **If Canada-only residency is a hard Dutiva promise:** shortlist
   Keycloak first — self-hosted only if Martin accepts the operational
   burden, otherwise managed Keycloak with contractual Canada-only terms.
   Supabase remains attractive only if pairwise is relaxed; Ory and
   Microsoft do not currently prove Canada-only processing.
2. **If cross-border processing can be approved after the Law 25
   assessment:** rehearse Microsoft Entra External ID first. It is the
   strongest managed cost/privacy fit because pairwise `sub` is documented
   and the first 50,000 MAU are free. Keycloak remains the control case.
3. **If operational simplicity inside Supabase outweighs strict
   pairwise:** Supabase is the least expensive credible implementation,
   but accepting it means deliberately replacing ADR-0002 condition 1 in
   the new ADR and documenting why the hidden auth-metadata correlation
   is acceptable. That is a founder/legal decision, not an engineering
   workaround.
4. **Ory stays a fallback:** technically strong, but its missing Canada
   region and $770/year base cost make it inferior to Microsoft for a
   cross-border-approved path and inferior to Keycloak for a strict-Canada
   path.

## Keycloak local rehearsal completed (2026-12-05)

`tool/rehearse_keycloak_pairwise.py` now performs the disposable local
Keycloak negative control with synthetic people and product-like clients.
Its sixteen checks passed on 2026-12-05: pairwise subjects differed by
product, remained stable within one product, hid the central user UUID,
matched across ID/access/UserInfo tokens, and omitted email/name/username
claims after the default identifying client scopes were removed. OIDC
discovery and JWKS validation passed. Changing the pairwise salt changed
the subject; restoring it restored the subject. Rotating the signing key
changed new token key ids, kept the prior token verifiable during JWKS
overlap, and did not change the pairwise subject.

That evidence is protocol-only and specific to local Keycloak. It does
not prove Supabase acceptance, product linking, residency, operations,
contracts or cost.

## Remaining rehearsal checklist

The detailed synthetic account-link lifecycle is in
[adr0035-linking-rehearsal.md](adr0035-linking-rehearsal.md). Before any
production migration or member-facing copy:

- use synthetic people only; no real member data;
- for any candidate other than the rehearsed local Keycloak
  configuration, register two fake product clients and prove pairwise
  subjects differ and signing-key rotation does not change them;
- inspect ID/access/userinfo tokens and Supabase auth identity metadata
  for every possible correlation claim;
- prove Supabase custom-provider sign-in on Flutter web and Android;
- prove local email-code sign-in still works and linking is optional;
- prove unlinking, relinking, product erasure and whole-identity erasure;
- prove token expiry and incident-response behaviour;
- document region of identity records, backups, logs, support access and
  subprocessors;
- obtain the exact DPA/contract terms and current monthly cost;
- write the privacy impact assessment and bilingual notice text for legal
  review.

## Sources checked

- Supabase pricing/auth quotas: <https://supabase.com/pricing> and
  <https://supabase.com/docs/guides/platform/manage-your-usage/monthly-active-users-third-party>
- Supabase custom providers: <https://supabase.com/docs/guides/auth/custom-oauth-providers>
- Supabase third-party JWT requirements: <https://supabase.com/docs/guides/auth/third-party/custom-oidc>
- Supabase OAuth server/token shape: <https://supabase.com/docs/guides/auth/oauth-server> and
  <https://supabase.com/docs/guides/auth/oauth-server/token-security>
- Microsoft pairwise subject: <https://learn.microsoft.com/en-us/entra/architecture/deployment-external-authentication-access-control>
- Microsoft External ID pricing: <https://www.microsoft.com/en-us/security/pricing/microsoft-entra-external-id> and
  <https://learn.microsoft.com/en-us/entra/external-id/external-identities-pricing>
- Microsoft data residency: <https://learn.microsoft.com/en-us/entra/fundamentals/data-residency>
- Ory pairwise subjects: <https://www.ory.com/docs/hydra/guides/openid>
- Ory pricing: <https://www.ory.com/pricing>
- Ory personal-data location: <https://www.ory.com/docs/security-compliance/personal-data-location>
- Keycloak pairwise mapper: <https://www.keycloak.org/admin-api/protocol-mappers>
- Managed Keycloak market comparison: <https://www.cloud-iam.com/alternatives/managed-keycloak-providers>
- Better Auth pairwise subjects: <https://github.com/better-auth/better-auth/pull/8292>
- Neon Managed Better Auth/OAuth provider: <https://neon.com/docs/auth/about> and
  <https://neon.com/docs/auth/guides/plugins/oauth-provider>
- Neon regions/pricing: <https://neon.com/docs/introduction/regions> and <https://neon.com/pricing>
- Turso regions/pricing/auth scope: <https://turso.tech/blog/turso-cloud-new-regions>,
  <https://turso.tech/pricing.md> and <https://docs.turso.tech/sdk/authorization>
- Quebec private-sector act, section 17: <https://www.legisquebec.gouv.qc.ca/fr/document/lc/p-39.1?code=se%3A17&langCont=en>
