# SEC-02 identity-provider evidence report

<!-- evidence-metadata
date: 2026-12-29
environment: local
result: see-record
products:
-->

**Date:** 2026-12-29 UTC
**Status:** narrow evidence track; accepted as evidence for the SEC-02 need-based architecture direction, not an ADR amendment or production identity implementation.
**Workspace:** `/home/ubuntu/sec02-spike`

## Verdict

The evidence supports the recorded SEC-02 direction: a **split, need-based posture** rather than one universal provider:

1. **No conventional account remains the default** for personal products where pairing/device credentials can satisfy the need.
2. **Ory is the most promising self-hosted candidate for first-party product accounts** because Kratos is small, API-first, exportable and showed low local operational footprint. It is not a complete OIDC provider by itself; add Hydra and login/consent only when standards-based delegated authorization is truly required.
3. **Managed sign-in remains the lowest-operational-burden option** and may be the right pragmatic choice for an early cloud-backed product, provided the specific provider's export, region, passkey/MFA, session and pricing evidence is accepted before adoption.
4. **Keycloak is strategically strong but operationally heavy for a solo developer.** It is best reserved for concrete organization/B2B/enterprise-SSO requirements, not ordinary product sign-in.
5. **Custom identity remains excluded.**

This resolves the architecture-level posture, not the provider for any specific product. The next evidence gate should be one concrete product pilot before a provider is adopted for that product.

## Local smoke evidence

| Measured item | Keycloak 26.8.4 dev mode | Ory Kratos v1.1.0 dev mode |
|---|---:|---:|
| Container image size | 751 MB | 85.5 MB |
| First local readiness | 29.9 s launch-to-ready | 1.7 s launch-to-ready |
| Observed memory after smoke activity | about 1.2 GiB | about 35 MiB |
| Smoke result | 6/6 passed | 6/6 passed |
| Smoke elapsed after startup | 835 ms | 82 ms |
| Smoke scope | admin token, realm creation, OIDC client creation, user creation, direct grant, userinfo | registration flow, password registration, session token, whoami, login flow, password login |
| Development mode caveat | embedded/dev database, no production TLS/database/backup topology | in-memory DSN, no production PostgreSQL/email/UI topology |

These results do not mean Keycloak is always slow or Ory always fast. They do show the baseline operational weight a solo developer must understand before even reaching production configuration.

## Important architectural distinction

**Ory Kratos is not a complete OAuth2/OIDC provider by itself.** Kratos handles identity, credentials, registration, login, recovery, MFA and sessions. Ory Hydra handles OAuth2/OIDC token issuance, clients, consent and discovery. Ory's own documentation states that Hydra delegates user authentication to an external login provider such as Kratos.

That makes the comparison asymmetric:

- For **first-party Dutiva apps using product-owned sessions**, Kratos may be enough.
- For **standards-based OIDC/SAML/enterprise SSO or third-party delegation**, Keycloak or managed sign-in is more directly integrated; self-hosted Ory becomes a multi-component design.

## Decision matrix

| Criterion | Managed sign-in examples: Auth0, Supabase Auth, Firebase/Identity Platform | Keycloak self-hosted | Ory self-hosted |
|---|---|---|---|
| Control and portability | Lowest control; portability depends on provider export support. | High control; integrated IdP and OIDC/SAML features. | High control for identity data; modular architecture. |
| Exit/migration evidence | Variable. Auth0 password-hash export is support-gated and not guaranteed at a required date; Supabase/Firebase require separate verification. | Realm export can include users/credentials, but export/import is not a simple online backup and has consistency caveats. | Strong documented admin export; password hashes can be included explicitly. Sessions are not part of identity export. |
| Passkeys/MFA | Generally strong, but plan- and provider-dependent. Auth0 documents passkeys in all plans; Firebase MFA requires Identity Platform; Supabase free includes basic MFA but advanced/phone features are paid. | Supports WebAuthn/passkeys and MFA through configurable authentication flows. | Supports passkeys/WebAuthn, TOTP, lookup secrets and step-up MFA. |
| Session/revocation | Managed and mature, but exact revocation/visibility varies by provider and plan. | Integrated session administration and revocation; access-token revocation has protocol/client caveats. | User/admin session listing and revocation are documented; OIDC token behavior requires Hydra if used. |
| Region/subprocessor/privacy | Provider-specific; must be verified contractually before use. | Dutiva-controlled deployment region and data flow, at the cost of operating it. | Dutiva-controlled if self-hosted; Ory Network is managed and needs the same managed-provider review. |
| Incident control | Provider handles much of incident response, but Dutiva depends on provider status and support. | Maximum local control, but Dutiva owns detection, patching and response. | Maximum local control for self-hosted components, but Dutiva owns detection, patching and response. |
| Cost at realistic scale | Often free/cheap at small scale. Examples observed: Supabase free includes 50,000 MAU and Pro includes 100,000 MAU then $0.00325/MAU; Auth0 free includes up to 25,000 MAU, with paid jumps for production/B2B features; Identity Platform includes 50,000 ordinary MAU but only 50 SAML/OIDC MAU before per-MAU pricing. | No per-user license, but infrastructure plus operator time is substantial. | No per-user license for open-source self-hosting, but infrastructure plus operator time; enterprise/security-patch offerings are commercial. |
| Solo operational burden | Lowest. | Highest in this comparison: large footprint, complex realm/client model, production database/TLS/upgrade/backup burden. | Moderate: small services and API-first model, but headless UI and multi-component OIDC architecture add work. |
| Product isolation/pairwise identity | Separate projects/tenants can preserve isolation, but the provider may still see cross-product authentication metadata if one tenant is shared. | Separate realms or instances can isolate products; many instances are too heavy for solo operation. | Separate projects/deployments or schemas can isolate products; operationally lighter than Keycloak but still real work. |
| UI/product fit | Hosted or SDK-provided UI accelerates delivery but may constrain native/local feel. | Integrated login pages and account console, but customization is another system to maintain. | Headless API fits Dutiva-controlled native UX, but Dutiva must build and maintain the UI. |

## Product-need interpretation

### Personal product sync/account needs

Examples: optional cross-device sync, account-backed backup, community identity.

Best fit to investigate first: **Ory Kratos for self-hosted first-party sessions** or a carefully selected managed provider if operational risk dominates. Keycloak is probably excessive unless the product needs standards-based external federation.

### Organization/B2B identity

Examples: Dutiva Web/HR organization members, enterprise SSO, role-bearing organizational access.

Best fit to investigate first: **managed sign-in or Keycloak**, because OIDC/SAML, organization onboarding, enterprise federation and administrative policies matter more than minimal footprint. For a solo developer, managed sign-in is operationally safer unless privacy/control requirements are decisive.

### Accountless/pairing products

No conventional identity provider should be introduced merely because it is available. Device credentials and pairing remain the preferred architecture.

## Cost evidence observed from public documentation

These are point-in-time documentation observations, not contractual quotes:

- **Supabase:** free plan includes 50,000 MAU; Pro includes 100,000 MAU, then $0.00325 per additional MAU. Basic MFA is included in free; advanced phone MFA, SAML SSO, session timeout controls and other advanced features are plan-dependent.
- **Auth0:** free tier documented up to 25,000 MAU; passkeys are documented as available in all plans. Paid production/B2B feature steps can jump materially, especially for organizations, enterprise connections, advanced MFA and audit-log streaming.
- **Firebase/Identity Platform:** ordinary authentication has a 50,000 MAU no-cost tier, but MFA/OIDC/SAML/multi-tenancy require Identity Platform capabilities; SAML/OIDC MAU pricing is much more restrictive than ordinary email/social sign-in.
- **Ory Network:** published pricing observed at $770/year for Production and $9,350/year for Growth; enterprise/multi-region/data-residency features are higher-touch. Self-hosting avoids per-user pricing but transfers the burden to Dutiva.

## Key evidence gaps

No real managed-provider tenant was created. Before selecting a managed provider, a concrete pilot must verify:

- passkeys and MFA in the exact target plan;
- browser and native/mobile behavior;
- session revocation and logout semantics;
- export of identities, credentials/password hashes, metadata and audit-relevant records;
- deletion/erasure behavior;
- region, subprocessors, retention and incident notification terms;
- pricing at realistic Dutiva scale, including inactive versus active users;
- separate product tenants/projects and whether cross-product metadata correlation is avoidable.

Self-hosted gaps also remain:

- production PostgreSQL/TLS/backup/upgrade topology;
- email/SMS delivery;
- browser/native passkey UX;
- Hydra/login/consent proof for OIDC use cases;
- migration rehearsal into and out of the provider;
- administrative access control and audit evidence.

## Recommendation for the next evidence gate

Run one scoped pilot per need type only when that product need becomes real:

1. **First-party personal cloud account pilot:** Ory Kratos versus one managed provider, using a non-production product-scoped test app. Measure implementation effort, native UX, passkeys, session revocation, export/delete and operational runbooks.
2. **Organization/B2B pilot when needed:** Keycloak versus managed sign-in, focused on organizations, OIDC/SAML, admin operations, onboarding/offboarding and solo operational burden.

Until then, the safest architecture position is: **accountless/pairing first; provider selected per concrete product need; no central cross-product identity; no custom identity system.**

## Sources used

- Keycloak Docker guide: `https://www.keycloak.org/getting-started/getting-started-docker`
- Keycloak session administration: `https://www.keycloak.org/docs/latest/server_admin/index.html`
- Keycloak import/export: `https://www.keycloak.org/server/importExport`
- Ory Kratos Docker guide: `https://www.ory.com/docs/kratos/guides/docker`
- Ory Kratos quickstart: `https://www.ory.com/docs/oss/kratos/quickstarts/quickstart`
- Ory session management: `https://www.ory.com/docs/kratos/session-management/list-revoke-get-sessions`
- Ory identity export: `https://www.ory.com/docs/kratos/manage-identities/export-user-accounts-identities`
- Ory Hydra/Kratos separation: `https://www.ory.com/hydra`
- Supabase pricing/MAU documentation: `https://supabase.com/pricing`, `https://supabase.com/docs/guides/platform/manage-your-usage/monthly-active-users.md`
- Auth0 pricing/passkey/export documentation: `https://auth0.com/pricing`, `https://auth0.com/blog/all-you-need-to-know-about-passkeys-at-auth0/`, `https://auth0.com/docs/manage-users/user-migration/export-password-hashes-and-mfa-secrets`
- Firebase/Identity Platform pricing/comparison: `https://firebase.google.com/pricing`, `https://docs.cloud.google.com/identity-platform/docs/product-comparison`, `https://cloud.google.com/identity-platform/pricing`
