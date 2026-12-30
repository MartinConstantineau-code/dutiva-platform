//! Économie's product surface (ADR-0031): the accountless exact-money
//! ledger, deterministic recurring automation, encrypted logical backup and
//! exact CSV export. It adapts the owned `dutiva_core::EconomieCore`; no rule
//! lives here.

use crate::api::core::{Failure, FailureKind};
use flutter_rust_bridge::frb;
use std::path::Path;
use zeroize::Zeroize;

use dutiva_core::economie_facade::EconomieCore as DutivaEconomieCore;

// flutter_rust_bridge's mirrors let this adapter use the facade's own
// records without copying or reimplementing their rules.
pub use dutiva_core::economie::{
    Account, AccountSummary, AccountType, AmountEvaluation, ArchiveAccount, ArchiveCategory,
    ArchiveRecurringRule, ArchiveVisibility, ArchivedAccountBalance, BudgetMonthRow,
    BudgetTransferReport, Cadence, Category, DeleteTransaction, EditAccount, EditCategory,
    EditRecurringRule, EditTransaction, EntryType, LogRecurringOccurrence, MoodTag, NewAccount,
    NewCategory, NewRecurringRule, NewTransaction, ProcessDueRecurring, ReconcileAccount,
    ReconciliationRow, RecurringAutomationReport, RecurringReviewItem, RecurringRuleRow,
    RestoreAccount, RestoreCategory, RestoreRecurringRule, SetBudgetAllocation, SetRecurringActive,
    SetRecurringAutomation, SkipRecurringOccurrence, TaxReviewFilter, TransactionPage,
    TransactionPageInput, TransactionRow, TransferBudgetLimit,
};
pub use dutiva_core::economie_activity::{
    ActivityBucketPace, ActivityBucketSummary, ActivityMonthSummary, ActivityMoodPace,
    ActivityMoodSummary, ActivityPaceInput, ActivityPaceMeasure, ActivityPaceReport,
    ActivitySummaryInput, ActivitySummaryReport, ActivityTotalSummary,
};
pub use dutiva_core::economie_ai::{
    AiAffordabilityStance, AiConsentInput, AiConsentState, AiCredentialState, AiEndpointInput,
    AiEndpointNetwork, AiEndpointReport, AiExecutionMode, AiInsightInput, AiInsightObservation,
    AiInsightReport, AiSettingsReport,
};
pub use dutiva_core::economie_backup::{
    ArtifactOutcome, ArtifactReceipt, BackupPreviewReport, BackupRestoreReport,
    BackupVaultRelation, CsvExportInput, CsvLanguage, GeneratedArtifact, MarkArtifactInput,
    RestoreBackupInput,
};

#[frb(mirror(AccountType))]
pub enum _AccountType {
    Chequing,
    CreditCard,
    Savings,
    Cash,
}

#[frb(mirror(EntryType))]
pub enum _EntryType {
    Expense,
    Refund,
    Income,
    Transfer,
}

#[frb(mirror(MoodTag))]
pub enum _MoodTag {
    Planned,
    Essential,
    Treat,
    Impulse,
}

#[frb(mirror(Cadence))]
pub enum _Cadence {
    Weekly,
    Biweekly,
    SemiMonthly,
    Monthly,
}

#[frb(mirror(ArchiveVisibility))]
pub enum _ArchiveVisibility {
    Active,
    Archived,
    All,
}

#[frb(mirror(ArtifactOutcome))]
pub enum _ArtifactOutcome {
    Saved,
    Shared,
    Discarded,
    SaveFailed,
}

#[frb(mirror(TaxReviewFilter))]
pub enum _TaxReviewFilter {
    Flagged,
    Unflagged,
}

#[frb(mirror(BackupVaultRelation))]
pub enum _BackupVaultRelation {
    FreshTarget,
    SameVault,
    DifferentVault,
}

#[frb(mirror(CsvLanguage))]
pub enum _CsvLanguage {
    English,
    French,
}

#[frb(mirror(AiExecutionMode))]
pub enum _AiExecutionMode {
    Device,
    OwnEndpoint,
}

#[frb(mirror(AiConsentState))]
pub enum _AiConsentState {
    NotGiven,
    Given,
}

#[frb(mirror(AiCredentialState))]
pub enum _AiCredentialState {
    Absent,
    Present,
}

#[frb(mirror(AiEndpointNetwork))]
pub enum _AiEndpointNetwork {
    Private,
    Cloud,
}

#[frb(mirror(AiAffordabilityStance))]
pub enum _AiAffordabilityStance {
    InsufficientEvidence,
    Cautious,
    Pressure,
    Comfortable,
}

#[frb(mirror(AiConsentInput))]
pub struct _AiConsentInput {
    pub mode: AiExecutionMode,
    pub consented: bool,
    pub now_ms: i64,
}

#[frb(mirror(AiEndpointInput))]
pub struct _AiEndpointInput {
    pub url: String,
    pub model: String,
    pub key: Option<String>,
    pub now_ms: i64,
}

#[frb(mirror(AiEndpointReport))]
pub struct _AiEndpointReport {
    pub url: String,
    pub host: String,
    pub model: String,
    pub credential_state: AiCredentialState,
    pub network: AiEndpointNetwork,
}

#[frb(mirror(AiSettingsReport))]
pub struct _AiSettingsReport {
    pub device_consent: AiConsentState,
    pub own_endpoint_consent: AiConsentState,
    pub endpoint: Option<AiEndpointReport>,
    pub validated_generation_count: i64,
    pub last_validated_at_ms: Option<i64>,
}

#[frb(mirror(AiInsightInput))]
pub struct _AiInsightInput {
    pub operation_id: String,
    pub now_ms: i64,
    pub timezone: String,
    pub language: String,
}

#[frb(mirror(AiInsightObservation))]
pub struct _AiInsightObservation {
    pub text: String,
    pub evidence_keys: Vec<String>,
}

#[frb(mirror(AiInsightReport))]
pub struct _AiInsightReport {
    pub headline: String,
    pub observations: Vec<AiInsightObservation>,
    pub affordability_stance: AiAffordabilityStance,
    pub execution_mode: AiExecutionMode,
    pub model: String,
    pub endpoint_host: String,
    pub context_hash: String,
    pub generated_at_ms: i64,
}

#[frb(mirror(ArchivedAccountBalance))]
pub struct _ArchivedAccountBalance {
    pub account_id: String,
    pub name: String,
    pub account_type: AccountType,
    pub currency: String,
    pub balance_minor: i64,
}

#[frb(mirror(AccountSummary))]
pub struct _AccountSummary {
    pub liquid_cash_minor: i64,
    pub savings_minor: i64,
    pub credit_card_owed_minor: i64,
    pub payoff_reserve_minor: i64,
    pub shortfall_minor: i64,
    pub net_spendable_cash_minor: i64,
    pub archived_nonzero_balances: Vec<ArchivedAccountBalance>,
}

#[frb(mirror(NewAccount))]
pub struct _NewAccount {
    pub operation_id: String,
    pub name: String,
    pub account_type: AccountType,
    pub currency: String,
    pub opening_balance_minor: i64,
    pub credit_limit_minor: i64,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(EditAccount))]
pub struct _EditAccount {
    pub operation_id: String,
    pub account_id: String,
    pub name: String,
    pub credit_limit_minor: i64,
    pub now_ms: i64,
}

#[frb(mirror(Account))]
pub struct _Account {
    pub id: String,
    pub name: String,
    pub account_type: AccountType,
    pub currency: String,
    pub balance_minor: i64,
    pub credit_limit_minor: i64,
    pub archived_at_ms: Option<i64>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

#[frb(mirror(ArchiveAccount))]
pub struct _ArchiveAccount {
    pub operation_id: String,
    pub account_id: String,
    pub now_ms: i64,
}

#[frb(mirror(ArchiveCategory))]
pub struct _ArchiveCategory {
    pub operation_id: String,
    pub category_id: String,
    pub now_ms: i64,
}

#[frb(mirror(RestoreAccount))]
pub struct _RestoreAccount {
    pub operation_id: String,
    pub account_id: String,
    pub now_ms: i64,
}

#[frb(mirror(RestoreCategory))]
pub struct _RestoreCategory {
    pub operation_id: String,
    pub category_id: String,
    pub now_ms: i64,
}

#[frb(mirror(NewCategory))]
pub struct _NewCategory {
    pub operation_id: String,
    pub name: String,
    pub icon_key: String,
    pub color_key: String,
    pub currency: String,
    pub now_ms: i64,
}

#[frb(mirror(EditCategory))]
pub struct _EditCategory {
    pub operation_id: String,
    pub category_id: String,
    pub name: String,
    pub icon_key: String,
    pub color_key: String,
    pub now_ms: i64,
}

#[frb(mirror(Category))]
pub struct _Category {
    pub id: String,
    pub name: Option<String>,
    pub semantic_key: Option<String>,
    pub icon_key: String,
    pub color_key: String,
    pub currency: String,
    pub archived_at_ms: Option<i64>,
}

#[frb(mirror(SetBudgetAllocation))]
pub struct _SetBudgetAllocation {
    pub operation_id: String,
    pub category_id: String,
    pub effective_month: String,
    pub limit_minor: Option<i64>,
    pub now_ms: i64,
}

#[frb(mirror(TransferBudgetLimit))]
pub struct _TransferBudgetLimit {
    pub operation_id: String,
    pub source_category_id: String,
    pub target_category_id: String,
    pub effective_month: String,
    pub amount_minor: i64,
    pub now_ms: i64,
}

#[frb(mirror(BudgetTransferReport))]
pub struct _BudgetTransferReport {
    pub source_limit_minor: i64,
    pub target_limit_minor: i64,
}

#[frb(mirror(BudgetMonthRow))]
pub struct _BudgetMonthRow {
    pub category_id: String,
    pub category_name: Option<String>,
    pub allocation_present: bool,
    pub allocation_minor: Option<i64>,
    pub net_use_minor: i64,
}

#[frb(mirror(NewTransaction))]
pub struct _NewTransaction {
    pub operation_id: String,
    pub title: String,
    pub amount_minor: i64,
    pub currency: String,
    pub entry_type: EntryType,
    pub account_id: Option<String>,
    pub category_id: Option<String>,
    pub mood_tag: Option<MoodTag>,
    pub note: Option<String>,
    pub occurred_on: String,
    pub occurred_at_ms: Option<i64>,
    pub transfer_to_account_id: Option<String>,
    pub transfer_to_amount_minor: Option<i64>,
    pub reconciliation_account_id: Option<String>,
    pub is_pre_tax_income: bool,
    pub is_tax_deductible: bool,
    pub tax_category: Option<String>,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(TransactionRow))]
pub struct _TransactionRow {
    pub id: String,
    pub title: String,
    pub amount_minor: i64,
    pub currency: String,
    pub category_id: Option<String>,
    pub mood_tag: Option<String>,
    pub note: Option<String>,
    pub occurred_on: String,
    pub occurred_at_ms: Option<i64>,
    pub entry_type: EntryType,
    pub account_id: Option<String>,
    pub account_delta_minor: Option<i64>,
    pub transfer_to_account_id: Option<String>,
    pub transfer_to_account_delta_minor: Option<i64>,
    pub reconciliation_adjustment: bool,
    pub reconciliation_account_id: Option<String>,
    pub recurring_rule_id: Option<String>,
    pub recurring_period_key: Option<String>,
    pub is_pre_tax_income: bool,
    pub is_tax_deductible: bool,
    pub tax_category: Option<String>,
    pub created_at_ms: i64,
}

#[frb(mirror(TransactionPageInput))]
pub struct _TransactionPageInput {
    pub page_size: u32,
    pub cursor: Option<String>,
    pub start_on: Option<String>,
    pub end_on: Option<String>,
    pub account_id: Option<String>,
    pub category_id: Option<String>,
    pub entry_type: Option<EntryType>,
    pub mood_tag: Option<String>,
    pub tax_review: Option<TaxReviewFilter>,
    pub search_text: Option<String>,
}

#[frb(mirror(ActivitySummaryInput))]
pub struct _ActivitySummaryInput {
    pub start_on: Option<String>,
    pub end_on: Option<String>,
    pub currency: String,
}

#[frb(mirror(ActivityTotalSummary))]
pub struct _ActivityTotalSummary {
    pub expense_minor: i64,
    pub refund_minor: i64,
    pub net_expense_minor: i64,
    pub income_minor: i64,
    pub transaction_count: i64,
}

#[frb(mirror(ActivityBucketSummary))]
pub struct _ActivityBucketSummary {
    pub category_id: Option<String>,
    pub expense_minor: i64,
    pub refund_minor: i64,
    pub net_expense_minor: i64,
    pub transaction_count: i64,
}

#[frb(mirror(ActivityMoodSummary))]
pub struct _ActivityMoodSummary {
    pub mood_tag: Option<String>,
    pub expense_minor: i64,
    pub transaction_count: i64,
}

#[frb(mirror(ActivityMonthSummary))]
pub struct _ActivityMonthSummary {
    pub month: String,
    pub expense_minor: i64,
    pub refund_minor: i64,
    pub net_expense_minor: i64,
    pub income_minor: i64,
    pub transaction_count: i64,
}

#[frb(mirror(ActivitySummaryReport))]
pub struct _ActivitySummaryReport {
    pub start_on: Option<String>,
    pub end_on: Option<String>,
    pub currency: String,
    pub total: ActivityTotalSummary,
    pub buckets: Vec<ActivityBucketSummary>,
    pub moods: Vec<ActivityMoodSummary>,
    pub months: Vec<ActivityMonthSummary>,
}

#[frb(mirror(ActivityPaceInput))]
pub struct _ActivityPaceInput {
    pub now_ms: i64,
    pub timezone: String,
    pub currency: String,
}

#[frb(mirror(ActivityPaceMeasure))]
pub struct _ActivityPaceMeasure {
    pub current_expense_minor: i64,
    pub current_refund_minor: i64,
    pub current_net_expense_minor: i64,
    pub current_transaction_count: i64,
    pub previous_expense_minor: i64,
    pub previous_refund_minor: i64,
    pub previous_net_expense_minor: i64,
    pub previous_transaction_count: i64,
    pub net_change_minor: i64,
    pub projected_month_net_expense_minor: i64,
}

#[frb(mirror(ActivityBucketPace))]
pub struct _ActivityBucketPace {
    pub category_id: Option<String>,
    pub measure: ActivityPaceMeasure,
}

#[frb(mirror(ActivityMoodPace))]
pub struct _ActivityMoodPace {
    pub mood_tag: Option<String>,
    pub measure: ActivityPaceMeasure,
}

#[frb(mirror(ActivityPaceReport))]
pub struct _ActivityPaceReport {
    pub month: String,
    pub current_start_on: String,
    pub current_end_on: String,
    pub previous_start_on: String,
    pub previous_end_on: String,
    pub elapsed_days: i64,
    pub days_in_month: i64,
    pub currency: String,
    pub total: ActivityPaceMeasure,
    pub buckets: Vec<ActivityBucketPace>,
    pub moods: Vec<ActivityMoodPace>,
}

#[frb(mirror(TransactionPage))]
pub struct _TransactionPage {
    pub rows: Vec<TransactionRow>,
    pub next_cursor: Option<String>,
}

#[frb(mirror(DeleteTransaction))]
pub struct _DeleteTransaction {
    pub operation_id: String,
    pub transaction_id: String,
    pub now_ms: i64,
}

#[frb(mirror(EditTransaction))]
pub struct _EditTransaction {
    pub operation_id: String,
    pub transaction_id: String,
    pub title: String,
    pub amount_minor: i64,
    pub category_id: Option<String>,
    pub mood_tag: Option<MoodTag>,
    pub note: Option<String>,
    pub occurred_on: String,
    pub occurred_at_ms: Option<i64>,
    pub is_pre_tax_income: bool,
    pub is_tax_deductible: bool,
    pub tax_category: Option<String>,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(ReconcileAccount))]
pub struct _ReconcileAccount {
    pub operation_id: String,
    pub account_id: String,
    pub actual_balance_minor: i64,
    pub reconciled_at_ms: i64,
    pub reconciled_on: String,
    pub now_ms: i64,
}

#[frb(mirror(NewRecurringRule))]
pub struct _NewRecurringRule {
    pub operation_id: String,
    pub title: String,
    pub amount_minor: i64,
    pub currency: String,
    pub entry_type: EntryType,
    pub category_id: Option<String>,
    pub account_id: Option<String>,
    pub cadence: Cadence,
    pub next_due_on: String,
    pub active: bool,
    pub automation_enabled: bool,
    pub anchor_day_of_month: i64,
    pub now_ms: i64,
}

#[frb(mirror(EditRecurringRule))]
pub struct _EditRecurringRule {
    pub operation_id: String,
    pub rule_id: String,
    pub expected_updated_at_ms: i64,
    pub title: String,
    pub amount_minor: i64,
    pub currency: String,
    pub entry_type: EntryType,
    pub category_id: Option<String>,
    pub account_id: Option<String>,
    pub cadence: Cadence,
    pub next_due_on: String,
    pub anchor_day_of_month: i64,
    pub now_ms: i64,
}

#[frb(mirror(ArchiveRecurringRule))]
pub struct _ArchiveRecurringRule {
    pub operation_id: String,
    pub rule_id: String,
    pub now_ms: i64,
}

#[frb(mirror(RestoreRecurringRule))]
pub struct _RestoreRecurringRule {
    pub operation_id: String,
    pub rule_id: String,
    pub now_ms: i64,
}

#[frb(mirror(ProcessDueRecurring))]
pub struct _ProcessDueRecurring {
    pub operation_id: String,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(RecurringReviewItem))]
pub struct _RecurringReviewItem {
    pub rule_id: String,
    pub period_key: String,
    pub reason: String,
}

#[frb(mirror(ReconciliationRow))]
pub struct _ReconciliationRow {
    pub id: String,
    pub account_id: String,
    pub previous_balance_minor: i64,
    pub actual_balance_minor: i64,
    pub difference_minor: i64,
    pub reconciled_at_ms: i64,
    pub reconciled_on: String,
    pub created_at_ms: i64,
}

#[frb(mirror(RecurringAutomationReport))]
pub struct _RecurringAutomationReport {
    pub processed: u32,
    pub logged: u32,
    pub already_recorded: u32,
    pub remaining_due: bool,
    pub transaction_ids: Vec<String>,
    pub review_items: Vec<RecurringReviewItem>,
}

#[frb(mirror(RecurringRuleRow))]
pub struct _RecurringRuleRow {
    pub id: String,
    pub title: String,
    pub amount_minor: i64,
    pub currency: String,
    pub entry_type: EntryType,
    pub category_id: Option<String>,
    pub account_id: Option<String>,
    pub cadence: Cadence,
    pub next_due_on: String,
    pub active: bool,
    pub automation_enabled: bool,
    pub anchor_day_of_month: i64,
    pub updated_at_ms: i64,
    pub archived_at_ms: Option<i64>,
}

#[frb(mirror(LogRecurringOccurrence))]
pub struct _LogRecurringOccurrence {
    pub operation_id: String,
    pub rule_id: String,
    pub period_key: String,
    pub expected_updated_at_ms: i64,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(SkipRecurringOccurrence))]
pub struct _SkipRecurringOccurrence {
    pub operation_id: String,
    pub rule_id: String,
    pub period_key: String,
    pub expected_updated_at_ms: i64,
    pub now_ms: i64,
    pub timezone: String,
}

#[frb(mirror(SetRecurringAutomation))]
pub struct _SetRecurringAutomation {
    pub operation_id: String,
    pub rule_id: String,
    pub automation_enabled: bool,
    pub now_ms: i64,
}

#[frb(mirror(SetRecurringActive))]
pub struct _SetRecurringActive {
    pub operation_id: String,
    pub rule_id: String,
    pub active: bool,
    pub now_ms: i64,
}

#[frb(mirror(AmountEvaluation))]
pub struct _AmountEvaluation {
    pub exact: bool,
    pub exact_minor: Option<i64>,
    pub rounded_minor: Option<i64>,
    pub exact_text: String,
}

#[frb(mirror(GeneratedArtifact))]
pub struct _GeneratedArtifact {
    pub artifact_id: String,
    pub bytes: Vec<u8>,
    pub size_bytes: u64,
    pub sha256: String,
}

#[frb(mirror(RestoreBackupInput))]
pub struct _RestoreBackupInput {
    pub operation_id: String,
    pub passphrase: String,
    pub bytes: Vec<u8>,
    pub allow_vault_merge: bool,
    pub now_ms: i64,
}

#[frb(mirror(BackupRestoreReport))]
pub struct _BackupRestoreReport {
    pub artifact_id: String,
    pub inserted_rows: u32,
    pub identical_rows: u32,
    pub adopted_vault_identity: bool,
    pub merged_different_vault: bool,
}

#[frb(mirror(BackupPreviewReport))]
pub struct _BackupPreviewReport {
    pub size_bytes: u64,
    pub sha256: String,
    pub relation: BackupVaultRelation,
    pub insertable_rows: u32,
    pub identical_rows: u32,
    pub conflicting_rows: u32,
    pub tombstoned_rows: u32,
    pub requires_merge_confirmation: bool,
    pub first_conflict_table: Option<String>,
}

#[frb(mirror(MarkArtifactInput))]
pub struct _MarkArtifactInput {
    pub operation_id: String,
    pub artifact_id: String,
    pub outcome: ArtifactOutcome,
    pub error_code: Option<String>,
    pub now_ms: i64,
}

#[frb(mirror(ArtifactReceipt))]
pub struct _ArtifactReceipt {
    pub id: String,
    pub artifact_id: String,
    pub artifact_kind: String,
    pub event_kind: String,
    pub size_bytes: Option<u64>,
    pub sha256: Option<String>,
    pub period_start_on: Option<String>,
    pub period_end_on: Option<String>,
    pub error_code: Option<String>,
    pub created_at_ms: i64,
}

#[frb(mirror(CsvExportInput))]
pub struct _CsvExportInput {
    pub start_on: Option<String>,
    pub end_on: Option<String>,
    pub language: CsvLanguage,
    pub now_ms: i64,
}

/// The Économie product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct EconomieCore(DutivaEconomieCore);

impl EconomieCore {
    /// Opens or creates Économie's encrypted accountless product vault.
    pub fn open(db_path: String, key: Vec<u8>) -> Result<Self, Failure> {
        let mut key = key;
        if key.len() != 32 {
            key.zeroize();
            return Err(Failure::of(FailureKind::StoreLocked));
        }
        let mut key_bytes = [0_u8; 32];
        key_bytes.copy_from_slice(&key);
        key.zeroize();
        let result = DutivaEconomieCore::open(Path::new(&db_path), &key_bytes);
        key_bytes.zeroize();
        result.map(Self).map_err(Into::into)
    }

    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        DutivaEconomieCore::restore_vault_snapshot(Path::new(&db_path), &bytes).map_err(Into::into)
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The device zone's IANA name, when the platform exposes one.
    pub fn device_timezone() -> Option<String> {
        DutivaEconomieCore::device_timezone()
    }

    /// The member-local civil date for an instant in an explicit IANA timezone.
    pub fn civil_date(now_ms: i64, timezone: String) -> Result<String, Failure> {
        Ok(DutivaEconomieCore::civil_date(now_ms, &timezone)?)
    }

    /// The first monthly due date on or after the member-local current civil date.
    pub fn next_monthly_due_on(
        now_ms: i64,
        timezone: String,
        anchor_day: i64,
    ) -> Result<String, Failure> {
        Ok(DutivaEconomieCore::next_monthly_due_on(
            now_ms, &timezone, anchor_day,
        )?)
    }

    /// Parses signed member-entered decimal text into exact minor units.
    pub fn parse_signed_amount_minor(
        text: String,
        minor_unit_exponent: u32,
    ) -> Result<i64, Failure> {
        Ok(DutivaEconomieCore::parse_signed_amount_minor(
            &text,
            minor_unit_exponent,
        )?)
    }

    /// Parses non-negative member-entered decimal text into exact minor units.
    pub fn parse_nonnegative_amount_minor(
        text: String,
        minor_unit_exponent: u32,
    ) -> Result<i64, Failure> {
        Ok(DutivaEconomieCore::parse_nonnegative_amount_minor(
            &text,
            minor_unit_exponent,
        )?)
    }

    /// Parses plain member-entered amount text into exact minor units.
    pub fn parse_amount_minor(text: String, minor_unit_exponent: u32) -> Result<i64, Failure> {
        Ok(DutivaEconomieCore::parse_amount_minor(
            &text,
            minor_unit_exponent,
        )?)
    }

    /// Evaluates one member-entered amount expression exactly.
    pub fn evaluate_amount_expression(
        expression: String,
        minor_unit_exponent: u32,
    ) -> Result<AmountEvaluation, Failure> {
        Ok(DutivaEconomieCore::evaluate_amount_expression(
            &expression,
            minor_unit_exponent,
        )?)
    }

    /// Evaluates one exact amount-entry helper.
    pub fn evaluate_amount_helper(
        expression: String,
        helper: String,
        minor_unit_exponent: u32,
    ) -> Result<AmountEvaluation, Failure> {
        Ok(DutivaEconomieCore::evaluate_amount_helper(
            &expression,
            &helper,
            minor_unit_exponent,
        )?)
    }

    pub fn create_account(&self, input: NewAccount) -> Result<String, Failure> {
        Ok(self.0.create_account(input)?)
    }
    pub fn accounts(&self) -> Result<Vec<Account>, Failure> {
        Ok(self.0.accounts()?)
    }
    pub fn accounts_visible(&self, visibility: ArchiveVisibility) -> Result<Vec<Account>, Failure> {
        Ok(self.0.accounts_visible(visibility)?)
    }
    pub fn account_summary(&self) -> Result<AccountSummary, Failure> {
        Ok(self.0.account_summary()?)
    }
    pub fn edit_account(&self, input: EditAccount) -> Result<(), Failure> {
        Ok(self.0.edit_account(input)?)
    }
    pub fn archive_account(&self, input: ArchiveAccount) -> Result<(), Failure> {
        Ok(self.0.archive_account(input)?)
    }
    pub fn restore_account(&self, input: RestoreAccount) -> Result<(), Failure> {
        Ok(self.0.restore_account(input)?)
    }

    pub fn create_category(&self, input: NewCategory) -> Result<String, Failure> {
        Ok(self.0.create_category(input)?)
    }
    pub fn categories(&self) -> Result<Vec<Category>, Failure> {
        Ok(self.0.categories()?)
    }
    pub fn categories_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<Category>, Failure> {
        Ok(self.0.categories_visible(visibility)?)
    }
    pub fn edit_category(&self, input: EditCategory) -> Result<(), Failure> {
        Ok(self.0.edit_category(input)?)
    }
    pub fn archive_category(&self, input: ArchiveCategory) -> Result<(), Failure> {
        Ok(self.0.archive_category(input)?)
    }
    pub fn restore_category(&self, input: RestoreCategory) -> Result<(), Failure> {
        Ok(self.0.restore_category(input)?)
    }

    pub fn set_budget_allocation(&self, input: SetBudgetAllocation) -> Result<String, Failure> {
        Ok(self.0.set_budget_allocation(input)?)
    }
    pub fn transfer_budget_limit(
        &self,
        input: TransferBudgetLimit,
    ) -> Result<BudgetTransferReport, Failure> {
        Ok(self.0.transfer_budget_limit(input)?)
    }
    pub fn budget_month(
        &self,
        month: String,
        currency: String,
    ) -> Result<Vec<BudgetMonthRow>, Failure> {
        Ok(self.0.budget_month(&month, &currency)?)
    }

    pub fn create_transaction(&self, input: NewTransaction) -> Result<String, Failure> {
        Ok(self.0.create_transaction(input)?)
    }
    pub fn edit_transaction(&self, input: EditTransaction) -> Result<(), Failure> {
        Ok(self.0.edit_transaction(input)?)
    }
    pub fn delete_transaction(&self, input: DeleteTransaction) -> Result<(), Failure> {
        Ok(self.0.delete_transaction(input)?)
    }
    pub fn recent_transactions(&self, limit: u32) -> Result<Vec<TransactionRow>, Failure> {
        Ok(self.0.recent_transactions(limit)?)
    }
    pub fn transaction_page(
        &self,
        input: TransactionPageInput,
    ) -> Result<TransactionPage, Failure> {
        Ok(self.0.transaction_page(input)?)
    }
    pub fn activity_summary(
        &self,
        input: ActivitySummaryInput,
    ) -> Result<ActivitySummaryReport, Failure> {
        Ok(self.0.activity_summary(input)?)
    }
    pub fn activity_pace(&self, input: ActivityPaceInput) -> Result<ActivityPaceReport, Failure> {
        Ok(self.0.activity_pace(input)?)
    }
    pub fn ai_settings(&self) -> Result<AiSettingsReport, Failure> {
        Ok(self.0.ai_settings()?)
    }
    pub fn ai_set_consent(&self, input: AiConsentInput) -> Result<(), Failure> {
        Ok(self.0.ai_set_consent(input)?)
    }
    pub fn ai_set_endpoint(&self, input: AiEndpointInput) -> Result<(), Failure> {
        Ok(self.0.ai_set_endpoint(input)?)
    }
    pub fn ai_clear_endpoint(&self, now_ms: i64) -> Result<(), Failure> {
        Ok(self.0.ai_clear_endpoint(now_ms)?)
    }
    pub fn ai_generate_insight(&self, input: AiInsightInput) -> Result<AiInsightReport, Failure> {
        Ok(self.0.ai_generate_insight(input)?)
    }
    pub fn reconcile_account(&self, input: ReconcileAccount) -> Result<i64, Failure> {
        Ok(self.0.reconcile_account(input)?)
    }
    pub fn reconciliations(
        &self,
        account_id: String,
        limit: u32,
    ) -> Result<Vec<ReconciliationRow>, Failure> {
        Ok(self.0.reconciliations(&account_id, limit)?)
    }

    pub fn create_recurring_rule(&self, input: NewRecurringRule) -> Result<String, Failure> {
        Ok(self.0.create_recurring_rule(input)?)
    }
    pub fn edit_recurring_rule(&self, input: EditRecurringRule) -> Result<(), Failure> {
        Ok(self.0.edit_recurring_rule(input)?)
    }
    pub fn log_recurring_occurrence(
        &self,
        input: LogRecurringOccurrence,
    ) -> Result<String, Failure> {
        Ok(self.0.log_recurring_occurrence(input)?)
    }
    pub fn skip_recurring_occurrence(&self, input: SkipRecurringOccurrence) -> Result<(), Failure> {
        Ok(self.0.skip_recurring_occurrence(input)?)
    }
    pub fn recurring_rules(&self) -> Result<Vec<RecurringRuleRow>, Failure> {
        Ok(self.0.recurring_rules()?)
    }
    pub fn recurring_rules_visible(
        &self,
        visibility: ArchiveVisibility,
    ) -> Result<Vec<RecurringRuleRow>, Failure> {
        Ok(self.0.recurring_rules_visible(visibility)?)
    }
    pub fn recurring_review_items(&self) -> Result<Vec<RecurringReviewItem>, Failure> {
        Ok(self.0.recurring_review_items()?)
    }
    pub fn process_due_recurring(
        &self,
        input: ProcessDueRecurring,
    ) -> Result<RecurringAutomationReport, Failure> {
        Ok(self.0.process_due_recurring(input)?)
    }
    pub fn archive_recurring_rule(&self, input: ArchiveRecurringRule) -> Result<(), Failure> {
        Ok(self.0.archive_recurring_rule(input)?)
    }
    pub fn restore_recurring_rule(&self, input: RestoreRecurringRule) -> Result<(), Failure> {
        Ok(self.0.restore_recurring_rule(input)?)
    }
    pub fn set_recurring_automation(&self, input: SetRecurringAutomation) -> Result<(), Failure> {
        Ok(self.0.set_recurring_automation(input)?)
    }
    pub fn set_recurring_active(&self, input: SetRecurringActive) -> Result<(), Failure> {
        Ok(self.0.set_recurring_active(input)?)
    }

    pub fn export_backup(
        &self,
        mut passphrase: String,
        now_ms: i64,
    ) -> Result<GeneratedArtifact, Failure> {
        let result = self.0.export_backup(&passphrase, now_ms);
        passphrase.zeroize();
        Ok(result?)
    }
    pub fn preview_backup(
        &self,
        mut passphrase: String,
        bytes: Vec<u8>,
    ) -> Result<BackupPreviewReport, Failure> {
        let result = self.0.preview_backup(&passphrase, &bytes);
        passphrase.zeroize();
        Ok(result?)
    }
    pub fn restore_backup(
        &self,
        input: RestoreBackupInput,
    ) -> Result<BackupRestoreReport, Failure> {
        Ok(self.0.restore_backup(input)?)
    }
    pub fn export_csv(&self, input: CsvExportInput) -> Result<GeneratedArtifact, Failure> {
        Ok(self.0.export_csv(input)?)
    }
    pub fn mark_artifact(&self, input: MarkArtifactInput) -> Result<(), Failure> {
        Ok(self.0.mark_artifact(input)?)
    }
    pub fn artifact_receipts(&self) -> Result<Vec<ArtifactReceipt>, Failure> {
        Ok(self.0.artifact_receipts()?)
    }
    pub fn erase_local_data(&self) -> Result<(), Failure> {
        Ok(self.0.erase_local_data()?)
    }
}
