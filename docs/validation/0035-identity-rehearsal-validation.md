# Identity provider rehearsal evidence

Source: [ADR-0035](../archive/adr/0035-sign-in-and-consolidation.md). Dated evidence and implementation history preserved from the ADR; not a new decision. Where the record contains a founder-approved condition it remains applicable as referenced by the ADR.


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

