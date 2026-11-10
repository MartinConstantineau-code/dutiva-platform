# Core: `dutiva-core`

Back to [Home](Home.md). The one library behind every Dutiva app and
device (`core/dutiva-core`, Rust edition 2024, version 0.1.0).

## Modules

| Module | Feature | What it owns |
|---|---|---|
| `lib.rs` | none | Re-exports, and `version()`: the crate version, shown in each app's settings. |
| `error.rs` | none | `CoreError` and `Result`. |
| `money.rs` | none | Parsing and formatting amounts. Pure; no database. |
| `store.rs` | `store` | The encrypted database, its schema and migrations, `meta` rows, `wipe`. See [Store and encryption](Store-and-Encryption.md). |
| `ledger.rs` | `store` | Accounts, entries, recording, totals, cancelling, and the outbox queries the sync uses. |
| `api.rs` | `sync` | `Core`, the object every app holds; sign-in, ledger calls, `sync`. |
| `remote.rs` | `sync` | The `Remote` trait (what the core needs from a backend) and `Session`. |
| `supabase.rs` | `sync` | `Remote` over Supabase. The only code that speaks HTTP. |
| `preview.rs` | `preview` | `Core::open_preview()`: a seeded, always-offline book. |

## The `Core` API

Every app and both adapters hold one `Core` per product per device.

| Method | Does | Fails with |
|---|---|---|
| `open(db_path, key, remote)` | Opens or creates the encrypted database and binds a backend. | `StoreLocked`, `Store` |
| `open_supabase(db_path, key, url, anon_key)` | `open` against a Supabase project. | as `open` |
| `open_preview()` | The preview book (feature `preview`). | `Store` |
| `request_code(email)` | Emails a one-time sign-in code. Invite-only. | `Offline`, `Rejected` |
| `verify_code(email, code)` | Signs in. A different person signing in on this device starts from an empty database. | `Rejected`, `Offline` |
| `signed_in_email()` | The signed-in email, if any. Works offline. | `Store` |
| `sign_out()` | Erases everything the device holds for the member, unsynced entries included. | `Store` |
| `accounts()` | Active accounts, by name, with synced and projected balances and the pending count. | `Store` |
| `entries(account_id)` | One account's ledger, newest first: unconfirmed entries on top, then up to 500 synced ones. | `AccountNotFound`, `Store` |
| `record_cash(account_id, kind, amount, note)` | Queues a deposit or withdrawal; returns its `op_id`. | `InvalidAmount`, `Overdraft`, `AccountNotFound` |
| `cash_totals()` | Cash per currency across accounts, CAD first, then by code. | `Store` |
| `cancel_pending(op_id)` | Takes back an entry that has never left the device. | `AlreadySent` |
| `dismiss_rejected(op_id)` | Clears a refused entry after the member has seen why. | `Store` |
| `last_sync_at()` | RFC 3339 time of the last complete sync. | `Store` |
| `sync()` | Sends the queue in order, then refreshes the device's copy. Returns a `SyncReport { pushed, rejected, accounts, events }`. | `SignedOut`, `Offline`, `Server` |

Both adapters expose exactly this list ([Bindings](Bindings.md)).

## Ledger views

The device never computes a server balance. It shows what the server
last confirmed and, separately, what is waiting.

- **`AccountView`**: `id`, `name`, `kind` (`paper`, `live` or
  `external`), `currency`, `synced_balance` (the server's figure),
  `projected_balance` (synced plus pending, not rejected, entries) and
  `pending_count`. Only `status = 'active'` accounts are listed.
- **`EntryView`**: `id` (server id, or the `op_id` while unconfirmed),
  `kind` (`deposit`, `withdrawal` or `dividend`), `amount` (always
  positive), `currency`, `balance_after` (synced entries only), `note`,
  `created_at` (RFC 3339), `state` (`synced`, `pending` or `rejected`),
  `error` (the server's code, for a rejected entry) and `cancellable`
  (pending and never tried).
- **`CashTotal`**: `currency`, `synced`, `projected`, `pending_count` and
  `accounts`. Currencies are never added together; the device does no
  currency conversion.
- **`CashKind`**: `Deposit` or `Withdrawal`, the two moves a member
  records by hand. Dividends attach to a position and arrive from the
  server.

Rules the ledger enforces:

- A withdrawal larger than the **projected** balance is an `Overdraft`,
  so two pending withdrawals cannot together overdraw an account.
- Notes are trimmed, empty notes dropped, and long notes cut to 200
  characters.
- A rejected entry stops counting towards the projected balance and
  stays visible, with its reason, until dismissed.

## Money

`money.rs` is the single conversion path for amounts (`AGENTS.md`
rule 6). Amounts are `rust_decimal::Decimal` inside the core and decimal
strings everywhere else.

`parse_cash_amount` takes what a member types:

- **Positive, at most two decimals,** and at most 1,000,000,000 per entry
  (a bound on typing errors).
- **Thousands separators** `,` or a space (plain, no-break U+00A0 or
  narrow no-break U+202F), and a `$` sign, are ignored.
- **Decimal mark:** `.`, or `,` when it is the only comma and is
  followed by one or two digits. `"1 234,50"` and `"1,234.50"` are both
  1234.50. `"1,234"` is 1234.00.
- **Refused:** empty, zero, negative, a leading `+`, three decimals,
  exponents, and misplaced separators (`"1,23,4"`).

`parse_server_decimal` reads what the server sends (`numeric` cast to
text) exactly, at any scale. `to_wire` writes a plain decimal with at
least two places: storage and the wire use it.

## Errors

`CoreError` has one variant per situation a UI can act on. None carries
a secret, a token or row content.

| Variant | Means | What the app does |
|---|---|---|
| `InvalidAmount` | Not a positive amount with at most two decimals. | Says so under the field. |
| `Overdraft` | A withdrawal over the projected balance. | Says so under the field. |
| `AlreadySent` | The entry is being sent, a send was tried, or it synced. | Explains it can no longer be cancelled. |
| `AccountNotFound` | The account is not on this device. | Generic message. |
| `StoreLocked` | The key does not open the file, or it is not a Dutiva database. | Startup error. |
| `Store(code)` | Any other local database failure. | Startup or generic error. |
| `SignedOut` | No session, or it could not be renewed. | Back to sign-in; nothing is lost. |
| `Offline` | The server could not be reached. | Quiet banner; the queue stays. |
| `Rejected(code)` | The server refused with a stable code. | A sentence per code. |
| `Server(code)` | The server failed or answered oddly. | Retry later. |

A SQLite "not a database" error becomes `StoreLocked`; any other SQLite
error becomes `Store` with its message. A poisoned lock is recovered
(the panicking write's transaction rolled back, so the data is sound).

## The preview book

`Core::open_preview()` (feature `preview`) gives a self-contained book:
an encrypted **in-memory** store seeded with two CAD accounts, RRSP at
250.00 and TFSA at 1,000.00, with a short deposit history, and a
`Remote` whose every call returns `Offline`. Every local rule runs for
real: recording, overdraft, pending, cancelling, totals. Nothing reaches
a network, and nothing persists after the process ends.

It is used by the Flutter app's preview build, the Wear OS client, the
Kotlin and Swift binding checks, and design previews.
