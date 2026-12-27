# Google Drive sync provider setup

This document covers the first user-owned `dosync/1` provider adapter. Google Drive is encrypted
object storage only. It is not a database, transactional backend, conflict-resolution mechanism or
live SQLite file replica.

## Verified provider properties

Sources verified during implementation: [Drive API scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth),
[resumable uploads](https://developers.google.com/workspace/drive/api/guides/manage-uploads), and
[Android authorization](https://developer.android.com/identity/authorization).

- The adapter requests only `https://www.googleapis.com/auth/drive.file`. Google classifies this
  as a non-sensitive Drive scope. It is narrower than the restricted full-Drive scopes and does not
  require the restricted-scope security assessment.
- Objects live in a user-visible `KindBudget Sync` folder rather than hidden app data. This keeps
  the ciphertext inspectable, exportable and removable by the user.
- Uploads use Drive resumable sessions in 1 MiB chunks. A partially uploaded object is not visible
  as a file; the client queries the session `Range` after interruption or a 5xx response and resumes
  from the server-acknowledged byte.
- Google Drive does not document provider-enforced create-if-absent or compare-and-swap semantics
  for this use. `GoogleDriveSyncTransport.conditionalWriteScope` is therefore `NONE`. The dosync
  design must continue to use per-device heads and must never treat Drive as a lock service.
- Distinct duplicate objects with the same logical path fail closed. This matters because a create
  race cannot be atomically prevented by Drive. Pairing UX must serialize vault creation: one device
  creates a vault, while additional devices explicitly join an existing vault. Devices must not all
  auto-create merely because the object is absent.
- Access tokens come from Google Play services `AuthorizationClient`. KindBudget does not persist
  access tokens, refresh tokens or client secrets. A short in-memory cache is invalidated and the
  request retried once after a 401.

## Google Cloud setup

Use the existing KindBudget/Firebase Google Cloud project if that is the project intended to own the
Android app identity. Otherwise create a dedicated test project first.

1. Enable the **Google Drive API** for the project.
2. Configure the OAuth consent screen before requesting authorization:
   - accurate app name, logo, homepage, privacy policy and terms links;
   - no broad or restricted Drive scope;
   - add only `https://www.googleapis.com/auth/drive.file`;
   - while the app remains in Testing, add each Google account used for validation as a test user.
3. Create Android OAuth client entries for every signing identity that must sync:
   - package name: `com.aistudio.kindbudget.nvqrmp`;
   - the debug SHA-1 fingerprint used for local validation;
   - the release/upload or Play App Signing SHA-1 fingerprint used for distributed builds.
4. If the pairing UI uses Credential Manager to choose the account, also create/use the project's
   Web application OAuth client ID for `GetGoogleIdOption.setServerClientId`. No backend server or
   offline refresh token is required for Drive synchronization. Keep OAuth client identifiers out
   of secrets storage. They are identifiers, not credentials. Never commit OAuth client secrets,
   refresh tokens, access tokens or real user Drive metadata.
5. If the application is later published beyond test users, submit Google's OAuth verification
   request. The selected scope is non-sensitive, so this should be basic app verification rather
   than a restricted-scope security assessment; Google's current reviewer decision is authoritative.

`app/google-services.json` remains a separate Firebase configuration file and is still intentionally
not committed. The Drive authorization flow itself is just-in-time: request Drive consent only when
the user chooses to pair or enable synchronization, not during first app sign-in.

## Consent and privacy copy requirements

The pairing UI must say before consent that:

- synchronization is optional and local-only use remains available;
- KindBudget stores encrypted operation objects in the user's own Google Drive;
- Google can observe object names, sizes, timestamps and approximate activity, but not plaintext
  financial records;
- revoking Google access stops synchronization but does not delete local data;
- deleting or editing objects in `KindBudget Sync` can make synchronization fail closed;
- a pairing passphrase is separate from the Google account password and is required on each device.

Do not claim that Google Drive provides transactional atomicity, end-to-end device attribution or
zero metadata exposure.

## Current validation boundary

The adapter is tested against a stateful fake Drive HTTP API for object round trips, path listing,
pagination, resumable multi-chunk uploads, server-acknowledged partial-upload resume, checksums,
conflicting duplicates, expired-token retry, persistent authorization failure, quota failure and an
end-to-end encrypted `DosyncEngine` exchange. The explicit pairing/runtime layer is tested on an
Android emulator with encrypted device-local configuration, create-versus-join failure behavior,
manual publication, wrong-passphrase non-destruction and unpaired fail-closed behavior. It has not
yet been validated against real Google Drive because OAuth client/cloud setup requires
account-specific console configuration.

The pairing screen now chooses the Google account locally, distinguishes vault creation from joining,
stores the account binding and vault key only in Android-Keystore-wrapped device configuration, and
supports manual synchronization. Google documents `AuthorizationRequest.setAccount` as binding
authorization to a device account. `AuthorizationResult.toGoogleSignInAccount()` exists only as a
deprecated compatibility conversion, so it is not the forward-compatible binding mechanism. The
selected account is therefore passed to `GoogleDriveAccessTokenProvider`'s bound-account support;
later token requests must fail closed rather than silently switching accounts.

Remaining production work is the background worker, real-account OAuth validation and provider migration.
Signed device registration/revocation and acknowledgement-gated snapshot compaction exist in the draft
stack but still need real-provider validation. Multi-batch atomic
groups and conflict-resolution controls exist in the draft stack but still need real-provider
validation. Automatic background synchronization is intentionally not enabled yet.
