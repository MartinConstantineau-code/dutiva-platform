//! Économie's local exact-money ledger.
//!
//! Batch 1 owns the accountless domain foundation: exact integer minor units,
//! product-scoped encrypted schema state, atomic balance writes, idempotent
//! operation receipts, recurring automation and exact amount-entry helpers.
//! It has no sign-in, sync, server verdict or assistant authority.

use rusqlite::{OptionalExtension, ToSql, Transaction, params, params_from_iter};
use serde::{Deserialize, Serialize};
use sha2::Digest;

use crate::error::{CoreError, Result};
use crate::store::{ScopedMigration, Store, hex};

const NAMESPACE: &str = "economie";
const WIPE_SEED_SQL: &str = "INSERT INTO economie_categories (
  id, name, semantic_key, icon_key, color_key, currency, created_at_ms, updated_at_ms
) VALUES (
  'semantic-uncategorized', NULL, 'uncategorized', 'uncategorized', 'neutral', 'CAD', 1, 1
)";

const CAD: &str = "CAD";
const MAX_BALANCE_MINOR: i64 = 1_000_000_000;
const MAX_TRANSFER_MINOR: i64 = 1_000_000_000;
const MAX_ORDINARY_MINOR: i64 = 100_000_000;
const RECURRING_SAFETY_BOUND: u32 = 1024;
const REFERENCE_LIST_LIMIT: usize = 1_000;

const ECONOMIE_MIGRATIONS: &[ScopedMigration] = &[
    ScopedMigration {
        version: 1,
        name: "initial",
        sql: include_str!("migrations/economie/0001_initial.sql"),
    },
    ScopedMigration {
        version: 2,
        name: "artifact_receipts",
        sql: include_str!("migrations/economie/0002_artifact_receipts.sql"),
    },
    ScopedMigration {
        version: 3,
        name: "ai_insights",
        sql: include_str!("migrations/economie/0003_ai_insights.sql"),
    },
];

/// Économie's account kinds. Only a credit card is a liability in slice one.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccountType {
    /// A chequing account.
    Chequing,
    /// A credit-card liability; positive balance means money owed.
    CreditCard,
    /// A savings account.
    Savings,
    /// Physical cash.
    Cash,
}

impl AccountType {
    fn as_str(self) -> &'static str {
        match self {
            Self::Chequing => "chequing",
            Self::CreditCard => "credit_card",
            Self::Savings => "savings",
            Self::Cash => "cash",
        }
    }

    fn parse(value: &str) -> Result<Self> {
        match value {
            "chequing" => Ok(Self::Chequing),
            "credit_card" => Ok(Self::CreditCard),
            "savings" => Ok(Self::Savings),
            "cash" => Ok(Self::Cash),
            _ => Err(invalid("bad_account_type")),
        }
    }

    fn is_liability(self) -> bool {
        self == Self::CreditCard
    }
}

/// Ledger entry kinds supported by the first Économie slice.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EntryType {
    /// Money spent.
    Expense,
    /// Money returned against spending.
    Refund,
    /// Money received.
    Income,
    /// Exact movement between two ledger accounts.
    Transfer,
}

impl EntryType {
    fn as_str(self) -> &'static str {
        match self {
            Self::Expense => "expense",
            Self::Refund => "refund",
            Self::Income => "income",
            Self::Transfer => "transfer",
        }
    }

    fn parse(value: &str) -> Result<Self> {
        match value {
            "expense" => Ok(Self::Expense),
            "refund" => Ok(Self::Refund),
            "income" => Ok(Self::Income),
            "transfer" => Ok(Self::Transfer),
            _ => Err(invalid("bad_entry_type")),
        }
    }
}

/// The member-entered expense mood tags promoted for Économie.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MoodTag {
    /// Planned spending.
    Planned,
    /// Essential spending.
    Essential,
    /// A deliberate treat.
    Treat,
    /// Impulse spending.
    Impulse,
}

impl MoodTag {
    fn as_str(self) -> &'static str {
        match self {
            Self::Planned => "planned",
            Self::Essential => "essential",
            Self::Treat => "treat",
            Self::Impulse => "impulse",
        }
    }
}

/// Whether transaction history filters rows flagged for tax review, rows not
/// flagged, or either state when the filter is absent.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TaxReviewFilter {
    /// Only rows explicitly flagged for tax review.
    Flagged,
    /// Rows not explicitly flagged for tax review.
    Unflagged,
}

/// Recurring cadence in civil calendar dates.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Cadence {
    /// Every seven days.
    Weekly,
    /// Every fourteen days.
    Biweekly,
    /// The first and fifteenth of each month.
    SemiMonthly,
    /// The anchored day of each month, clamped in short months.
    Monthly,
}

impl Cadence {
    fn as_str(self) -> &'static str {
        match self {
            Self::Weekly => "weekly",
            Self::Biweekly => "biweekly",
            Self::SemiMonthly => "semimonthly",
            Self::Monthly => "monthly",
        }
    }

    fn parse(value: &str) -> Result<Self> {
        match value {
            "weekly" => Ok(Self::Weekly),
            "biweekly" => Ok(Self::Biweekly),
            "semimonthly" => Ok(Self::SemiMonthly),
            "monthly" => Ok(Self::Monthly),
            _ => Err(invalid("bad_cadence")),
        }
    }
}

/// Whether bounded reference-data lists show active rows, archived rows or both.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ArchiveVisibility {
    /// Rows available for new entry.
    Active,
    /// Rows hidden from new entry but retained for history and recovery.
    Archived,
    /// Active and archived rows together.
    All,
}

/// One archived account with a nonzero balance. These rows are excluded from
/// primary totals but disclosed separately so archiving cannot hide money or debt.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ArchivedAccountBalance {
    /// Stable account id.
    pub account_id: String,
    /// Member-visible account name.
    pub name: String,
    /// Account kind.
    pub account_type: AccountType,
    /// ISO 4217 currency.
    pub currency: String,
    /// Signed exact balance in minor units.
    pub balance_minor: i64,
}

/// Core-owned current account summary. Balances are member-maintained ledger
/// facts, not live institutional balances or advice.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AccountSummary {
    /// Signed chequing plus cash balance.
    pub liquid_cash_minor: i64,
    /// Signed savings balance.
    pub savings_minor: i64,
    /// Positive amounts owed across cards; issuer credit on one card never nets another.
    pub credit_card_owed_minor: i64,
    /// Positive liquid cash reserved against card debt, capped at the amount owed.
    pub payoff_reserve_minor: i64,
    /// Card debt not covered by positive liquid cash.
    pub shortfall_minor: i64,
    /// Signed liquid cash minus positive card debt.
    pub net_spendable_cash_minor: i64,
    /// Archived nonzero balances disclosed separately, never netted or mixed.
    pub archived_nonzero_balances: Vec<ArchivedAccountBalance>,
}

/// Input for creating an account. The opening balance is the member-confirmed
/// starting ledger truth, never a fabricated bank balance.
#[derive(Debug, Clone, Serialize)]
pub struct NewAccount {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Member-visible account name.
    pub name: String,
    /// Account kind.
    pub account_type: AccountType,
    /// ISO 4217 currency. Slice one accepts CAD only.
    pub currency: String,
    /// Signed opening balance in exact minor units.
    pub opening_balance_minor: i64,
    /// Credit limit in minor units; zero except for credit cards.
    pub credit_limit_minor: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used to derive the opening civil date.
    pub timezone: String,
}

/// Input for editing member-controlled account metadata. Type, currency and balance are immutable.
#[derive(Debug, Clone, Serialize)]
pub struct EditAccount {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Account to edit.
    pub account_id: String,
    /// Member-visible account name.
    pub name: String,
    /// Credit limit in minor units; zero except for credit cards.
    pub credit_limit_minor: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// A stored account row.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Account {
    /// Stable account id.
    pub id: String,
    /// Member-visible name.
    pub name: String,
    /// Account kind.
    pub account_type: AccountType,
    /// ISO 4217 currency.
    pub currency: String,
    /// Current signed balance in exact minor units.
    pub balance_minor: i64,
    /// Credit limit in minor units.
    pub credit_limit_minor: i64,
    /// Archive instant, when archived.
    pub archived_at_ms: Option<i64>,
    /// Creation instant.
    pub created_at_ms: i64,
    /// Last update instant.
    pub updated_at_ms: i64,
}

/// Input for archiving an account without destroying financial history.
#[derive(Debug, Clone, Serialize)]
pub struct ArchiveAccount {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Account to archive.
    pub account_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for archiving a category without destroying financial history.
#[derive(Debug, Clone, Serialize)]
pub struct ArchiveCategory {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Category to archive.
    pub category_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for restoring an archived account to active use.
#[derive(Debug, Clone, Serialize)]
pub struct RestoreAccount {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Account to restore.
    pub account_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for restoring an archived category to active use.
#[derive(Debug, Clone, Serialize)]
pub struct RestoreCategory {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Category to restore.
    pub category_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for creating a member-defined budget category.
#[derive(Debug, Clone, Serialize)]
pub struct NewCategory {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Member-visible category name.
    pub name: String,
    /// Stable icon token key.
    pub icon_key: String,
    /// Stable colour token key.
    pub color_key: String,
    /// ISO 4217 currency. Slice one accepts CAD only.
    pub currency: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for editing member-controlled category presentation. Currency is immutable.
#[derive(Debug, Clone, Serialize)]
pub struct EditCategory {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// User category to edit.
    pub category_id: String,
    /// Member-visible category name.
    pub name: String,
    /// Design-system icon key.
    pub icon_key: String,
    /// Design-system color key.
    pub color_key: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// A stored budget category.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Category {
    /// Stable category id.
    pub id: String,
    /// Member-visible name; semantic built-ins carry `None`.
    pub name: Option<String>,
    /// Stable semantic key for built-ins.
    pub semantic_key: Option<String>,
    /// Icon token key.
    pub icon_key: String,
    /// Colour token key.
    pub color_key: String,
    /// ISO 4217 currency.
    pub currency: String,
    /// Archive instant, when archived.
    pub archived_at_ms: Option<i64>,
}

/// Input for setting or correcting one effective-dated budget allocation.
#[derive(Debug, Clone, Serialize)]
pub struct SetBudgetAllocation {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Category receiving the allocation.
    pub category_id: String,
    /// First `YYYY-MM` month this allocation governs.
    pub effective_month: String,
    /// Explicit nonnegative limit, or `None` for no limit.
    pub limit_minor: Option<i64>,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for moving exact budget room between two limited categories.
#[derive(Debug, Clone, Serialize)]
pub struct TransferBudgetLimit {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Category losing room.
    pub source_category_id: String,
    /// Category gaining room.
    pub target_category_id: String,
    /// Month whose effective allocations are changed.
    pub effective_month: String,
    /// Exact positive minor units to move.
    pub amount_minor: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Result of a budget-limit transfer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BudgetTransferReport {
    /// Source limit after the transfer.
    pub source_limit_minor: i64,
    /// Target limit after the transfer.
    pub target_limit_minor: i64,
}

/// One category's exact budget position for one civil month.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct BudgetMonthRow {
    /// Category id.
    pub category_id: String,
    /// Member-visible category name.
    pub category_name: Option<String>,
    /// Whether any allocation row is in effect; distinguishes absent history from explicit null termination.
    pub allocation_present: bool,
    /// Latest effective-dated allocation for the month; `None` means no envelope.
    pub allocation_minor: Option<i64>,
    /// Signed net budget use: expenses positive, refunds negative.
    pub net_use_minor: i64,
}

/// Input for posting a transaction.
#[derive(Debug, Clone, Serialize)]
pub struct NewTransaction {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Member-visible title.
    pub title: String,
    /// Positive amount in exact minor units.
    pub amount_minor: i64,
    /// ISO 4217 currency. Slice one accepts CAD only.
    pub currency: String,
    /// Entry kind.
    pub entry_type: EntryType,
    /// Source/primary account. Native member entry requires one; imported/no-account recurring rows may omit it.
    pub account_id: Option<String>,
    /// Required for expense/refund, optional for income, forbidden for transfer.
    pub category_id: Option<String>,
    /// Optional member-entered expense mood.
    pub mood_tag: Option<MoodTag>,
    /// Optional member note.
    pub note: Option<String>,
    /// Member-intended civil date, `YYYY-MM-DD`.
    pub occurred_on: String,
    /// Real exact instant when known; never fabricated for date-only input.
    pub occurred_at_ms: Option<i64>,
    /// Destination account for a transfer.
    pub transfer_to_account_id: Option<String>,
    /// Destination amount for future conversion transfers; must match in CAD slice one.
    pub transfer_to_amount_minor: Option<i64>,
    /// Account whose reconciliation this explicit correction explains. When set,
    /// the row is budget/history evidence only and never applies an account effect.
    pub reconciliation_account_id: Option<String>,
    /// Whether income is pre-tax review metadata.
    pub is_pre_tax_income: bool,
    /// Whether an expense is tax-deductible review metadata.
    pub is_tax_deductible: bool,
    /// Optional member-entered tax classification label.
    pub tax_category: Option<String>,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used for the current civil date.
    pub timezone: String,
}

/// A stored transaction row.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct TransactionRow {
    /// Stable transaction id.
    pub id: String,
    /// Member-visible title.
    pub title: String,
    /// Positive amount in exact minor units.
    pub amount_minor: i64,
    /// ISO 4217 currency.
    pub currency: String,
    /// Category reference, when classified.
    pub category_id: Option<String>,
    /// Optional expense mood.
    pub mood_tag: Option<String>,
    /// Optional member note.
    pub note: Option<String>,
    /// Member-intended civil date.
    pub occurred_on: String,
    /// Optional real exact instant.
    pub occurred_at_ms: Option<i64>,
    /// Entry kind.
    pub entry_type: EntryType,
    /// Primary account.
    pub account_id: Option<String>,
    /// Exact primary-account delta.
    pub account_delta_minor: Option<i64>,
    /// Destination account for a transfer.
    pub transfer_to_account_id: Option<String>,
    /// Exact destination-account delta.
    pub transfer_to_account_delta_minor: Option<i64>,
    /// Whether this is an explicit reconciliation correction rather than a bank transaction.
    pub reconciliation_adjustment: bool,
    /// Account whose reconciliation the correction explains.
    pub reconciliation_account_id: Option<String>,
    /// Native recurring-rule provenance.
    pub recurring_rule_id: Option<String>,
    /// Native recurring-period provenance.
    pub recurring_period_key: Option<String>,
    /// Whether income is pre-tax review metadata.
    pub is_pre_tax_income: bool,
    /// Whether an expense is flagged for tax review.
    pub is_tax_deductible: bool,
    /// Optional member-entered tax classification label.
    pub tax_category: Option<String>,
    /// Creation instant used as a stable paging tie-breaker.
    pub created_at_ms: i64,
}

/// Stable cursor/keyset input for transaction history. Newest rows come first;
/// the cursor is opaque to callers and must be passed back unchanged.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransactionPageInput {
    /// Maximum rows to return, clamped by the core to its bounded page size.
    pub page_size: u32,
    /// Cursor returned by the previous page, or none for the first page.
    pub cursor: Option<String>,
    /// Optional inclusive civil-date lower bound.
    pub start_on: Option<String>,
    /// Optional inclusive civil-date upper bound.
    pub end_on: Option<String>,
    /// Optional primary-or-transfer-destination account filter.
    pub account_id: Option<String>,
    /// Optional category filter.
    pub category_id: Option<String>,
    /// Optional entry-kind filter.
    pub entry_type: Option<EntryType>,
    /// Optional exact expense mood filter. Legacy rows can carry the same
    /// controlled vocabulary as strings, so this remains text rather than a
    /// client-only interpretation.
    pub mood_tag: Option<String>,
    /// Optional tax-review state filter.
    pub tax_review: Option<TaxReviewFilter>,
    /// Optional case-insensitive substring matched against title and note.
    /// SQLite's ASCII case folding is the exact documented behavior here; the
    /// `%`/`_` characters are literal text, never wildcard syntax.
    pub search_text: Option<String>,
}

/// One stable transaction-history page.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct TransactionPage {
    /// Rows in newest-first stable order.
    pub rows: Vec<TransactionRow>,
    /// Cursor for the next page; absent at the end.
    pub next_cursor: Option<String>,
}

/// Input for deleting a transaction as a reversal.
#[derive(Debug, Clone, Serialize)]
pub struct DeleteTransaction {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Transaction to remove.
    pub transaction_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Member-confirmed transaction edit. Account linkage, entry type, transfer
/// destination and currency are immutable in slice one; delete/reverse and
/// recreate is safer than ambiguous relinking.
#[derive(Debug, Clone, Serialize)]
pub struct EditTransaction {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Transaction to edit.
    pub transaction_id: String,
    /// Corrected title.
    pub title: String,
    /// Corrected positive amount in minor units.
    pub amount_minor: i64,
    /// Corrected category reference for expense/refund rows.
    pub category_id: Option<String>,
    /// Corrected member-selected mood for expense rows.
    pub mood_tag: Option<MoodTag>,
    /// Corrected member note.
    pub note: Option<String>,
    /// Corrected member-intended civil date.
    pub occurred_on: String,
    /// Corrected real occurrence instant, when actually known.
    pub occurred_at_ms: Option<i64>,
    /// Whether income is pre-tax classification metadata.
    pub is_pre_tax_income: bool,
    /// Whether the expense is flagged for tax review.
    pub is_tax_deductible: bool,
    /// Optional tax-review grouping label.
    pub tax_category: Option<String>,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used for the current civil date.
    pub timezone: String,
}

/// Input for reconciling one account to a member-confirmed actual balance.
#[derive(Debug, Clone, Serialize)]
pub struct ReconcileAccount {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Account being reconciled.
    pub account_id: String,
    /// Member-confirmed actual balance in exact minor units.
    pub actual_balance_minor: i64,
    /// Exact cutoff instant.
    pub reconciled_at_ms: i64,
    /// Member-intended reconciliation civil date.
    pub reconciled_on: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// One member-confirmed account reconciliation truth row.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ReconciliationRow {
    /// Stable reconciliation id.
    pub id: String,
    /// Account being reconciled.
    pub account_id: String,
    /// Ledger balance before the check in exact minor units.
    pub previous_balance_minor: i64,
    /// Member-confirmed actual balance in exact minor units.
    pub actual_balance_minor: i64,
    /// Signed exact difference applied to the ledger.
    pub difference_minor: i64,
    /// Exact cutoff instant.
    pub reconciled_at_ms: i64,
    /// Member-intended reconciliation civil date.
    pub reconciled_on: String,
    /// Creation instant.
    pub created_at_ms: i64,
}

/// Input for creating a recurring rule.
#[derive(Debug, Clone, Serialize)]
pub struct NewRecurringRule {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Member-visible title.
    pub title: String,
    /// Positive amount in exact minor units.
    pub amount_minor: i64,
    /// ISO 4217 currency. Slice one accepts CAD only.
    pub currency: String,
    /// Expense/refund/income entry kind.
    pub entry_type: EntryType,
    /// Required for expense/refund.
    pub category_id: Option<String>,
    /// Optional account; blank linkage means no account effect.
    pub account_id: Option<String>,
    /// Civil cadence.
    pub cadence: Cadence,
    /// First or next due civil date.
    pub next_due_on: String,
    /// Whether the rule is active.
    pub active: bool,
    /// Whether exact due occurrences may auto-commit.
    pub automation_enabled: bool,
    /// Concrete monthly anchor day, 1–31; zero for nonmonthly cadences.
    pub anchor_day_of_month: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for editing future recurring-rule terms. Already logged transactions are never rewritten.
#[derive(Debug, Clone, Serialize)]
pub struct EditRecurringRule {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule to edit.
    pub rule_id: String,
    /// Rule `updated_at_ms` read by the caller; stale edits refuse.
    pub expected_updated_at_ms: i64,
    /// Member-visible title.
    pub title: String,
    /// Positive exact amount.
    pub amount_minor: i64,
    /// ISO 4217 currency.
    pub currency: String,
    /// Entry kind; recurring transfers are unsupported.
    pub entry_type: EntryType,
    /// Required for expense/refund.
    pub category_id: Option<String>,
    /// Optional account; blank linkage means no account effect.
    pub account_id: Option<String>,
    /// Civil cadence.
    pub cadence: Cadence,
    /// Next due civil date.
    pub next_due_on: String,
    /// Concrete monthly anchor day, 1–31; zero for nonmonthly cadences.
    pub anchor_day_of_month: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for archiving a recurring rule while preserving occurrence provenance.
#[derive(Debug, Clone, Serialize)]
pub struct ArchiveRecurringRule {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule to archive.
    pub rule_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for restoring an archived recurring rule. It returns inactive until explicitly resumed.
#[derive(Debug, Clone, Serialize)]
pub struct RestoreRecurringRule {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule to restore.
    pub rule_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for processing due recurring automation.
#[derive(Debug, Clone, Serialize)]
pub struct ProcessDueRecurring {
    /// Opaque client operation identity for this processing batch.
    pub operation_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used to derive today.
    pub timezone: String,
}

/// One recurring occurrence that needs member review.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecurringReviewItem {
    /// Rule that could not automatically commit.
    pub rule_id: String,
    /// Civil period requiring review.
    pub period_key: String,
    /// Stable machine-readable reason.
    pub reason: String,
}

/// What recurring automation did in one processing batch.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecurringAutomationReport {
    /// Occurrence periods examined.
    pub processed: u32,
    /// Occurrences automatically committed.
    pub logged: u32,
    /// Existing occurrences left untouched.
    pub already_recorded: u32,
    /// Whether more due occurrences remain after the safety bound.
    pub remaining_due: bool,
    /// Created transaction ids, in chronological processing order.
    pub transaction_ids: Vec<String>,
    /// Occurrences needing review.
    pub review_items: Vec<RecurringReviewItem>,
}

/// A stored recurring rule.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct RecurringRuleRow {
    /// Stable rule id.
    pub id: String,
    /// Member-visible title.
    pub title: String,
    /// Positive exact amount.
    pub amount_minor: i64,
    /// ISO 4217 currency.
    pub currency: String,
    /// Entry kind.
    pub entry_type: EntryType,
    /// Category reference.
    pub category_id: Option<String>,
    /// Optional account reference; blank means accountless occurrences.
    pub account_id: Option<String>,
    /// Cadence.
    pub cadence: Cadence,
    /// Next civil due date.
    pub next_due_on: String,
    /// Whether future occurrences may be processed.
    pub active: bool,
    /// Whether exact occurrences may auto-commit.
    pub automation_enabled: bool,
    /// Monthly anchor day, or zero for nonmonthly cadences.
    pub anchor_day_of_month: i64,
    /// Last rule-update instant used for optimistic stale-term checks.
    pub updated_at_ms: i64,
    /// Archive instant, when archived.
    pub archived_at_ms: Option<i64>,
}

/// Input for manually logging one exact due or review-required occurrence.
#[derive(Debug, Clone, Serialize)]
pub struct LogRecurringOccurrence {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule owning the occurrence.
    pub rule_id: String,
    /// Civil period to log.
    pub period_key: String,
    /// Rule `updated_at_ms` read by the caller; stale terms refuse.
    pub expected_updated_at_ms: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used to derive today.
    pub timezone: String,
}

/// Input for deliberately skipping one exact due or review-required occurrence.
#[derive(Debug, Clone, Serialize)]
pub struct SkipRecurringOccurrence {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule owning the occurrence.
    pub rule_id: String,
    /// Civil period to skip.
    pub period_key: String,
    /// Rule `updated_at_ms` read by the caller; stale terms refuse.
    pub expected_updated_at_ms: i64,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone used to derive today.
    pub timezone: String,
}

/// Input for changing a rule's automation switch.
#[derive(Debug, Clone, Serialize)]
pub struct SetRecurringAutomation {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule to change.
    pub rule_id: String,
    /// Whether exact due occurrences may auto-commit.
    pub automation_enabled: bool,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for pausing or resuming a recurring rule.
#[derive(Debug, Clone, Serialize)]
pub struct SetRecurringActive {
    /// Opaque client operation identity.
    pub operation_id: String,
    /// Rule to change.
    pub rule_id: String,
    /// Whether future occurrences may be processed.
    pub active: bool,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// The result of exact amount-expression evaluation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AmountEvaluation {
    /// Whether the result is exactly representable in minor units.
    pub exact: bool,
    /// Exact minor-unit result when representable.
    pub exact_minor: Option<i64>,
    /// Half-up minor-unit result offered when confirmation is required.
    pub rounded_minor: Option<i64>,
    /// Exact consequence in major units, decimal or fractional text.
    pub exact_text: String,
}

#[derive(Debug)]
pub(crate) struct OperationReceipt {
    result_id: Option<String>,
    result_summary: Option<String>,
}

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidEconomie(code.to_owned())
}

pub(crate) fn sha256_hex(bytes: &[u8]) -> String {
    hex(&sha2::Sha256::digest(bytes))
}

fn bounded_reference_rows<T>(rows: Vec<T>) -> Result<Vec<T>> {
    if rows.len() > REFERENCE_LIST_LIMIT {
        return Err(invalid("too_many_reference_rows"));
    }
    Ok(rows)
}

pub(crate) fn payload_hash<T: Serialize>(payload: &T) -> Result<String> {
    Ok(sha256_hex(serde_json::to_string(payload)?.as_bytes()))
}

fn text_len(value: &str) -> usize {
    value.chars().count()
}

fn validate_text(value: &str, min: usize, max: usize, code: &'static str) -> Result<()> {
    let len = text_len(value.trim());
    if len < min || len > max {
        return Err(invalid(code));
    }
    Ok(())
}

pub(crate) fn validate_operation_id(value: &str) -> Result<()> {
    if value.is_empty()
        || value.len() > 128
        || !value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    {
        return Err(invalid("bad_operation_id"));
    }
    Ok(())
}

pub(crate) fn validate_currency(value: &str) -> Result<()> {
    if value.len() != 3 || !value.bytes().all(|b| b.is_ascii_uppercase()) {
        return Err(invalid("bad_currency"));
    }
    if value != CAD {
        return Err(invalid("unsupported_currency"));
    }
    Ok(())
}

pub(crate) fn validate_now(now_ms: i64) -> Result<()> {
    if now_ms <= 0 {
        return Err(invalid("bad_time"));
    }
    Ok(())
}

pub(crate) fn parse_date(value: &str) -> Result<jiff::civil::Date> {
    if value.len() != 10 {
        return Err(invalid("bad_date"));
    }
    value.parse().map_err(|_| invalid("bad_date"))
}

fn validate_month(value: &str) -> Result<()> {
    let bytes = value.as_bytes();
    if bytes.len() != 7
        || bytes[4] != b'-'
        || !bytes
            .iter()
            .enumerate()
            .all(|(i, b)| i == 4 || b.is_ascii_digit())
    {
        return Err(invalid("bad_month"));
    }
    let month = value[5..7]
        .parse::<u32>()
        .map_err(|_| invalid("bad_month"))?;
    if !(1..=12).contains(&month) {
        return Err(invalid("bad_month"));
    }
    Ok(())
}

fn civil_today(now_ms: i64, timezone: &str) -> Result<String> {
    let zone = jiff::tz::TimeZone::get(timezone).map_err(|_| invalid("bad_timezone"))?;
    let instant = jiff::Timestamp::from_millisecond(now_ms).map_err(|_| invalid("bad_time"))?;
    Ok(instant.to_zoned_datetime(zone).date().to_string())
}

/// The member-local civil date for an instant in an explicit IANA timezone.
///
/// # Errors
/// `invalid_economie: bad_timezone` or `bad_time` when the inputs cannot form a
/// calendar date.
pub fn economie_civil_date(now_ms: i64, timezone: &str) -> Result<String> {
    civil_today(now_ms, timezone)
}

/// The first monthly due date on or after the member-local current civil date,
/// clamped to short months just like recurring monthly advancement.
///
/// # Errors
/// `invalid_economie` when the timezone, instant or anchor day is invalid.
pub fn economie_next_monthly_due_on(
    now_ms: i64,
    timezone: &str,
    anchor_day: i64,
) -> Result<String> {
    if !(1..=31).contains(&anchor_day) {
        return Err(invalid("bad_anchor_day"));
    }
    let today = parse_date(&civil_today(now_ms, timezone)?)?;
    let first = jiff::civil::date(today.year(), today.month(), 1);
    let anchor = i8::try_from(anchor_day).map_err(|_| invalid("bad_anchor_day"))?;
    let mut year = today.year();
    let mut month = today.month();
    if today.day() > anchor.min(first.days_in_month()) {
        if month == 12 {
            year += 1;
            month = 1;
        } else {
            month += 1;
        }
    }
    let first = jiff::civil::date(year, month, 1);
    Ok(jiff::civil::date(year, month, anchor.min(first.days_in_month())).to_string())
}

pub(crate) fn begin_operation(
    tx: &Transaction<'_>,
    operation_id: &str,
    kind: &str,
    hash: &str,
    now_ms: i64,
) -> Result<Option<OperationReceipt>> {
    validate_operation_id(operation_id)?;
    let existing = tx
        .query_row(
            "SELECT mutation_kind, canonical_payload_hash, result_id, result_summary
             FROM economie_operations WHERE operation_id = ?1",
            [operation_id],
            |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, Option<String>>(2)?,
                    row.get::<_, Option<String>>(3)?,
                ))
            },
        )
        .optional()?;
    if let Some((existing_kind, existing_hash, result_id, result_summary)) = existing {
        if existing_kind != kind || existing_hash != hash {
            return Err(invalid("operation_conflict"));
        }
        return Ok(Some(OperationReceipt {
            result_id,
            result_summary,
        }));
    }
    tx.execute(
        "INSERT INTO economie_operations
           (operation_id, mutation_kind, canonical_payload_hash, created_at_ms)
         VALUES (?1, ?2, ?3, ?4)",
        params![operation_id, kind, hash, now_ms],
    )?;
    Ok(None)
}

pub(crate) fn finish_operation(
    tx: &Transaction<'_>,
    operation_id: &str,
    result_table: Option<&str>,
    result_id: Option<&str>,
    summary: &impl Serialize,
) -> Result<()> {
    let summary = serde_json::to_string(summary)?;
    tx.execute(
        "UPDATE economie_operations
         SET result_table = ?2, result_id = ?3, result_summary = ?4
         WHERE operation_id = ?1",
        params![operation_id, result_table, result_id, summary],
    )?;
    Ok(())
}

fn replay_id(receipt: OperationReceipt) -> Result<String> {
    receipt
        .result_id
        .ok_or_else(|| invalid("operation_incomplete"))
}

pub(crate) fn replay_report<T: for<'de> Deserialize<'de>>(receipt: OperationReceipt) -> Result<T> {
    let summary = receipt
        .result_summary
        .ok_or_else(|| invalid("operation_incomplete"))?;
    serde_json::from_str(&summary).map_err(CoreError::from)
}

fn account_type_of(tx: &Transaction<'_>, id: &str) -> Result<(AccountType, String, i64, bool)> {
    tx.query_row(
        "SELECT account_type, currency, balance_minor, archived_at_ms IS NOT NULL
         FROM economie_accounts WHERE id = ?1",
        [id],
        |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, bool>(3)?,
            ))
        },
    )
    .optional()?
    .map(|(kind, currency, balance, archived)| {
        AccountType::parse(&kind).map(|kind| (kind, currency, balance, archived))
    })
    .transpose()?
    .ok_or_else(|| invalid("account_not_found"))
}

fn category_row(tx: &Transaction<'_>, id: &str) -> Result<(String, bool)> {
    tx.query_row(
        "SELECT currency, archived_at_ms IS NOT NULL FROM economie_categories WHERE id = ?1",
        [id],
        |row| Ok((row.get::<_, String>(0)?, row.get::<_, bool>(1)?)),
    )
    .optional()?
    .ok_or_else(|| invalid("category_not_found"))
}

fn active_category_name_exists(
    tx: &Transaction<'_>,
    name: &str,
    exclude_id: Option<&str>,
) -> Result<bool> {
    let wanted = name.trim().to_lowercase();
    let mut statement = tx.prepare(
        "SELECT id, name FROM economie_categories
         WHERE semantic_key IS NULL AND archived_at_ms IS NULL",
    )?;
    let rows = statement
        .query_map([], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
        })?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    Ok(rows.iter().any(|(id, existing)| {
        exclude_id != Some(id.as_str()) && existing.trim().to_lowercase() == wanted
    }))
}

fn checked_balance(balance: i64) -> Result<i64> {
    if balance.unsigned_abs() > MAX_BALANCE_MINOR as u64 {
        return Err(invalid("balance_out_of_bounds"));
    }
    Ok(balance)
}

#[allow(clippy::too_many_arguments)] // one atomic audit row's evidence fields
fn insert_balance_effect(
    tx: &Transaction<'_>,
    account_id: &str,
    effect_kind: &str,
    transaction_id: Option<&str>,
    reconciliation_id: Option<&str>,
    delta: i64,
    previous: i64,
    operation_id: &str,
    now_ms: i64,
) -> Result<()> {
    if delta == 0 {
        return Ok(());
    }
    let resulting = previous
        .checked_add(delta)
        .ok_or_else(|| invalid("balance_out_of_bounds"))?;
    checked_balance(resulting)?;
    tx.execute(
        "INSERT INTO economie_balance_effects
           (id, account_id, effect_kind, transaction_id, reconciliation_id, delta_minor,
            previous_balance_minor, resulting_balance_minor, operation_id, created_at_ms)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
        params![
            uuid::Uuid::new_v4().to_string(),
            account_id,
            effect_kind,
            transaction_id,
            reconciliation_id,
            delta,
            previous,
            resulting,
            operation_id,
            now_ms
        ],
    )?;
    Ok(())
}

fn linked_transfer_transition_mismatch(
    transaction: &TransactionRow,
    old_states: &[bool],
    new_states: &[bool],
) -> bool {
    if transaction.entry_type != EntryType::Transfer || old_states.len() != 2 {
        return false;
    }
    (old_states[0] != new_states[0]) != (old_states[1] != new_states[1])
}

fn occurrence_is_post_cutoff(
    tx: &Transaction<'_>,
    account_id: &str,
    occurred_on: &str,
    occurred_at_ms: Option<i64>,
) -> Result<bool> {
    let (cutoff_ms, cutoff_on): (i64, Option<String>) = tx
        .query_row(
            "SELECT last_reconciled_at_ms, last_reconciled_on FROM economie_accounts WHERE id = ?1",
            [account_id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .optional()?
        .ok_or_else(|| invalid("account_not_found"))?;
    if cutoff_ms == 0 {
        return Ok(true);
    }
    if let Some(at) = occurred_at_ms {
        return Ok(at > cutoff_ms);
    }
    let cutoff_on = cutoff_on.ok_or_else(|| invalid("reconciliation_cutoff_inconsistent"))?;
    let occurred = parse_date(occurred_on)?;
    let reconciled = parse_date(&cutoff_on)?;
    match occurred.cmp(&reconciled) {
        std::cmp::Ordering::Greater => Ok(true),
        std::cmp::Ordering::Less => Ok(false),
        std::cmp::Ordering::Equal => Err(invalid("reconciliation_order_ambiguous")),
    }
}

fn ordinary_delta(entry_type: EntryType, account_type: AccountType, amount: i64) -> i64 {
    match entry_type {
        EntryType::Expense => {
            if account_type.is_liability() {
                amount
            } else {
                -amount
            }
        }
        EntryType::Refund | EntryType::Income => {
            if account_type.is_liability() {
                -amount
            } else {
                amount
            }
        }
        EntryType::Transfer => unreachable!("transfers use the two-account matrix"),
    }
}

fn transfer_deltas(source: AccountType, destination: AccountType, amount: i64) -> (i64, i64) {
    match (source.is_liability(), destination.is_liability()) {
        (false, false) => (-amount, amount),
        (false, true) => (-amount, -amount),
        (true, false) => (amount, amount),
        (true, true) => (amount, -amount),
    }
}

fn validate_account_input(input: &NewAccount) -> Result<()> {
    validate_operation_id(&input.operation_id)?;
    validate_text(&input.name, 1, 60, "blank_name")?;
    validate_currency(&input.currency)?;
    validate_now(input.now_ms)?;
    checked_balance(input.opening_balance_minor)?;
    if !(0..=MAX_BALANCE_MINOR).contains(&input.credit_limit_minor) {
        return Err(invalid("bad_credit_limit"));
    }
    if input.account_type != AccountType::CreditCard && input.credit_limit_minor != 0 {
        return Err(invalid("credit_limit_not_card"));
    }
    civil_today(input.now_ms, &input.timezone)?;
    Ok(())
}

fn validate_transaction_input(input: &NewTransaction) -> Result<()> {
    validate_operation_id(&input.operation_id)?;
    validate_text(&input.title, 1, 80, "blank_title")?;
    validate_currency(&input.currency)?;
    validate_now(input.now_ms)?;
    if input.amount_minor <= 0 {
        return Err(invalid("bad_amount"));
    }
    let ceiling = if input.entry_type == EntryType::Transfer {
        MAX_TRANSFER_MINOR
    } else {
        MAX_ORDINARY_MINOR
    };
    if input.amount_minor > ceiling {
        return Err(invalid("amount_too_large"));
    }
    let occurred = parse_date(&input.occurred_on)?;
    let today = parse_date(&civil_today(input.now_ms, &input.timezone)?)?;
    if occurred > today {
        return Err(invalid("future_date"));
    }
    if input.occurred_at_ms.is_some_and(|at| at <= 0) {
        return Err(invalid("bad_time"));
    }
    if input.occurred_at_ms.is_some_and(|at| at > input.now_ms) {
        return Err(invalid("future_time"));
    }
    if input.account_id.is_none() && input.reconciliation_account_id.is_none() {
        return Err(invalid("account_required"));
    }
    if input.reconciliation_account_id.is_some() {
        if input.account_id.is_some() || input.transfer_to_account_id.is_some() {
            return Err(invalid("adjustment_has_account_effect"));
        }
        if input.entry_type == EntryType::Transfer {
            return Err(invalid("adjustment_transfer_unsupported"));
        }
    }
    match input.entry_type {
        EntryType::Expense | EntryType::Refund => {
            if input.category_id.is_none() {
                return Err(invalid("category_required"));
            }
        }
        EntryType::Income => {
            if input.category_id.is_some() {
                return Err(invalid("income_has_category"));
            }
        }
        EntryType::Transfer => {
            if input.category_id.is_some() {
                return Err(invalid("transfer_has_category"));
            }
            if input.transfer_to_account_id.is_none() {
                return Err(invalid("transfer_target_required"));
            }
        }
    }
    if input.entry_type != EntryType::Transfer
        && (input.transfer_to_account_id.is_some() || input.transfer_to_amount_minor.is_some())
    {
        return Err(invalid("transfer_target_unexpected"));
    }
    if input.mood_tag.is_some() && input.entry_type != EntryType::Expense {
        return Err(invalid("mood_not_expense"));
    }
    if input.is_pre_tax_income && input.entry_type != EntryType::Income {
        return Err(invalid("pre_tax_not_income"));
    }
    if input.is_tax_deductible && input.entry_type != EntryType::Expense {
        return Err(invalid("deductible_not_expense"));
    }
    if input.tax_category.is_some() && !input.is_tax_deductible {
        return Err(invalid("tax_category_without_flag"));
    }
    if let Some(note) = &input.note {
        validate_text(note, 1, 200, "note_too_long")?;
    }
    if let Some(tax) = &input.tax_category {
        validate_text(tax, 1, 40, "tax_category_too_long")?;
    }
    Ok(())
}

#[allow(clippy::too_many_lines)] // posting, balance mutation, audit and receipt are one atomic operation
fn insert_transaction_in_transaction(
    tx: &Transaction<'_>,
    input: &NewTransaction,
    recurring: Option<(&str, &str)>,
) -> Result<String> {
    let hash = payload_hash(input)?;
    if let Some(receipt) = begin_operation(
        tx,
        &input.operation_id,
        "transaction_create",
        &hash,
        input.now_ms,
    )? {
        return replay_id(receipt);
    }

    if let Some(account_id) = &input.reconciliation_account_id {
        let (_, currency, _, archived) = account_type_of(tx, account_id)?;
        if archived {
            return Err(invalid("account_archived"));
        }
        if currency != input.currency {
            return Err(invalid("currency_mismatch"));
        }
    }
    let source = input
        .account_id
        .as_deref()
        .map(|account_id| account_type_of(tx, account_id))
        .transpose()?;
    if let Some((_, currency, _, archived)) = &source {
        if *archived {
            return Err(invalid("account_archived"));
        }
        if currency != &input.currency {
            return Err(invalid("currency_mismatch"));
        }
    }
    if let Some(category_id) = &input.category_id {
        let (currency, archived) = category_row(tx, category_id)?;
        if archived {
            return Err(invalid("category_archived"));
        }
        if currency != input.currency {
            return Err(invalid("currency_mismatch"));
        }
    }

    let source_post_cutoff = input
        .account_id
        .as_deref()
        .map(|account_id| {
            occurrence_is_post_cutoff(tx, account_id, &input.occurred_on, input.occurred_at_ms)
        })
        .transpose()?;

    let (account_delta, destination_delta) = if input.entry_type == EntryType::Transfer {
        let source_id = input
            .account_id
            .as_deref()
            .ok_or_else(|| invalid("account_required"))?;
        let (source_type, _, _, _) = source.as_ref().ok_or_else(|| invalid("account_required"))?;
        let destination_id = input
            .transfer_to_account_id
            .as_deref()
            .ok_or_else(|| invalid("transfer_target_required"))?;
        if destination_id == source_id {
            return Err(invalid("same_transfer_account"));
        }
        let (destination_type, destination_currency, _, destination_archived) =
            account_type_of(tx, destination_id)?;
        if destination_archived {
            return Err(invalid("account_archived"));
        }
        if destination_currency != input.currency {
            return Err(invalid("currency_mismatch"));
        }
        let destination_amount = input.transfer_to_amount_minor.unwrap_or(input.amount_minor);
        if destination_amount != input.amount_minor {
            return Err(invalid("conversion_not_supported"));
        }
        let destination_post_cutoff = occurrence_is_post_cutoff(
            tx,
            destination_id,
            &input.occurred_on,
            input.occurred_at_ms,
        )?;
        if source_post_cutoff != Some(destination_post_cutoff) {
            return Err(invalid("reconciliation_cutoff_mismatch"));
        }
        if destination_post_cutoff {
            let deltas = transfer_deltas(*source_type, destination_type, input.amount_minor);
            (Some(deltas.0), Some(deltas.1))
        } else {
            (None, None)
        }
    } else {
        (
            source.as_ref().and_then(|(kind, _, _, _)| {
                (source_post_cutoff == Some(true))
                    .then(|| ordinary_delta(input.entry_type, *kind, input.amount_minor))
            }),
            None,
        )
    };

    let id = uuid::Uuid::new_v4().to_string();
    let (recurring_rule_id, recurring_period_key) = recurring
        .map_or((None, None), |(rule, period)| {
            (Some(rule.to_owned()), Some(period.to_owned()))
        });
    tx.execute(
        "INSERT INTO economie_transactions (
           id, title, amount_minor, currency, category_id, category_name, mood_tag, note,
           occurred_on, occurred_at_ms, entry_type, is_pre_tax_income, is_tax_deductible,
           tax_category, account_id, account_delta_minor, transfer_to_amount_minor,
           transfer_to_account_delta_minor, transfer_to_account_id, reconciliation_adjustment,
           reconciliation_account_id, recurring_rule_id, recurring_period_key, created_at_ms, updated_at_ms
         ) VALUES (?1,?2,?3,?4,?5,NULL,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23,?24)",
        params![
            id,
            input.title.trim(),
            input.amount_minor,
            input.currency,
            input.category_id,
            input.mood_tag.map(MoodTag::as_str),
            input.note.as_deref().map(str::trim),
            input.occurred_on,
            input.occurred_at_ms,
            input.entry_type.as_str(),
            i64::from(input.is_pre_tax_income),
            i64::from(input.is_tax_deductible),
            input.tax_category.as_deref().map(str::trim),
            input.account_id,
            account_delta,
            (input.entry_type == EntryType::Transfer && input.transfer_to_account_id.is_some()).then_some(input.amount_minor),
            destination_delta,
            input.transfer_to_account_id,
            i64::from(input.reconciliation_account_id.is_some()),
            input.reconciliation_account_id,
            recurring_rule_id,
            recurring_period_key,
            input.now_ms,
            input.now_ms
        ],
    )?;

    if let (Some(account_id), Some(delta)) = (&input.account_id, account_delta) {
        let (_, _, source_balance, _) =
            source.as_ref().ok_or_else(|| invalid("account_required"))?;
        let new_source_balance = source_balance
            .checked_add(delta)
            .ok_or_else(|| invalid("balance_out_of_bounds"))?;
        checked_balance(new_source_balance)?;
        tx.execute(
            "UPDATE economie_accounts SET balance_minor = ?2, updated_at_ms = ?3 WHERE id = ?1",
            params![account_id, new_source_balance, input.now_ms],
        )?;
        insert_balance_effect(
            tx,
            account_id,
            "transaction_post",
            Some(&id),
            None,
            delta,
            *source_balance,
            &input.operation_id,
            input.now_ms,
        )?;
    }

    if let (Some(destination_id), Some(delta)) = (&input.transfer_to_account_id, destination_delta)
    {
        let (_, _, destination_balance, _) = account_type_of(tx, destination_id)?;
        let new_destination_balance = destination_balance
            .checked_add(delta)
            .ok_or_else(|| invalid("balance_out_of_bounds"))?;
        checked_balance(new_destination_balance)?;
        tx.execute(
            "UPDATE economie_accounts SET balance_minor = ?2, updated_at_ms = ?3 WHERE id = ?1",
            params![destination_id, new_destination_balance, input.now_ms],
        )?;
        insert_balance_effect(
            tx,
            destination_id,
            "transaction_post",
            Some(&id),
            None,
            delta,
            destination_balance,
            &input.operation_id,
            input.now_ms,
        )?;
    }

    finish_operation(
        tx,
        &input.operation_id,
        Some("transactions"),
        Some(&id),
        &serde_json::json!({ "id": id }),
    )?;
    Ok(id)
}

fn advance_due_date(
    date: jiff::civil::Date,
    cadence: Cadence,
    anchor_day: i64,
) -> Result<jiff::civil::Date> {
    match cadence {
        Cadence::Weekly => date
            .checked_add(std::time::Duration::from_hours(7 * 24))
            .map_err(|_| invalid("calendar_overflow")),
        Cadence::Biweekly => date
            .checked_add(std::time::Duration::from_hours(14 * 24))
            .map_err(|_| invalid("calendar_overflow")),
        Cadence::SemiMonthly => {
            if date.day() < 15 {
                Ok(jiff::civil::date(date.year(), date.month(), 15))
            } else {
                let (year, month) = if date.month() == 12 {
                    (date.year() + 1, 1)
                } else {
                    (date.year(), date.month() + 1)
                };
                Ok(jiff::civil::date(year, month, 1))
            }
        }
        Cadence::Monthly => {
            let (year, month) = if date.month() == 12 {
                (date.year() + 1, 1)
            } else {
                (date.year(), date.month() + 1)
            };
            let first = jiff::civil::date(year, month, 1);
            let day = i8::try_from(anchor_day)
                .map_err(|_| invalid("bad_anchor_day"))?
                .min(first.days_in_month());
            Ok(jiff::civil::date(year, month, day))
        }
    }
}

fn recurring_reviewable_error(code: &str) -> bool {
    matches!(
        code,
        "account_archived"
            | "category_archived"
            | "currency_mismatch"
            | "balance_out_of_bounds"
            | "reconciliation_order_ambiguous"
    )
}

fn occurrence_operation_id(batch_id: &str, rule_id: &str, period: &str) -> String {
    let mut digest = sha2::Sha256::new();
    digest.update(batch_id.as_bytes());
    digest.update([0]);
    digest.update(rule_id.as_bytes());
    digest.update([0]);
    digest.update(period.as_bytes());
    format!("recur-{}", &hex(&digest.finalize())[..64])
}

fn validate_recurring_references(
    tx: &Transaction<'_>,
    currency: &str,
    account_id: Option<&String>,
    category_id: Option<&String>,
) -> Result<()> {
    if let Some(account_id) = account_id {
        let (_, account_currency, _, archived) = account_type_of(tx, account_id)?;
        if archived {
            return Err(invalid("account_archived"));
        }
        if account_currency != currency {
            return Err(invalid("currency_mismatch"));
        }
    }
    if let Some(category_id) = category_id {
        let (category_currency, archived) = category_row(tx, category_id)?;
        if archived {
            return Err(invalid("category_archived"));
        }
        if category_currency != currency {
            return Err(invalid("currency_mismatch"));
        }
    }
    Ok(())
}

fn rule_last_logged_period(tx: &Transaction<'_>, rule_id: &str) -> Result<Option<String>> {
    Ok(tx.query_row(
        "SELECT last_logged_period_key FROM economie_recurring_rules WHERE id = ?1",
        [rule_id],
        |row| row.get(0),
    )?)
}

fn recurring_rule_row(tx: &Transaction<'_>, id: &str) -> Result<RuleRow> {
    tx.query_row(
        "SELECT id,title,amount_minor,currency,entry_type,category_id,account_id,cadence,
                next_due_on,active,anchor_day_of_month,updated_at_ms
         FROM economie_recurring_rules
         WHERE id = ?1 AND archived_at_ms IS NULL",
        [id],
        |row| {
            Ok(RuleRow {
                id: row.get(0)?,
                title: row.get(1)?,
                amount: row.get(2)?,
                currency: row.get(3)?,
                entry_type: row.get(4)?,
                category_id: row.get(5)?,
                account_id: row.get(6)?,
                cadence: row.get(7)?,
                next_due_on: row.get(8)?,
                active: row.get(9)?,
                anchor_day: row.get(10)?,
                updated_at_ms: row.get(11)?,
            })
        },
    )
    .optional()?
    .ok_or_else(|| invalid("recurring_rule_not_found"))
}

fn read_transaction(row: &rusqlite::Row<'_>) -> rusqlite::Result<TransactionRow> {
    Ok(TransactionRow {
        id: row.get(0)?,
        title: row.get(1)?,
        amount_minor: row.get(2)?,
        currency: row.get(3)?,
        category_id: row.get(4)?,
        mood_tag: row.get(5)?,
        note: row.get(6)?,
        occurred_on: row.get(7)?,
        occurred_at_ms: row.get(8)?,
        entry_type: EntryType::parse(&row.get::<_, String>(9)?)
            .map_err(|_| rusqlite::Error::InvalidQuery)?,
        account_id: row.get(10)?,
        account_delta_minor: row.get(11)?,
        transfer_to_account_id: row.get(12)?,
        transfer_to_account_delta_minor: row.get(13)?,
        reconciliation_adjustment: row.get(14)?,
        reconciliation_account_id: row.get(15)?,
        recurring_rule_id: row.get(16)?,
        recurring_period_key: row.get(17)?,
        is_pre_tax_income: row.get(18)?,
        is_tax_deductible: row.get(19)?,
        tax_category: row.get(20)?,
        created_at_ms: row.get(21)?,
    })
}

fn parse_transaction_cursor(cursor: &str) -> Result<(String, i64, i64, String)> {
    let parts: Vec<&str> = cursor.split('|').collect();
    if parts.len() != 5 || parts[0] != "v1" {
        return Err(invalid("bad_cursor"));
    }
    let occurred_on = parts[1].to_owned();
    parse_date(&occurred_on)?;
    let occurred_key: i64 = parts[2].parse().map_err(|_| invalid("bad_cursor"))?;
    let created_at_ms: i64 = parts[3].parse().map_err(|_| invalid("bad_cursor"))?;
    let id = parts[4].to_owned();
    validate_text(&id, 16, 128, "bad_cursor")?;
    if occurred_key != -1 && occurred_key <= 0 || created_at_ms <= 0 {
        return Err(invalid("bad_cursor"));
    }
    Ok((occurred_on, occurred_key, created_at_ms, id))
}

#[derive(Debug)]
struct RuleRow {
    id: String,
    title: String,
    amount: i64,
    currency: String,
    entry_type: String,
    category_id: Option<String>,
    account_id: Option<String>,
    cadence: String,
    next_due_on: String,
    active: bool,
    anchor_day: i64,
    updated_at_ms: i64,
}

impl Store {
    /// Opens an Économie vault using composable product-scoped migrations.
    ///
    /// # Errors
    /// Any store or migration failure.
    pub fn open_economie(path: &std::path::Path, key: &[u8; 32]) -> Result<Self> {
        let store = Self::open_scoped(
            path,
            key,
            NAMESPACE,
            ECONOMIE_MIGRATIONS,
            Some(WIPE_SEED_SQL),
        )?;
        store.ensure_economie_vault_identity()?;
        Ok(store)
    }

    /// Opens an encrypted in-memory Économie vault, for tests and previews.
    ///
    /// # Errors
    /// Any store or migration failure.
    pub fn open_economie_in_memory(key: &[u8; 32]) -> Result<Self> {
        let store =
            Self::open_scoped_in_memory(key, NAMESPACE, ECONOMIE_MIGRATIONS, Some(WIPE_SEED_SQL))?;
        store.ensure_economie_vault_identity()?;
        Ok(store)
    }

    fn ensure_economie_vault_identity(&self) -> Result<()> {
        let exists: bool = self.conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_vault_identity)",
            [],
            |row| row.get(0),
        )?;
        if !exists {
            self.conn.execute(
                "INSERT INTO economie_vault_identity (singleton, vault_id, created_at_ms)
                 VALUES (1, ?1, ?2)",
                params![
                    uuid::Uuid::new_v4().to_string(),
                    time::OffsetDateTime::now_utc().unix_timestamp().max(1) * 1000
                ],
            )?;
        }
        Ok(())
    }

    /// Creates an account and its member-confirmed opening reconciliation atomically.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_create_account(&self, input: NewAccount) -> Result<String> {
        validate_account_input(&input)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "account_create",
            &hash,
            input.now_ms,
        )? {
            let id = replay_id(receipt)?;
            tx.commit()?;
            return Ok(id);
        }

        let id = uuid::Uuid::new_v4().to_string();
        let reconciled_on = civil_today(input.now_ms, &input.timezone)?;
        tx.execute(
            "INSERT INTO economie_accounts (
               id, name, account_type, currency, balance_minor, credit_limit_minor,
               last_reconciled_at_ms, last_reconciled_on, created_at_ms, updated_at_ms
             ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10)",
            params![
                id,
                input.name.trim(),
                input.account_type.as_str(),
                input.currency,
                input.opening_balance_minor,
                input.credit_limit_minor,
                input.now_ms,
                reconciled_on,
                input.now_ms,
                input.now_ms
            ],
        )?;
        let reconciliation_id = uuid::Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO economie_reconciliations (
               id, account_id, previous_balance_minor, actual_balance_minor, difference_minor,
               reconciled_at_ms, reconciled_on, operation_id, created_at_ms
             ) VALUES (?1,?2,0,?3,?3,?4,?5,?6,?7)",
            params![
                reconciliation_id,
                id,
                input.opening_balance_minor,
                input.now_ms,
                reconciled_on,
                input.operation_id,
                input.now_ms
            ],
        )?;
        insert_balance_effect(
            &tx,
            &id,
            "reconciliation",
            None,
            Some(&reconciliation_id),
            input.opening_balance_minor,
            0,
            &input.operation_id,
            input.now_ms,
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("accounts"),
            Some(&id),
            &serde_json::json!({ "id": id }),
        )?;
        tx.commit()?;
        Ok(id)
    }

    /// Lists non-archived accounts in creation order.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_accounts(&self) -> Result<Vec<Account>> {
        self.economie_list_accounts_visible(ArchiveVisibility::Active)
    }

    /// Lists accounts with explicit active/archived visibility for management screens.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_accounts_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<Account>> {
        let filter = match visibility {
            ArchiveVisibility::Active => "WHERE archived_at_ms IS NULL",
            ArchiveVisibility::Archived => "WHERE archived_at_ms IS NOT NULL",
            ArchiveVisibility::All => "",
        };
        let mut statement = self.conn.prepare(&format!(
            "SELECT id, name, account_type, currency, balance_minor, credit_limit_minor,
                    archived_at_ms, created_at_ms, updated_at_ms
             FROM economie_accounts {filter} ORDER BY created_at_ms, id LIMIT {}",
            REFERENCE_LIST_LIMIT + 1,
        ))?;
        let rows = statement
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, Option<i64>>(6)?,
                    row.get::<_, i64>(7)?,
                    row.get::<_, i64>(8)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let rows = bounded_reference_rows(rows)?;
        rows.into_iter()
            .map(
                |(id, name, kind, currency, balance, limit, archived, created, updated)| {
                    Ok(Account {
                        id,
                        name,
                        account_type: AccountType::parse(&kind)?,
                        currency,
                        balance_minor: balance,
                        credit_limit_minor: limit,
                        archived_at_ms: archived,
                        created_at_ms: created,
                        updated_at_ms: updated,
                    })
                },
            )
            .collect()
    }

    /// Computes the core-owned current account summary from active accounts.
    ///
    /// # Errors
    /// Store failures or arithmetic overflow.
    pub fn economie_account_summary(&self) -> Result<AccountSummary> {
        let accounts = self.economie_list_accounts()?;
        let mut liquid = 0_i64;
        let mut savings = 0_i64;
        let mut owed = 0_i64;
        for account in accounts {
            match account.account_type {
                AccountType::Chequing | AccountType::Cash => {
                    liquid = liquid
                        .checked_add(account.balance_minor)
                        .ok_or_else(|| invalid("balance_out_of_bounds"))?;
                }
                AccountType::Savings => {
                    savings = savings
                        .checked_add(account.balance_minor)
                        .ok_or_else(|| invalid("balance_out_of_bounds"))?;
                }
                AccountType::CreditCard => {
                    owed = owed
                        .checked_add(account.balance_minor.max(0))
                        .ok_or_else(|| invalid("balance_out_of_bounds"))?;
                }
            }
        }
        let positive_liquid = liquid.max(0);
        let payoff_reserve = positive_liquid.min(owed);
        let archived_nonzero_balances = self
            .economie_list_accounts_visible(ArchiveVisibility::Archived)?
            .into_iter()
            .filter(|account| account.balance_minor != 0)
            .map(|account| ArchivedAccountBalance {
                account_id: account.id,
                name: account.name,
                account_type: account.account_type,
                currency: account.currency,
                balance_minor: account.balance_minor,
            })
            .collect();
        Ok(AccountSummary {
            liquid_cash_minor: liquid,
            savings_minor: savings,
            credit_card_owed_minor: owed,
            payoff_reserve_minor: payoff_reserve,
            shortfall_minor: owed - payoff_reserve,
            net_spendable_cash_minor: liquid
                .checked_sub(owed)
                .ok_or_else(|| invalid("balance_out_of_bounds"))?,
            archived_nonzero_balances,
        })
    }

    /// Restores an archived account to active use without changing financial history.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_restore_account(&self, input: RestoreAccount) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "account_restore",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        account_type_of(&tx, &input.account_id)?;
        tx.execute(
            "UPDATE economie_accounts SET archived_at_ms = NULL, updated_at_ms = ?2 WHERE id = ?1",
            params![input.account_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("accounts"),
            Some(&input.account_id),
            &serde_json::json!({ "restored": input.account_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Edits member-controlled account metadata. Type, currency and balance stay immutable.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_edit_account(&self, input: EditAccount) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_text(&input.name, 1, 60, "blank_name")?;
        validate_now(input.now_ms)?;
        if input.credit_limit_minor < 0 || input.credit_limit_minor > MAX_BALANCE_MINOR {
            return Err(invalid("bad_credit_limit"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "account_edit",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let (account_type, _, _, archived) = account_type_of(&tx, &input.account_id)?;
        if archived {
            return Err(invalid("account_archived"));
        }
        if account_type != AccountType::CreditCard && input.credit_limit_minor != 0 {
            return Err(invalid("credit_limit_not_card"));
        }
        tx.execute(
            "UPDATE economie_accounts SET name = ?2, credit_limit_minor = ?3, updated_at_ms = ?4 WHERE id = ?1",
            params![input.account_id, input.name.trim(), input.credit_limit_minor, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("accounts"),
            Some(&input.account_id),
            &serde_json::json!({ "id": input.account_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Archives an account while preserving history. Active recurring dependencies refuse.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_archive_account(&self, input: ArchiveAccount) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "account_archive",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        account_type_of(&tx, &input.account_id)?;
        let dependent: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_recurring_rules
             WHERE account_id = ?1 AND active = 1 AND archived_at_ms IS NULL)",
            [&input.account_id],
            |row| row.get(0),
        )?;
        if dependent {
            return Err(invalid("active_recurring_dependency"));
        }
        tx.execute(
            "UPDATE economie_accounts SET archived_at_ms = COALESCE(archived_at_ms, ?2), updated_at_ms = ?2 WHERE id = ?1",
            params![input.account_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("accounts"),
            Some(&input.account_id),
            &serde_json::json!({"archived": input.account_id}),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Restores an archived user category when doing so would not recreate duplicate active names.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_restore_category(&self, input: RestoreCategory) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "category_restore",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let row: Option<(bool, Option<String>)> = tx
            .query_row(
                "SELECT semantic_key IS NOT NULL, name FROM economie_categories WHERE id = ?1",
                [&input.category_id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()?;
        let Some((is_builtin, name)) = row else {
            return Err(invalid("category_not_found"));
        };
        if is_builtin {
            return Err(invalid("builtin_category_immutable"));
        }
        let duplicate = active_category_name_exists(
            &tx,
            name.as_deref().unwrap_or_default(),
            Some(&input.category_id),
        )?;
        if duplicate {
            return Err(invalid("duplicate_category_name"));
        }
        tx.execute(
            "UPDATE economie_categories SET archived_at_ms = NULL, updated_at_ms = ?2 WHERE id = ?1",
            params![input.category_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("categories"),
            Some(&input.category_id),
            &serde_json::json!({ "restored": input.category_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Edits member-controlled category presentation while refusing duplicate active names.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_edit_category(&self, input: EditCategory) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_text(&input.name, 1, 40, "blank_name")?;
        validate_text(&input.icon_key, 1, 30, "bad_icon_key")?;
        validate_text(&input.color_key, 1, 20, "bad_color_key")?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "category_edit",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let row: Option<(bool, bool)> = tx
            .query_row(
                "SELECT semantic_key IS NOT NULL, archived_at_ms IS NOT NULL
                 FROM economie_categories WHERE id = ?1",
                [&input.category_id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()?;
        let Some((is_builtin, archived)) = row else {
            return Err(invalid("category_not_found"));
        };
        if is_builtin {
            return Err(invalid("builtin_category_immutable"));
        }
        if archived {
            return Err(invalid("category_archived"));
        }
        let duplicate =
            active_category_name_exists(&tx, input.name.trim(), Some(&input.category_id))?;
        if duplicate {
            return Err(invalid("duplicate_category_name"));
        }
        tx.execute(
            "UPDATE economie_categories SET name = ?2, icon_key = ?3, color_key = ?4, updated_at_ms = ?5 WHERE id = ?1",
            params![
                input.category_id,
                input.name.trim(),
                input.icon_key.trim(),
                input.color_key.trim(),
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("categories"),
            Some(&input.category_id),
            &serde_json::json!({ "id": input.category_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Archives a category while preserving history. Active recurring dependencies refuse.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_archive_category(&self, input: ArchiveCategory) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "category_archive",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        category_row(&tx, &input.category_id)?;
        let semantic: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_categories WHERE id = ?1 AND semantic_key IS NOT NULL)",
            [&input.category_id],
            |row| row.get(0),
        )?;
        if semantic {
            return Err(invalid("builtin_category_immutable"));
        }
        let dependent: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_recurring_rules
             WHERE category_id = ?1 AND active = 1 AND archived_at_ms IS NULL)",
            [&input.category_id],
            |row| row.get(0),
        )?;
        if dependent {
            return Err(invalid("active_recurring_dependency"));
        }
        tx.execute(
            "UPDATE economie_categories SET archived_at_ms = COALESCE(archived_at_ms, ?2), updated_at_ms = ?2 WHERE id = ?1",
            params![input.category_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("categories"),
            Some(&input.category_id),
            &serde_json::json!({"archived": input.category_id}),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Creates a member-defined category.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_create_category(&self, input: NewCategory) -> Result<String> {
        validate_operation_id(&input.operation_id)?;
        validate_text(&input.name, 1, 40, "blank_name")?;
        validate_text(&input.icon_key, 1, 30, "bad_icon_key")?;
        validate_text(&input.color_key, 1, 20, "bad_color_key")?;
        validate_currency(&input.currency)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "category_create",
            &hash,
            input.now_ms,
        )? {
            let id = replay_id(receipt)?;
            tx.commit()?;
            return Ok(id);
        }
        let duplicate = active_category_name_exists(&tx, input.name.trim(), None)?;
        if duplicate {
            return Err(invalid("duplicate_category_name"));
        }
        let id = uuid::Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO economie_categories (
               id, name, semantic_key, icon_key, color_key, currency, created_at_ms, updated_at_ms
             ) VALUES (?1,?2,NULL,?3,?4,?5,?6,?7)",
            params![
                id,
                input.name.trim(),
                input.icon_key.trim(),
                input.color_key.trim(),
                input.currency,
                input.now_ms,
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("categories"),
            Some(&id),
            &serde_json::json!({ "id": id }),
        )?;
        tx.commit()?;
        Ok(id)
    }

    /// Lists active categories in creation order.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_categories(&self) -> Result<Vec<Category>> {
        self.economie_list_categories_visible(ArchiveVisibility::Active)
    }

    /// Lists categories with explicit active/archived visibility for management screens.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_categories_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<Category>> {
        let filter = match visibility {
            ArchiveVisibility::Active => "WHERE archived_at_ms IS NULL",
            ArchiveVisibility::Archived => "WHERE archived_at_ms IS NOT NULL",
            ArchiveVisibility::All => "",
        };
        let mut statement = self.conn.prepare(&format!(
            "SELECT id, name, semantic_key, icon_key, color_key, currency, archived_at_ms
             FROM economie_categories {filter} ORDER BY created_at_ms, id LIMIT {}",
            REFERENCE_LIST_LIMIT + 1,
        ))?;
        let rows = statement
            .query_map([], |row| {
                Ok(Category {
                    id: row.get(0)?,
                    name: row.get(1)?,
                    semantic_key: row.get(2)?,
                    icon_key: row.get(3)?,
                    color_key: row.get(4)?,
                    currency: row.get(5)?,
                    archived_at_ms: row.get(6)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        bounded_reference_rows(rows)
    }

    /// Sets or corrects an effective-dated allocation.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_set_budget_allocation(&self, input: SetBudgetAllocation) -> Result<String> {
        validate_operation_id(&input.operation_id)?;
        validate_month(&input.effective_month)?;
        validate_now(input.now_ms)?;
        if input
            .limit_minor
            .is_some_and(|limit| !(0..=MAX_BALANCE_MINOR).contains(&limit))
        {
            return Err(invalid("bad_budget_limit"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "budget_allocation_set",
            &hash,
            input.now_ms,
        )? {
            let id = replay_id(receipt)?;
            tx.commit()?;
            return Ok(id);
        }
        category_row(&tx, &input.category_id)?;
        let existing: Option<String> = tx
            .query_row(
                "SELECT id FROM economie_budget_allocations
                 WHERE category_id = ?1 AND effective_month = ?2",
                params![input.category_id, input.effective_month],
                |row| row.get(0),
            )
            .optional()?;
        let id = existing.unwrap_or_else(|| uuid::Uuid::new_v4().to_string());
        tx.execute(
            "INSERT INTO economie_budget_allocations
               (id, category_id, effective_month, limit_minor, created_at_ms, updated_at_ms)
             VALUES (?1,?2,?3,?4,?5,?6)
             ON CONFLICT (category_id, effective_month) DO UPDATE SET
               limit_minor = excluded.limit_minor,
               updated_at_ms = excluded.updated_at_ms",
            params![
                id,
                input.category_id,
                input.effective_month,
                input.limit_minor,
                input.now_ms,
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("budget_allocations"),
            Some(&id),
            &serde_json::json!({ "id": id }),
        )?;
        tx.commit()?;
        Ok(id)
    }

    /// Moves exact budget room between two explicitly limited same-currency categories.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_transfer_budget_limit(
        &self,
        input: TransferBudgetLimit,
    ) -> Result<BudgetTransferReport> {
        validate_operation_id(&input.operation_id)?;
        validate_month(&input.effective_month)?;
        validate_now(input.now_ms)?;
        if input.amount_minor <= 0 || input.amount_minor > MAX_BALANCE_MINOR {
            return Err(invalid("bad_amount"));
        }
        if input.source_category_id == input.target_category_id {
            return Err(invalid("same_budget_category"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "budget_limit_transfer",
            &hash,
            input.now_ms,
        )? {
            let report = replay_report(receipt)?;
            tx.commit()?;
            return Ok(report);
        }
        let (source_currency, source_archived) = category_row(&tx, &input.source_category_id)?;
        let (target_currency, target_archived) = category_row(&tx, &input.target_category_id)?;
        if source_archived || target_archived {
            return Err(invalid("category_archived"));
        }
        if source_currency != target_currency {
            return Err(invalid("currency_mismatch"));
        }
        let effective_limit = |category_id: &str| -> Result<Option<i64>> {
            tx.query_row(
                "SELECT limit_minor FROM economie_budget_allocations
                 WHERE category_id = ?1 AND effective_month <= ?2
                 ORDER BY effective_month DESC LIMIT 1",
                params![category_id, input.effective_month],
                |row| row.get(0),
            )
            .optional()
            .map(Option::flatten)
            .map_err(CoreError::from)
        };
        let source_limit = effective_limit(&input.source_category_id)?
            .ok_or_else(|| invalid("budget_limit_required"))?;
        let target_limit = effective_limit(&input.target_category_id)?
            .ok_or_else(|| invalid("budget_limit_required"))?;
        if input.amount_minor > source_limit {
            return Err(invalid("budget_limit_exceeded"));
        }
        let report = BudgetTransferReport {
            source_limit_minor: source_limit - input.amount_minor,
            target_limit_minor: target_limit
                .checked_add(input.amount_minor)
                .ok_or_else(|| invalid("budget_limit_out_of_bounds"))?,
        };
        if report.target_limit_minor > MAX_BALANCE_MINOR {
            return Err(invalid("budget_limit_out_of_bounds"));
        }
        for (category, limit) in [
            (&input.source_category_id, report.source_limit_minor),
            (&input.target_category_id, report.target_limit_minor),
        ] {
            tx.execute(
                "INSERT INTO economie_budget_allocations
                   (id, category_id, effective_month, limit_minor, created_at_ms, updated_at_ms)
                 VALUES (?1,?2,?3,?4,?5,?6)
                 ON CONFLICT (category_id, effective_month) DO UPDATE SET
                   limit_minor = excluded.limit_minor,
                   updated_at_ms = excluded.updated_at_ms",
                params![
                    uuid::Uuid::new_v4().to_string(),
                    category,
                    input.effective_month,
                    limit,
                    input.now_ms,
                    input.now_ms
                ],
            )?;
        }
        finish_operation(&tx, &input.operation_id, None, None, &report)?;
        tx.commit()?;
        Ok(report)
    }

    /// Computes exact signed net budget use for one explicit civil month.
    /// Expenses add and refunds subtract; income and transfers never affect budget use.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn economie_budget_month(
        &self,
        month: &str,
        currency: &str,
    ) -> Result<Vec<BudgetMonthRow>> {
        validate_month(month)?;
        validate_currency(currency)?;
        let mut statement = self.conn.prepare(
            "SELECT c.id, c.name,
                    (SELECT a.id FROM economie_budget_allocations a
                      WHERE a.category_id = c.id AND a.effective_month <= ?1
                      ORDER BY a.effective_month DESC, a.created_at_ms DESC LIMIT 1),
                    (SELECT a.limit_minor FROM economie_budget_allocations a
                      WHERE a.category_id = c.id AND a.effective_month <= ?1
                      ORDER BY a.effective_month DESC, a.created_at_ms DESC LIMIT 1),
                    COALESCE(SUM(CASE t.entry_type
                      WHEN 'expense' THEN t.amount_minor
                      WHEN 'refund' THEN -t.amount_minor
                      ELSE 0 END), 0)
             FROM economie_categories c
             LEFT JOIN economie_transactions t
               ON t.category_id = c.id AND substr(t.occurred_on, 1, 7) = ?1
             WHERE c.currency = ?2
               AND (
                 c.archived_at_ms IS NULL
                 OR EXISTS(SELECT 1 FROM economie_budget_allocations a
                    WHERE a.category_id = c.id AND a.effective_month <= ?1)
                 OR EXISTS(SELECT 1 FROM economie_transactions history
                    WHERE history.category_id = c.id AND substr(history.occurred_on, 1, 7) = ?1)
               )
             GROUP BY c.id, c.name, c.created_at_ms
             ORDER BY c.created_at_ms, c.id",
        )?;
        let rows = statement
            .query_map(params![month, currency], |row| {
                Ok(BudgetMonthRow {
                    category_id: row.get(0)?,
                    category_name: row.get(1)?,
                    allocation_present: row.get::<_, Option<String>>(2)?.is_some(),
                    allocation_minor: row.get(3)?,
                    net_use_minor: row.get(4)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// Posts a transaction and all exact balance effects atomically.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_create_transaction(&self, input: NewTransaction) -> Result<String> {
        validate_transaction_input(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        let id = insert_transaction_in_transaction(&tx, &input, None)?;
        tx.commit()?;
        Ok(id)
    }

    /// Edits member-controlled transaction fields with exact cutoff-aware correction audit rows.
    ///
    /// Account linkage, entry type, transfer destination and currency stay immutable. A post-cutoff
    /// row without exact legacy delta evidence never gains a guessed effect merely because it was edited.
    ///
    /// # Errors
    /// Validation, idempotency, reconciliation-order or store failures.
    #[allow(clippy::needless_pass_by_value, clippy::too_many_lines)] // one atomic correction operation
    pub fn economie_edit_transaction(&self, input: EditTransaction) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        validate_text(&input.title, 1, 80, "blank_title")?;
        parse_date(&input.occurred_on)?;
        let today = civil_today(input.now_ms, &input.timezone)?;
        if input.occurred_on > today {
            return Err(invalid("future_date"));
        }
        if let Some(at) = input.occurred_at_ms {
            validate_now(at)?;
            if at > input.now_ms {
                return Err(invalid("future_time"));
            }
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "transaction_edit",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let transaction = tx
            .query_row(
                "SELECT id,title,amount_minor,currency,category_id,mood_tag,note,occurred_on,
                        occurred_at_ms,entry_type,account_id,account_delta_minor,
                        transfer_to_account_id,transfer_to_account_delta_minor,
                        reconciliation_adjustment,reconciliation_account_id,
                        recurring_rule_id,recurring_period_key,is_pre_tax_income,is_tax_deductible,
                        tax_category,created_at_ms
                 FROM economie_transactions WHERE id = ?1",
                [&input.transaction_id],
                read_transaction,
            )
            .optional()?
            .ok_or_else(|| invalid("transaction_not_found"))?;
        let entry_type = transaction.entry_type;
        let ceiling = if entry_type == EntryType::Transfer {
            MAX_TRANSFER_MINOR
        } else {
            MAX_ORDINARY_MINOR
        };
        if input.amount_minor <= 0 || input.amount_minor > ceiling {
            return Err(invalid("bad_amount"));
        }
        if matches!(entry_type, EntryType::Expense | EntryType::Refund) {
            let category_id = input
                .category_id
                .as_deref()
                .ok_or_else(|| invalid("category_required"))?;
            let (currency, archived) = category_row(&tx, category_id)?;
            if archived && transaction.category_id.as_deref() != Some(category_id) {
                return Err(invalid("category_archived"));
            }
            if currency != transaction.currency {
                return Err(invalid("currency_mismatch"));
            }
        }
        if entry_type == EntryType::Income && input.category_id.is_some() {
            return Err(invalid("income_has_category"));
        }
        if entry_type == EntryType::Transfer && input.category_id.is_some() {
            return Err(invalid("transfer_has_category"));
        }
        if input.mood_tag.is_some() && entry_type != EntryType::Expense {
            return Err(invalid("mood_not_expense"));
        }
        if input.is_pre_tax_income && entry_type != EntryType::Income {
            return Err(invalid("pre_tax_not_income"));
        }
        if input.is_tax_deductible && entry_type != EntryType::Expense {
            return Err(invalid("deductible_not_expense"));
        }
        if input.tax_category.is_some() && !input.is_tax_deductible {
            return Err(invalid("tax_category_without_flag"));
        }
        if let Some(note) = &input.note {
            validate_text(note, 1, 200, "note_too_long")?;
        }
        if let Some(tax_category) = &input.tax_category {
            validate_text(tax_category, 1, 40, "tax_category_too_long")?;
        }

        let linked = [
            (
                transaction.account_id.as_deref(),
                transaction.account_delta_minor,
                false,
            ),
            (
                transaction.transfer_to_account_id.as_deref(),
                transaction.transfer_to_account_delta_minor,
                true,
            ),
        ];
        let mut corrections = Vec::new();
        let mut new_deltas = [None, None];
        let mut old_states = Vec::new();
        let mut new_states = Vec::new();
        for (index, (account_id, old_delta, is_destination)) in linked.into_iter().enumerate() {
            let Some(account_id) = account_id else {
                if old_delta.is_some() {
                    return Err(invalid("account_not_found"));
                }
                continue;
            };
            let old_post = occurrence_is_post_cutoff(
                &tx,
                account_id,
                &transaction.occurred_on,
                transaction.occurred_at_ms,
            )?;
            let new_post = occurrence_is_post_cutoff(
                &tx,
                account_id,
                &input.occurred_on,
                input.occurred_at_ms,
            )?;
            old_states.push(old_post);
            new_states.push(new_post);
            let (kind, _, previous, _) = account_type_of(&tx, account_id)?;
            let mut new_delta = None;
            if new_post && (!old_post || old_delta.is_some()) {
                new_delta = Some(if entry_type == EntryType::Transfer {
                    let destination_id = transaction
                        .transfer_to_account_id
                        .as_deref()
                        .ok_or_else(|| invalid("transfer_target_required"))?;
                    let source_id = transaction
                        .account_id
                        .as_deref()
                        .ok_or_else(|| invalid("account_required"))?;
                    let other_id = if is_destination {
                        source_id
                    } else {
                        destination_id
                    };
                    let (other_kind, _, _, _) = account_type_of(&tx, other_id)?;
                    let (source_kind, destination_kind) = if is_destination {
                        (other_kind, kind)
                    } else {
                        (kind, other_kind)
                    };
                    let deltas = transfer_deltas(source_kind, destination_kind, input.amount_minor);
                    if is_destination { deltas.1 } else { deltas.0 }
                } else {
                    ordinary_delta(entry_type, kind, input.amount_minor)
                });
            }
            new_deltas[index] = new_delta;
            let old_applied = if old_post { old_delta.unwrap_or(0) } else { 0 };
            let new_applied = if new_post { new_delta.unwrap_or(0) } else { 0 };
            let correction = new_applied
                .checked_sub(old_applied)
                .ok_or_else(|| invalid("balance_out_of_bounds"))?;
            corrections.push((account_id.to_owned(), previous, correction));
        }
        if old_states.len() == 2
            && (old_states[0] != old_states[1] || new_states[0] != new_states[1])
        {
            return Err(invalid("reconciliation_cutoff_mismatch"));
        }
        if linked_transfer_transition_mismatch(&transaction, &old_states, &new_states) {
            return Err(invalid("reconciliation_cutoff_mismatch"));
        }

        for (account_id, previous, correction) in corrections {
            if correction == 0 {
                continue;
            }
            let resulting = previous
                .checked_add(correction)
                .ok_or_else(|| invalid("balance_out_of_bounds"))?;
            checked_balance(resulting)?;
            tx.execute(
                "UPDATE economie_accounts SET balance_minor = ?2, updated_at_ms = ?3 WHERE id = ?1",
                params![&account_id, resulting, input.now_ms],
            )?;
            insert_balance_effect(
                &tx,
                &account_id,
                "transaction_edit_correction",
                Some(&transaction.id),
                None,
                correction,
                previous,
                &input.operation_id,
                input.now_ms,
            )?;
        }
        tx.execute(
            "UPDATE economie_transactions
             SET title=?2,amount_minor=?3,category_id=?4,mood_tag=?5,note=?6,occurred_on=?7,
                 occurred_at_ms=?8,account_delta_minor=?9,transfer_to_account_delta_minor=?10,
                 is_pre_tax_income=?11,is_tax_deductible=?12,tax_category=?13,updated_at_ms=?14
             WHERE id=?1",
            params![
                transaction.id,
                input.title.trim(),
                input.amount_minor,
                input.category_id,
                input.mood_tag.map(MoodTag::as_str),
                input.note.as_deref().map(str::trim),
                input.occurred_on,
                input.occurred_at_ms,
                new_deltas[0],
                new_deltas[1],
                i64::from(input.is_pre_tax_income),
                i64::from(input.is_tax_deductible),
                input.tax_category.as_deref().map(str::trim),
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("transactions"),
            Some(&transaction.id),
            &serde_json::json!({ "edited": transaction.id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Lists recent transactions, newest civil date first.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_transactions(&self, limit: u32) -> Result<Vec<TransactionRow>> {
        let limit = limit.clamp(1, 500);
        let mut statement = self.conn.prepare(
            "SELECT id,title,amount_minor,currency,category_id,mood_tag,note,occurred_on,
                    occurred_at_ms,entry_type,account_id,account_delta_minor,
                    transfer_to_account_id,transfer_to_account_delta_minor,
                    reconciliation_adjustment,reconciliation_account_id,
                    recurring_rule_id,recurring_period_key,is_pre_tax_income,is_tax_deductible,
                    tax_category,created_at_ms
             FROM economie_transactions
             ORDER BY occurred_on DESC, occurred_at_ms DESC, created_at_ms DESC, id
             LIMIT ?1",
        )?;
        let rows = statement
            .query_map([limit], read_transaction)?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    fn transaction_page_filters(
        input: TransactionPageInput,
    ) -> Result<(String, Vec<Box<dyn ToSql>>)> {
        let mut filters = Vec::new();
        let mut values: Vec<Box<dyn ToSql>> = Vec::new();
        if let Some(start) = input.start_on {
            filters.push("occurred_on >= ?");
            values.push(Box::new(start));
        }
        if let Some(end) = input.end_on {
            filters.push("occurred_on <= ?");
            values.push(Box::new(end));
        }
        if let Some(account) = input.account_id {
            validate_text(&account, 16, 128, "bad_account_id")?;
            filters.push("(account_id = ? OR transfer_to_account_id = ?)");
            values.push(Box::new(account.clone()));
            values.push(Box::new(account));
        }
        if let Some(category) = input.category_id {
            validate_text(&category, 16, 128, "bad_category_id")?;
            filters.push("category_id = ?");
            values.push(Box::new(category));
        }
        if let Some(entry_type) = input.entry_type {
            filters.push("entry_type = ?");
            values.push(Box::new(entry_type.as_str()));
        }
        if let Some(mood_tag) = input.mood_tag {
            validate_text(&mood_tag, 1, 40, "bad_mood_tag")?;
            filters.push("mood_tag = ?");
            values.push(Box::new(mood_tag));
        }
        if let Some(tax_review) = input.tax_review {
            filters.push(match tax_review {
                TaxReviewFilter::Flagged => "is_tax_deductible = 1",
                TaxReviewFilter::Unflagged => "is_tax_deductible = 0",
            });
        }
        if let Some(search_text) = input.search_text {
            let search_text = search_text.trim().to_owned();
            validate_text(&search_text, 1, 200, "bad_search_text")?;
            filters.push(
                "(instr(lower(title), lower(?)) > 0 OR instr(lower(COALESCE(note, '')), lower(?)) > 0)",
            );
            values.push(Box::new(search_text.clone()));
            values.push(Box::new(search_text));
        }
        if let Some(cursor) = input.cursor {
            let (occurred_on, occurred_key, created_at_ms, id) = parse_transaction_cursor(&cursor)?;
            filters.push(
                "(occurred_on, COALESCE(occurred_at_ms, -1), created_at_ms, id) < (?, ?, ?, ?)",
            );
            values.push(Box::new(occurred_on));
            values.push(Box::new(occurred_key));
            values.push(Box::new(created_at_ms));
            values.push(Box::new(id));
        }
        let where_sql = if filters.is_empty() {
            String::new()
        } else {
            format!("WHERE {}", filters.join(" AND "))
        };
        Ok((where_sql, values))
    }

    /// Reads one stable cursor/keyset page of transaction history.
    ///
    /// # Errors
    /// Validation or store failures; a malformed cursor refuses as `bad_cursor`.
    pub fn economie_transaction_page(
        &self,
        input: TransactionPageInput,
    ) -> Result<TransactionPage> {
        let page_size = input.page_size.clamp(1, 200);
        if let Some(start) = &input.start_on {
            parse_date(start)?;
        }
        if let Some(end) = &input.end_on {
            parse_date(end)?;
        }
        if let (Some(start), Some(end)) = (&input.start_on, &input.end_on)
            && start > end
        {
            return Err(invalid("date_range_inverted"));
        }

        let (where_sql, mut values) = Self::transaction_page_filters(input)?;
        values.push(Box::new(i64::from(page_size) + 1));
        let sql = format!(
            "SELECT id,title,amount_minor,currency,category_id,mood_tag,note,occurred_on,
                    occurred_at_ms,entry_type,account_id,account_delta_minor,
                    transfer_to_account_id,transfer_to_account_delta_minor,
                    reconciliation_adjustment,reconciliation_account_id,
                    recurring_rule_id,recurring_period_key,is_pre_tax_income,is_tax_deductible,
                    tax_category,created_at_ms
             FROM economie_transactions
             {where_sql}
             ORDER BY occurred_on DESC, COALESCE(occurred_at_ms, -1) DESC, created_at_ms DESC, id DESC
             LIMIT ?"
        );
        let mut statement = self.conn.prepare(&sql)?;
        let mut rows = statement
            .query_map(params_from_iter(values), read_transaction)?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let has_more = rows.len() > usize::try_from(page_size).unwrap_or(200);
        if has_more {
            rows.pop();
        }
        let next_cursor = if has_more {
            rows.last().map(|row| {
                format!(
                    "v1|{}|{}|{}|{}",
                    row.occurred_on,
                    row.occurred_at_ms.unwrap_or(-1),
                    row.created_at_ms,
                    row.id
                )
            })
        } else {
            None
        };
        Ok(TransactionPage { rows, next_cursor })
    }

    /// Deletes a transaction through exact reversal audit rows and a minimal tombstone.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value, clippy::too_many_lines)] // reversal, tombstone and receipt are one atomic operation
    pub fn economie_delete_transaction(&self, input: DeleteTransaction) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "transaction_delete",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let transaction = tx
            .query_row(
                "SELECT id,title,amount_minor,currency,category_id,mood_tag,note,occurred_on,
                        occurred_at_ms,entry_type,account_id,account_delta_minor,
                        transfer_to_account_id,transfer_to_account_delta_minor,
                        reconciliation_adjustment,reconciliation_account_id,
                        recurring_rule_id,recurring_period_key,is_pre_tax_income,is_tax_deductible,
                        tax_category,created_at_ms
                 FROM economie_transactions WHERE id = ?1",
                [&input.transaction_id],
                read_transaction,
            )
            .optional()?
            .ok_or_else(|| invalid("transaction_not_found"))?;
        let mut linked_states = Vec::new();
        let mut reversals = Vec::new();
        for (account_id, original_delta) in [
            (
                transaction.account_id.as_deref(),
                transaction.account_delta_minor,
            ),
            (
                transaction.transfer_to_account_id.as_deref(),
                transaction.transfer_to_account_delta_minor,
            ),
        ] {
            if let Some(account_id) = account_id {
                let post_cutoff = occurrence_is_post_cutoff(
                    &tx,
                    account_id,
                    &transaction.occurred_on,
                    transaction.occurred_at_ms,
                )?;
                linked_states.push(post_cutoff);
                if post_cutoff && let Some(original_delta) = original_delta {
                    reversals.push((account_id.to_owned(), original_delta));
                }
            } else if original_delta.is_some() {
                return Err(invalid("account_not_found"));
            }
        }
        if linked_states.len() == 2 && linked_states[0] != linked_states[1] {
            return Err(invalid("reconciliation_cutoff_mismatch"));
        }
        for (account_id, original_delta) in reversals {
            let (_, _, previous, _) = account_type_of(&tx, &account_id)?;
            let reversal = -original_delta;
            let resulting = previous
                .checked_add(reversal)
                .ok_or_else(|| invalid("balance_out_of_bounds"))?;
            checked_balance(resulting)?;
            tx.execute(
                "UPDATE economie_accounts SET balance_minor = ?2, updated_at_ms = ?3 WHERE id = ?1",
                params![&account_id, resulting, input.now_ms],
            )?;
            insert_balance_effect(
                &tx,
                &account_id,
                "transaction_delete_reversal",
                Some(&transaction.id),
                None,
                reversal,
                previous,
                &input.operation_id,
                input.now_ms,
            )?;
        }
        tx.execute(
            "UPDATE economie_recurring_occurrences
             SET transaction_deleted_at_ms = ?2 WHERE transaction_id = ?1",
            params![transaction.id, input.now_ms],
        )?;
        tx.execute(
            "INSERT INTO economie_tombstones
               (subject_table, subject_id, deleted_at_ms, deletion_operation_id, created_at_ms)
             VALUES ('transactions', ?1, ?2, ?3, ?2)",
            params![transaction.id, input.now_ms, input.operation_id],
        )?;
        tx.execute(
            "DELETE FROM economie_transactions WHERE id = ?1",
            [&transaction.id],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("transactions"),
            Some(&transaction.id),
            &serde_json::json!({ "deleted": transaction.id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Reconciles an account to the member-confirmed actual balance.
    /// Returns the signed difference applied to the ledger.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_reconcile_account(&self, input: ReconcileAccount) -> Result<i64> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        validate_now(input.reconciled_at_ms)?;
        if input.reconciled_at_ms > input.now_ms {
            return Err(invalid("future_reconciliation"));
        }
        let reconciled_on = parse_date(&input.reconciled_on)?;
        checked_balance(input.actual_balance_minor)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "account_reconcile",
            &hash,
            input.now_ms,
        )? {
            let difference: i64 = replay_report(receipt)?;
            tx.commit()?;
            return Ok(difference);
        }
        let (_, _, previous, archived) = account_type_of(&tx, &input.account_id)?;
        if archived {
            return Err(invalid("account_archived"));
        }
        let (cutoff_ms, cutoff_on): (i64, Option<String>) = tx.query_row(
            "SELECT last_reconciled_at_ms, last_reconciled_on FROM economie_accounts WHERE id = ?1",
            [&input.account_id],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        if input.reconciled_at_ms <= cutoff_ms {
            return Err(invalid("reconciliation_cutoff_regresses"));
        }
        if let Some(cutoff_on) = cutoff_on
            && reconciled_on < parse_date(&cutoff_on)?
        {
            return Err(invalid("reconciliation_date_regresses"));
        }
        let difference = input
            .actual_balance_minor
            .checked_sub(previous)
            .ok_or_else(|| invalid("balance_out_of_bounds"))?;
        let reconciliation_id = uuid::Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO economie_reconciliations (
               id, account_id, previous_balance_minor, actual_balance_minor, difference_minor,
               reconciled_at_ms, reconciled_on, operation_id, created_at_ms
             ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9)",
            params![
                reconciliation_id,
                input.account_id,
                previous,
                input.actual_balance_minor,
                difference,
                input.reconciled_at_ms,
                input.reconciled_on,
                input.operation_id,
                input.now_ms
            ],
        )?;
        tx.execute(
            "UPDATE economie_accounts
             SET balance_minor = ?2, last_reconciled_at_ms = ?3, last_reconciled_on = ?4,
                 updated_at_ms = ?5
             WHERE id = ?1",
            params![
                input.account_id,
                input.actual_balance_minor,
                input.reconciled_at_ms,
                input.reconciled_on,
                input.now_ms
            ],
        )?;
        insert_balance_effect(
            &tx,
            &input.account_id,
            "reconciliation",
            None,
            Some(&reconciliation_id),
            difference,
            previous,
            &input.operation_id,
            input.now_ms,
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("reconciliations"),
            Some(&reconciliation_id),
            &difference,
        )?;
        tx.commit()?;
        Ok(difference)
    }

    /// Lists recent reconciliation truth rows for one account, newest first.
    ///
    /// # Errors
    /// Validation, dependency or store failures.
    pub fn economie_list_reconciliations(
        &self,
        account_id: &str,
        limit: u32,
    ) -> Result<Vec<ReconciliationRow>> {
        validate_text(account_id, 16, 128, "bad_account_id")?;
        let exists: bool = self.conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_accounts WHERE id = ?1)",
            [account_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err(invalid("account_not_found"));
        }
        let limit = limit.clamp(1, 500);
        let mut statement = self.conn.prepare(
            "SELECT id,account_id,previous_balance_minor,actual_balance_minor,difference_minor,
                    reconciled_at_ms,reconciled_on,created_at_ms
             FROM economie_reconciliations
             WHERE account_id = ?1
             ORDER BY reconciled_at_ms DESC, created_at_ms DESC, id
             LIMIT ?2",
        )?;
        let rows = statement
            .query_map(params![account_id, limit], |row| {
                Ok(ReconciliationRow {
                    id: row.get(0)?,
                    account_id: row.get(1)?,
                    previous_balance_minor: row.get(2)?,
                    actual_balance_minor: row.get(3)?,
                    difference_minor: row.get(4)?,
                    reconciled_at_ms: row.get(5)?,
                    reconciled_on: row.get(6)?,
                    created_at_ms: row.get(7)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(rows)
    }

    /// Creates a recurring rule.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_create_recurring_rule(&self, input: NewRecurringRule) -> Result<String> {
        validate_operation_id(&input.operation_id)?;
        validate_text(&input.title, 1, 80, "blank_title")?;
        validate_currency(&input.currency)?;
        validate_now(input.now_ms)?;
        parse_date(&input.next_due_on)?;
        if input.amount_minor <= 0 || input.amount_minor > MAX_ORDINARY_MINOR {
            return Err(invalid("bad_amount"));
        }
        if input.entry_type == EntryType::Transfer {
            return Err(invalid("recurring_transfer_unsupported"));
        }
        if matches!(input.entry_type, EntryType::Expense | EntryType::Refund)
            && input.category_id.is_none()
        {
            return Err(invalid("category_required"));
        }
        if input.entry_type == EntryType::Income && input.category_id.is_some() {
            return Err(invalid("income_has_category"));
        }
        if input.cadence == Cadence::Monthly && !(1..=31).contains(&input.anchor_day_of_month) {
            return Err(invalid("bad_anchor_day"));
        }
        if input.cadence != Cadence::Monthly && input.anchor_day_of_month != 0 {
            return Err(invalid("bad_anchor_day"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "recurring_rule_create",
            &hash,
            input.now_ms,
        )? {
            let id = replay_id(receipt)?;
            tx.commit()?;
            return Ok(id);
        }
        if let Some(account_id) = &input.account_id {
            let (_, currency, _, archived) = account_type_of(&tx, account_id)?;
            if archived {
                return Err(invalid("account_archived"));
            }
            if currency != input.currency {
                return Err(invalid("currency_mismatch"));
            }
        }
        if let Some(category_id) = &input.category_id {
            let (currency, archived) = category_row(&tx, category_id)?;
            if archived {
                return Err(invalid("category_archived"));
            }
            if currency != input.currency {
                return Err(invalid("currency_mismatch"));
            }
        }
        let id = uuid::Uuid::new_v4().to_string();
        tx.execute(
            "INSERT INTO economie_recurring_rules (
               id,title,amount_minor,currency,entry_type,category_id,account_id,cadence,
               next_due_on,active,automation_enabled,anchor_day_of_month,created_at_ms,updated_at_ms
             ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14)",
            params![
                id,
                input.title.trim(),
                input.amount_minor,
                input.currency,
                input.entry_type.as_str(),
                input.category_id,
                input.account_id,
                input.cadence.as_str(),
                input.next_due_on,
                i64::from(input.active),
                i64::from(input.automation_enabled),
                input.anchor_day_of_month,
                input.now_ms,
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&id),
            &serde_json::json!({ "id": id }),
        )?;
        tx.commit()?;
        Ok(id)
    }

    /// Edits future recurring-rule terms with an optimistic stale-term check.
    /// Already logged transactions and closed occurrence outcomes are never rewritten.
    ///
    /// # Errors
    /// Validation, idempotency, dependency or store failures.
    #[allow(clippy::needless_pass_by_value, clippy::too_many_lines)] // one atomic recurring-term mutation
    pub fn economie_edit_recurring_rule(&self, input: EditRecurringRule) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_text(&input.title, 1, 80, "blank_title")?;
        validate_currency(&input.currency)?;
        validate_now(input.now_ms)?;
        let next_due = parse_date(&input.next_due_on)?;
        if input.amount_minor <= 0 || input.amount_minor > MAX_ORDINARY_MINOR {
            return Err(invalid("bad_amount"));
        }
        if input.entry_type == EntryType::Transfer {
            return Err(invalid("recurring_transfer_unsupported"));
        }
        if matches!(input.entry_type, EntryType::Expense | EntryType::Refund)
            && input.category_id.is_none()
        {
            return Err(invalid("category_required"));
        }
        if input.entry_type == EntryType::Income && input.category_id.is_some() {
            return Err(invalid("income_has_category"));
        }
        if input.cadence == Cadence::Monthly && !(1..=31).contains(&input.anchor_day_of_month) {
            return Err(invalid("bad_anchor_day"));
        }
        if input.cadence != Cadence::Monthly && input.anchor_day_of_month != 0 {
            return Err(invalid("bad_anchor_day"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_rule_edit",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let rule = recurring_rule_row(&tx, &input.rule_id)?;
        if rule.updated_at_ms != input.expected_updated_at_ms {
            return Err(invalid("recurring_rule_changed"));
        }
        validate_recurring_references(
            &tx,
            &input.currency,
            input.account_id.as_ref(),
            input.category_id.as_ref(),
        )?;
        if let Some(last_logged) = rule_last_logged_period(&tx, &input.rule_id)?
            && next_due <= parse_date(&last_logged)?
        {
            return Err(invalid("recurring_schedule_overlap"));
        }
        let latest_outcome: Option<String> = tx.query_row(
            "SELECT MAX(period_key) FROM economie_recurring_occurrences WHERE recurring_rule_id = ?1",
            [&input.rule_id],
            |row| row.get(0),
        )?;
        if let Some(latest) = latest_outcome
            && next_due <= parse_date(&latest)?
        {
            return Err(invalid("recurring_schedule_overlap"));
        }
        tx.execute(
            "UPDATE economie_recurring_rules
             SET title = ?2, amount_minor = ?3, currency = ?4, entry_type = ?5,
                 category_id = ?6, account_id = ?7, cadence = ?8, next_due_on = ?9,
                 anchor_day_of_month = ?10, updated_at_ms = ?11
             WHERE id = ?1",
            params![
                input.rule_id,
                input.title.trim(),
                input.amount_minor,
                input.currency,
                input.entry_type.as_str(),
                input.category_id,
                input.account_id,
                input.cadence.as_str(),
                input.next_due_on,
                input.anchor_day_of_month,
                input.now_ms
            ],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&input.rule_id),
            &serde_json::json!({ "id": input.rule_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Manually logs one exact due or review-required recurring occurrence.
    /// Deliberately skipped or already logged periods stay closed.
    ///
    /// # Errors
    /// Validation, idempotency, dependency, calendar or store failures.
    #[allow(clippy::needless_pass_by_value, clippy::too_many_lines)] // occurrence logging is one atomic state transition
    pub fn economie_log_recurring_occurrence(
        &self,
        input: LogRecurringOccurrence,
    ) -> Result<String> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let period_date = parse_date(&input.period_key)?;
        let today = parse_date(&civil_today(input.now_ms, &input.timezone)?)?;
        if period_date > today {
            return Err(invalid("future_date"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "recurring_occurrence_log",
            &hash,
            input.now_ms,
        )? {
            let id = replay_id(receipt)?;
            tx.commit()?;
            return Ok(id);
        }
        let rule = recurring_rule_row(&tx, &input.rule_id)?;
        if rule.updated_at_ms != input.expected_updated_at_ms {
            return Err(invalid("recurring_rule_changed"));
        }
        if !rule.active {
            return Err(invalid("recurring_rule_inactive"));
        }
        let existing: Option<(String, Option<String>, Option<i64>)> = tx
            .query_row(
                "SELECT outcome, transaction_id, transaction_deleted_at_ms
                 FROM economie_recurring_occurrences
                 WHERE recurring_rule_id = ?1 AND period_key = ?2",
                params![input.rule_id, input.period_key],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .optional()?;
        if let Some((outcome, _, _)) = &existing {
            if outcome != "review_required" {
                return Err(invalid("recurring_occurrence_closed"));
            }
        } else if input.period_key != rule.next_due_on {
            return Err(invalid("recurring_occurrence_not_due"));
        }

        if let Some(account_id) = &rule.account_id {
            let (_, currency, _, archived) = account_type_of(&tx, account_id)?;
            if archived {
                return Err(invalid("account_archived"));
            }
            if currency != rule.currency {
                return Err(invalid("currency_mismatch"));
            }
        }
        if let Some(category_id) = &rule.category_id {
            let (currency, archived) = category_row(&tx, category_id)?;
            if archived {
                return Err(invalid("category_archived"));
            }
            if currency != rule.currency {
                return Err(invalid("currency_mismatch"));
            }
        }
        let entry_type = EntryType::parse(&rule.entry_type)?;
        let transaction_input = NewTransaction {
            operation_id: occurrence_operation_id(&input.operation_id, &rule.id, &input.period_key),
            title: rule.title.clone(),
            amount_minor: rule.amount,
            currency: rule.currency.clone(),
            entry_type,
            account_id: rule.account_id.clone(),
            category_id: rule.category_id.clone(),
            mood_tag: None,
            note: None,
            occurred_on: input.period_key.clone(),
            occurred_at_ms: None,
            transfer_to_account_id: None,
            transfer_to_amount_minor: None,
            reconciliation_account_id: None,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: input.now_ms,
            timezone: input.timezone.clone(),
        };
        let transaction_id = insert_transaction_in_transaction(
            &tx,
            &transaction_input,
            Some((&rule.id, &input.period_key)),
        )?;
        if existing.is_some() {
            tx.execute(
                "UPDATE economie_recurring_occurrences
                 SET outcome = 'logged', transaction_id = ?3, review_reason = NULL
                 WHERE recurring_rule_id = ?1 AND period_key = ?2",
                params![input.rule_id, input.period_key, transaction_id],
            )?;
        } else {
            tx.execute(
                "INSERT INTO economie_recurring_occurrences
                   (id,recurring_rule_id,period_key,outcome,transaction_id,created_at_ms)
                 VALUES (?1,?2,?3,'logged',?4,?5)",
                params![
                    uuid::Uuid::new_v4().to_string(),
                    input.rule_id,
                    input.period_key,
                    transaction_id,
                    input.now_ms
                ],
            )?;
        }
        if input.period_key == rule.next_due_on {
            let cadence = Cadence::parse(&rule.cadence)?;
            let next = advance_due_date(period_date, cadence, rule.anchor_day)?;
            tx.execute(
                "UPDATE economie_recurring_rules
                 SET next_due_on = ?2, last_logged_period_key = ?3, updated_at_ms = ?4
                 WHERE id = ?1",
                params![
                    input.rule_id,
                    next.to_string(),
                    input.period_key,
                    input.now_ms
                ],
            )?;
        }
        finish_operation(
            &tx,
            &input.operation_id,
            Some("transactions"),
            Some(&transaction_id),
            &serde_json::json!({ "id": transaction_id }),
        )?;
        tx.commit()?;
        Ok(transaction_id)
    }

    /// Deliberately skips one exact due or review-required recurring occurrence.
    ///
    /// # Errors
    /// Validation, idempotency, calendar or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_skip_recurring_occurrence(&self, input: SkipRecurringOccurrence) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let period_date = parse_date(&input.period_key)?;
        let today = parse_date(&civil_today(input.now_ms, &input.timezone)?)?;
        if period_date > today {
            return Err(invalid("future_date"));
        }
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_occurrence_skip",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let rule = recurring_rule_row(&tx, &input.rule_id)?;
        if rule.updated_at_ms != input.expected_updated_at_ms {
            return Err(invalid("recurring_rule_changed"));
        }
        let existing: Option<String> = tx
            .query_row(
                "SELECT outcome FROM economie_recurring_occurrences
                 WHERE recurring_rule_id = ?1 AND period_key = ?2",
                params![input.rule_id, input.period_key],
                |row| row.get(0),
            )
            .optional()?;
        if let Some(outcome) = &existing {
            if outcome != "review_required" {
                return Err(invalid("recurring_occurrence_closed"));
            }
        } else if input.period_key != rule.next_due_on {
            return Err(invalid("recurring_occurrence_not_due"));
        }
        if existing.is_some() {
            tx.execute(
                "UPDATE economie_recurring_occurrences
                 SET outcome = 'skipped', review_reason = NULL
                 WHERE recurring_rule_id = ?1 AND period_key = ?2",
                params![input.rule_id, input.period_key],
            )?;
        } else {
            tx.execute(
                "INSERT INTO economie_recurring_occurrences
                   (id,recurring_rule_id,period_key,outcome,created_at_ms)
                 VALUES (?1,?2,?3,'skipped',?4)",
                params![
                    uuid::Uuid::new_v4().to_string(),
                    input.rule_id,
                    input.period_key,
                    input.now_ms
                ],
            )?;
        }
        if input.period_key == rule.next_due_on {
            let cadence = Cadence::parse(&rule.cadence)?;
            let next = advance_due_date(period_date, cadence, rule.anchor_day)?;
            tx.execute(
                "UPDATE economie_recurring_rules
                 SET next_due_on = ?2, updated_at_ms = ?3
                 WHERE id = ?1",
                params![input.rule_id, next.to_string(), input.now_ms],
            )?;
        }
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_occurrences"),
            Some(&input.rule_id),
            &serde_json::json!({ "rule_id": input.rule_id, "period_key": input.period_key, "outcome": "skipped" }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Lists active recurring rules in creation order.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_recurring_rules(&self) -> Result<Vec<RecurringRuleRow>> {
        self.economie_list_recurring_rules_visible(ArchiveVisibility::Active)
    }

    /// Lists recurring rules with explicit active/archived visibility for management screens.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_recurring_rules_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<RecurringRuleRow>> {
        let filter = match visibility {
            ArchiveVisibility::Active => "WHERE archived_at_ms IS NULL",
            ArchiveVisibility::Archived => "WHERE archived_at_ms IS NOT NULL",
            ArchiveVisibility::All => "",
        };
        let mut statement = self.conn.prepare(&format!(
            "SELECT id,title,amount_minor,currency,entry_type,category_id,account_id,cadence,
                    next_due_on,active,automation_enabled,anchor_day_of_month,updated_at_ms,archived_at_ms
             FROM economie_recurring_rules
             {filter}
             ORDER BY created_at_ms, id LIMIT {}",
            REFERENCE_LIST_LIMIT + 1,
        ))?;
        let rows = statement
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, Option<String>>(6)?,
                    row.get::<_, String>(7)?,
                    row.get::<_, String>(8)?,
                    row.get::<_, bool>(9)?,
                    row.get::<_, bool>(10)?,
                    row.get::<_, i64>(11)?,
                    row.get::<_, i64>(12)?,
                    row.get::<_, Option<i64>>(13)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let rows = bounded_reference_rows(rows)?;
        rows.into_iter()
            .map(
                |(
                    id,
                    title,
                    amount,
                    currency,
                    entry_type,
                    category,
                    account,
                    cadence,
                    next,
                    active,
                    automation,
                    anchor,
                    updated,
                    archived,
                )| {
                    Ok(RecurringRuleRow {
                        id,
                        title,
                        amount_minor: amount,
                        currency,
                        entry_type: EntryType::parse(&entry_type)?,
                        category_id: category,
                        account_id: account,
                        cadence: Cadence::parse(&cadence)?,
                        next_due_on: next,
                        active,
                        automation_enabled: automation,
                        anchor_day_of_month: anchor,
                        updated_at_ms: updated,
                        archived_at_ms: archived,
                    })
                },
            )
            .collect()
    }

    /// Lists recurring occurrences currently requiring member review.
    ///
    /// # Errors
    /// Any store failure.
    pub fn economie_list_recurring_review_items(&self) -> Result<Vec<RecurringReviewItem>> {
        let mut statement = self.conn.prepare(
            "SELECT recurring_rule_id, period_key, review_reason
             FROM economie_recurring_occurrences
             WHERE outcome = 'review_required'
             ORDER BY period_key, recurring_rule_id LIMIT ?1",
        )?;
        let review_limit = i64::try_from(REFERENCE_LIST_LIMIT + 1).unwrap_or(i64::MAX);
        let rows = statement
            .query_map([review_limit], |row| {
                Ok(RecurringReviewItem {
                    rule_id: row.get(0)?,
                    period_key: row.get(1)?,
                    reason: row
                        .get::<_, Option<String>>(2)?
                        .unwrap_or_else(|| "unknown".to_owned()),
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        bounded_reference_rows(rows)
    }

    /// Archives a recurring rule without deleting logged occurrence provenance.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_archive_recurring_rule(&self, input: ArchiveRecurringRule) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_rule_archive",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        recurring_rule_row(&tx, &input.rule_id)?;
        tx.execute(
            "UPDATE economie_recurring_rules
             SET archived_at_ms = COALESCE(archived_at_ms, ?2), active = 0, updated_at_ms = ?2
             WHERE id = ?1",
            params![input.rule_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&input.rule_id),
            &serde_json::json!({ "archived": input.rule_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Restores an archived recurring rule as inactive; explicit resume revalidates dependencies.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_restore_recurring_rule(&self, input: RestoreRecurringRule) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_rule_restore",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let exists: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM economie_recurring_rules WHERE id = ?1)",
            [&input.rule_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err(invalid("recurring_rule_not_found"));
        }
        tx.execute(
            "UPDATE economie_recurring_rules
             SET archived_at_ms = NULL, active = 0, updated_at_ms = ?2
             WHERE id = ?1",
            params![input.rule_id, input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&input.rule_id),
            &serde_json::json!({ "restored": input.rule_id }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Changes whether one rule may automatically commit exact occurrences.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_set_recurring_automation(&self, input: SetRecurringAutomation) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_automation_set",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let changed = tx.execute(
            "UPDATE economie_recurring_rules
             SET automation_enabled = ?2, updated_at_ms = ?3
             WHERE id = ?1 AND archived_at_ms IS NULL",
            params![
                input.rule_id,
                i64::from(input.automation_enabled),
                input.now_ms
            ],
        )?;
        if changed == 0 {
            return Err(invalid("recurring_rule_not_found"));
        }
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&input.rule_id),
            &serde_json::json!({ "automation_enabled": input.automation_enabled }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Pauses or resumes a recurring rule. Reactivation refuses archived or mismatched dependencies.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    #[allow(clippy::needless_pass_by_value)] // operation input is semantically consumed by the mutation
    pub fn economie_set_recurring_active(&self, input: SetRecurringActive) -> Result<()> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if begin_operation(
            &tx,
            &input.operation_id,
            "recurring_rule_set_active",
            &hash,
            input.now_ms,
        )?
        .is_some()
        {
            tx.commit()?;
            return Ok(());
        }
        let (currency, account_id, category_id): (String, Option<String>, Option<String>) = tx
            .query_row(
                "SELECT currency, account_id, category_id FROM economie_recurring_rules
                 WHERE id = ?1 AND archived_at_ms IS NULL",
                [&input.rule_id],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .optional()?
            .ok_or_else(|| invalid("recurring_rule_not_found"))?;
        if input.active {
            if let Some(account_id) = &account_id {
                let (_, account_currency, _, archived) = account_type_of(&tx, account_id)?;
                if archived {
                    return Err(invalid("account_archived"));
                }
                if account_currency != currency {
                    return Err(invalid("currency_mismatch"));
                }
            }
            if let Some(category_id) = &category_id {
                let (category_currency, archived) = category_row(&tx, category_id)?;
                if archived {
                    return Err(invalid("category_archived"));
                }
                if category_currency != currency {
                    return Err(invalid("currency_mismatch"));
                }
            }
        }
        tx.execute(
            "UPDATE economie_recurring_rules SET active = ?2, updated_at_ms = ?3 WHERE id = ?1",
            params![input.rule_id, i64::from(input.active), input.now_ms],
        )?;
        finish_operation(
            &tx,
            &input.operation_id,
            Some("recurring_rules"),
            Some(&input.rule_id),
            &serde_json::json!({ "id": input.rule_id, "active": input.active }),
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Processes exact due recurring occurrences chronologically in the explicit timezone.
    ///
    /// # Errors
    /// Validation, idempotency, calendar or store failures.
    #[allow(clippy::too_many_lines, clippy::needless_pass_by_value)] // catch-up processing is one deterministic pipeline; operation inputs are consumed semantically
    pub fn economie_process_due_recurring(
        &self,
        input: ProcessDueRecurring,
    ) -> Result<RecurringAutomationReport> {
        validate_operation_id(&input.operation_id)?;
        validate_now(input.now_ms)?;
        let today = parse_date(&civil_today(input.now_ms, &input.timezone)?)?;
        let hash = payload_hash(&input)?;
        let tx = self.conn.unchecked_transaction()?;
        if let Some(receipt) = begin_operation(
            &tx,
            &input.operation_id,
            "recurring_process_due",
            &hash,
            input.now_ms,
        )? {
            let report = replay_report(receipt)?;
            tx.commit()?;
            return Ok(report);
        }

        let mut statement = tx.prepare(
            "SELECT id,title,amount_minor,currency,entry_type,category_id,account_id,cadence,
                    next_due_on,active,anchor_day_of_month,updated_at_ms
             FROM economie_recurring_rules
             WHERE active = 1 AND automation_enabled = 1 AND archived_at_ms IS NULL
               AND next_due_on <= ?1
             ORDER BY next_due_on, id",
        )?;
        let rules = statement
            .query_map([today.to_string()], |row| {
                Ok(RuleRow {
                    id: row.get(0)?,
                    title: row.get(1)?,
                    amount: row.get(2)?,
                    currency: row.get(3)?,
                    entry_type: row.get(4)?,
                    category_id: row.get(5)?,
                    account_id: row.get(6)?,
                    cadence: row.get(7)?,
                    next_due_on: row.get(8)?,
                    active: row.get(9)?,
                    anchor_day: row.get(10)?,
                    updated_at_ms: row.get(11)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        drop(statement);

        let mut report = RecurringAutomationReport::default();
        'rules: for rule in rules {
            let cadence = Cadence::parse(&rule.cadence)?;
            let entry_type = EntryType::parse(&rule.entry_type)?;
            let mut due = parse_date(&rule.next_due_on)?;
            while due <= today {
                if report.processed >= RECURRING_SAFETY_BOUND {
                    report.remaining_due = true;
                    break 'rules;
                }
                report.processed += 1;
                let period = due.to_string();
                let existing: Option<String> = tx
                    .query_row(
                        "SELECT outcome FROM economie_recurring_occurrences
                         WHERE recurring_rule_id = ?1 AND period_key = ?2",
                        params![rule.id, period],
                        |row| row.get(0),
                    )
                    .optional()?;
                let mut period_logged = existing.as_deref() == Some("logged");
                if existing.is_some() {
                    report.already_recorded += 1;
                } else {
                    let mut review_reason = None;
                    if let Some(account_id) = &rule.account_id {
                        match account_type_of(&tx, account_id) {
                            Ok((_, currency, _, archived)) => {
                                if archived {
                                    review_reason = Some("account_archived");
                                } else if currency != rule.currency {
                                    review_reason = Some("currency_mismatch");
                                }
                            }
                            Err(CoreError::InvalidEconomie(code))
                                if code == "account_not_found" =>
                            {
                                review_reason = Some("account_not_found");
                            }
                            Err(error) => return Err(error),
                        }
                    }
                    if let Some(category_id) = &rule.category_id {
                        match category_row(&tx, category_id) {
                            Ok((currency, archived)) => {
                                if archived {
                                    review_reason = Some("category_archived");
                                } else if currency != rule.currency {
                                    review_reason = Some("currency_mismatch");
                                }
                            }
                            Err(CoreError::InvalidEconomie(code))
                                if code == "category_not_found" =>
                            {
                                review_reason = Some("category_not_found");
                            }
                            Err(error) => return Err(error),
                        }
                    }

                    if let Some(reason) = review_reason {
                        tx.execute(
                            "INSERT INTO economie_recurring_occurrences
                               (id,recurring_rule_id,period_key,outcome,review_reason,created_at_ms)
                             VALUES (?1,?2,?3,'review_required',?4,?5)",
                            params![
                                uuid::Uuid::new_v4().to_string(),
                                rule.id,
                                period,
                                reason,
                                input.now_ms
                            ],
                        )?;
                        report.review_items.push(RecurringReviewItem {
                            rule_id: rule.id.clone(),
                            period_key: period.clone(),
                            reason: reason.to_owned(),
                        });
                    } else {
                        let operation_id =
                            occurrence_operation_id(&input.operation_id, &rule.id, &period);
                        let transaction_input = NewTransaction {
                            operation_id,
                            title: rule.title.clone(),
                            amount_minor: rule.amount,
                            currency: rule.currency.clone(),
                            entry_type,
                            account_id: rule.account_id.clone(),
                            category_id: rule.category_id.clone(),
                            mood_tag: None,
                            note: None,
                            occurred_on: period.clone(),
                            occurred_at_ms: None,
                            transfer_to_account_id: None,
                            transfer_to_amount_minor: None,
                            reconciliation_account_id: None,
                            is_pre_tax_income: false,
                            is_tax_deductible: false,
                            tax_category: None,
                            now_ms: input.now_ms,
                            timezone: input.timezone.clone(),
                        };
                        tx.execute_batch("SAVEPOINT economie_occurrence")?;
                        match insert_transaction_in_transaction(
                            &tx,
                            &transaction_input,
                            Some((&rule.id, &period)),
                        ) {
                            Ok(transaction_id) => {
                                tx.execute(
                                    "INSERT INTO economie_recurring_occurrences
                                       (id,recurring_rule_id,period_key,outcome,transaction_id,created_at_ms)
                                     VALUES (?1,?2,?3,'logged',?4,?5)",
                                    params![
                                        uuid::Uuid::new_v4().to_string(),
                                        rule.id,
                                        period,
                                        transaction_id,
                                        input.now_ms
                                    ],
                                )?;
                                tx.execute_batch("RELEASE SAVEPOINT economie_occurrence")?;
                                report.logged += 1;
                                period_logged = true;
                                report.transaction_ids.push(transaction_id);
                            }
                            Err(CoreError::InvalidEconomie(code))
                                if recurring_reviewable_error(&code) =>
                            {
                                tx.execute_batch(
                                    "ROLLBACK TO SAVEPOINT economie_occurrence;
                                     RELEASE SAVEPOINT economie_occurrence",
                                )?;
                                let reason = if code.len() <= 64 {
                                    code
                                } else {
                                    "occurrence_invalid".to_owned()
                                };
                                tx.execute(
                                    "INSERT INTO economie_recurring_occurrences
                                       (id,recurring_rule_id,period_key,outcome,review_reason,created_at_ms)
                                     VALUES (?1,?2,?3,'review_required',?4,?5)",
                                    params![
                                        uuid::Uuid::new_v4().to_string(),
                                        rule.id,
                                        period,
                                        reason.clone(),
                                        input.now_ms
                                    ],
                                )?;
                                report.review_items.push(RecurringReviewItem {
                                    rule_id: rule.id.clone(),
                                    period_key: period.clone(),
                                    reason,
                                });
                            }
                            Err(error) => {
                                let _ = tx.execute_batch(
                                    "ROLLBACK TO SAVEPOINT economie_occurrence;
                                     RELEASE SAVEPOINT economie_occurrence",
                                );
                                return Err(error);
                            }
                        }
                    }
                }

                let next = advance_due_date(due, cadence, rule.anchor_day)?;
                tx.execute(
                    "UPDATE economie_recurring_rules
                     SET next_due_on = ?2,
                         last_logged_period_key = CASE WHEN ?3 = 1 THEN ?4 ELSE last_logged_period_key END,
                         updated_at_ms = ?5
                     WHERE id = ?1",
                    params![rule.id, next.to_string(), i64::from(period_logged), period, input.now_ms],
                )?;
                due = next;
            }
        }

        finish_operation(&tx, &input.operation_id, None, None, &report)?;
        tx.commit()?;
        Ok(report)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Rational {
    num: i128,
    den: i128,
}

impl Rational {
    fn new(num: i128, den: i128) -> Option<Self> {
        if den == 0 {
            return None;
        }
        let mut num = num;
        let mut den = den;
        if den < 0 {
            num = num.checked_neg()?;
            den = den.checked_neg()?;
        }
        let divisor = i128::try_from(gcd(num.unsigned_abs(), den.unsigned_abs())).ok()?;
        Some(Self {
            num: num / divisor,
            den: den / divisor,
        })
    }

    fn add(self, other: Self) -> Option<Self> {
        Self::new(
            self.num
                .checked_mul(other.den)?
                .checked_add(other.num.checked_mul(self.den)?)?,
            self.den.checked_mul(other.den)?,
        )
    }

    fn sub(self, other: Self) -> Option<Self> {
        self.add(Self::new(other.num.checked_neg()?, other.den)?)
    }

    fn mul(self, other: Self) -> Option<Self> {
        Self::new(
            self.num.checked_mul(other.num)?,
            self.den.checked_mul(other.den)?,
        )
    }

    fn div(self, other: Self) -> Option<Self> {
        if other.num == 0 {
            return None;
        }
        Self::new(
            self.num.checked_mul(other.den)?,
            self.den.checked_mul(other.num)?,
        )
    }
}

fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        let r = a % b;
        a = b;
        b = r;
    }
    a.max(1)
}

fn expression_decimal(input: &str) -> Option<rust_decimal::Decimal> {
    let input = input.trim();
    let input = input
        .strip_prefix('$')
        .or_else(|| input.strip_suffix('$'))
        .unwrap_or(input)
        .trim();
    crate::money::parse_member_decimal(input)
}

fn parse_expression_number(input: &str) -> Option<Rational> {
    let normalized = expression_decimal(input)?;
    let scale = normalized.scale();
    let mantissa = normalized.mantissa();
    let den = 10_i128.checked_pow(scale)?;
    Rational::new(mantissa, den)
}

fn tokenize_expression(input: &str) -> Result<Vec<String>> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    let mut expect_number = true;
    for ch in input.chars() {
        let operator = matches!(ch, '+' | '-' | '*' | '×' | 'x' | 'X' | '/' | '÷');
        if operator {
            let number = current.trim();
            if number.is_empty() {
                return Err(invalid("bad_expression"));
            }
            tokens.push(number.to_owned());
            tokens.push(ch.to_string());
            current.clear();
            expect_number = false;
        } else if ch.is_ascii_digit()
            || ch == '.'
            || ch == ','
            || ch == ' '
            || ch == '\u{a0}'
            || ch == '\u{202f}'
            || ch == '$'
        {
            current.push(ch);
        } else {
            return Err(invalid("bad_expression"));
        }
    }
    let number = current.trim();
    if number.is_empty() || expect_number && tokens.is_empty() && input.trim().is_empty() {
        return Err(invalid("bad_expression"));
    }
    tokens.push(number.to_owned());
    Ok(tokens)
}

fn validate_expression_token_precision(tokens: &[String], minor_unit_exponent: u32) -> Result<()> {
    for index in (0..tokens.len()).step_by(2) {
        let decimal =
            expression_decimal(&tokens[index]).ok_or_else(|| invalid("bad_expression"))?;
        if decimal.scale() > minor_unit_exponent {
            return Err(invalid("fractional_minor_unit"));
        }
    }
    Ok(())
}

fn evaluate_tokens(tokens: &[String]) -> Option<Rational> {
    if tokens.is_empty() || tokens.len().is_multiple_of(2) {
        return None;
    }
    let mut values = vec![parse_expression_number(&tokens[0])?];
    let mut ops = Vec::new();
    for pair in tokens[1..].as_chunks::<2>().0 {
        let op = pair[0].as_str();
        let rhs = parse_expression_number(&pair[1])?;
        if matches!(op, "*" | "×" | "x" | "X" | "/" | "÷") {
            let lhs = values.pop()?;
            let value = if matches!(op, "/" | "÷") {
                lhs.div(rhs)?
            } else {
                lhs.mul(rhs)?
            };
            values.push(value);
        } else {
            ops.push(op.to_owned());
            values.push(rhs);
        }
    }
    let mut result = values.first().copied()?;
    for (op, rhs) in ops.iter().zip(values.iter().skip(1)) {
        result = if op == "+" {
            result.add(*rhs)?
        } else if op == "-" {
            result.sub(*rhs)?
        } else {
            return None;
        };
    }
    Some(result)
}

fn evaluate_expression_rational(input: &str, minor_unit_exponent: u32) -> Result<Rational> {
    if minor_unit_exponent > 6 {
        return Err(invalid("bad_currency_exponent"));
    }
    let tokens = tokenize_expression(input)?;
    validate_expression_token_precision(&tokens, minor_unit_exponent)?;
    evaluate_tokens(&tokens).ok_or_else(|| invalid("bad_expression"))
}

fn minor_text(minor: i64, exponent: u32) -> String {
    let sign = if minor < 0 { "-" } else { "" };
    let magnitude = minor.unsigned_abs();
    let scale = 10_u64.pow(exponent);
    let whole = magnitude / scale;
    let fraction = magnitude % scale;
    if exponent == 0 {
        format!("{sign}{whole}")
    } else {
        format!(
            "{sign}{whole}.{fraction:0width$}",
            width = exponent as usize
        )
    }
}

fn amount_evaluation(value: Rational, minor_unit_exponent: u32) -> Result<AmountEvaluation> {
    if minor_unit_exponent > 6 {
        return Err(invalid("bad_currency_exponent"));
    }
    if value.num <= 0 {
        return Err(invalid("bad_amount"));
    }
    let scale = 10_i128
        .checked_pow(minor_unit_exponent)
        .ok_or_else(|| invalid("bad_currency_exponent"))?;
    let scaled_num = value
        .num
        .checked_mul(scale)
        .ok_or_else(|| invalid("amount_out_of_bounds"))?;
    let quotient = scaled_num / value.den;
    let remainder = scaled_num % value.den;
    let exact_minor = if remainder == 0 {
        Some(i64::try_from(quotient).map_err(|_| invalid("amount_out_of_bounds"))?)
    } else {
        None
    };
    let rounds_up = remainder
        .checked_mul(2)
        .is_none_or(|doubled| doubled >= value.den);
    let rounded = quotient + i128::from(rounds_up);
    let rounded_minor = Some(i64::try_from(rounded).map_err(|_| invalid("amount_out_of_bounds"))?);
    let exact_text = exact_minor.map_or_else(
        || format!("{}/{}", value.num, value.den),
        |minor| minor_text(minor, minor_unit_exponent),
    );
    Ok(AmountEvaluation {
        exact: remainder == 0,
        exact_minor,
        rounded_minor,
        exact_text,
    })
}

/// Parses member-entered signed decimal text — an account's confirmed
/// position may be zero or negative — into exact minor units through the
/// single member-number conversion path.
///
/// # Errors
/// `invalid_economie: bad_amount` when the text is not exact for the exponent.
pub fn economie_parse_signed_amount_minor(input: &str, minor_unit_exponent: u32) -> Result<i64> {
    if minor_unit_exponent > 6 {
        return Err(invalid("bad_currency_exponent"));
    }
    let decimal = crate::money::parse_member_decimal(input).ok_or_else(|| invalid("bad_amount"))?;
    if decimal.scale() > minor_unit_exponent {
        return Err(invalid("bad_amount"));
    }
    let scale_difference = minor_unit_exponent - decimal.scale();
    let multiplier = 10_i128
        .checked_pow(scale_difference)
        .ok_or_else(|| invalid("bad_currency_exponent"))?;
    let minor = decimal
        .mantissa()
        .checked_mul(multiplier)
        .ok_or_else(|| invalid("amount_out_of_bounds"))?;
    let minor = i64::try_from(minor).map_err(|_| invalid("amount_out_of_bounds"))?;
    if minor.unsigned_abs() > MAX_ORDINARY_MINOR as u64 {
        return Err(invalid("amount_too_large"));
    }
    Ok(minor)
}

/// Parses member-entered decimal text for a value that may be zero but never
/// negative — such as a monthly bucket limit — into exact minor units through
/// the single member-number conversion path.
///
/// # Errors
/// `invalid_economie: bad_amount` when the text is negative or not exact for
/// the exponent.
pub fn economie_parse_nonnegative_amount_minor(
    input: &str,
    minor_unit_exponent: u32,
) -> Result<i64> {
    let minor = economie_parse_signed_amount_minor(input, minor_unit_exponent)?;
    if minor < 0 {
        return Err(invalid("bad_amount"));
    }
    Ok(minor)
}

/// Parses plain member-entered amount text into exact minor units through
/// the shared English/French decimal conversion path. Arithmetic expressions
/// are separately evaluated by [`economie_evaluate_amount_expression`].
///
/// # Errors
/// [`CoreError::InvalidEconomie`] for malformed, non-positive, fractional
/// minor-unit or out-of-range input.
pub fn economie_parse_amount_minor(input: &str, minor_unit_exponent: u32) -> Result<i64> {
    if minor_unit_exponent > 6 {
        return Err(invalid("bad_currency_exponent"));
    }
    let decimal = crate::money::parse_member_decimal(input).ok_or_else(|| invalid("bad_amount"))?;
    if decimal.is_sign_negative() || decimal.is_zero() || decimal.scale() > minor_unit_exponent {
        return Err(invalid("bad_amount"));
    }
    let scale_difference = minor_unit_exponent - decimal.scale();
    let multiplier = 10_i128
        .checked_pow(scale_difference)
        .ok_or_else(|| invalid("bad_currency_exponent"))?;
    let minor = decimal
        .mantissa()
        .checked_mul(multiplier)
        .ok_or_else(|| invalid("amount_out_of_bounds"))?;
    let minor = i64::try_from(minor).map_err(|_| invalid("amount_out_of_bounds"))?;
    if minor > MAX_ORDINARY_MINOR {
        return Err(invalid("amount_too_large"));
    }
    Ok(minor)
}

/// Evaluates an amount-entry arithmetic expression exactly.
///
/// Supported operators are `+`, `-`, `*`/`×`/`x` and `/`/`÷`, with ordinary
/// multiplication/division precedence and no parentheses, variables or eval.
/// A non-terminating minor-unit result is never silently rounded: the exact
/// rational consequence and proposed half-up result are returned for explicit
/// member confirmation.
///
/// # Errors
/// [`CoreError::InvalidEconomie`] with `bad_expression` or overflow.
pub fn economie_evaluate_amount_expression(
    input: &str,
    minor_unit_exponent: u32,
) -> Result<AmountEvaluation> {
    amount_evaluation(
        evaluate_expression_rational(input, minor_unit_exponent)?,
        minor_unit_exponent,
    )
}

/// Evaluates one promoted amount helper: `split2`, `plus10`, `tip15` or `plus20`.
/// The helper applies to the exact result of the amount currently being entered.
///
/// # Errors
/// Same as [`economie_evaluate_amount_expression`].
pub fn economie_evaluate_amount_helper(
    input: &str,
    helper: &str,
    minor_unit_exponent: u32,
) -> Result<AmountEvaluation> {
    let factor = match helper {
        "split2" => Rational::new(1, 2),
        "plus10" => Rational::new(11, 10),
        "tip15" => Rational::new(23, 20),
        "plus20" => Rational::new(6, 5),
        _ => return Err(invalid("bad_helper")),
    }
    .ok_or_else(|| invalid("bad_helper"))?;
    let value = evaluate_expression_rational(input, minor_unit_exponent)?
        .mul(factor)
        .ok_or_else(|| invalid("amount_out_of_bounds"))?;
    amount_evaluation(value, minor_unit_exponent)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store() -> Store {
        Store::open_economie_in_memory(&[3; 32]).unwrap()
    }

    fn account(store: &Store, operation: &str, opening: i64) -> String {
        store
            .economie_create_account(NewAccount {
                operation_id: operation.to_owned(),
                name: "Chequing".to_owned(),
                account_type: AccountType::Chequing,
                currency: CAD.to_owned(),
                opening_balance_minor: opening,
                credit_limit_minor: 0,
                now_ms: 1_767_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap()
    }

    fn category(store: &Store, operation: &str) -> String {
        store
            .economie_create_category(NewCategory {
                operation_id: operation.to_owned(),
                name: "Groceries".to_owned(),
                icon_key: "groceries".to_owned(),
                color_key: "green".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap()
    }

    fn transaction_input(
        operation: &str,
        account: &str,
        category: &str,
        amount: i64,
    ) -> NewTransaction {
        NewTransaction {
            operation_id: operation.to_owned(),
            title: "Groceries".to_owned(),
            amount_minor: amount,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            account_id: Some(account.to_owned()),
            category_id: Some(category.to_owned()),
            mood_tag: Some(MoodTag::Essential),
            note: None,
            occurred_on: "2025-12-29".to_owned(),
            occurred_at_ms: Some(1_767_000_100_000),
            transfer_to_account_id: None,
            transfer_to_amount_minor: None,
            reconciliation_account_id: None,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: 1_767_000_100_000,
            timezone: "America/Toronto".to_owned(),
        }
    }

    #[test]
    fn scoped_schema_opens_and_is_contiguous() {
        let s = store();
        let row: (String, i64) = s
            .conn
            .query_row(
                "SELECT namespace, version FROM dutiva_schema_migrations WHERE namespace='economie'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(row, ("economie".to_owned(), 1));
        let vault: String = s
            .conn
            .query_row("SELECT vault_id FROM economie_vault_identity", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(vault.len(), 36);
    }

    #[test]
    fn account_creation_is_atomic_and_idempotent() {
        let s = store();
        let input = NewAccount {
            operation_id: "op-account".to_owned(),
            name: "Cash".to_owned(),
            account_type: AccountType::Cash,
            currency: CAD.to_owned(),
            opening_balance_minor: 1250,
            credit_limit_minor: 0,
            now_ms: 1_767_000_000_000,
            timezone: "America/Toronto".to_owned(),
        };
        let first = s.economie_create_account(input.clone()).unwrap();
        let second = s.economie_create_account(input).unwrap();
        assert_eq!(first, second);
        assert_eq!(s.economie_list_accounts().unwrap().len(), 1);
        let effects: i64 = s
            .conn
            .query_row("SELECT count(*) FROM economie_balance_effects", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(effects, 1);
    }

    #[test]
    fn expense_posts_exact_balance_and_reversal_restores_it() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let tx = s
            .economie_create_transaction(transaction_input("op-t", &account, &category, 2_345))
            .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 7_655);
        s.economie_delete_transaction(DeleteTransaction {
            operation_id: "op-del".to_owned(),
            transaction_id: tx,
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
        let reversals: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM economie_balance_effects WHERE effect_kind='transaction_delete_reversal'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(reversals, 1);
    }

    #[test]
    fn transfer_matrix_reduces_card_debt_when_paid() {
        let s = store();
        let chequing = account(&s, "op-ch", 10_000);
        let card = s
            .economie_create_account(NewAccount {
                operation_id: "op-card".to_owned(),
                name: "Card".to_owned(),
                account_type: AccountType::CreditCard,
                currency: CAD.to_owned(),
                opening_balance_minor: 4_000,
                credit_limit_minor: 10_000,
                now_ms: 1_767_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        let mut input =
            transaction_input("op-transfer", &chequing, "semantic-uncategorized", 1_500);
        input.entry_type = EntryType::Transfer;
        input.category_id = None;
        input.mood_tag = None;
        input.transfer_to_account_id = Some(card.clone());
        input.transfer_to_amount_minor = Some(1_500);
        s.economie_create_transaction(input).unwrap();
        let accounts = s.economie_list_accounts().unwrap();
        let chequing_row = accounts.iter().find(|row| row.id == chequing).unwrap();
        let card_row = accounts.iter().find(|row| row.id == card).unwrap();
        assert_eq!(chequing_row.balance_minor, 8_500);
        assert_eq!(card_row.balance_minor, 2_500);
    }

    #[test]
    fn recurring_automation_catches_up_chronologically() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-rule".to_owned(),
                title: "Rent".to_owned(),
                amount_minor: 100_000,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category),
                account_id: Some(account),
                cadence: Cadence::Monthly,
                next_due_on: "2026-01-31".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 31,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        let process = ProcessDueRecurring {
            operation_id: "op-process".to_owned(),
            now_ms: 1_772_000_000_000,
            timezone: "America/Toronto".to_owned(),
        };
        let report = s.economie_process_due_recurring(process.clone()).unwrap();
        assert_eq!(report.logged, 1, "{report:?}");
        let replay = s.economie_process_due_recurring(process).unwrap();
        assert_eq!(replay, report);
        assert_eq!(s.economie_list_transactions(10).unwrap().len(), 1);
        let next: String = s
            .conn
            .query_row(
                "SELECT next_due_on FROM economie_recurring_rules WHERE id=?1",
                [rule],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(next, "2026-02-28");
    }

    #[test]
    fn budget_transfer_is_exact_and_capped() {
        let s = store();
        let source = category(&s, "op-source");
        let target = s
            .economie_create_category(NewCategory {
                operation_id: "op-target".to_owned(),
                name: "Dining".to_owned(),
                icon_key: "dining".to_owned(),
                color_key: "orange".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        for (op, category, limit) in [("op-bs", &source, 20_000), ("op-bt", &target, 5_000)] {
            s.economie_set_budget_allocation(SetBudgetAllocation {
                operation_id: op.to_owned(),
                category_id: category.clone(),
                effective_month: "2026-02".to_owned(),
                limit_minor: Some(limit),
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        }
        let report = s
            .economie_transfer_budget_limit(TransferBudgetLimit {
                operation_id: "op-move".to_owned(),
                source_category_id: source,
                target_category_id: target,
                effective_month: "2026-02".to_owned(),
                amount_minor: 7_500,
                now_ms: 1_767_000_100_000,
            })
            .unwrap();
        assert_eq!(report.source_limit_minor, 12_500);
        assert_eq!(report.target_limit_minor, 12_500);
    }

    #[test]
    fn expression_evaluation_is_exact_or_requires_confirmation() {
        let exact = economie_evaluate_amount_expression("10+2.50*2", 2).unwrap();
        assert!(exact.exact);
        assert_eq!(exact.exact_minor, Some(1500));
        let rounded = economie_evaluate_amount_expression("10/3", 2).unwrap();
        assert!(!rounded.exact);
        assert_eq!(rounded.exact_minor, None);
        assert_eq!(rounded.rounded_minor, Some(333));
        assert_eq!(rounded.exact_text, "10/3");
        let french = economie_evaluate_amount_expression("1\u{202f}234,50+0,50", 2).unwrap();
        let dollar = economie_evaluate_amount_expression("$1,234.56", 2).unwrap();
        assert_eq!(dollar.exact_minor, Some(123_456));
        assert!(
            economie_evaluate_amount_expression("1.001", 2)
                .unwrap_err()
                .to_string()
                .contains("fractional_minor_unit")
        );
        assert_eq!(french.exact_minor, Some(123_500));
        let tip = economie_evaluate_amount_helper("10", "tip15", 2).unwrap();
        assert_eq!(tip.exact_minor, Some(1_150));
    }

    #[test]
    fn scoped_file_reopens_without_reapplying_migrations() {
        let path = std::env::temp_dir().join(format!("economie-{}.db", uuid::Uuid::new_v4()));
        {
            let first = Store::open_economie(&path, &[4; 32]).unwrap();
            first
                .economie_create_category(NewCategory {
                    operation_id: "op-file-category".to_owned(),
                    name: "Persisted".to_owned(),
                    icon_key: "category".to_owned(),
                    color_key: "green".to_owned(),
                    currency: CAD.to_owned(),
                    now_ms: 1_767_000_000_000,
                })
                .unwrap();
        }
        let reopened = Store::open_economie(&path, &[4; 32]).unwrap();
        let migrations: i64 = reopened
            .conn
            .query_row(
                "SELECT count(*) FROM dutiva_schema_migrations WHERE namespace='economie'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            migrations,
            i64::try_from(ECONOMIE_MIGRATIONS.len()).unwrap()
        );
        assert!(
            reopened
                .economie_list_categories()
                .unwrap()
                .iter()
                .any(|row| row.name.as_deref() == Some("Persisted"))
        );
        drop(reopened);
        for suffix in ["", "-wal", "-shm"] {
            let _ = std::fs::remove_file(format!("{}{}", path.display(), suffix));
        }
    }

    #[test]
    fn edit_applies_exact_correction_and_replays() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut create = transaction_input("op-t", &account, &category, 2_345);
        create.is_tax_deductible = true;
        create.tax_category = Some("work".to_owned());
        let transaction = s.economie_create_transaction(create).unwrap();
        let edit = EditTransaction {
            operation_id: "op-edit".to_owned(),
            transaction_id: transaction.clone(),
            title: "Corrected groceries".to_owned(),
            amount_minor: 3_000,
            category_id: Some(category),
            mood_tag: Some(MoodTag::Essential),
            note: None,
            occurred_on: "2025-12-29".to_owned(),
            occurred_at_ms: Some(1_767_000_100_000),
            is_pre_tax_income: false,
            is_tax_deductible: true,
            tax_category: Some("work".to_owned()),
            now_ms: 1_767_000_200_000,
            timezone: "America/Toronto".to_owned(),
        };
        s.economie_edit_transaction(edit.clone()).unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 7_000);
        s.economie_edit_transaction(edit).unwrap();
        let corrections: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM economie_balance_effects WHERE effect_kind='transaction_edit_correction'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(corrections, 1);
        let stored = s.economie_list_transactions(10).unwrap();
        assert_eq!(stored[0].title, "Corrected groceries");
        assert_eq!(stored[0].amount_minor, 3_000);
        assert!(stored[0].is_tax_deductible);
        assert_eq!(stored[0].tax_category.as_deref(), Some("work"));
    }

    #[test]
    fn pre_cutoff_backdating_does_not_change_reconciled_balance() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-backdated", &account, &category, 2_000);
        input.occurred_on = "2025-12-01".to_owned();
        input.occurred_at_ms = None;
        let transaction = s.economie_create_transaction(input).unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
        let stored = s.economie_list_transactions(10).unwrap();
        assert_eq!(stored[0].account_delta_minor, None);
        s.economie_delete_transaction(DeleteTransaction {
            operation_id: "op-delete-backdated".to_owned(),
            transaction_id: transaction,
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
    }

    #[test]
    fn same_day_date_only_entry_is_ambiguous_after_reconciliation() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-ambiguous", &account, &category, 2_000);
        input.occurred_at_ms = None;
        let error = s
            .economie_create_transaction(input)
            .unwrap_err()
            .to_string();
        assert!(error.contains("reconciliation_order_ambiguous"), "{error}");
    }

    #[test]
    fn reconciliation_freezes_prior_entry_against_delete_reversal() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let transaction = s
            .economie_create_transaction(transaction_input("op-t", &account, &category, 2_000))
            .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 8_000);
        s.economie_reconcile_account(ReconcileAccount {
            operation_id: "op-reconcile".to_owned(),
            account_id: account.clone(),
            actual_balance_minor: 8_000,
            reconciled_at_ms: 1_767_000_200_000,
            reconciled_on: "2025-12-29".to_owned(),
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        s.economie_delete_transaction(DeleteTransaction {
            operation_id: "op-delete-reconciled".to_owned(),
            transaction_id: transaction,
            now_ms: 1_767_000_300_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 8_000);
    }

    #[test]
    fn reconciliation_history_returns_exact_opening_and_member_checks_newest_first() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        s.economie_reconcile_account(ReconcileAccount {
            operation_id: "op-reconcile-history".to_owned(),
            account_id: account.clone(),
            actual_balance_minor: 9_250,
            reconciled_at_ms: 1_767_000_100_000,
            reconciled_on: "2025-12-29".to_owned(),
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        let rows = s.economie_list_reconciliations(&account, 10).unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].previous_balance_minor, 10_000);
        assert_eq!(rows[0].actual_balance_minor, 9_250);
        assert_eq!(rows[0].difference_minor, -750);
        assert_eq!(rows[0].reconciled_on, "2025-12-29");
        assert_eq!(rows[1].previous_balance_minor, 0);
        assert_eq!(rows[1].actual_balance_minor, 10_000);
        assert_eq!(rows[1].difference_minor, 10_000);
    }

    #[test]
    fn injected_balance_effect_failure_rolls_back_account_creation() {
        let s = store();
        s.conn
            .execute_batch(
                "CREATE TRIGGER fail_balance_effects BEFORE INSERT ON economie_balance_effects
             BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        let result = s.economie_create_account(NewAccount {
            operation_id: "op-fail-account".to_owned(),
            name: "Broken".to_owned(),
            account_type: AccountType::Cash,
            currency: CAD.to_owned(),
            opening_balance_minor: 100,
            credit_limit_minor: 0,
            now_ms: 1_767_000_000_000,
            timezone: "America/Toronto".to_owned(),
        });
        assert!(result.is_err());
        for table in [
            "economie_accounts",
            "economie_operations",
            "economie_reconciliations",
        ] {
            let count: i64 = s
                .conn
                .query_row(&format!("SELECT count(*) FROM {table}"), [], |r| r.get(0))
                .unwrap();
            assert_eq!(count, 0, "{table}");
        }
    }

    #[test]
    fn injected_transaction_failure_rolls_back_operation_and_balance() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        s.conn
            .execute_batch(
                "CREATE TRIGGER fail_transactions BEFORE INSERT ON economie_transactions
             BEGIN SELECT RAISE(ABORT, 'injected'); END;",
            )
            .unwrap();
        let result =
            s.economie_create_transaction(transaction_input("op-fail-t", &account, &category, 100));
        assert!(result.is_err());
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
        let posts: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM economie_operations WHERE mutation_kind='transaction_create'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(posts, 0);
    }

    #[test]
    fn no_account_recurring_occurrence_logs_accountless_transaction() {
        let s = store();
        let category = category(&s, "op-c");
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-no-account-rule".to_owned(),
            title: "Allowance".to_owned(),
            amount_minor: 2_500,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: true,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let report = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-process-no-account".to_owned(),
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(report.logged, 1);
        let transactions = s.economie_list_transactions(10).unwrap();
        assert_eq!(transactions[0].account_id, None);
        assert_eq!(transactions[0].account_delta_minor, None);
    }

    #[test]
    fn automation_off_leaves_recurring_rule_unprocessed() {
        let s = store();
        let category = category(&s, "op-c");
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-manual-rule".to_owned(),
            title: "Manual".to_owned(),
            amount_minor: 2_500,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: false,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let report = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-process-manual".to_owned(),
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(report.logged, 0);
        assert_eq!(s.economie_list_transactions(10).unwrap().len(), 0);
    }

    #[test]
    fn budget_month_uses_signed_net_and_effective_allocation() {
        let s = store();
        let account = account(&s, "op-a", 20_000);
        let category = category(&s, "op-c");
        s.economie_set_budget_allocation(SetBudgetAllocation {
            operation_id: "op-budget".to_owned(),
            category_id: category.clone(),
            effective_month: "2026-02".to_owned(),
            limit_minor: Some(20_000),
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        for (operation, entry_type, amount) in [
            ("op-expense", EntryType::Expense, 5_000),
            ("op-refund", EntryType::Refund, 7_000),
        ] {
            let mut input = transaction_input(operation, &account, &category, amount);
            input.entry_type = entry_type;
            if entry_type != EntryType::Expense {
                input.mood_tag = None;
            }
            input.occurred_on = "2026-02-10".to_owned();
            input.occurred_at_ms = None;
            input.now_ms = 1_772_000_000_000;
            s.economie_create_transaction(input).unwrap();
        }
        let rows = s.economie_budget_month("2026-02", CAD).unwrap();
        let row = rows.iter().find(|row| row.category_id == category).unwrap();
        assert!(row.allocation_present);
        assert_eq!(row.allocation_minor, Some(20_000));
        assert_eq!(row.net_use_minor, -2_000);
        s.economie_set_budget_allocation(SetBudgetAllocation {
            operation_id: "op-budget-later".to_owned(),
            category_id: category.clone(),
            effective_month: "2026-03".to_owned(),
            limit_minor: Some(30_000),
            now_ms: 1_772_000_000_000,
        })
        .unwrap();
        let february = s.economie_budget_month("2026-02", CAD).unwrap();
        assert_eq!(
            february
                .iter()
                .find(|row| row.category_id == category)
                .unwrap()
                .allocation_minor,
            Some(20_000)
        );
        let march = s.economie_budget_month("2026-03", CAD).unwrap();
        assert_eq!(
            march
                .iter()
                .find(|row| row.category_id == category)
                .unwrap()
                .allocation_minor,
            Some(30_000)
        );
    }

    #[test]
    fn french_expression_and_helper_results_are_exact() {
        let french = economie_evaluate_amount_expression("1 234,50+0,50", 2).unwrap();
        assert!(french.exact);
        assert_eq!(french.exact_minor, Some(123_500));
        let split = economie_evaluate_amount_helper("10.01", "split2", 2).unwrap();
        assert!(!split.exact);
        assert_eq!(split.exact_minor, None);
        assert_eq!(split.rounded_minor, Some(501));
        assert_eq!(split.exact_text, "1001/200");
    }

    #[test]
    fn archive_dependency_refuses_and_wipe_preserves_schema_ledger() {
        let s = store();
        let category = category(&s, "op-c");
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-dependent-rule".to_owned(),
            title: "Dependent".to_owned(),
            amount_minor: 100,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category.clone()),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: true,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let error = s
            .economie_archive_category(ArchiveCategory {
                operation_id: "op-archive-category".to_owned(),
                category_id: category,
                now_ms: 1_767_000_100_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("active_recurring_dependency"), "{error}");
        s.conn
            .execute_batch(
                "CREATE TABLE other_product_rows (id TEXT PRIMARY KEY) STRICT;
             INSERT INTO other_product_rows VALUES ('kept');",
            )
            .unwrap();
        let before_vault: String = s
            .conn
            .query_row("SELECT vault_id FROM economie_vault_identity", [], |row| {
                row.get(0)
            })
            .unwrap();
        s.wipe().unwrap();
        let after_vault: String = s
            .conn
            .query_row("SELECT vault_id FROM economie_vault_identity", [], |row| {
                row.get(0)
            })
            .unwrap();
        assert_ne!(before_vault, after_vault);
        let untouched: i64 = s
            .conn
            .query_row("SELECT count(*) FROM other_product_rows", [], |row| {
                row.get(0)
            })
            .unwrap();
        assert_eq!(untouched, 1);
        let migrations: i64 = s
            .conn
            .query_row(
                "SELECT count(*) FROM dutiva_schema_migrations WHERE namespace='economie'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            migrations,
            i64::try_from(ECONOMIE_MIGRATIONS.len()).unwrap()
        );
        let categories = s.economie_list_categories().unwrap();
        assert_eq!(categories.len(), 1);
        assert_eq!(categories[0].id, "semantic-uncategorized");
        assert_eq!(categories[0].name, None);
        assert_eq!(categories[0].semantic_key.as_deref(), Some("uncategorized"));
        assert_eq!(categories[0].icon_key, "uncategorized");
        assert_eq!(categories[0].color_key, "neutral");
        assert_eq!(categories[0].currency, CAD);
    }

    #[test]
    fn pre_cutoff_edit_can_establish_exact_post_cutoff_effect() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-pre", &account, &category, 2_000);
        input.occurred_on = "2025-12-01".to_owned();
        input.occurred_at_ms = None;
        let transaction = s.economie_create_transaction(input).unwrap();
        s.economie_edit_transaction(EditTransaction {
            operation_id: "op-edit-post".to_owned(),
            transaction_id: transaction,
            title: "Moved groceries".to_owned(),
            amount_minor: 2_000,
            category_id: Some(category),
            mood_tag: Some(MoodTag::Essential),
            note: None,
            occurred_on: "2026-02-10".to_owned(),
            occurred_at_ms: None,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: 1_772_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 8_000);
        assert_eq!(
            s.economie_list_transactions(10).unwrap()[0].account_delta_minor,
            Some(-2_000)
        );
    }

    #[test]
    fn post_cutoff_missing_legacy_effect_never_gains_guessed_effect() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let transaction = s
            .economie_create_transaction(transaction_input("op-post", &account, &category, 2_000))
            .unwrap();
        s.conn
            .execute(
                "UPDATE economie_transactions SET account_delta_minor = NULL WHERE id = ?1",
                [&transaction],
            )
            .unwrap();
        s.conn
            .execute(
                "UPDATE economie_accounts SET balance_minor = 10_000 WHERE id = ?1",
                [&account],
            )
            .unwrap();
        s.economie_edit_transaction(EditTransaction {
            operation_id: "op-edit-missing".to_owned(),
            transaction_id: transaction,
            title: "Corrected".to_owned(),
            amount_minor: 3_000,
            category_id: Some(category),
            mood_tag: Some(MoodTag::Essential),
            note: None,
            occurred_on: "2025-12-29".to_owned(),
            occurred_at_ms: Some(1_767_000_100_000),
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: 1_767_000_200_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
        assert_eq!(
            s.economie_list_transactions(10).unwrap()[0].account_delta_minor,
            None
        );
    }

    #[test]
    fn transfer_matrix_covers_liability_and_asset_combinations() {
        assert_eq!(
            transfer_deltas(AccountType::Cash, AccountType::Savings, 100),
            (-100, 100)
        );
        assert_eq!(
            transfer_deltas(AccountType::Cash, AccountType::CreditCard, 100),
            (-100, -100)
        );
        assert_eq!(
            transfer_deltas(AccountType::CreditCard, AccountType::Cash, 100),
            (100, 100)
        );
        assert_eq!(
            transfer_deltas(AccountType::CreditCard, AccountType::CreditCard, 100),
            (100, -100)
        );
    }

    #[test]
    fn recurrence_calendar_rules_match_the_inventory() {
        let jan31 = parse_date("2026-01-31").unwrap();
        assert_eq!(
            advance_due_date(jan31, Cadence::Monthly, 31)
                .unwrap()
                .to_string(),
            "2026-02-28"
        );
        let first = parse_date("2026-02-01").unwrap();
        assert_eq!(
            advance_due_date(first, Cadence::SemiMonthly, 0)
                .unwrap()
                .to_string(),
            "2026-02-15"
        );
        let fifteenth = parse_date("2026-02-15").unwrap();
        assert_eq!(
            advance_due_date(fifteenth, Cadence::SemiMonthly, 0)
                .unwrap()
                .to_string(),
            "2026-03-01"
        );
    }

    #[test]
    fn duplicate_active_category_name_and_operation_conflict_refuse() {
        let s = store();
        category(&s, "op-c");
        let error = s
            .economie_create_category(NewCategory {
                operation_id: "op-c-duplicate".to_owned(),
                name: " groceries ".to_owned(),
                icon_key: "groceries".to_owned(),
                color_key: "green".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("duplicate_category_name"), "{error}");
        let first = NewAccount {
            operation_id: "op-conflict".to_owned(),
            name: "Cash".to_owned(),
            account_type: AccountType::Cash,
            currency: CAD.to_owned(),
            opening_balance_minor: 100,
            credit_limit_minor: 0,
            now_ms: 1_767_000_000_000,
            timezone: "America/Toronto".to_owned(),
        };
        s.economie_create_account(first.clone()).unwrap();
        let mut changed = first;
        changed.opening_balance_minor = 200;
        let error = s.economie_create_account(changed).unwrap_err().to_string();
        assert!(error.contains("operation_conflict"), "{error}");
    }

    #[test]
    fn reconciliation_adjustment_is_budget_history_without_balance_effect() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        s.economie_reconcile_account(ReconcileAccount {
            operation_id: "op-reconcile-adjust".to_owned(),
            account_id: account.clone(),
            actual_balance_minor: 8_000,
            reconciled_at_ms: 1_767_000_200_000,
            reconciled_on: "2025-12-29".to_owned(),
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        let mut input = transaction_input("op-adjustment", "unused", &category, 2_000);
        input.account_id = None;
        input.reconciliation_account_id = Some(account.clone());
        input.occurred_on = "2025-12-29".to_owned();
        input.occurred_at_ms = None;
        input.now_ms = 1_767_000_300_000;
        let transaction = s.economie_create_transaction(input).unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 8_000);
        let row: (bool, Option<String>, Option<i64>) = s
            .conn
            .query_row(
                "SELECT reconciliation_adjustment, account_id, account_delta_minor FROM economie_transactions WHERE id=?1",
                [transaction],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        assert_eq!(row, (true, None, None));
        let budget = s.economie_budget_month("2025-12", CAD).unwrap();
        assert_eq!(
            budget
                .iter()
                .find(|row| row.category_id == category)
                .unwrap()
                .net_use_minor,
            2_000
        );
    }

    #[test]
    fn paused_rule_allows_category_archive_and_reactivation_refuses() {
        let s = store();
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-pause-rule".to_owned(),
                title: "Dependent".to_owned(),
                amount_minor: 100,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category.clone()),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.economie_set_recurring_active(SetRecurringActive {
            operation_id: "op-pause".to_owned(),
            rule_id: rule.clone(),
            active: false,
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        s.economie_archive_category(ArchiveCategory {
            operation_id: "op-archive-paused".to_owned(),
            category_id: category,
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        let error = s
            .economie_set_recurring_active(SetRecurringActive {
                operation_id: "op-resume".to_owned(),
                rule_id: rule,
                active: true,
                now_ms: 1_767_000_300_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("category_archived"), "{error}");
    }

    #[test]
    fn manual_log_and_skip_are_durable_one_period_transitions() {
        let s = store();
        let category = category(&s, "op-c");
        let log_rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-log-rule".to_owned(),
                title: "Manual log".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category.clone()),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: false,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        let transaction = s
            .economie_log_recurring_occurrence(LogRecurringOccurrence {
                operation_id: "op-manual-log".to_owned(),
                rule_id: log_rule,
                period_key: "2026-02-20".to_owned(),
                expected_updated_at_ms: 1_767_000_000_000,
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(s.economie_list_transactions(10).unwrap()[0].id, transaction);
        let skip_rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-skip-rule".to_owned(),
                title: "Skip".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.economie_skip_recurring_occurrence(SkipRecurringOccurrence {
            operation_id: "op-manual-skip".to_owned(),
            rule_id: skip_rule.clone(),
            period_key: "2026-02-20".to_owned(),
            expected_updated_at_ms: 1_767_000_000_000,
            now_ms: 1_772_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        let (outcome, next): (String, String) = s
            .conn
            .query_row(
                "SELECT o.outcome, r.next_due_on FROM economie_recurring_occurrences o
                 JOIN economie_recurring_rules r ON r.id = o.recurring_rule_id
                 WHERE o.recurring_rule_id = ?1 AND o.period_key = '2026-02-20'",
                [skip_rule],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .unwrap();
        assert_eq!((outcome.as_str(), next.as_str()), ("skipped", "2026-02-27"));
    }

    #[test]
    fn review_required_occurrence_can_be_logged_after_repair() {
        let s = store();
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-review-rule".to_owned(),
                title: "Review".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category.clone()),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.conn
            .execute(
                "UPDATE economie_categories SET archived_at_ms = 1767000000000 WHERE id = ?1",
                [&category],
            )
            .unwrap();
        let report = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-process-review".to_owned(),
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(report.review_items.len(), 1);
        assert_eq!(s.economie_list_recurring_review_items().unwrap().len(), 1);
        s.conn
            .execute(
                "UPDATE economie_categories SET archived_at_ms = NULL WHERE id = ?1",
                [&category],
            )
            .unwrap();
        let expected = s
            .economie_list_recurring_rules()
            .unwrap()
            .into_iter()
            .find(|row| row.id == rule)
            .unwrap()
            .updated_at_ms;
        s.economie_log_recurring_occurrence(LogRecurringOccurrence {
            operation_id: "op-log-review".to_owned(),
            rule_id: rule,
            period_key: "2026-02-20".to_owned(),
            expected_updated_at_ms: expected,
            now_ms: 1_772_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        assert_eq!(s.economie_list_recurring_review_items().unwrap().len(), 0);
        assert_eq!(s.economie_list_transactions(10).unwrap().len(), 1);
    }

    #[test]
    fn stale_recurring_terms_refuse_manual_logging() {
        let s = store();
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-stale-rule".to_owned(),
                title: "Stale".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: false,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        let error = s
            .economie_log_recurring_occurrence(LogRecurringOccurrence {
                operation_id: "op-stale-log".to_owned(),
                rule_id: rule,
                period_key: "2026-02-20".to_owned(),
                expected_updated_at_ms: 1_767_000_000_001,
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("recurring_rule_changed"), "{error}");
    }

    #[test]
    #[allow(clippy::too_many_lines)] // covers stale, overlap and forward-only behavior in one regression
    fn recurring_edit_changes_future_terms_without_rewriting_logged_history() {
        let s = store();
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-edit-rule".to_owned(),
                title: "Edit".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category.clone()),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.economie_process_due_recurring(ProcessDueRecurring {
            operation_id: "op-process-before-edit".to_owned(),
            now_ms: 1_772_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        let original = s.economie_list_transactions(10).unwrap()[0].amount_minor;
        let expected = s.economie_list_recurring_rules().unwrap()[0].updated_at_ms;
        let stale = EditRecurringRule {
            operation_id: "op-stale-rule-edit".to_owned(),
            rule_id: rule.clone(),
            expected_updated_at_ms: expected + 1,
            title: "Edit".to_owned(),
            amount_minor: 700,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category.clone()),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-03-06".to_owned(),
            anchor_day_of_month: 0,
            now_ms: 1_772_000_100_000,
        };
        assert!(
            s.economie_edit_recurring_rule(stale)
                .unwrap_err()
                .to_string()
                .contains("recurring_rule_changed")
        );
        let overlap = EditRecurringRule {
            operation_id: "op-overlap-rule-edit".to_owned(),
            next_due_on: "2026-02-20".to_owned(),
            ..EditRecurringRule {
                operation_id: "unused".to_owned(),
                rule_id: rule.clone(),
                expected_updated_at_ms: expected,
                title: "Edit".to_owned(),
                amount_minor: 700,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category.clone()),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                anchor_day_of_month: 0,
                now_ms: 1_772_000_100_000,
            }
        };
        assert!(
            s.economie_edit_recurring_rule(overlap)
                .unwrap_err()
                .to_string()
                .contains("recurring_schedule_overlap")
        );
        s.economie_edit_recurring_rule(EditRecurringRule {
            operation_id: "op-rule-edit".to_owned(),
            rule_id: rule.clone(),
            expected_updated_at_ms: expected,
            title: "Edited".to_owned(),
            amount_minor: 700,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-03-06".to_owned(),
            anchor_day_of_month: 0,
            now_ms: 1_772_000_100_000,
        })
        .unwrap();
        assert_eq!(
            s.economie_list_transactions(10).unwrap()[0].amount_minor,
            original
        );
        let edited = s.economie_list_recurring_rules().unwrap()[0].clone();
        assert_eq!(
            (
                edited.title.as_str(),
                edited.amount_minor,
                edited.next_due_on.as_str()
            ),
            ("Edited", 700, "2026-03-06")
        );
    }

    #[test]
    fn account_and_category_edits_are_bounded_and_builtin_is_immutable() {
        let s = store();
        let account = account(&s, "op-a", 0);
        s.economie_edit_account(EditAccount {
            operation_id: "op-edit-account".to_owned(),
            account_id: account.clone(),
            name: "Renamed".to_owned(),
            credit_limit_minor: 0,
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].name, "Renamed");
        let invalid = EditAccount {
            operation_id: "op-bad-limit".to_owned(),
            account_id: account,
            name: "Renamed".to_owned(),
            credit_limit_minor: 1,
            now_ms: 1_767_000_200_000,
        };
        assert!(
            s.economie_edit_account(invalid)
                .unwrap_err()
                .to_string()
                .contains("credit_limit_not_card")
        );
        let cat = category(&s, "op-c");
        s.economie_edit_category(EditCategory {
            operation_id: "op-edit-category".to_owned(),
            category_id: cat,
            name: "Food".to_owned(),
            icon_key: "food".to_owned(),
            color_key: "red".to_owned(),
            now_ms: 1_767_000_300_000,
        })
        .unwrap();
        let updated = s
            .economie_list_categories()
            .unwrap()
            .into_iter()
            .find(|row| row.name.as_deref() == Some("Food"))
            .unwrap();
        assert_eq!(
            (updated.icon_key.as_str(), updated.color_key.as_str()),
            ("food", "red")
        );
        let error = s
            .economie_archive_category(ArchiveCategory {
                operation_id: "op-archive-builtin".to_owned(),
                category_id: "semantic-uncategorized".to_owned(),
                now_ms: 1_767_000_400_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("builtin_category_immutable"), "{error}");

        let second = category(&s, "op-c2");
        s.economie_archive_category(ArchiveCategory {
            operation_id: "op-archive-food".to_owned(),
            category_id: updated.id.clone(),
            now_ms: 1_767_000_500_000,
        })
        .unwrap();
        s.economie_edit_category(EditCategory {
            operation_id: "op-rename-second".to_owned(),
            category_id: second.clone(),
            name: "food".to_owned(),
            icon_key: "food".to_owned(),
            color_key: "red".to_owned(),
            now_ms: 1_767_000_600_000,
        })
        .unwrap();
        let error = s
            .economie_restore_category(RestoreCategory {
                operation_id: "op-restore-duplicate".to_owned(),
                category_id: updated.id.clone(),
                now_ms: 1_767_000_700_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("duplicate_category_name"), "{error}");
        s.economie_edit_category(EditCategory {
            operation_id: "op-rename-second-back".to_owned(),
            category_id: second,
            name: "Other".to_owned(),
            icon_key: "category".to_owned(),
            color_key: "green".to_owned(),
            now_ms: 1_767_000_800_000,
        })
        .unwrap();
        s.economie_restore_category(RestoreCategory {
            operation_id: "op-restore-food".to_owned(),
            category_id: updated.id,
            now_ms: 1_767_000_900_000,
        })
        .unwrap();
        assert!(
            s.economie_list_categories()
                .unwrap()
                .iter()
                .any(|row| row.name.as_deref() == Some("Food"))
        );
    }

    #[test]
    fn scoped_schema_checksum_mismatch_refuses_reopen() {
        let path =
            std::env::temp_dir().join(format!("economie-corrupt-{}.db", uuid::Uuid::new_v4()));
        {
            let first = Store::open_economie(&path, &[5; 32]).unwrap();
            first.conn.execute(
                "UPDATE dutiva_schema_migrations SET checksum = 'corrupted-checksum-value' WHERE namespace='economie'",
                [],
            ).unwrap();
        }
        let error = match Store::open_economie(&path, &[5; 32]) {
            Ok(_) => panic!("corrupted schema reopened"),
            Err(error) => error.to_string(),
        };
        assert!(error.contains("schema_checksum_mismatch"), "{error}");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn archived_account_category_history_remains_exactly_editable() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let transaction = s
            .economie_create_transaction(transaction_input("op-t", &account, &category, 2_000))
            .unwrap();
        s.economie_archive_account(ArchiveAccount {
            operation_id: "op-archive-account-history".to_owned(),
            account_id: account,
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        s.economie_archive_category(ArchiveCategory {
            operation_id: "op-archive-category-history".to_owned(),
            category_id: category.clone(),
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        s.economie_edit_transaction(EditTransaction {
            operation_id: "op-edit-archived-history".to_owned(),
            transaction_id: transaction,
            title: "Corrected".to_owned(),
            amount_minor: 3_000,
            category_id: Some(category),
            mood_tag: Some(MoodTag::Essential),
            note: None,
            occurred_on: "2025-12-29".to_owned(),
            occurred_at_ms: Some(1_767_000_100_000),
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: 1_767_000_300_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        let balance: i64 = s
            .conn
            .query_row("SELECT balance_minor FROM economie_accounts", [], |row| {
                row.get(0)
            })
            .unwrap();
        assert_eq!(balance, 7_000);
    }

    #[test]
    fn reconciliation_cutoff_cannot_regress() {
        let s = store();
        let account = account(&s, "op-a", 1_000);
        let error = s
            .economie_reconcile_account(ReconcileAccount {
                operation_id: "op-reconcile-regression".to_owned(),
                account_id: account,
                actual_balance_minor: 1_000,
                reconciled_at_ms: 1_767_000_000_000,
                reconciled_on: "2025-12-29".to_owned(),
                now_ms: 1_767_000_100_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("reconciliation_cutoff_regresses"), "{error}");
    }

    #[test]
    fn archived_recurring_rule_hides_and_restores_inactive() {
        let s = store();
        let category = category(&s, "op-c");
        let rule = s
            .economie_create_recurring_rule(NewRecurringRule {
                operation_id: "op-archive-rule".to_owned(),
                title: "Archive".to_owned(),
                amount_minor: 500,
                currency: CAD.to_owned(),
                entry_type: EntryType::Expense,
                category_id: Some(category),
                account_id: None,
                cadence: Cadence::Weekly,
                next_due_on: "2026-02-20".to_owned(),
                active: true,
                automation_enabled: true,
                anchor_day_of_month: 0,
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.economie_archive_recurring_rule(ArchiveRecurringRule {
            operation_id: "op-archive-recurring".to_owned(),
            rule_id: rule.clone(),
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_recurring_rules().unwrap().len(), 0);
        s.economie_restore_recurring_rule(RestoreRecurringRule {
            operation_id: "op-restore-recurring".to_owned(),
            rule_id: rule,
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        let restored = s.economie_list_recurring_rules().unwrap();
        assert_eq!(restored.len(), 1);
        assert!(!restored[0].active);
    }

    #[test]
    fn balance_bound_failure_is_atomic() {
        let s = store();
        let account = account(&s, "op-max-account", MAX_BALANCE_MINOR);
        let category = category(&s, "op-max-category");
        let mut input = transaction_input("op-overflow-income", &account, &category, 1);
        input.entry_type = EntryType::Income;
        input.category_id = None;
        input.mood_tag = None;
        let error = s
            .economie_create_transaction(input)
            .unwrap_err()
            .to_string();
        assert!(error.contains("balance_out_of_bounds"), "{error}");
        assert_eq!(s.economie_list_transactions(10).unwrap().len(), 0);
        assert_eq!(
            s.economie_list_accounts().unwrap()[0].balance_minor,
            MAX_BALANCE_MINOR
        );
    }

    #[test]
    fn explicit_iana_zones_derive_distinct_civil_dates() {
        let instant = 1_767_234_600_000;
        assert_eq!(civil_today(instant, "UTC").unwrap(), "2026-01-01");
        assert_eq!(
            civil_today(instant, "America/Toronto").unwrap(),
            "2025-12-31"
        );
        assert_eq!(
            civil_today(instant, "Pacific/Kiritimati").unwrap(),
            "2026-01-01"
        );
        assert_eq!(
            civil_today(instant, "Pacific/Pago_Pago").unwrap(),
            "2025-12-31"
        );
        assert_eq!(
            advance_due_date(parse_date("2026-03-08").unwrap(), Cadence::Weekly, 0)
                .unwrap()
                .to_string(),
            "2026-03-15"
        );
    }

    #[test]
    fn invalid_recurring_occurrence_becomes_review_without_blocking_valid_occurrence() {
        let s = store();
        let full = account(&s, "op-full", MAX_BALANCE_MINOR);
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-overflow-rule".to_owned(),
            title: "Overflow".to_owned(),
            amount_minor: 1,
            currency: CAD.to_owned(),
            entry_type: EntryType::Income,
            category_id: None,
            account_id: Some(full),
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: true,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let category = category(&s, "op-valid-category");
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-valid-rule".to_owned(),
            title: "Valid".to_owned(),
            amount_minor: 100,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category),
            account_id: None,
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: true,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let report = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-process-mixed".to_owned(),
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(report.logged, 1, "{report:?}");
        assert_eq!(report.review_items.len(), 1, "{report:?}");
        assert_eq!(report.review_items[0].reason, "balance_out_of_bounds");
        assert_eq!(s.economie_list_transactions(10).unwrap().len(), 1);
    }

    #[test]
    fn transaction_exactly_at_reconciliation_cutoff_does_not_reaffect_balance() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-at-cutoff", &account, &category, 2_000);
        input.occurred_at_ms = Some(1_767_000_000_000);
        s.economie_create_transaction(input).unwrap();
        assert_eq!(s.economie_list_accounts().unwrap()[0].balance_minor, 10_000);
        assert_eq!(
            s.economie_list_transactions(10).unwrap()[0].account_delta_minor,
            None
        );
    }

    #[test]
    fn same_day_date_only_reconciliation_order_refuses() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-same-day", &account, &category, 2_000);
        input.occurred_at_ms = None;
        let error = s
            .economie_create_transaction(input)
            .unwrap_err()
            .to_string();
        assert!(error.contains("reconciliation_order_ambiguous"), "{error}");
    }

    #[test]
    fn native_income_and_transfer_do_not_use_spending_categories() {
        let s = store();
        let account = account(&s, "op-a", 0);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-income-category", &account, &category, 100);
        input.entry_type = EntryType::Income;
        input.mood_tag = None;
        let error = s
            .economie_create_transaction(input)
            .unwrap_err()
            .to_string();
        assert!(error.contains("income_has_category"), "{error}");
    }

    #[test]
    fn transfer_edit_reverses_and_reposts_both_sides_exactly() {
        let s = store();
        let chequing = account(&s, "op-chequing", 10_000);
        let card = s
            .economie_create_account(NewAccount {
                operation_id: "op-card".to_owned(),
                name: "Card".to_owned(),
                account_type: AccountType::CreditCard,
                currency: CAD.to_owned(),
                opening_balance_minor: 4_000,
                credit_limit_minor: 10_000,
                now_ms: 1_767_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        let mut input = transaction_input(
            "op-transfer-edit",
            &chequing,
            "semantic-uncategorized",
            1_500,
        );
        input.entry_type = EntryType::Transfer;
        input.category_id = None;
        input.mood_tag = None;
        input.transfer_to_account_id = Some(card.clone());
        let transaction = s.economie_create_transaction(input.clone()).unwrap();
        s.economie_edit_transaction(EditTransaction {
            operation_id: "op-transfer-edit-amount".to_owned(),
            transaction_id: transaction,
            title: input.title,
            amount_minor: 1_000,
            category_id: None,
            mood_tag: None,
            note: input.note,
            occurred_on: input.occurred_on,
            occurred_at_ms: input.occurred_at_ms,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: input.now_ms + 1,
            timezone: input.timezone,
        })
        .unwrap();
        let accounts = s.economie_list_accounts().unwrap();
        assert_eq!(
            accounts
                .iter()
                .find(|row| row.id == chequing)
                .unwrap()
                .balance_minor,
            9_000
        );
        assert_eq!(
            accounts
                .iter()
                .find(|row| row.id == card)
                .unwrap()
                .balance_minor,
            3_000
        );
    }

    #[test]
    fn account_summary_does_not_net_issuer_credit_across_cards() {
        let s = store();
        account(&s, "op-chequing", 5_000);
        s.economie_create_account(NewAccount {
            operation_id: "op-cash".to_owned(),
            name: "Cash".to_owned(),
            account_type: AccountType::Cash,
            currency: CAD.to_owned(),
            opening_balance_minor: -500,
            credit_limit_minor: 0,
            now_ms: 1_767_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        s.economie_create_account(NewAccount {
            operation_id: "op-savings".to_owned(),
            name: "Savings".to_owned(),
            account_type: AccountType::Savings,
            currency: CAD.to_owned(),
            opening_balance_minor: 7_000,
            credit_limit_minor: 0,
            now_ms: 1_767_000_000_000,
            timezone: "America/Toronto".to_owned(),
        })
        .unwrap();
        for (op, balance) in [("op-card-owed", 3_000), ("op-card-credit", -2_000)] {
            s.economie_create_account(NewAccount {
                operation_id: op.to_owned(),
                name: op.to_owned(),
                account_type: AccountType::CreditCard,
                currency: CAD.to_owned(),
                opening_balance_minor: balance,
                credit_limit_minor: 10_000,
                now_ms: 1_767_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        }
        let summary = s.economie_account_summary().unwrap();
        assert_eq!(summary.liquid_cash_minor, 4_500);
        assert_eq!(summary.savings_minor, 7_000);
        assert_eq!(summary.credit_card_owed_minor, 3_000);
        assert_eq!(summary.payoff_reserve_minor, 3_000);
        assert_eq!(summary.shortfall_minor, 0);
        assert_eq!(summary.net_spendable_cash_minor, 1_500);
    }

    #[test]
    fn future_real_transaction_time_refuses_even_on_current_civil_date() {
        let s = store();
        let account = account(&s, "op-a", 0);
        let category = category(&s, "op-c");
        let mut input = transaction_input("op-future-time", &account, &category, 100);
        input.occurred_on = "2025-12-29".to_owned();
        input.occurred_at_ms = Some(1_767_000_100_001);
        let error = s
            .economie_create_transaction(input)
            .unwrap_err()
            .to_string();
        assert!(error.contains("future_time"), "{error}");
    }

    #[test]
    fn unicode_category_duplicate_comparison_is_not_ascii_only() {
        let s = store();
        s.economie_create_category(NewCategory {
            operation_id: "op-accent-category".to_owned(),
            name: "Épicerie".to_owned(),
            icon_key: "grocery".to_owned(),
            color_key: "green".to_owned(),
            currency: CAD.to_owned(),
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let error = s
            .economie_create_category(NewCategory {
                operation_id: "op-accent-duplicate".to_owned(),
                name: "épicerie".to_owned(),
                icon_key: "grocery".to_owned(),
                color_key: "green".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap_err()
            .to_string();
        assert!(error.contains("duplicate_category_name"), "{error}");
    }

    #[test]
    fn deleting_logged_recurring_transaction_preserves_closed_outcome() {
        let s = store();
        let account = account(&s, "op-a", 10_000);
        let category = category(&s, "op-c");
        s.economie_create_recurring_rule(NewRecurringRule {
            operation_id: "op-delete-rule".to_owned(),
            title: "Rent".to_owned(),
            amount_minor: 1_000,
            currency: CAD.to_owned(),
            entry_type: EntryType::Expense,
            category_id: Some(category),
            account_id: Some(account),
            cadence: Cadence::Weekly,
            next_due_on: "2026-02-20".to_owned(),
            active: true,
            automation_enabled: true,
            anchor_day_of_month: 0,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let report = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-delete-process".to_owned(),
                now_ms: 1_772_000_000_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(report.logged, 1);
        s.economie_delete_transaction(DeleteTransaction {
            operation_id: "op-delete-occurrence-transaction".to_owned(),
            transaction_id: report.transaction_ids[0].clone(),
            now_ms: 1_772_000_100_000,
        })
        .unwrap();
        let second = s
            .economie_process_due_recurring(ProcessDueRecurring {
                operation_id: "op-delete-process-again".to_owned(),
                now_ms: 1_772_000_200_000,
                timezone: "America/Toronto".to_owned(),
            })
            .unwrap();
        assert_eq!(second.logged, 0);
        let row: (String, Option<i64>) = s
            .conn
            .query_row(
                "SELECT outcome, transaction_deleted_at_ms FROM economie_recurring_occurrences",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(row.0, "logged");
        assert!(row.1.is_some());
    }

    #[test]
    fn budget_month_distinguishes_absent_null_and_zero() {
        let s = store();
        let absent = category(&s, "op-absent-category");
        let null_category = s
            .economie_create_category(NewCategory {
                operation_id: "op-null-category".to_owned(),
                name: "Null".to_owned(),
                icon_key: "other".to_owned(),
                color_key: "neutral".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        let zero = s
            .economie_create_category(NewCategory {
                operation_id: "op-zero-category".to_owned(),
                name: "Zero".to_owned(),
                icon_key: "other".to_owned(),
                color_key: "neutral".to_owned(),
                currency: CAD.to_owned(),
                now_ms: 1_767_000_000_000,
            })
            .unwrap();
        s.economie_set_budget_allocation(SetBudgetAllocation {
            operation_id: "op-null-allocation".to_owned(),
            category_id: null_category.clone(),
            effective_month: "2026-02".to_owned(),
            limit_minor: None,
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        s.economie_set_budget_allocation(SetBudgetAllocation {
            operation_id: "op-zero-allocation".to_owned(),
            category_id: zero.clone(),
            effective_month: "2026-02".to_owned(),
            limit_minor: Some(0),
            now_ms: 1_767_000_000_000,
        })
        .unwrap();
        let rows = s.economie_budget_month("2026-02", CAD).unwrap();
        let absent_row = rows.iter().find(|row| row.category_id == absent).unwrap();
        assert!(!absent_row.allocation_present);
        assert_eq!(absent_row.allocation_minor, None);
        let null_row = rows
            .iter()
            .find(|row| row.category_id == null_category)
            .unwrap();
        assert!(null_row.allocation_present);
        assert_eq!(null_row.allocation_minor, None);
        let zero_row = rows.iter().find(|row| row.category_id == zero).unwrap();
        assert!(zero_row.allocation_present);
        assert_eq!(zero_row.allocation_minor, Some(0));
    }

    #[test]
    fn reference_lists_refuse_beyond_their_explicit_bound() {
        assert!(bounded_reference_rows(vec![0_usize; REFERENCE_LIST_LIMIT]).is_ok());
        let error = bounded_reference_rows(vec![0_usize; REFERENCE_LIST_LIMIT + 1]).unwrap_err();
        assert!(
            matches!(error, CoreError::InvalidEconomie(code) if code == "too_many_reference_rows")
        );
    }

    #[test]
    fn transaction_pages_are_stable_keysets_with_filters() {
        let s = store();
        let account = account(&s, "op-page-account", 10_000);
        let category = category(&s, "op-page-category");
        let mut first_input = transaction_input("op-page-1", &account, &category, 100);
        first_input.now_ms = 1_767_000_100_000;
        let first = s.economie_create_transaction(first_input).unwrap();
        let mut second_input = transaction_input("op-page-2", &account, &category, 200);
        second_input.now_ms = 1_767_000_101_000;
        let second = s.economie_create_transaction(second_input).unwrap();
        let first_page = s
            .economie_transaction_page(TransactionPageInput {
                page_size: 1,
                cursor: None,
                start_on: None,
                end_on: None,
                account_id: Some(account.clone()),
                category_id: Some(category.clone()),
                entry_type: Some(EntryType::Expense),
                mood_tag: None,
                tax_review: None,
                search_text: None,
            })
            .unwrap();
        assert_eq!(first_page.rows.len(), 1);
        assert!(first_page.next_cursor.is_some());
        let first_seen = first_page.rows[0].id.clone();
        assert_eq!(first_seen, second);

        let mut newer_input = transaction_input("op-page-newer", &account, &category, 300);
        newer_input.now_ms = 1_767_000_102_000;
        let newer = s.economie_create_transaction(newer_input).unwrap();
        let second_page = s
            .economie_transaction_page(TransactionPageInput {
                page_size: 10,
                cursor: first_page.next_cursor,
                start_on: None,
                end_on: None,
                account_id: Some(account),
                category_id: Some(category),
                entry_type: Some(EntryType::Expense),
                mood_tag: None,
                tax_review: None,
                search_text: None,
            })
            .unwrap();
        let ids: Vec<&str> = second_page.rows.iter().map(|row| row.id.as_str()).collect();
        assert_eq!(ids, vec![first.as_str()]);
        assert!(!ids.contains(&first_seen.as_str()));
        assert!(!ids.contains(&newer.as_str()));
        assert_eq!(second_page.rows.len(), 1);
        let error = s
            .economie_transaction_page(TransactionPageInput {
                page_size: 10,
                cursor: Some("not-a-cursor".into()),
                start_on: None,
                end_on: None,
                account_id: None,
                category_id: None,
                entry_type: None,
                mood_tag: None,
                tax_review: None,
                search_text: None,
            })
            .unwrap_err();
        assert!(matches!(error, CoreError::InvalidEconomie(code) if code == "bad_cursor"));
    }

    #[test]
    fn signed_member_amounts_are_exact_for_opening_positions() {
        assert_eq!(economie_parse_signed_amount_minor("0", 2).unwrap(), 0);
        assert_eq!(
            economie_parse_signed_amount_minor("1 234,56", 2).unwrap(),
            123_456
        );
        assert_eq!(
            economie_parse_signed_amount_minor("-25.50", 2).unwrap(),
            -2_550
        );
        assert!(economie_parse_signed_amount_minor("1.234", 2).is_err());
        assert!(economie_parse_signed_amount_minor("abc", 2).is_err());
    }

    #[test]
    fn monthly_due_dates_use_the_member_calendar_and_clamp_short_months() {
        let jan_31_utc = 1_769_817_600_000; // 2026-01-31T00:00:00Z
        assert_eq!(
            economie_civil_date(jan_31_utc, "UTC").unwrap(),
            "2026-01-31"
        );
        assert_eq!(
            economie_next_monthly_due_on(jan_31_utc, "UTC", 31).unwrap(),
            "2026-01-31"
        );
        let feb_1_utc = 1_769_904_000_000; // 2026-02-01T00:00:00Z
        assert_eq!(
            economie_next_monthly_due_on(feb_1_utc, "UTC", 31).unwrap(),
            "2026-02-28"
        );
        assert!(economie_next_monthly_due_on(feb_1_utc, "UTC", 32).is_err());
    }

    #[test]
    fn archived_rows_are_visible_for_management_and_disclosed_not_totalled() {
        let s = store();
        let account_id = account(&s, "op-archive-summary-account", 12_345);
        s.economie_archive_account(ArchiveAccount {
            operation_id: "op-archive-summary".into(),
            account_id: account_id.clone(),
            now_ms: 1_767_000_100_000,
        })
        .unwrap();
        assert_eq!(s.economie_list_accounts().unwrap(), Vec::new());
        let archived = s
            .economie_list_accounts_visible(ArchiveVisibility::Archived)
            .unwrap();
        assert_eq!(archived.len(), 1);
        assert_eq!(archived[0].id, account_id);
        let summary = s.economie_account_summary().unwrap();
        assert_eq!(summary.liquid_cash_minor, 0);
        assert_eq!(summary.archived_nonzero_balances.len(), 1);
        assert_eq!(summary.archived_nonzero_balances[0].balance_minor, 12_345);

        let category_id = category(&s, "op-archive-visible-category");
        s.economie_archive_category(ArchiveCategory {
            operation_id: "op-archive-visible-category-archive".into(),
            category_id,
            now_ms: 1_767_000_200_000,
        })
        .unwrap();
        assert_eq!(
            s.economie_list_categories_visible(ArchiveVisibility::Archived)
                .unwrap()
                .iter()
                .filter(|row| row.name.as_deref() == Some("Groceries"))
                .count(),
            1
        );
    }
}
