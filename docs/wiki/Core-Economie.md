# Core: Dutiva Économie

Économie is Dutiva’s budgeting product. The core slices implement underlying local money-record rules, and Wave R1 has begun the real Flutter shell. The shell is connected to the exact ledger but is not yet the complete polished ledger experience. See [the app guide](Economie-App.md), [the consolidation guide](Imported-personal-apps.md), [the first slice plan](../plans/economie-slice-one.md) and [the Wave R1 plan](../plans/economie-wave-r1-shell.md).

## More technical details

Back to [Core](Core.md) and [Home](Home.md).

## Contents

- [Store and schema composition](#store-and-schema-composition)
- [Exact money and calendar](#exact-money-and-calendar)
- [Accounts, reconciliation and balance effects](#accounts-reconciliation-and-balance-effects)
- [Transactions, categories and operations](#transactions-categories-and-operations)
- [Recurring automation](#recurring-automation)
- [Budgets and amount evaluation](#budgets-and-amount-evaluation)
- [Product facade and Flutter binding](#product-facade-and-flutter-binding)
- [Backup, restore and artifact receipts](#backup-restore-and-artifact-receipts)
- [Exact human-readable CSV](#exact-human-readable-csv)
- [Errors and tests](#errors-and-tests)
- [Not yet implemented](#not-yet-implemented)

`economie.rs` is Dutiva Économie's accountless local exact-money ledger
behind Cargo feature `economie`. Batch 1 core domain/store infrastructure and
the Batch 2 local product facade, encrypted logical backup/restore, exact CSV
export, paging contract and Flutter Rust Bridge surface are implemented. Wave R1
scaffolding now also wires encrypted browser-vault snapshot restoration through
the facade and bridge, but production browser-persistence evidence is still
missing. There is still no complete ledger UI, KindBudget importer, UniFFI
surface or sync. There is no Dutiva server, shared-assistant surface or hosted
AI dependency; the Wave R1 product-owned bounded member-endpoint AI insight
surface is documented below.

## Store and schema composition

Économie opens through `Store::open_economie` or
`Store::open_economie_in_memory`. It uses the same SQLCipher hardening as the
legacy store — raw 32-byte key, WAL, foreign keys and secure deletion — but
not the legacy global `PRAGMA user_version` migration chain. Its composable
schema runner applies append-only migrations in the `economie` namespace and
records `(namespace, version, checksum, applied_at_ms)` in
`dutiva_schema_migrations`. Opening reuses applied migrations, refuses a
newer, noncontiguous or checksum-mismatched schema, and applies missing
migrations atomically with their ledger rows.

The initial migrations create only `economie_` tables plus vault identity,
operation receipts, balance-effect audit rows, artifact receipts and
tombstones. A random
product-local vault id is created on first open. It is recovery lineage
metadata only, never telemetry, authorization or cross-product identity.
`Store::wipe` on this scoped store removes only `economie_` member rows while
preserving the schema-migration ledger and leaving any other product namespace's
tables untouched. It rotates the random vault-instance identity and restores the
non-member semantic uncategorized fixture in the same transaction, so a wiped
vault is clean but structurally usable and does not retain pre-erasure recovery lineage.

## Exact money and calendar

Ledger amounts are signed integer minor units (`i64` cents in the CAD-only
slice). Decimal text exists only at input/output and helper boundaries. The
schema remains currency-aware, but writes currently accept CAD only and never
convert currencies.

Financial dates are civil dates. Operations that need “today” receive an
explicit IANA timezone; the core does not use hidden ambient timezone state in
financial rules. Transactions store the member-intended `occurred_on` date and
an optional real `occurred_at_ms` instant. Date-only rows never gain fake time
precision.

## Accounts, reconciliation and balance effects

Accounts are chequing, savings, cash or credit-card rows. Positive credit-card
balance means money owed. Account creation stores the opening balance as
member-confirmed state and writes an opening reconciliation plus audit effect
atomically.

`economie_account_summary` is core-owned active-account presentation support: liquid cash is
signed chequing plus cash, savings is separate, card debt sums positive card
balances without cross-card issuer-credit netting, payoff reserve is positive
liquid cash capped at that debt, shortfall is the uncovered remainder and net
spendable cash is signed liquid cash minus card debt. Archived accounts are
excluded from those primary totals; every archived nonzero balance is returned
separately as an exact per-account disclosure so archive cannot hide money or
debt.

Économie is a pragmatic exact ledger, not event sourcing: the account balance
is member-maintained state, while every balance-affecting post, correction,
reversal or reconciliation writes exact nonzero rows to
`economie_balance_effects` in the same SQLite transaction. Reconciliation is
append-only history in `economie_reconciliations` and returns the signed
difference. `economie_list_reconciliations` returns bounded newest-first exact
check history for one account. Reconciliation cutoff instants and civil dates
cannot regress.

Reconciliation cutoffs govern account effects:

- a real occurred-at instant compares directly with the cutoff instant;
- a date-only transaction compares its civil date with the reconciliation
  civil date when those dates differ;
- same-civil-date ordering without an instant refuses as
  `reconciliation_order_ambiguous`;
- a pre-cutoff row affects budget/history but not the already reconciled
  balance, and its account delta remains absent;
- deletion reverses only an exact post-cutoff stored delta. If a later
  reconciliation has frozen the row, deletion leaves the reconciled balance
  unchanged;
- edit corrections reverse/apply only exact effects. Account linkage, entry
  type, transfer destination and currency are immutable in slice one. A
  post-cutoff legacy row without exact delta evidence never gains a guessed
  effect merely because it was edited;
- two-sided transfers refuse when their source/destination cutoff behavior
  differs rather than partially reversing one side.

The strict transfer matrix in minor-unit deltas is asset→asset `-a/+a`,
asset→liability `-a/-a`, liability→asset `+a/+a`, and liability→liability
`+a/-a`. Same-currency CAD transfers only; conversion is refused.

Explicit reconciliation adjustments are ordinary budget/history rows with
member-chosen type/category, structured `reconciliation_account_id`
provenance and no account linkage or delta. They never infer income versus
expense direction.

## Transactions, categories and operations

Transactions support expense, refund, income and transfer. Expense/refund
rows require active same-currency categories; native income/transfer rows do
not use spending-bucket category references. Optional mood tags are valid
only on expenses; tax fields are member-entered classification metadata only,
never tax advice or withholding behavior. Duplicate Unicode-aware case-insensitive active
user-category names are refused. Built-in uncategorized is a semantic row,
not user-entered English copy.

Every ledger/domain mutation has an opaque operation id and canonical payload hash in
`economie_operations`. Artifact generation writes artifact evidence rows linked to an internal artifact-generation operation because generated bytes cannot be replayed from an operation receipt; restore and platform outcome marking use caller operation ids. Replaying the same operation id and payload returns
the stored result without duplicating effects; the same id with a different
payload refuses as `operation_conflict`. The receipt commits atomically with
the mutation it describes.

Deleting a transaction writes exact applicable reversal effects, marks any
recurring occurrence transaction as deleted, records a minimal tombstone and
removes the row. Accounts and categories archive rather than deleting;
archiving refuses while an active recurring rule depends on them. Archive is
reversible. Reactivating a user category refuses when it would recreate a
duplicate active case-insensitive name. The semantic uncategorized built-in is
immutable and cannot be archived. Account name/credit-limit and category
name/icon/color metadata are editable; account type/currency/balance and
category currency are immutable. Archived rows are unavailable for new links,
but existing historical transactions remain exactly editable and their
corrections still preserve ledger truth. Transaction rows returned to product
clients include the pre-tax-income, tax-deductible and tax-category metadata
needed for faithful editing; clients must round-trip those fields rather than
silently stripping them.

Transaction history uses stable cursor/keyset pages through
`economie_transaction_page`: newest first, optional inclusive civil-date
bounds, account/category/entry-type/mood/tax-review filters, bounded
case-insensitive title/note substring search, a bounded page size and an opaque
cursor. Search uses SQLite ASCII case folding exactly and treats `%`/`_` as
literal text rather than wildcard syntax. Accounts, categories and recurring
rules remain bounded full reference lists (at most 1,000 rows before
`too_many_reference_rows`), with explicit active/archived/all visibility for
management surfaces. Active-only compatibility list methods still exist for
the first client, but new binding callers should use the paging/visibility
contract.

## Deterministic Activity intelligence

`economie_activity_summary` is an exact read-only aggregate over one currency
and optional inclusive civil-date range. It reports whole-range gross expense,
refund, net expense, income and row count; expense/refund groups by bucket;
expense-only groups by mood because refunds do not carry mood; and monthly
facts grouped by the exact civil-date string. It never converts currencies,
infers missing facts or writes state.

`economie_activity_pace` compares current month-to-date facts with the same
number of civil days immediately before the current month. The input carries
Unix milliseconds plus an explicit IANA timezone; the report returns exact
current and comparison evidence boundaries so clients do not reimplement
calendar arithmetic. The projection is presentation-only arithmetic —
current net expense multiplied by days in the month, divided by elapsed days
and rounded half away from zero to the nearest minor unit. It is not ledger
truth, advice, affordability or permission to spend. Bucket pace uses
expense/refund rows; mood pace is expense-only for the same reason as mood
summaries.

## Bounded AI insight surface

`economie_ai.rs` implements the optional Wave R1 AI interpretation contract.
It is not the shared Dutiva assistant and it is not Dutiva-hosted AI. The
executable Wave R1 mode is a member-owned OpenAI-compatible endpoint. An
on-device mode is represented in consent state so future consent cannot be
silently carried across modes, but no on-device generation path is exposed
because device capability evidence does not yet exist.

Generation is explicit and local-first. Settings schema migration 3 stores
revocable per-mode consent timestamps, normalized endpoint URL/model and an
optional endpoint key inside the encrypted Économie vault. The key is
endpoint-bound: changing the normalized endpoint clears it and resets
member-owned-endpoint consent so the disclosure is accepted again for the new
destination. Settings and AI audit rows are intentionally absent from the
logical backup table set, so
endpoint credentials, consent choices and audit metadata are device-local and
never exported or synchronized by the backup/restore path. Erasing the scoped
vault removes them with the rest of Économie's local rows.

When the member explicitly requests an insight, the core assembles a bounded
context packet rather than letting the client or model query the vault. The
packet contains deterministic summary/pace-derived facts, including an explicit
previous-period comparison fact, up to five bucket and budget positions with explicit
within/at/over-limit positions, arithmetic projection positions/summaries, ordered
visible bucket/mood lists, up to four mood groups and at most 40 recent
CAD expense, refund and income rows relevant to current spending
interpretation. Structured exact amount, date and count fields are deliberately
omitted before the packet leaves the core: rows can include title, note, type, mood and
tax-review flag, while facts carry qualitative value states, entry-volume
labels, ordered-label relations and explicit budget/projection positions. Account
names and credentials are not included. The packet always names the
important missing inputs — bills, debts, savings goals, tax set-asides, bank
connection and reconciliation freshness — and carries the boundary that the
result is provisional budgeting interpretation only. Titles, notes and bucket
labels are scanned by the deterministic crisis safety backstop before network
use. A positive signal refuses generation as `ai_safety_blocked` and records
only bounded audit metadata.

The product facade prepares the bounded context and reserves a pending audit row
inside the store, performs the network wait outside the store mutex, then
validates output and finalizes that audit row inside the store. Completion
re-checks the same consent timestamp and endpoint/model snapshot, so revoking
consent or changing the endpoint during the network wait rejects the result.
The endpoint call is a non-streaming OpenAI-compatible chat completion with a
90-second transport timeout, zero-temperature sampling, a 400-completion-token request
cap, a strict JSON-schema structured-output request, a 64 KiB system-plus-user
prompt cap and a 256 KiB response-body cap. Endpoints that cannot accept that
standard structured-output request fail closed rather than receiving a weaker
hidden mode. HTTPS is required outside localhost and
private-network ranges through the shared member-endpoint rules; loopback and
RFC-1918 endpoints may use HTTP for genuinely member-controlled local inference.
The model receives a strict output contract, but the core does not trust the
prompt as enforcement.

Returned text must be one JSON object with only `headline`, `observations` and
`affordability_stance`. At most two observations are accepted. Every observation
needs a primary `claim_type` and one to three evidence keys that already exist
in the bounded context packet; the claim type must match at least one cited evidence family, so a budget claim
needs budget evidence, a pace/projection claim needs pace/projection evidence,
and transaction, mood, cash, entry-volume or data-limitation claims need their
corresponding evidence. Headlines and observations are length-capped. Numeric claims are rejected outright: digits, number words,
currency symbols/names and percent forms fail closed because exact deterministic
facts are rendered beside the interpretation rather than repeated by the model.
Text is also rejected for certainty, affordability or safe-to-spend permission
claims, direct action instructions, investment or securities recommendations
and unexpected top-level/action-like fields. Valid output can choose only
`insufficient_evidence`, `cautious` or `pressure`; Wave R1 rejects
`comfortable` because important inputs are always missing. The stance is
interpretation, never exact safe-to-spend. Invalid, ungrounded, oversized or
unsafe output is rejected and the deterministic Activity facts remain the
fallback. The model cannot write ledger rows, budgets, memories or recurring
rules.

Audit rows record operation id, mode, language, model, endpoint host, context
SHA-256, byte counts, transaction count, outcome, stable error code and time.
They never store endpoint credentials, prompts, context plaintext or model
output. Generation operation ids are single-use evidence identifiers: a seen
operation id is refused before any network use, so retrying cannot silently
send the same context again or create a duplicate audit row.

The implementation mechanics are evidence-complete, but local reference
model evaluation did not pass the ADR-0047 model-benefit gate: output was
invalid, timed out or remained semantically unreliable after deterministic
validation. The model-backed surface is therefore not evidence-approved for
enablement. The Flutter surface is hidden by default behind the evaluation-only
`ECONOMIE_AI_SURFACE` compile-time switch; deterministic Activity facts remain
the approved Wave R1 interpretation surface unless stronger endpoint evidence
is reviewed and accepted. See [Validation 0269](../validation/0269-economie-wave-r1-ai.md).

`src/fixtures/economie_ai_golden.json` is the committed EN/FR golden
structured-output contract. Its tests prove accepted grounded examples and
reject invented/scaled numeric claims, uncited evidence, single-transaction
overgeneralization, spending permission,
direct action instructions, investment recommendations, unexpected action
fields and missing evidence. `examples/economie_ai_eval.rs` is the reproducible
deterministic-versus-model harness: it seeds fixed exact facts in an encrypted
in-memory vault, runs EN/FR generation through a caller-supplied member-owned
endpoint and emits deterministic facts beside only validator-accepted reports
for dated quality review. The golden fixture and harness are contract/reproducibility
evidence, not proof that every member-chosen endpoint model is good enough.

## Recurring automation

Recurring rules support weekly, biweekly, semimonthly and monthly cadences.
Monthly dates clamp the anchor day to short months; semimonthly dates advance
before the 15th to the 15th and on/after the 15th to the next month's first.
Rules have member-visible automation state.

`economie_process_due_recurring` processes exact due and catch-up occurrences
chronologically under a deterministic safety bound. Valid occurrences commit
automatically when automation is enabled; missing/archived/currency-mismatched
dependencies become explicit review-required occurrence rows without blocking
unrelated valid occurrences. Every rule/period has a unique outcome row and a
deterministic nested operation id, so retries do not duplicate transactions.
Generated occurrences do not invent mood or notes. Blank account linkage is
valid imported/no-account semantics and produces an accountless transaction
with no balance effect.

Recurring-rule edits carry an optimistic `expected_updated_at_ms` compare
check, change future occurrences only and never rewrite logged transactions.
A backward edit into an already logged or outcome-recorded period refuses as
schedule overlap. Manual `economie_log_recurring_occurrence` and
`economie_skip_recurring_occurrence` resolve due or review-required periods;
already logged/skipped periods stay closed. Both carry the same optimistic
compare check so stale terms cannot post after the rule changed. Rules can also be archived without destroying occurrence provenance. Restore returns a rule inactive rather than silently resuming automation. Pausing a
rule permits its account/category dependencies to archive; reactivation
validates those dependencies again.

## Budgets and amount evaluation

Budget allocations are effective-dated. A later allocation does not rewrite
earlier months. Budget-limit transfer is a core-owned atomic adjustment in a
chosen month: both source and target must already have explicit limits, the
transfer cannot exceed the source, and exact zero is meaningful. Transfers
into a null/no-limit category are refused.

`economie_budget_month` computes exact signed net use by category for an
explicit month: expenses add, refunds subtract, and income/transfers do not
count. It distinguishes no allocation row, an explicit null/no-limit
allocation termination and explicit zero through `allocation_present` plus
`allocation_minor`. Refund-heavy negative net is preserved rather than
clamped. Active
categories are always listed; an archived category appears only when that
month still has allocation or transaction evidence, so historical budget truth
is not erased by archive.

`economie_evaluate_amount_expression` evaluates `+`, `-`, `*`/`×`/`x` and
`/`/`÷` with ordinary precedence using exact rational arithmetic and shared
English/French member-number parsing. It has no parentheses, variables or eval.
Input literals more precise than the currency minor unit refuse as
`fractional_minor_unit`. Non-terminating arithmetic results return exact
rational text plus a proposed half-up rounded value for explicit member
confirmation; the core never rounds silently.
`economie_evaluate_amount_helper` applies the promoted exact helper factors
`split2`, `plus10`, `tip15` and `plus20` to that result.

## Product facade and Flutter binding

`economie_facade.rs` owns `EconomieCore`, the thread-safe object product
adapters hold. It opens only the accountless scoped encrypted vault and exposes
Économie's local methods: accounts, categories, budgets, transactions,
reconciliation, recurring automation, backup/CSV artifacts, local erasure,
device IANA timezone lookup, member-local civil-date/initial monthly-due
helpers, exact signed/non-negative/positive member amount parsing, exact amount
expression/helper evaluation and encrypted at-rest vault snapshot/change/restore
methods used by the browser persistence seam, plus the bounded product-owned
AI insight methods above. It deliberately exposes no sign-in, synchronization,
server verdict or shared-assistant method. Writes are serialized through the
facade's store mutex.

`packages/dutiva_bridge/rust/src/api/economie.rs` is the Flutter adapter over
that facade. Its generated product-only glue lives in
`packages/dutiva_bridge/lib/src/rust_economie/` and
`rust/src/frb_generated_economie.rs`; the app entry point is
`package:dutiva_bridge/economie.dart` with `RustLibEconomie`/`EconomieCore`.
Exact facade records cross as flutter_rust_bridge mirrors rather than copied
adapter rules. Économie uses `--type-64bit-int` because timestamps and minor
units are already exact `i64` values. UniFFI is intentionally absent for now:
the approved product decision defers it unless a real native companion surface
enters scope.

`erase_local_data` deletes member rows in the scoped vault, rotates vault
lineage and restores the semantic uncategorized fixture, but it is not by
itself the platform erasure claim. A real client must
still close the vault, remove encrypted file/browser storage and remove
platform key material before recreating a clean vault; member-held backup files
remain outside the app's control.

## Backup, restore and artifact receipts

`economie_backup.rs` implements the native logical backup. The plaintext is
canonical versioned JSON (`dutiva-economie-backup` version 1) read from one
consistent database transaction in deterministic table/row order. It carries
domain rows, operation receipts, balance-effect audit rows, reconciliation
history, recurring occurrence outcomes, tombstones, vault identity and prior
artifact receipts. The artifact currently being generated cannot include its
own completed receipt. No live SQLCipher file is exported or synchronized.

The encrypted envelope uses PBKDF2-HMAC-SHA256 with 600,000 rounds, a random
16-byte salt, AES-256-GCM with a random 12-byte nonce and 16-byte tag, and the
complete `DUTIVA-ECONOMIE-BACKUP-1` magic/salt/nonce header as authenticated
data. Passphrase admission is counted in UTF-16 code units while PBKDF2 uses
exact UTF-8 passphrase bytes. Files are capped at 16 MiB before encryption or
decryption allocation. Keys and owned plaintext buffers are zeroized where
practical; passphrases never enter receipts or errors.

`economie_preview_backup` decrypts and validates without writing and reports
vault lineage plus insert/identical/conflict/tombstone counts. A fresh empty
vault can adopt the backup identity, same-lineage restore is merge-only
recovery, and a different non-empty lineage requires explicit merge
confirmation. Apply revalidates rather than trusting preview state. Matching
vault ids must also carry identical creation metadata. Restore is
atomic: identical rows skip, missing rows insert, any conflicting key refuses
the whole restore, absent backup rows never delete target rows, backup
tombstones restore as lineage rather than deletion instructions, and a target
tombstone makes resurrection of that transaction refuse as
`backup_tombstone_conflict` rather than silently restoring content.

Artifact receipts are two-stage evidence. Generation writes a `generated`
receipt and returns bytes plus artifact id; successful restore atomically writes a
`restored` receipt carrying the encrypted artifact size/hash. Only the platform can later record
`saved`, `shared`, `discarded` or `save_failed` through `economie_mark_artifact`.
Successful (`saved`/`shared`) or deliberately discarded outcomes are terminal and closed to contradictory later outcomes. A `save_failed` attempt is evidence, not a terminal state, so a later save/share/discard outcome remains possible.
Receipts store metadata and hashes, never passphrases or artifact plaintext.

## Exact human-readable CSV

`economie_export_csv` generates one UTF-8 RFC-4180 CSV containing metadata,
transaction rows and tax-review aggregate sections. Ordering is deterministic,
amounts are exact two-decimal minor-unit text, either optional inclusive
civil-date bound may be supplied independently or both omitted for all history,
and internal UUIDs are not exported. Columns are operational facts: civil date, optional
real UTC instant, title, type, currency, amount, account/effect, transfer
destination/effect, current category, original imported-category provenance,
mood, tax metadata, reconciliation marker and note. English and French labels
are core-generated. Spreadsheet formula mitigation applies to user-controlled
text fields without turning generated negative numeric effects into text.

## Errors and tests

Économie validation uses `CoreError::InvalidEconomie` with stable snake_case
reason codes. Codes carry no secrets or row content.

The unit suite covers schema reopen/idempotency, atomic injected-failure
rollback, exact posting/edit/delete corrections, reconciliation cutoff
monotonicity and ambiguity, transfer-matrix signs, recurring automation,
manual log/skip review resolution, stale-rule compare checks, no-account
behavior, budget-net arithmetic, duplicate/reactivated categories, schema
checksum refusal, namespace-scoped wipe behavior, exact amount expressions,
keyset paging, bounded reference lists, archive visibility/disclosure, independent backup cryptographic
vectors, wrong-passphrase/tamper/truncation/oversize refusal, backup preview
and round-trip restore, conflict rollback, different-vault confirmation,
target-tombstone refusal, artifact lifecycle idempotency, exact bilingual
CSV output, AI endpoint binding/consent requirements, backup exclusion of endpoint credentials/settings,
structured-output validation, committed EN/FR golden output-contract cases, crisis blocking and
localhost endpoint generation. This is local Rust evidence only, not physical
device, production hosting, importer or broad endpoint-model quality evidence.

## Not yet implemented

There is still no KindBudget importer, UniFFI surface, pairing, sync, Dutiva
server dependency or shared-assistant surface. Browser compile/persistence,
local data-control drills and the bounded own-endpoint AI insight surface have
local evidence, but physical-device browser persistence, public hosting and
platform key/backup-file erasure still need final device evidence. Backup cost
at the 16 MiB ceiling still needs device/browser benchmark evidence before any
responsive-experience claim. Real endpoint/model output quality also remains
separate evidence; the committed golden fixture proves deterministic output
enforcement, not model quality.
