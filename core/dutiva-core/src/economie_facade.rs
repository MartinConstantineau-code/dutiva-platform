//! Dutiva Économie's owned product facade (ADR-0031).
//!
//! `EconomieCore` is the object product adapters hold. Économie slice one is
//! accountless and local-first: there is deliberately no sign-in, sync or
//! Dutiva server dependency. The bounded AI insight surface uses only explicit
//! member-owned endpoint configuration. The rules stay in the `economie*`
//! modules; this facade only exposes the product-owned surface.

use std::path::Path;
use std::sync::{Mutex, MutexGuard};

use crate::economie::{
    Account, AccountSummary, AmountEvaluation, ArchiveAccount, ArchiveCategory,
    ArchiveRecurringRule, ArchiveVisibility, BudgetMonthRow, BudgetTransferReport, Category,
    DeleteTransaction, EditAccount, EditCategory, EditRecurringRule, EditTransaction,
    LogRecurringOccurrence, NewAccount, NewCategory, NewRecurringRule, NewTransaction,
    ProcessDueRecurring, ReconcileAccount, ReconciliationRow, RecurringAutomationReport,
    RecurringReviewItem, RecurringRuleRow, RestoreAccount, RestoreCategory, RestoreRecurringRule,
    SetBudgetAllocation, SetRecurringActive, SetRecurringAutomation, SkipRecurringOccurrence,
    TransactionPage, TransactionPageInput, TransactionRow, TransferBudgetLimit,
};
use crate::economie_activity::{
    ActivityPaceInput, ActivityPaceReport, ActivitySummaryInput, ActivitySummaryReport,
};
use crate::economie_ai::{
    AiConsentInput, AiEndpointInput, AiInsightInput, AiInsightReport, AiSettingsReport,
};
use crate::economie_backup::{
    ArtifactReceipt, BackupPreviewReport, BackupRestoreReport, CsvExportInput, GeneratedArtifact,
    MarkArtifactInput, RestoreBackupInput,
};
use crate::error::Result;
use crate::store::Store;

/// Économie's accountless local product core. Thread-safe; hold one for the
/// app's lifetime.
pub struct EconomieCore {
    store: Mutex<Store>,
}

macro_rules! input_method {
    ($($(#[$meta:meta])* pub fn $name:ident(&self, input: $input:ty) -> $ret:ty => $target:ident;)*) => {
        impl EconomieCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding crate-private implementation method.
                pub fn $name(&self, input: $input) -> $ret {
                    self.store().$target(input)
                }
            )*
        }
    };
}

impl EconomieCore {
    /// Opens or creates Économie's encrypted accountless product vault.
    ///
    /// # Errors
    /// Any store, key or migration failure.
    pub fn open(db_path: &Path, key: &[u8; 32]) -> Result<Self> {
        Store::open_economie(db_path, key).map(|store| Self {
            store: Mutex::new(store),
        })
    }

    /// Opens an encrypted in-memory Économie vault, for previews and tests.
    ///
    /// # Errors
    /// Any store or migration failure.
    pub fn open_in_memory(key: &[u8; 32]) -> Result<Self> {
        Store::open_economie_in_memory(key).map(|store| Self {
            store: Mutex::new(store),
        })
    }

    fn store(&self) -> MutexGuard<'_, Store> {
        self.store
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    /// Lists active accounts in creation order.
    ///
    /// # Errors
    /// Any store failure.
    pub fn accounts(&self) -> Result<Vec<Account>> {
        self.store().economie_list_accounts()
    }

    /// Lists accounts with explicit active/archived visibility.
    ///
    /// # Errors
    /// Any store failure.
    pub fn accounts_visible(&self, visibility: ArchiveVisibility) -> Result<Vec<Account>> {
        self.store().economie_list_accounts_visible(visibility)
    }

    /// Core-owned exact account totals, including separate archived nonzero disclosure.
    ///
    /// # Errors
    /// Store failures or arithmetic overflow.
    pub fn account_summary(&self) -> Result<AccountSummary> {
        self.store().economie_account_summary()
    }

    /// Lists active categories in creation order.
    ///
    /// # Errors
    /// Any store failure.
    pub fn categories(&self) -> Result<Vec<Category>> {
        self.store().economie_list_categories()
    }

    /// Lists categories with explicit active/archived visibility.
    ///
    /// # Errors
    /// Any store failure.
    pub fn categories_visible(&self, visibility: ArchiveVisibility) -> Result<Vec<Category>> {
        self.store().economie_list_categories_visible(visibility)
    }

    /// Exact budget positions for one civil month.
    ///
    /// # Errors
    /// Validation, store or arithmetic failures.
    pub fn budget_month(&self, month: &str, currency: &str) -> Result<Vec<BudgetMonthRow>> {
        self.store().economie_budget_month(month, currency)
    }

    /// Recent transactions through the bounded compatibility list.
    ///
    /// New clients should use [`Self::transaction_page`].
    ///
    /// # Errors
    /// Any store failure.
    pub fn recent_transactions(&self, limit: u32) -> Result<Vec<TransactionRow>> {
        self.store().economie_list_transactions(limit)
    }

    /// One stable cursor/keyset page of transaction history.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn transaction_page(&self, input: TransactionPageInput) -> Result<TransactionPage> {
        self.store().economie_transaction_page(input)
    }

    /// Exact factual Activity summaries grouped by bucket, mood and civil month.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn activity_summary(&self, input: ActivitySummaryInput) -> Result<ActivitySummaryReport> {
        self.store().economie_activity_summary(input)
    }

    /// Deterministic current-month pace facts with exact evidence dates.
    ///
    /// # Errors
    /// Validation, date arithmetic or store failures.
    pub fn activity_pace(&self, input: ActivityPaceInput) -> Result<ActivityPaceReport> {
        self.store().economie_activity_pace(input)
    }

    /// Non-secret AI insight execution, consent and audit state.
    ///
    /// # Errors
    /// Any store or endpoint validation failure.
    pub fn ai_settings(&self) -> Result<AiSettingsReport> {
        self.store().economie_ai_settings()
    }

    /// Grants or revokes consent for one AI execution mode.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn ai_set_consent(&self, input: AiConsentInput) -> Result<()> {
        self.store().economie_ai_set_consent(input)
    }

    /// Configures the member-owned OpenAI-compatible endpoint.
    ///
    /// # Errors
    /// Endpoint, model, time or store validation failures.
    pub fn ai_set_endpoint(&self, input: AiEndpointInput) -> Result<()> {
        self.store().economie_ai_set_endpoint(input)
    }

    /// Clears endpoint configuration and credential material.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn ai_clear_endpoint(&self, now_ms: i64) -> Result<()> {
        self.store().economie_ai_clear_endpoint(now_ms)
    }

    /// Generates one explicitly requested bounded AI insight.
    ///
    /// # Errors
    /// Consent, endpoint, safety, transport, output-validation or store failures.
    pub fn ai_generate_insight(&self, input: AiInsightInput) -> Result<AiInsightReport> {
        let plan = self.store().economie_ai_prepare_insight(input)?;
        let response = plan.call_endpoint();
        self.store().economie_ai_finish_insight(plan, response)
    }

    /// Lists active recurring rules.
    ///
    /// # Errors
    /// Any store failure.
    pub fn recurring_rules(&self) -> Result<Vec<RecurringRuleRow>> {
        self.store().economie_list_recurring_rules()
    }

    /// Lists recurring rules with explicit active/archived visibility.
    ///
    /// # Errors
    /// Any store failure.
    pub fn recurring_rules_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<RecurringRuleRow>> {
        self.store()
            .economie_list_recurring_rules_visible(visibility)
    }

    /// Recurring occurrences currently requiring review.
    ///
    /// # Errors
    /// Any store failure.
    pub fn recurring_review_items(&self) -> Result<Vec<RecurringReviewItem>> {
        self.store().economie_list_recurring_review_items()
    }

    /// Lists recent reconciliation truth rows for one account, newest first.
    ///
    /// # Errors
    /// Validation, dependency or store failures.
    pub fn reconciliations(&self, account_id: &str, limit: u32) -> Result<Vec<ReconciliationRow>> {
        self.store()
            .economie_list_reconciliations(account_id, limit)
    }

    /// Exports the encrypted native logical backup artifact.
    ///
    /// # Errors
    /// Validation, cryptography or store failures.
    pub fn export_backup(&self, passphrase: &str, now_ms: i64) -> Result<GeneratedArtifact> {
        self.store().economie_export_backup(passphrase, now_ms)
    }

    /// Validates encrypted backup bytes and previews restore counts without writing.
    ///
    /// # Errors
    /// Authentication, format, size or store-read failures.
    pub fn preview_backup(&self, passphrase: &str, bytes: &[u8]) -> Result<BackupPreviewReport> {
        self.store().economie_preview_backup(passphrase, bytes)
    }

    /// Restores an encrypted native logical backup with merge-only conflict refusal.
    ///
    /// # Errors
    /// Validation, cryptography or store failures.
    pub fn restore_backup(&self, input: RestoreBackupInput) -> Result<BackupRestoreReport> {
        self.store().economie_restore_backup(input)
    }

    /// Exports the exact human-readable CSV artifact.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn export_csv(&self, input: CsvExportInput) -> Result<GeneratedArtifact> {
        self.store().economie_export_csv(input)
    }

    /// Confirms the platform save/share/discard outcome for a generated artifact.
    ///
    /// # Errors
    /// Validation, idempotency or store failures.
    pub fn mark_artifact(&self, input: MarkArtifactInput) -> Result<()> {
        self.store().economie_mark_artifact(input)
    }

    /// The vault's bytes at rest, still encrypted, for browser storage.
    ///
    /// # Errors
    /// As [`Store::at_rest`].
    pub fn vault_snapshot(&self) -> Result<Vec<u8>> {
        self.store().at_rest()
    }

    /// How many changes the vault has taken since it opened.
    #[must_use]
    pub fn vault_changes(&self) -> u64 {
        self.store().conn.total_changes()
    }

    /// Puts a snapshot back at `db_path` before the vault is opened there.
    /// Never overwrites a vault already in place.
    ///
    /// # Errors
    /// [`crate::error::CoreError::Store`] when the bytes cannot be written.
    pub fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()> {
        crate::snapshot::write_file_once(db_path, bytes)
    }

    /// Erases every member row in this local vault while preserving its schema.
    /// The platform/member remains responsible for any separately held backup files.
    /// This is irreversible locally and must only be called after explicit member confirmation.
    ///
    /// # Errors
    /// Any store failure.
    pub fn erase_local_data(&self) -> Result<()> {
        self.store().wipe()
    }

    /// Historical artifact/import receipts.
    ///
    /// # Errors
    /// Any store failure.
    pub fn artifact_receipts(&self) -> Result<Vec<ArtifactReceipt>> {
        self.store().economie_list_artifact_receipts()
    }

    /// The device zone's IANA name, when the platform exposes one.
    #[must_use]
    pub fn device_timezone() -> Option<String> {
        crate::member_zone::system_zone_name()
    }

    /// The member-local civil date for an instant in an explicit IANA timezone.
    ///
    /// # Errors
    /// `invalid_economie: bad_timezone` or `bad_time` when the inputs cannot form a
    /// calendar date.
    pub fn civil_date(now_ms: i64, timezone: &str) -> Result<String> {
        crate::economie::economie_civil_date(now_ms, timezone)
    }

    /// The first monthly due date on or after the member-local current civil date.
    ///
    /// # Errors
    /// `invalid_economie` when the timezone, instant or anchor day is invalid.
    pub fn next_monthly_due_on(now_ms: i64, timezone: &str, anchor_day: i64) -> Result<String> {
        crate::economie::economie_next_monthly_due_on(now_ms, timezone, anchor_day)
    }

    /// Parses member-entered signed decimal text — an account position may be zero
    /// or negative — into exact minor units through the single conversion path.
    ///
    /// # Errors
    /// `invalid_economie: bad_amount` when the text is not exact for the exponent.
    pub fn parse_signed_amount_minor(text: &str, minor_unit_exponent: u32) -> Result<i64> {
        crate::economie::economie_parse_signed_amount_minor(text, minor_unit_exponent)
    }

    /// Parses member-entered decimal text for a value that may be zero but never
    /// negative into exact minor units through the single conversion path.
    ///
    /// # Errors
    /// `invalid_economie: bad_amount` when the text is negative or not exact for
    /// the exponent.
    pub fn parse_nonnegative_amount_minor(text: &str, minor_unit_exponent: u32) -> Result<i64> {
        crate::economie::economie_parse_nonnegative_amount_minor(text, minor_unit_exponent)
    }

    /// Parses member-entered decimal text to exact minor units through the single conversion path.
    ///
    /// # Errors
    /// `invalid_economie: bad_amount` when the text is not exact for the exponent.
    pub fn parse_amount_minor(text: &str, minor_unit_exponent: u32) -> Result<i64> {
        crate::economie::economie_parse_amount_minor(text, minor_unit_exponent)
    }

    /// Evaluates a member-entered amount expression exactly.
    ///
    /// # Errors
    /// `invalid_economie` for a malformed expression, fractional input minor units or overflow.
    pub fn evaluate_amount_expression(
        expression: &str,
        minor_unit_exponent: u32,
    ) -> Result<AmountEvaluation> {
        crate::economie::economie_evaluate_amount_expression(expression, minor_unit_exponent)
    }

    /// Evaluates an amount-entry helper exactly.
    ///
    /// # Errors
    /// `invalid_economie` for a malformed expression/helper or overflow.
    pub fn evaluate_amount_helper(
        expression: &str,
        helper: &str,
        minor_unit_exponent: u32,
    ) -> Result<AmountEvaluation> {
        crate::economie::economie_evaluate_amount_helper(expression, helper, minor_unit_exponent)
    }
}

input_method! {
    /// Creates an exact-balance account.
    pub fn create_account(&self, input: NewAccount) -> Result<String> => economie_create_account;
    /// Edits member-controlled account metadata.
    pub fn edit_account(&self, input: EditAccount) -> Result<()> => economie_edit_account;
    /// Archives an account without destroying history.
    pub fn archive_account(&self, input: ArchiveAccount) -> Result<()> => economie_archive_account;
    /// Restores an archived account.
    pub fn restore_account(&self, input: RestoreAccount) -> Result<()> => economie_restore_account;
    /// Creates a budget category.
    pub fn create_category(&self, input: NewCategory) -> Result<String> => economie_create_category;
    /// Edits category presentation.
    pub fn edit_category(&self, input: EditCategory) -> Result<()> => economie_edit_category;
    /// Archives a category without destroying history.
    pub fn archive_category(&self, input: ArchiveCategory) -> Result<()> => economie_archive_category;
    /// Restores an archived category.
    pub fn restore_category(&self, input: RestoreCategory) -> Result<()> => economie_restore_category;
    /// Sets or corrects an effective-dated budget allocation.
    pub fn set_budget_allocation(&self, input: SetBudgetAllocation) -> Result<String> => economie_set_budget_allocation;
    /// Transfers budget limit between categories as an explicit core operation.
    pub fn transfer_budget_limit(&self, input: TransferBudgetLimit) -> Result<BudgetTransferReport> => economie_transfer_budget_limit;
    /// Posts a transaction atomically with exact balance and audit effects.
    pub fn create_transaction(&self, input: NewTransaction) -> Result<String> => economie_create_transaction;
    /// Edits member-controlled transaction facts through exact corrections.
    pub fn edit_transaction(&self, input: EditTransaction) -> Result<()> => economie_edit_transaction;
    /// Deletes a transaction through exact reversal audit rows and a tombstone.
    pub fn delete_transaction(&self, input: DeleteTransaction) -> Result<()> => economie_delete_transaction;
    /// Records member-confirmed reconciliation truth.
    pub fn reconcile_account(&self, input: ReconcileAccount) -> Result<i64> => economie_reconcile_account;
    /// Creates a recurring rule.
    pub fn create_recurring_rule(&self, input: NewRecurringRule) -> Result<String> => economie_create_recurring_rule;
    /// Edits a recurring rule.
    pub fn edit_recurring_rule(&self, input: EditRecurringRule) -> Result<()> => economie_edit_recurring_rule;
    /// Manually logs one exact due or review-required recurring occurrence.
    pub fn log_recurring_occurrence(&self, input: LogRecurringOccurrence) -> Result<String> => economie_log_recurring_occurrence;
    /// Skips one exact recurring occurrence with durable evidence.
    pub fn skip_recurring_occurrence(&self, input: SkipRecurringOccurrence) -> Result<()> => economie_skip_recurring_occurrence;
    /// Archives a recurring rule without deleting occurrence provenance.
    pub fn archive_recurring_rule(&self, input: ArchiveRecurringRule) -> Result<()> => economie_archive_recurring_rule;
    /// Restores an archived recurring rule in paused state.
    pub fn restore_recurring_rule(&self, input: RestoreRecurringRule) -> Result<()> => economie_restore_recurring_rule;
    /// Processes due exact recurring occurrences under deterministic automation.
    pub fn process_due_recurring(&self, input: ProcessDueRecurring) -> Result<RecurringAutomationReport> => economie_process_due_recurring;
    /// Sets per-rule deterministic automation.
    pub fn set_recurring_automation(&self, input: SetRecurringAutomation) -> Result<()> => economie_set_recurring_automation;
    /// Activates or pauses a recurring rule.
    pub fn set_recurring_active(&self, input: SetRecurringActive) -> Result<()> => economie_set_recurring_active;
}

/// Re-export the entry type for adapters needing the filter vocabulary.
pub use crate::economie::EntryType as EconomieEntryType;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::economie::{AccountType, EntryType};

    #[test]
    fn facade_serializes_product_calls_across_threads() {
        let core = std::sync::Arc::new(EconomieCore::open_in_memory(&[7_u8; 32]).unwrap());
        let account = core
            .create_account(NewAccount {
                operation_id: "op-facade-account".into(),
                name: "Chequing".into(),
                account_type: AccountType::Chequing,
                currency: "CAD".into(),
                opening_balance_minor: 5_000,
                credit_limit_minor: 0,
                now_ms: 1_700_000_000_000,
                timezone: "America/Toronto".into(),
            })
            .unwrap();
        let category = core
            .create_category(NewCategory {
                operation_id: "op-facade-category".into(),
                name: "Groceries".into(),
                icon_key: "basket".into(),
                color_key: "green".into(),
                currency: "CAD".into(),
                now_ms: 1_700_000_000_000,
            })
            .unwrap();
        core.create_transaction(NewTransaction {
            operation_id: "op-facade-transaction".into(),
            title: "Groceries".into(),
            amount_minor: 1_000,
            currency: "CAD".into(),
            entry_type: EntryType::Expense,
            account_id: Some(account),
            category_id: Some(category),
            mood_tag: None,
            note: None,
            occurred_on: "2025-12-20".into(),
            occurred_at_ms: None,
            transfer_to_account_id: None,
            transfer_to_amount_minor: None,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            reconciliation_account_id: None,
            now_ms: 1_766_300_000_000,
            timezone: "America/Toronto".into(),
        })
        .unwrap();
        std::thread::scope(|scope| {
            for _ in 0..4 {
                let core = std::sync::Arc::clone(&core);
                scope.spawn(move || {
                    assert_eq!(core.accounts().unwrap().len(), 1);
                    assert_eq!(core.categories().unwrap().len(), 2);
                });
            }
        });
        let page = core
            .transaction_page(TransactionPageInput {
                page_size: 10,
                cursor: None,
                start_on: None,
                end_on: None,
                account_id: None,
                category_id: None,
                entry_type: None,
                mood_tag: None,
                tax_review: None,
                search_text: None,
            })
            .unwrap();
        assert_eq!(page.rows.len(), 1);
        assert!(page.next_cursor.is_none());
    }
}
