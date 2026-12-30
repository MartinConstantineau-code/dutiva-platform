//! Reproducible deterministic-versus-model evidence harness for Économie's
//! bounded AI spending insight. It uses a fresh encrypted in-memory vault,
//! fixed exact ledger facts, a caller-supplied member-owned endpoint and fixed
//! EN/FR generation requests. A successful run means the endpoint's output
//! passed the same deterministic grounding/safety validator used by the app;
//! semantic quality is reviewed from the recorded JSON, not inferred here.

use dutiva_core::economie::{
    AccountType, EntryType, MoodTag, NewAccount, NewCategory, NewTransaction, SetBudgetAllocation,
};
use dutiva_core::economie_activity::{ActivityPaceInput, ActivitySummaryInput};
use dutiva_core::economie_ai::{AiConsentInput, AiEndpointInput, AiExecutionMode, AiInsightInput};
use dutiva_core::economie_facade::EconomieCore;
use serde_json::json;

const NOW_MS: i64 = 1_798_622_000_000;
const TIMEZONE: &str = "America/Toronto";

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let endpoint = std::env::var("ECONOMIE_AI_EVAL_ENDPOINT")
        .unwrap_or_else(|_| "http://127.0.0.1:48931/v1".to_owned());
    let model =
        std::env::var("ECONOMIE_AI_EVAL_MODEL").unwrap_or_else(|_| "economie-eval-qwen".to_owned());
    let core = EconomieCore::open_in_memory(&[11_u8; 32])?;
    seed(&core)?;
    core.ai_set_endpoint(AiEndpointInput {
        url: endpoint.clone(),
        model: model.clone(),
        key: None,
        now_ms: NOW_MS,
    })?;
    core.ai_set_consent(AiConsentInput {
        mode: AiExecutionMode::OwnEndpoint,
        consented: true,
        now_ms: NOW_MS,
    })?;

    let deterministic = json!({
        "activity_summary": core.activity_summary(ActivitySummaryInput {
            start_on: None,
            end_on: None,
            currency: "CAD".into(),
        })?,
        "activity_pace": core.activity_pace(ActivityPaceInput {
            now_ms: NOW_MS,
            timezone: TIMEZONE.into(),
            currency: "CAD".into(),
        })?,
    });
    let mut model_runs = Vec::new();
    for language in ["en", "fr"] {
        let report = core.ai_generate_insight(AiInsightInput {
            operation_id: format!("op-ai-eval-{language}"),
            now_ms: NOW_MS,
            timezone: TIMEZONE.into(),
            language: language.into(),
        })?;
        model_runs.push(json!({"language": language, "validated_report": report}));
    }
    println!(
        "{}",
        serde_json::to_string_pretty(&json!({
            "purpose": "deterministic facts beside endpoint-generated interpretations for manual EN/FR quality review",
            "endpoint": endpoint,
            "model": model,
            "fixture_now_ms": NOW_MS,
            "fixture_timezone": TIMEZONE,
            "deterministic_baseline": deterministic,
            "model_runs": model_runs,
        }))?
    );
    Ok(())
}

fn seed(core: &EconomieCore) -> Result<(), Box<dyn std::error::Error>> {
    let account = core.create_account(NewAccount {
        operation_id: "op-ai-eval-account".into(),
        name: "Everyday".into(),
        account_type: AccountType::Chequing,
        currency: "CAD".into(),
        opening_balance_minor: 250_000,
        credit_limit_minor: 0,
        now_ms: NOW_MS,
        timezone: TIMEZONE.into(),
    })?;
    let groceries = core.create_category(NewCategory {
        operation_id: "op-ai-eval-groceries".into(),
        name: "Groceries".into(),
        icon_key: "basket".into(),
        color_key: "green".into(),
        currency: "CAD".into(),
        now_ms: NOW_MS,
    })?;
    let fun = core.create_category(NewCategory {
        operation_id: "op-ai-eval-fun".into(),
        name: "Fun".into(),
        icon_key: "spark".into(),
        color_key: "violet".into(),
        currency: "CAD".into(),
        now_ms: NOW_MS,
    })?;
    for (operation_id, category, limit) in [
        ("op-ai-eval-budget-groceries", &groceries, 12_000),
        ("op-ai-eval-budget-fun", &fun, 4_000),
    ] {
        core.set_budget_allocation(SetBudgetAllocation {
            operation_id: operation_id.into(),
            category_id: category.clone(),
            effective_month: "2026-12".into(),
            limit_minor: Some(limit),
            now_ms: NOW_MS,
        })?;
    }
    for (index, title, amount, category, mood, note, day) in [
        (
            1,
            "Weekly market",
            8_420,
            &groceries,
            MoodTag::Planned,
            Some("stocked the kitchen"),
            "2026-12-27",
        ),
        (
            2,
            "Late-night snacks",
            1_895,
            &fun,
            MoodTag::Impulse,
            Some("after a stressful shift"),
            "2026-12-28",
        ),
        (
            3,
            "Coffee with a friend",
            725,
            &fun,
            MoodTag::Treat,
            None,
            "2026-12-29",
        ),
    ] {
        core.create_transaction(NewTransaction {
            operation_id: format!("op-ai-eval-transaction-{index}"),
            title: title.into(),
            amount_minor: amount,
            currency: "CAD".into(),
            entry_type: EntryType::Expense,
            account_id: Some(account.clone()),
            category_id: Some(category.clone()),
            mood_tag: Some(mood),
            note: note.map(str::to_owned),
            occurred_on: day.into(),
            occurred_at_ms: None,
            transfer_to_account_id: None,
            transfer_to_amount_minor: None,
            reconciliation_account_id: None,
            is_pre_tax_income: false,
            is_tax_deductible: false,
            tax_category: None,
            now_ms: NOW_MS,
            timezone: TIMEZONE.into(),
        })?;
    }
    Ok(())
}
