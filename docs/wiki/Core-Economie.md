# Core: Dutiva Économie

Back to [Core](Core.md) and [Home](Home.md).

`economie.rs` is Dutiva Économie's accountless local exact-money ledger
behind Cargo feature `economie`. Batch 1 is core domain/store infrastructure
only: there is no product facade, binding surface, UI, backup implementation,
KindBudget importer, sync, server or assistant surface yet.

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

The first migration creates only `economie_` tables plus vault identity,
operation receipts, balance-effect audit rows and tombstones. A random
product-local vault id is created on first open. It is recovery lineage
metadata only, never telemetry, authorization or cross-product identity.
`Store::wipe` on this scoped store removes only `economie_` member rows while
preserving the schema-migration ledger and leaving any other product namespace's
tables untouched. It rotates the random vault-instance identity in the same
transaction so a wiped vault does not retain pre-erasure recovery lineage.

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
spendable cash is signed liquid cash minus card debt.

Économie is a pragmatic exact ledger, not event sourcing: the account balance
is member-maintained state, while every balance-affecting post, correction,
reversal or reconciliation writes exact nonzero rows to
`economie_balance_effects` in the same SQLite transaction. Reconciliation is
append-only history in `economie_reconciliations` and returns the signed
difference. Reconciliation cutoff instants and civil dates cannot regress.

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
never tax advice or withholding behavior. Duplicate case-insensitive active
user-category names are refused. Built-in uncategorized is a semantic row,
not user-entered English copy.

Every mutation has an opaque operation id and canonical payload hash in
`economie_operations`. Replaying the same operation id and payload returns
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
corrections still preserve ledger truth.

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

## Errors and tests

Économie validation uses `CoreError::InvalidEconomie` with stable snake_case
reason codes. Codes carry no secrets or row content.

The Batch 1 unit suite covers schema reopen/idempotency, atomic injected
failure rollback, exact posting/edit/delete corrections, reconciliation
cutoff monotonicity and ambiguity, transfer-matrix signs, recurring automation,
manual log/skip review resolution, stale-rule compare checks, no-account
behavior, budget-net arithmetic, duplicate/reactivated categories, schema
checksum refusal, namespace-scoped wipe behavior and exact amount expressions.
This is local Rust evidence only, not device, browser, backup or importer
evidence.

## Not yet implemented

Batch 1 is intentionally incomplete product infrastructure. There is no
`EconomieCore` facade, Flutter/frb or UniFFI binding, UI, encrypted logical
backup implementation, human-readable export, KindBudget importer, pairing,
sync, network or assistant surface. List/query APIs are not yet a final
paginated binding contract; transaction listing is bounded, while final facade
paging belongs to Batch 2. Archived-row browsing/management is also a facade/UI
concern even though archive/restore mutations already exist in the core.
