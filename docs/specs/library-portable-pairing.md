# Library portable pairing profile `DLP1`

**Status:** accepted implementation profile; first endpoint slice (2026-12-28)
**Protocol:** [`DLS1`](library-sync-protocol.md)
**Endpoint:** [`backends/library/portable/`](../../backends/library/portable/README.md)

`DLP1` is the first member-controlled authentication and pairing binding for
Library's portable PostgreSQL synchronization endpoint. It replaces disposable
operator-provisioned member bearer tokens with pairing-issued, per-device
credentials. It does not create a Dutiva account, an email identity or a
cross-product identity.

## In plain language

Pairing lets an individual device use a member-controlled Archive service. It does not create a Dutiva account or transfer the key that unlocks files. See [Archive](../wiki/Library-App.md).

## More technical details

## 1. Security boundaries

- The endpoint never receives the Library key, recovery key, plaintext item
  content or plaintext device labels.
- Library-key transfer remains the separate existing recovery-code or `DLT1` /
  `DLT2` device-transfer ceremony. Pairing authorizes endpoint access only;
  it never transfers or wraps the Library key.
- Pairing secrets and device credential secrets are generated on the client or
  operator tool that will show them. The endpoint stores only lowercase
  SHA-256 hex hashes.
- A device credential is bound to exactly one member identity and exactly one
  client-generated device id. A credential for one device must not authenticate
  an operation naming another device.
- Device credentials are high-entropy bearer secrets. They are revocable and
  rotatable. The first profile expires a credential 180 days after claim or
  rotation; clients rotate during use well before that boundary. If every
  credential expires or is lost, bootstrap re-issue recovers endpoint access
  only.
- Pairing is rate-limited and one-time. A pairing secret alone does not prove
  possession of the Library key and must not decrypt any Library content.
- TLS remains a transport requirement outside reviewed loopback test fixtures.
  Private or home-network plaintext HTTP is not sufficient because the bearer
  credential would still cross a network link. The credential hash never
  substitutes for transport protection.
- Upgrade recovery does not weaken that rule: a client may open a local vault
  whose saved endpoint was valid before the hardening, but it must reject that
  endpoint before any network send and require correction to a conforming
  endpoint before pairing, registration or sync.

## 2. Secrets and identifiers

All cryptographic secrets are generated before first network use and retained
durably by the client/operator tool so an uncertain response can be retried
exactly.

| Value | Entropy | Who generates it | Endpoint evidence |
|---|---:|---|---|
| bootstrap pairing secret | 160 bits | operator provisioning tool | SHA-256 hash only |
| additional-device pairing secret | 160 bits | already paired active device | SHA-256 hash only |
| device credential secret | 256 bits | the new device | SHA-256 hash only |
| pairing operation id | UUID | active device | durable exact-retry key |
| claim id | UUID | new device | durable exact-retry key |
| rotation operation id | UUID | rotating device | durable exact-retry key |
| device id | UUID | new device before claim | stable credential binding |

Pairing secrets are person-copyable text. The canonical wire text is `DLP1-`
followed by eight hyphen-separated groups of four uppercase RFC 4648 base32
characters (`DLP1-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`). The 32 characters
are the base32 encoding of 20 bytes without padding. The hash is of those
decoded bytes, not of punctuation or spacing. Endpoint input must be canonical;
a client may normalize person-entered surrounding whitespace before validation,
but must not treat case or separator variants as distinct secrets.

A device credential is not person-copyable product copy. It is 32 random bytes
encoded as canonical unpadded base64url and transported as the bearer token.
The endpoint hash is of the decoded 32 bytes. Clients keep it only in the
encrypted product vault or platform-protected secret store.

## 3. Bootstrap pairing

The endpoint operator bootstraps the first member locally. Operator tooling:

1. creates or selects the member id in the endpoint database;
2. generates the bootstrap pairing secret locally;
3. stores only its hash, member id, creation time and expiry in the endpoint;
4. displays the plaintext secret once to the member/operator.

No service plaintext secret or operator password is embedded in the endpoint
database. Bootstrap issuance is operator database administration, not a
member-visible unauthenticated enrollment endpoint.

A deployment may expire bootstrap pairings quickly. The reference local profile
uses ten minutes. An expired or consumed pairing secret cannot be resurrected;
the operator issues a fresh one.

Bootstrap re-issue is also endpoint-access recovery when every device credential
has been lost, expired or revoked. There is no email/account-recovery identity
in this profile. That recovery authorizes endpoint access only; the local
library and its recovery/device-transfer key ceremonies remain independent.
The first client flow pairs a replacement device identity: it clears only the
vault's retired local registration identity after the claim succeeds, preserves
library content/sync state, and never deletes or revokes the prior server
device row implicitly. The person reviews inventory after access returns and
revokes a device they no longer use.

## 4. Additional-device pairing

An already paired active device creates an additional-device pairing through
the portable pairing endpoint:

```json
{
  "action": "create_pairing",
  "deviceId": "<active device uuid>",
  "opId": "<uuid>",
  "pairingHash": "<64 lowercase hex>"
}
```

The device generated the plaintext pairing secret before this call and keeps it
until the person copies it to the new device. The endpoint stores the hash,
member id, creator device id, operation id, creation time and expiry. Reusing
`opId` with the same semantic payload returns the original outcome and expiry;
altered reuse is `operation_conflict`.

The endpoint must enforce the credential/device binding before accepting the
operation. Pairing creation is rate-limited because wrong-secret attempts and
invitation creation both cost endpoint state.

## 5. Claiming a pairing

The new device generates its device id, claim id and device credential secret
before first network use. It stores the credential secret and claim state in
its encrypted vault before sending:

```json
{
  "action": "claim_pairing",
  "pairingSecret": "<person-copied DLP1 secret>",
  "deviceId": "<new device uuid>",
  "credentialHash": "<64 lowercase hex>",
  "claimId": "<uuid>"
}
```

The endpoint decodes and hashes the pairing secret, then in one transaction:

1. finds and locks a live unconsumed pairing row;
2. refuses expired, unknown or consumed pairings;
3. checks claim exact-retry evidence;
4. inserts the member/device credential hash;
5. marks the pairing consumed with the claim id, device id and credential hash;
6. records enough claim receipt state to replay the original outcome.

The plaintext device credential never appears in the claim. The endpoint learns
it only later as a bearer secret and still stores only its hash. A successful
claim answer is `{ "ok": true, "claimed": true, "memberId": "<uuid>" }`; the
member id lets the device distinguish the endpoint member it joined without
exposing that identifier to any device lacking the pairing secret.

Exact retry semantics:

- repeating the same `claimId`, pairing secret, device id and credential hash
  after an uncertain response returns the original success without creating a
  second credential or consuming another pairing;
- reusing `claimId` with any different semantic payload is
  `operation_conflict`;
- a distinct claim using the consumed pairing is `pairing_consumed`;
- malformed, unknown and expired pairings are stable refusals and must not
  create partial credential rows.

The client must write the exact claim durably before its first network use. On
browser vaults, where encrypted persistence is asynchronous, submission must
wait for the vault flush containing that write. Before pairing succeeds, an
explicit endpoint correction may abandon the local unfinished claim; the
abandoned claim must never be sent to the corrected endpoint. After pairing or
registration, endpoint migration is a separate recovery flow rather than silent
rewriting.

A claimed credential starts usable for `register_device` and the narrow
`inspect_devices` preflight for its bound device id only. Other member
operations still require successful device registration under `DLS1`; pairing
does not replace device inventory. The preflight returns encrypted device
labels only, so key compatibility can be proven before registration writes a
label sealed under the wrong library key.

Client activation must preserve that separation. Pairing may complete before
Library-key adoption because it writes no key-sealed content, but the client
must not automatically follow it with first encrypted device registration.
Registration is the first key-bound write, so the person must have an explicit
opportunity to adopt the existing recovery code or complete device transfer
first. If they continue without doing so, they are asserting that this vault's
fresh Library key is the intended one. The first product slice makes that a
separate finish step rather than hiding the decision in first-run pairing.

## 6. Credential-bound member operations

The portable backend resolves a bearer credential to a principal containing
both member id and device id. For every operation:

- registration and `inspect_devices` may use a pending/unregistered but
  unrevoked credential when the bound device id equals `deviceId` in the
  operation;
- every other non-registration operation additionally requires the
  corresponding `DLS1` device row to be active;
- an operation naming a different device id is `device_credential_mismatch`
  with HTTP 403;
- a revoked, unknown or malformed credential is `not_signed_in` with HTTP 401.

This binding is part of the portable profile. The reference Supabase adapter's
member-JWT behavior remains the reference compatibility behavior and is not
retroactively identical.

## 7. Rotation

A device rotates its credential by generating the next credential secret before
first network use and sending only its hash:

```json
{
  "action": "rotate_credential",
  "deviceId": "<device uuid>",
  "opId": "<uuid>",
  "nextCredentialHash": "<64 lowercase hex>"
}
```

The endpoint atomically records the operation receipt and replaces the current
hash with the next hash. Altered reuse is `operation_conflict`. A rotation
must not change the member or device binding.

If the response is uncertain, the client retries with the next credential
first. If that credential is not recognized, it retries the same operation
with the previous credential. This two-step rule distinguishes "rotation
committed but response lost" from "rotation never reached the endpoint"
without widening access: the endpoint still requires either the previous or
new secret for the same member/device and exact operation payload.

Rotation is both renewal and hygiene. Successful rotation extends endpoint
access for another 180 days. It is not key-compromise remediation by itself
because an attacker holding the old credential may race the legitimate device.
Compromise handling is revocation plus pairing a replacement device.

## 8. Revocation, erasure and lifecycle

- `revoke_device` must atomically revoke the target device's portable credential
  rows in the same state transition as the `DLS1` device revocation. Revocation
  of another device requires an active caller as before.
- A revoked device id cannot be registered again, and its credential cannot be
  rotated or resurrected. Because the credential itself is revoked, a
  post-revocation exact replay fails at authentication as `not_signed_in`;
  receipt-only replay is deliberately not exposed to a revoked portable
  credential.
- Account erasure removes pairing rows, claim receipts and credential rows with
  the member's other endpoint state. External ciphertext objects remain governed
  by `DLS1` object-erasure evidence.
- Unclaimed pairings expire by time. Expired rows may be retained only as
  bounded operational metadata or swept under the deployment retention policy;
  plaintext secrets are never available for recovery.

## 9. Required evidence

Before client activation, the portable profile needs endpoint-neutral or
profile-specific evidence for:

- bootstrap claim success, wrong/expired/consumed pairing refusal and exact
  retry after a dropped committed response;
- claim altered-payload conflict and concurrent claims for one pairing;
- credential/device mismatch refusal;
- registration through a pending credential, narrow `inspect_devices`
  preflight before registration, and no other non-registration access before
  registration;
- rotation exact retry under both commit orders and expired-credential refusal;
- revocation disabling the credential and prohibiting resurrection;
- erasure removing credential and pairing access;
- rate limiting without minting replacement operation ids;
- malformed/noncanonical pairing-secret text;
- endpoint database recovery/backup behavior for pairing rows.

These cases join, rather than replace, the `DLS1` endpoint-neutral conformance
corpus. A passing 24-case corpus that still uses operator-provisioned member
tokens is not pairing-profile evidence.
