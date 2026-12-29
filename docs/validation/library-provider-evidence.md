# Library object-provider evidence and first-validation decision support

**Status:** draft decision-support evidence; not a provider selection,
production deployment or migration authorization (2026-12-27)
**Package:** [Backend documentation index](../archive/backend/README.md)
**Decision record:** [ADR-0040](../archive/adr/0040-local-first-bring-your-own-cloud.md)

This document narrows the first real provider validation for Library's
object-only `DLB1` backup/export milestone. It does not implement another
provider adapter and does not change the approved sequencing: backup/export
evidence first, interactive sync only after the separate protocol endpoint.

## 1. What the current implementation needs

The implemented client transport is the existing narrow S3-compatible object
contract, not a general cloud-file API:

- HTTPS path-style object URLs below one member-selected bucket/prefix;
- SigV4-signed `PUT`, byte-exact `GET` (including ranges for legacy chunked
  files), prefix-paged `LIST`, `DELETE` and a one-key bucket check;
- immutable ciphertext objects, with the sealed manifest written last;
- exact byte-identical retry after uncertain publication;
- browser use through real CORS behavior as well as native use;
- deletion of expired incomplete prefixes that is honest about whether bytes
  are merely hidden or physically retained;
- least-privilege credentials that can be scoped, rotated, expired and revoked.

The member-facing object-storage form already carries an optional SigV4
region. The ignored live-provider tests read `DUTIVA_OWN_REGION` when it is
set, so a non-default provider region can be exercised without changing the
fixture format used for the existing local S3-shaped harness.

Backup objects are ciphertext, so provider retention of deleted bytes is less
severe than plaintext exposure. It still affects cost, erasure honesty and the
member's ability to control their storage.

## 2. Backblaze B2 Canada East evidence

Official Backblaze documentation verified on 2026-12-27 supports these facts:

- B2 is S3-compatible and uses endpoints of the form
  `https://s3.<region>.backblazeb2.com`; path-style and virtual-hosted-style
  addressing are documented. An account is tied to one region, and the exact
  endpoint/region must be copied from the created bucket rather than guessed.
- Canada East is a Toronto region. Region choice is made at account creation
  and cannot later be changed for that account.
- Current public pricing starts at US$6.95/TB-month. The first 10 GB of
  storage is always free, egress up to three times average monthly storage is
  free, and Class A/B/C API calls are currently free for pay-as-you-go
  customers. These are provider facts at verification time, not a permanent
  free-tier promise.
- Standard application keys can be limited to one bucket, limited by prefix,
  given an expiry and deleted/revoked. The master application key must not be
  used with the S3-compatible API.
- Buckets are always versioned. An ordinary S3 `DELETE` without a version id
  inserts a delete marker; older object versions remain hidden in the bucket.
  Permanent deletion requires a versioned delete or lifecycle processing.
- Lifecycle rules can delete hidden versions and cancel unfinished large
  files, but positive day counts are required. This means a one-day hidden-
  version retention period is the shortest documented console/rule shape; it
  is not immediate physical deletion.
- B2 data caps are daily spend caps with alerts, not a byte-exact bucket quota
  API. Without caps, usage and charges are unlimited within the account's
  billing arrangement.

References:

- <https://www.backblaze.com/cloud-storage/pricing>
- <https://www.backblaze.com/docs/cloud-storage-data-regions>
- <https://www.backblaze.com/apidocs/introduction-to-the-s3-compatible-api>
- <https://www.backblaze.com/docs/cloud-storage-application-keys>
- <https://www.backblaze.com/docs/cloud-storage-s3-compatible-api-bucket-versions>
- <https://www.backblaze.com/apidocs/s3-delete-object>
- <https://www.backblaze.com/docs/cloud-storage-lifecycle-rules>
- <https://www.backblaze.com/docs/en/cloud-storage-data-caps-and-alerts>
- <https://www.backblaze.com/docs/cloud-storage-enable-cors-with-the-s3-compatible-api>

## 3. Consequences for `DLB1`

B2 Canada East is the lowest-friction first validation provider because it
exercises the already implemented production transport directly. It does not
require a second adapter, OAuth client, platform-specific identity flow or a
new browser credential model. That fits the rule not to implement multiple
providers simultaneously.

The versioning behavior must be disclosed honestly. The implemented sweep can
make incomplete objects disappear from ordinary current-version listings, but
on B2 their older ciphertext versions may remain hidden until a lifecycle rule
deletes them. Therefore, before real validation, the disposable bucket must
have a lifecycle rule deleting hidden versions after the minimum positive
period. Validation must inspect hidden-version behavior instead of treating
`DELETE` as physical erasure. Backup ciphertext remains encrypted, but hidden
versions still consume storage and delay final deletion.

B2 can validate credential expiry, revocation, rotation, least-privilege
refusal, CORS, listing consistency, exact bytes and cost-cap behavior. It
cannot prove a byte-exact bucket-quota model because that is not the provider's
model; the validation report must call this cost-cap evidence, not pretend it
is hard quota exhaustion.

## 4. Why Google Drive is not the first validation provider here

Google Drive remains a plausible later mainstream encrypted-backup
destination. Official documentation confirms that the hidden `appDataFolder`
uses the non-sensitive `drive.appdata` scope and that `files.delete` can
permanently delete app-owned files. It also has OAuth token expiry/revocation
and a consumer storage quota model.

Those benefits do not make it the cheapest first validation of the existing
Library implementation. Drive is a file/id/query API, not the implemented
S3-compatible object-key API. Supporting it requires a new provider adapter,
OAuth client setup, token custody/refresh behavior, browser/native consent
differences and mapping object keys to file metadata. The hidden application
folder can also be deleted when the user uninstalls the app or deletes app
data, so visible portable encrypted exports remain necessary. Building that
adapter now would delay validation of the transport already shipped and would
violate the one-provider-at-a-time implementation rule.

References:

- <https://developers.google.com/workspace/drive/api/guides/appdata>
- <https://developers.google.com/workspace/drive/api/reference/rest/v3/files/delete>
- <https://developers.google.com/workspace/drive/api/guides/quotas>

## 5. Required disposable validation shape

Before any real-provider claim, use a disposable Canada East B2 account or a
disposable bucket/keyset isolated from any other data. Do not use a master
application key. Record evidence without secrets, key ids beyond partially
redacted operational identifiers, or member content.

Minimum setup:

1. Create the account in Canada East and a private validation bucket. Copy the
   exact endpoint and region shown for that bucket.
2. Configure lifecycle rules so hidden versions below the validation prefix
   are deleted after the minimum positive period and unfinished large files
   are cancelled after the minimum positive period. Record the exact rule.
3. Configure CORS for the browser validation origin and only the methods and
   headers the app needs. Record the exact redacted rule.
4. Create a bucket-scoped standard application key restricted to the
   validation prefix with only list/read/write/delete capabilities needed by
   the client. Record its configured expiry without recording the secret.
5. Configure conservative daily storage/download/transaction spend caps and
   alerts. Record the cap shape, not billing identity or payment details.

Minimum evidence matrix:

| Area | Required real-provider evidence |
|---|---|
| Baseline | encrypted backup publication, exact manifest listing, validated restore input and decrypted fresh-library restore |
| Sweep | expired incomplete prefix disappears; complete/recent/foreign objects remain; hidden-version behavior is inspected and lifecycle cleanup is either observed or explicitly left unclaimed |
| Exact retry | interrupted/uncertain publication retries byte-identically and never creates a second conflicting manifest |
| Credentials | wrong secret, expired key, revoked key and rotated key behave honestly; restored backups do not restore object-storage secrets |
| Least privilege | read-only or write-only key failure is surfaced in product words without exposing the secret |
| Browser | real Chromium/Firefox/WebKit CORS behavior for publication/list/restore/sweep, not only native HTTP |
| Interruption | network interruption/partial upload leaves either invisible garbage for later sweep or exact resumable state, never a torn valid backup |
| Cost/quota | configured data-cap behavior and free-tier accounting are measured honestly as cost-cap evidence; no byte-exact bucket quota is claimed |
| Region/lifecycle | Canada East endpoint evidence, region immutability consequence, lifecycle hidden-version deletion timing and CORS configuration are recorded |
| Portability | ciphertext can be copied or re-published to a replacement bucket/provider without relying on Dutiva-hosted state |

Validation is not production approval. It produces evidence for the founder's
provider decision and for any required adapter/product changes.

## 6. Recommendation to review

Use **Backblaze B2 Canada East as the first disposable validation provider**,
with the versioning/lifecycle and cost-cap limitations explicitly disclosed.
This validates the implemented object transport now and avoids prematurely
building a second provider adapter. Treat Google Drive as a later separate
backup destination decision after the object-only protocol and restoration
behavior are proven.

The founder decision needed before real-account validation is whether those
B2 limitations are acceptable for first validation, or whether the additional
Google Drive adapter investment should be made instead before any real
provider evidence exists.
