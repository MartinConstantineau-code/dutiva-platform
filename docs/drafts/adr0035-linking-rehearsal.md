# ADR-0035 synthetic linking rehearsal flows

**Status:** Draft rehearsal plan (2026-12-05). ADR-0035 remains proposed.
This document does not authorize implementation, production auth changes,
shared accounts, data movement, or use of member data.

## Scope

The rehearsal uses synthetic people, synthetic email addresses and disposable
projects only. Its purpose is to prove or reject the account-link lifecycle
before ADR-0035 is accepted. It must remain possible at no cost; a disposable
cloud project is used only if it is explicitly approved and creates no charge.

The product-side verifier in the first rehearsal is a local mock, not a Dutiva
product. Supabase-specific validation is a later gate because only Supabase can
prove what its Auth identity rows and custom-OIDC validation store.

## Terms and identifiers

- `central-user`: the identity provider's internal user id. It must never be
  written to a product database or emitted in a product token.
- `sub-A` / `sub-B`: pairwise subjects issued to two product clients. They
  must differ and must not be derivable from `central-user` or each other.
- `product-user-A`: the local account id inside product A.
- Product A and product B may independently hold the same email because the
  person typed it into both local sign-in flows. Neither may receive the other
  product's identifier, an email hash, a device id or a central subject as a
  correlation key.

Expected stored state:

- the provider stores the sign-in credential, the person's explicit product
  link/consent records, audit times and revocation state;
- the product stores only its local account id, issuer, product client id,
  pairwise subject, link time and revocation/unlink state;
- neither store copies product content across the boundary.

Client prerequisites for every run:

- each product client has a distinct pairwise sector;
- authorization-code flow uses PKCE with S256; password/direct grants are
  automation-only and never the product flow;
- identifying default scopes are removed unless a reviewed amendment says a
  product truly needs one;
- wildcard redirect URIs, implicit flow and tenant-wide identifiers are not
  accepted.

## Flow 1 — link an existing product account

1. Create synthetic central user `central-a@example.invalid` and synthetic
   product-A local user `product-a@example.invalid`. They may be the same
   address in one run and different addresses in another.
2. Sign in to product A with its local email code.
3. Choose **Use my Dutiva sign-in**. Before any redirect, the product shows
   in English and French: which product is being linked, that other products
   are not linked or shown, that local sign-in remains, and how to unlink.
4. Product A creates a short-lived, single-use link attempt containing a
   PKCE verifier, state, nonce, product client id and local account id. It
   stores only hashes of replay-sensitive values plus expiry.
5. The browser goes to the provider's product-A client. The person signs in
   to the central account or creates it. The provider consent screen names
   only product A; it must not list other linked products.
6. Product A exchanges the authorization code server-side and validates
   issuer, audience, expiry, nonce, signature and key id through OIDC
   discovery/JWKS.
7. The product rejects the assertion if it contains the central user UUID, a
   tenant-wide `oid`, an unexpected email/name/username claim, or a subject
   already linked to a different product account.
8. If the pairwise subject is unlinked, product A writes the product-local
   link. If it is already linked to the same account, the retry is idempotent.
9. The person sees a confirmation that product A alone is linked. No merge,
   copy or synchronization of product records occurs.

Pass evidence: before/after product link row, redacted token claim list,
negative claim check, idempotent retry, wrong-product replay rejection and a
screen capture of the consent/confirmation wording with synthetic data.

## Flow 2 — link a second product with the same email

1. Create product-B local user using the same email as product A in one run,
   then a different email in another.
2. Repeat flow 1 independently in product B, using the existing central
   session where appropriate.
3. Prove `sub-A != sub-B`, neither equals `central-user`, and neither product
   receives the other product's subject or any link list.
4. Reuse product A's assertion or audience in product B as a negative
   control; validation must fail.
5. If either pairwise subject is already linked to a different local account,
   stop at an account-collision state. There is no automatic merge, even when
   the email addresses match.

Pass evidence: two redacted token claim sets, differing pairwise subjects,
failed cross-product replay, collision failure state and proof that local
accounts and content remain separate.

## Flow 3 — sign in after linking

1. Sign out of product A.
2. Sign in through the central provider. Product A resolves the pairwise
   subject to `product-user-A` and creates only a product-local session.
3. Prove local email-code sign-in still works for the same product account.
4. Revoke the central session. The already-signed-in product session follows
   product-local expiry rules; new federated sign-in fails while local
   sign-in continues.

Pass evidence: product session belongs to the same local account, no central
session id is needed by the product after validation, and provider outage or
revocation does not lock out local sign-in.

## Flow 4 — unlink from the product

1. From product A settings, require a fresh product-local or federated
   authentication before unlinking.
2. Show exactly what will happen: product data stays, local sign-in stays,
   only the central sign-in link for product A is removed.
3. Product A deletes or marks revoked its pairwise-subject link.
4. The provider's matching consent/link record must also be revoked through
   a demonstrated mechanism. If the provider cannot propagate or prove that
   revocation, the provider candidate fails this part of the rehearsal.
5. A subsequent federated sign-in must not silently recreate the link. It
   must return to the explicit linking flow.
6. Local product sign-in must continue unchanged.

Open technical point: pairwise OIDC issuance is not the same thing as link
lifecycle management. Keycloak consent/account-console revocation,
back-channel logout, or a small provider-adjacent link service inside the
same privacy boundary must be proven before this flow can be marked passed.

## Flow 5 — unlink from the central account

1. In the provider account surface, the person sees only their own linked
   product labels and chooses product A.
2. The provider requires fresh authentication, explains that product records
   are not deleted, and revokes the product-A link/consent.
3. The product must not retain a usable federated sign-in path. A stale
   product-side row must fail closed and require explicit relinking rather
   than silently restoring access.
4. Products B and any other clients are unaffected and are never shown to
   product A.

Pass evidence: revocation time on both sides or a documented propagation
limit, failed federated sign-in after revocation, working local sign-in and
no cross-product exposure.

## Flow 6 — erase one product account

1. Export or delete product A using that product's normal erasure flow.
2. Product A deletes its local account, product data and pairwise-subject
   link. This must not depend on the identity provider being available.
3. Only after product erasure is confirmed, the provider deletes the matching
   product-A link record. Product B's link and records remain untouched.
4. A later federated sign-in for product A cannot resurrect the erased
   product account or product data.

Pass evidence: product data gone, product link gone, provider link gone or
explicitly unresolved as a provider failure, and no effect on product B.

## Flow 7 — erase the whole Dutiva sign-in

1. The provider shows the person the products they chose to link. This list
   is visible only to the person inside the provider account surface, never
   to a product.
2. The person confirms that deleting the central sign-in does not delete
   product accounts or product records.
3. Before deletion, each linked product must either have a working local
   sign-in/recovery path or the person must explicitly acknowledge loss of
   federated access to that product.
4. The provider deletes `central-user`, credentials, link/consent records,
   user-specific secret material and references no longer needed, sessions
   and audit data according to the written retention schedule. Client-level
   pairwise-salt continuity is retained for remaining users.
5. Product local accounts and records remain product-scoped. They must not
   receive a deletion cascade.

Pass evidence: central identity gone, no hidden cross-product deletion,
product-local sign-in or acknowledged access-loss state proven, and retention
times documented.

## Flow 8 — incident and failure rehearsals

| Incident | Required rehearsal | Pass condition |
|---|---|---|
| Provider unavailable | Stop the provider after a product session exists | Existing product session follows local rules; local sign-in still works; federated sign-in fails clearly |
| Signing-key rotation/compromise | Rotate RS256 keys with overlap, as already proven locally for Keycloak | Old tokens validate only during overlap; new tokens use the new key; pairwise subjects do not change |
| Pairwise-salt loss/rotation | Change and restore the salt, as already proven locally | Salt loss changes every pairwise subject and is treated as a re-linking incident, never a silent migration |
| Token replay across products | Present product A's token to product B | Rejected by audience/subject validation |
| Scope creep | Request `openid profile email` from a minimized product client | Product still receives no email/name/username unless a reviewed ADR change says otherwise |
| Mistaken link/collision | Link the same pairwise subject to a second local account | Fails closed; no merge; recovery requires explicit proof |
| Central account compromise | Revoke sessions and product links | New federated access stops; local product access follows product policy; audit records remain time-limited |

## Evidence checklist

The rehearsal is incomplete unless it records all of the following with
synthetic data:

- redacted claim keys and values classifications, never bearer tokens;
- product-side stored rows before and after each transition;
- provider-side link/consent rows before and after each transition;
- negative checks for `central-user`, tenant-wide ids, email hashes, device
  ids, other-product pairwise subjects and unexpected identifying claims;
- timestamps for propagation/revocation;
- exact bilingual copy shown before linking, unlinking and erasure;
- failure screenshots or logs for collision, replay, outage and revoked
  sign-in;
- a written list of anything the provider cannot prove.

## First mock lifecycle rehearsal result (2026-12-05)

`tool/rehearse_keycloak_lifecycle.py` ran the mock product verifier against a
fresh disposable local Keycloak realm with synthetic users only. Twelve of
thirteen checks passed: initial linking, idempotent retry, collision refusal,
federated sign-in resolution, distinct second-product subjects, cross-product
replay rejection, scope-creep rejection, explicit unlink/relink, product-scoped
erasure, central-erasure containment and stopped federated sign-in after
central-user deletion.

The remaining direct-grant check did **not** pass: Keycloak exposed zero
manageable consent records for that automation. A follow-up browser-like
authorization-code/PKCE rehearsal in
`tool/rehearse_keycloak_pkce_consent.py` then passed all four checks: sign-in
issued tokens, consent created a manageable provider link record, revocation
deleted that record, and a later sign-in recreated it only through a fresh
flow. This closes the local proof-of-mechanism gap, but it is still not a
product implementation or a Supabase validation.

`tool/rehearse_keycloak_erasure_outage.py` completed the remaining local
outage/erasure-ordering control with six of six checks passing. A bounded
token lifetime was present; a mock product-local erasure completed while the
provider was stopped; new federated sign-in failed closed during the outage;
the provider link survived until explicit deletion rather than disappearing
or merging silently; and the provider link was deleted after product erasure
was confirmed. Together with the pairwise, lifecycle and PKCE rehearsals,
this completes the free local Keycloak evidence. Supabase acceptance,
residency/contracts, production operations and cost remain external gates.

## Remaining provider-specific gates

Local Keycloak has already passed pairwise subject issuance, claim
minimization, OIDC/JWKS validation and signing-key/salt separation. It has
not yet passed the product-link lifecycle, Supabase validation, residency,
operations or cost gates. Microsoft, Ory, Supabase or another candidate must
run the same flows rather than inheriting Keycloak's evidence.

No production configuration or member data may be used until ADR-0035 or a
successor is accepted and the legal/privacy gates in that ADR are complete.
