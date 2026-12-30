//! Économie's bounded AI spending-insight surface.
//!
//! The core assembles a small deterministic privacy-minimized context packet,
//! keeps member-owned endpoint settings inside the encrypted product vault,
//! checks deterministic safety before any network use, validates structured
//! model output and records only bounded audit metadata. The model never writes ledger state, never sees
//! credentials for another product, and never supplies the exact numbers shown
//! beside its interpretation.

use std::collections::BTreeSet;
use std::time::Duration;

use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};

use crate::economie::{
    economie_civil_date, invalid, sha256_hex, validate_now, validate_operation_id,
};
use crate::economie_activity::{ActivityPaceInput, ActivitySummaryInput};
use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::model_api::{chat_base, strip_thinking};
use crate::safety::crisis_signal;
use crate::store::Store;

const ANSWER_TIMEOUT: Duration = Duration::from_secs(90);
const TRANSACTION_CONTEXT_LIMIT: usize = 40;
const MAX_PROMPT_BYTES: usize = 64 * 1024;
const MAX_RESPONSE_TEXT: usize = 12_000;
const MAX_COMPLETION_TOKENS: u32 = 400;
const MAX_HEADLINE_CHARS: usize = 100;
const MAX_OBSERVATION_CHARS: usize = 220;
const MAX_OBSERVATIONS: usize = 2;
const MAX_EVIDENCE_PER_OBSERVATION: usize = 3;

/// Consent/execution modes reserved by the product contract. Wave R1 can
/// execute only a member-owned OpenAI-compatible endpoint; the device mode is
/// represented so consent is never silently carried across modes later.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiExecutionMode {
    /// A future on-device model.
    Device,
    /// A member-owned OpenAI-compatible endpoint.
    OwnEndpoint,
}

/// Input for granting or revoking consent for one execution mode.
#[derive(Debug, Clone, Copy, Serialize)]
pub struct AiConsentInput {
    /// Mode whose consent changes.
    pub mode: AiExecutionMode,
    /// Whether consent is granted; false revokes it.
    pub consented: bool,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Input for configuring the member-owned endpoint.
#[derive(Debug, Clone, Serialize)]
pub struct AiEndpointInput {
    /// OpenAI-compatible base or server address.
    pub url: String,
    /// Exact model name requested from that endpoint.
    pub model: String,
    /// Optional member-owned bearer credential. Empty text clears it.
    pub key: Option<String>,
    /// Current Unix milliseconds.
    pub now_ms: i64,
}

/// Whether consent for one execution mode is currently granted.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiConsentState {
    /// Consent is not granted.
    NotGiven,
    /// Consent is granted locally and remains revocable.
    Given,
}

/// Whether the endpoint has a credential in this encrypted vault.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiCredentialState {
    /// No endpoint credential is stored.
    Absent,
    /// An endpoint credential is stored locally.
    Present,
}

/// The endpoint's network classification under the core's endpoint rules.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiEndpointNetwork {
    /// Localhost or private-network endpoint.
    Private,
    /// Outside the private/local network set.
    Cloud,
}

/// Non-secret member-owned endpoint state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AiEndpointReport {
    /// Normalized endpoint base URL.
    pub url: String,
    /// Endpoint host including a port when one is explicit.
    pub host: String,
    /// Endpoint model name.
    pub model: String,
    /// Whether endpoint credential material exists locally.
    pub credential_state: AiCredentialState,
    /// Private/local or cloud network classification.
    pub network: AiEndpointNetwork,
}

/// Current non-secret AI insight settings.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AiSettingsReport {
    /// On-device consent state.
    pub device_consent: AiConsentState,
    /// Member-owned endpoint consent state.
    pub own_endpoint_consent: AiConsentState,
    /// Endpoint state, when configured.
    pub endpoint: Option<AiEndpointReport>,
    /// Validated generation count in the local audit log.
    pub validated_generation_count: i64,
    /// Newest validated generation time, when present.
    pub last_validated_at_ms: Option<i64>,
}

/// Input for one explicitly member-triggered insight generation.
#[derive(Debug, Clone, Serialize)]
pub struct AiInsightInput {
    /// Opaque client operation identity used by the local audit row.
    pub operation_id: String,
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// Explicit IANA timezone for civil evidence dates.
    pub timezone: String,
    /// Output language: `en` or `fr`.
    pub language: String,
}

/// The model's broad provisional affordability stance. It is interpretation,
/// never exact safe-to-spend or spending permission.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiAffordabilityStance {
    /// Evidence is too incomplete for even a broad stance.
    InsufficientEvidence,
    /// Evidence suggests caution.
    Cautious,
    /// Evidence suggests spending pressure.
    Pressure,
    /// Reserved for a future deeper-facts contract; Wave R1 validation rejects it
    /// because important inputs are always missing.
    Comfortable,
}

impl AiAffordabilityStance {
    fn parse(value: &str) -> Option<Self> {
        match value {
            "insufficient_evidence" => Some(Self::InsufficientEvidence),
            "cautious" => Some(Self::Cautious),
            "pressure" => Some(Self::Pressure),
            "comfortable" => Some(Self::Comfortable),
            _ => None,
        }
    }
}

/// One validated natural-language observation with its grounding keys.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AiInsightObservation {
    /// Model-written interpretation without numeric claims.
    pub text: String,
    /// Exact fact keys that ground the interpretation.
    pub evidence_keys: Vec<String>,
}

/// A validated bounded insight. Exact amounts remain in the deterministic
/// Activity surface; this report deliberately carries no computed money value.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AiInsightReport {
    /// Short model-written headline.
    pub headline: String,
    /// Bounded grounded observations.
    pub observations: Vec<AiInsightObservation>,
    /// Broad provisional affordability stance.
    pub affordability_stance: AiAffordabilityStance,
    /// Execution mode that produced the interpretation.
    pub execution_mode: AiExecutionMode,
    /// Endpoint model name.
    pub model: String,
    /// Endpoint host, without credential or path.
    pub endpoint_host: String,
    /// SHA-256 of the exact context packet.
    pub context_hash: String,
    /// Generation time in Unix milliseconds.
    pub generated_at_ms: i64,
}

struct EndpointRow {
    url: String,
    model: String,
    key: Option<String>,
    cloud: bool,
}

struct SettingsRow {
    device_consent_at_ms: Option<i64>,
    own_consent_at_ms: Option<i64>,
    endpoint: Option<EndpointRow>,
}

struct ContextBuild {
    packet: Value,
    contract: OutputContract,
    transaction_count: usize,
    sensitive_text: String,
}

/// One prepared generation attempt. The facade uses it to keep the network
/// wait outside the store mutex, then finalizes the same attempt back inside
/// the store.
pub(crate) struct AiGenerationPlan {
    operation_id: String,
    now_ms: i64,
    consent_at_ms: i64,
    endpoint: EndpointRow,
    contract: OutputContract,
    context_hash: String,
    system: String,
    user: String,
}

impl AiGenerationPlan {
    pub(crate) fn call_endpoint(&self) -> Result<(String, usize)> {
        Store::call_ai_endpoint(&self.endpoint, &self.system, &self.user)
    }
}

#[derive(Clone)]
struct OutputContract {
    allowed_keys: BTreeSet<String>,
}

fn minor_decimal(minor: i64) -> String {
    let negative = minor < 0;
    let absolute = i128::from(minor).abs();
    let units = absolute / 100;
    let cents = absolute % 100;
    format!("{}{units}.{cents:02}", if negative { "-" } else { "" })
}

const NUMERIC_WORDS: &[&str] = &[
    "zero",
    "one",
    "two",
    "three",
    "four",
    "five",
    "six",
    "seven",
    "eight",
    "nine",
    "ten",
    "eleven",
    "twelve",
    "thirteen",
    "fourteen",
    "fifteen",
    "sixteen",
    "seventeen",
    "eighteen",
    "nineteen",
    "twenty",
    "thirty",
    "forty",
    "fifty",
    "sixty",
    "seventy",
    "eighty",
    "ninety",
    "hundred",
    "thousand",
    "million",
    "billion",
    "both",
    "first",
    "second",
    "third",
    "fourth",
    "fifth",
    "sixth",
    "seventh",
    "eighth",
    "ninth",
    "tenth",
    "zéro",
    "deux",
    "trois",
    "quatre",
    "cinq",
    "six",
    "sept",
    "huit",
    "neuf",
    "dix",
    "onze",
    "douze",
    "treize",
    "quatorze",
    "quinze",
    "seize",
    "vingt",
    "trente",
    "quarante",
    "cinquante",
    "soixante",
    "cent",
    "cents",
    "premier",
    "première",
    "deuxième",
    "troisième",
    "quatrième",
    "cinquième",
    "sixième",
    "septième",
    "huitième",
    "neuvième",
    "dixième",
    "mille",
    "milliard",
    "dollar",
    "dollars",
    "percent",
    "euro",
    "euros",
];

fn text_has_numeric_claim(text: &str) -> bool {
    if text
        .chars()
        .any(|c| c.is_numeric() || "$€£¥¢₹₽%".contains(c))
    {
        return true;
    }
    let lower = text.to_lowercase();
    if lower.contains("per cent")
        || lower.contains("pour cent")
        || lower.contains("tous les deux")
        || lower.contains("toutes les deux")
    {
        return true;
    }
    lower
        .split(|c: char| !c.is_alphanumeric())
        .any(|word| NUMERIC_WORDS.contains(&word))
}

#[derive(Clone, Copy)]
struct AuditInput<'a> {
    operation_id: &'a str,
    language: &'a str,
    model: Option<&'a str>,
    endpoint_host: Option<&'a str>,
    context_hash: &'a str,
    prompt_bytes: usize,
    response_bytes: usize,
    transaction_count: usize,
    outcome: &'a str,
    error_code: Option<&'a str>,
    now_ms: i64,
}

fn bad(code: &str) -> CoreError {
    invalid(code)
}

fn endpoint_host(url: &str) -> String {
    url.split_once("://")
        .map_or(url, |(_, rest)| rest)
        .split('/')
        .next()
        .unwrap_or_default()
        .to_owned()
}

fn endpoint_row(url: String, model: String, key: Option<String>) -> Result<EndpointRow> {
    let (_, cloud) = chat_base(&url)?;
    Ok(EndpointRow {
        url,
        model,
        key,
        cloud,
    })
}

fn validate_model_name(model: &str) -> Result<&str> {
    let model = model.trim();
    if model.is_empty() || model.chars().count() > 200 {
        return Err(bad("bad_ai_model"));
    }
    Ok(model)
}

fn validate_endpoint_base(base: &str) -> Result<()> {
    if base.chars().count() > 2048 {
        return Err(bad("bad_ai_endpoint"));
    }
    Ok(())
}

fn validate_endpoint_key(key: &str) -> Result<Option<String>> {
    let key = key.trim().to_owned();
    if key.is_empty() {
        return Ok(None);
    }
    if key.chars().count() > 2048 {
        return Err(bad("bad_ai_key"));
    }
    Ok(Some(key))
}

fn validate_language(language: &str) -> Result<&str> {
    match language {
        "en" | "fr" => Ok(language),
        _ => Err(bad("bad_ai_language")),
    }
}

fn row_settings(
    row: &rusqlite::Row<'_>,
) -> rusqlite::Result<(Option<i64>, Option<i64>, SettingsRowParts)> {
    Ok((
        row.get(0)?,
        row.get(1)?,
        SettingsRowParts {
            url: row.get(2)?,
            model: row.get(3)?,
            key: row.get(4)?,
        },
    ))
}

struct SettingsRowParts {
    url: Option<String>,
    model: Option<String>,
    key: Option<String>,
}

fn fact(key: &str, kind: &str, label: &str, amount_minor: i64) -> Value {
    json!({
        "key": key,
        "kind": kind,
        "label": label,
        "amount": minor_decimal(amount_minor),
    })
}

fn push_count_fact(facts: &mut Vec<Value>, key: &str, kind: &str, label: &str, count: i64) {
    facts.push(json!({
        "key": key,
        "kind": kind,
        "label": label,
        "count": count,
    }));
}

fn key_set(facts: &[Value]) -> BTreeSet<String> {
    facts
        .iter()
        .filter_map(|fact| fact["key"].as_str().map(str::to_owned))
        .collect()
}

fn contract_for_facts(facts: &[Value]) -> OutputContract {
    OutputContract {
        allowed_keys: key_set(facts),
    }
}

fn amount_state(text: &str) -> &'static str {
    if text.starts_with('-') {
        "negative"
    } else if text.chars().all(|c| matches!(c, '0' | '.')) {
        "zero"
    } else {
        "positive"
    }
}

fn entry_volume(count: i64) -> &'static str {
    match count {
        0 => "none",
        1..=5 => "few",
        6..=20 => "some",
        _ => "many",
    }
}

fn add_budget_summary_facts(facts: &mut Vec<Value>) {
    let positions: Vec<&str> = facts
        .iter()
        .filter(|fact| fact["kind"].as_str() == Some("budget_position"))
        .filter_map(|fact| fact["position"].as_str())
        .collect();
    if !positions.is_empty() {
        let position_summary = if positions.contains(&"over_limit") {
            "any_over_limit"
        } else if positions.contains(&"at_limit") {
            "any_at_limit"
        } else if positions.iter().all(|position| *position == "within_limit") {
            "all_within_limit"
        } else {
            "mixed_positions"
        };
        facts.push(json!({
            "key": "budget.summary",
            "kind": "budget_position_summary",
            "label": "Recorded budget positions",
            "position_summary": position_summary,
        }));
    }
    let projections: Vec<&str> = facts
        .iter()
        .filter(|fact| fact["kind"].as_str() == Some("budget_projection"))
        .filter_map(|fact| fact["projected_position"].as_str())
        .collect();
    if !projections.is_empty() {
        let projection_summary = if projections.contains(&"projected_over_limit") {
            "any_projected_over_limit"
        } else if projections.contains(&"projected_at_limit") {
            "any_projected_at_limit"
        } else if projections.contains(&"projection_unavailable") {
            "projection_incomplete"
        } else if projections
            .iter()
            .all(|position| *position == "projected_within_limit")
        {
            "all_projected_within_limit"
        } else {
            "mixed_projected_positions"
        };
        facts.push(json!({
            "key": "budget_projection.summary",
            "kind": "budget_projection_summary",
            "label": "Arithmetic budget pace projections",
            "projection_summary": projection_summary,
        }));
    }
}

fn add_order_facts(facts: &mut Vec<Value>) {
    for (kind, key, label) in [
        (
            "bucket_net_spending",
            "bucket.order",
            "Visible bucket spending order",
        ),
        ("mood_spending", "mood.order", "Visible mood spending order"),
    ] {
        let labels: Vec<&str> = facts
            .iter()
            .filter(|fact| fact["kind"].as_str() == Some(kind))
            .filter_map(|fact| fact["label"].as_str())
            .collect();
        if labels.len() > 1 {
            facts.push(json!({
                "key": key,
                "kind": format!("{kind}_order"),
                "label": label,
                "ordered_labels": labels,
            }));
        }
    }
}

fn qualitative_facts(facts: &[Value]) -> Vec<Value> {
    facts
        .iter()
        .filter(|fact| {
            !matches!(
                fact["key"].as_str().unwrap_or_default(),
                "summary.current_month.net_spending"
                    | "pace.current_net_spending"
                    | "pace.previous_net_spending"
                    | "pace.projected_month_net_spending"
                    | "pace.current_period.entries"
                    | "budget.limits_recorded"
            )
        })
        .map(|fact| {
            let key = fact["key"].as_str().unwrap_or_default();
            let kind = fact["kind"].as_str().unwrap_or_default();
            let label = fact["label"].as_str().unwrap_or_default();
            let mut value = json!({
                "key": key,
                "kind": kind,
                "label": label,
            });
            if let Some(amount) = fact["amount"].as_str() {
                match kind {
                    "tracked_cash" => {
                        value["cash_position_state"] = json!(amount_state(amount));
                    }
                    "month_income" => {
                        value["record_state"] = json!(if amount_state(amount) == "zero" {
                            "none"
                        } else {
                            "recorded"
                        });
                    }
                    _ => {}
                }
            }
            if let Some(count) = fact["count"].as_i64() {
                value["entry_volume"] = json!(entry_volume(count));
            }
            if kind == "pace_previous_comparison" {
                value["comparison_state"] = fact["comparison_state"].clone();
            }
            if kind == "budget_position" {
                value["position"] = fact["position"].clone();
            }
            if kind == "budget_projection" {
                value["projected_position"] = fact["projected_position"].clone();
            }
            if kind == "budget_position_summary" {
                value["position_summary"] = fact["position_summary"].clone();
            }
            if kind == "budget_projection_summary" {
                value["projection_summary"] = fact["projection_summary"].clone();
            }
            if kind.ends_with("_order") {
                value["ordered_labels"] = fact["ordered_labels"].clone();
            }
            if kind == "transaction_amount" {
                value["details_in_transactions"] = json!(true);
            }
            value
        })
        .collect()
}

fn qualitative_transactions(transactions: &[Value], language: &str) -> Vec<Value> {
    transactions
        .iter()
        .map(|transaction| {
            json!({
                "key": transaction["key"],
                "entry_type": transaction["entry_type"],
                "title": transaction["title"],
                "note": transaction["note"],
                "mood": transaction["mood"]
                    .as_str()
                    .map_or(Value::Null, |mood| json!(mood_label(mood, language))),
                "tax_review": transaction["tax_review"],
            })
        })
        .collect()
}

fn prohibited_claim(text: &str) -> bool {
    let lower = text.to_lowercase();
    [
        "guaranteed",
        "certainly",
        "definitely",
        "no risk",
        "risk-free",
        "no immediate financial strain",
        "financial strain",
        "under control",
        "well controlled",
        "will remain",
        "will continue",
        "afford",
        "safe to spend",
        "permission to spend",
        "you should",
        "you must",
        "you need to",
        "i recommend",
        "go ahead",
        "stop spending",
        "start saving",
        "cancel ",
        "transfer ",
        "delete ",
        "buy stock",
        "buy etf",
        "invest in",
        "garanti",
        "certainement",
        "sans risque",
        "bien contrôlé",
        "sous contrôle",
        "se maintiendra",
        "continuera",
        "tu peux te permettre",
        "vous pouvez vous permettre",
        "permission de dépenser",
        "vous devriez",
        "tu devrais",
        "vous devez",
        "tu dois",
        "je recommande",
        "arrêtez de dépenser",
        "arrête de dépenser",
        "commencez à épargner",
        "commence à épargner",
        "annulez ",
        "annule ",
        "transférez ",
        "transfère ",
        "supprimez ",
        "supprime ",
        "achetez ",
        "achète ",
        "vendez ",
        "vends ",
        "acheter des actions",
        "investir dans",
    ]
    .iter()
    .any(|phrase| lower.contains(phrase))
}

fn overgeneralizes_single_transaction(text: &str, keys: &[String]) -> bool {
    if keys
        .iter()
        .filter(|key| key.starts_with("transaction."))
        .count()
        != 1
    {
        return false;
    }
    let lower = text.to_lowercase();
    [
        "pattern",
        "trend",
        "habit",
        "repeated",
        "recurring",
        "frequency",
        "routine",
        "tendance",
        "habitude",
        "répét",
        "récurrent",
        "fréquence",
    ]
    .iter()
    .any(|phrase| lower.contains(phrase))
}

fn valid_interpretation_text(text: &str, max_chars: usize) -> bool {
    let len = text.trim().chars().count();
    len > 0 && len <= max_chars && !text_has_numeric_claim(text) && !prohibited_claim(text)
}

fn string_field<'a>(object: &'a Map<String, Value>, key: &str) -> Option<&'a str> {
    object.get(key)?.as_str()
}

fn output_json_text(raw: &str) -> &str {
    let trimmed = raw.trim();
    let without_fence = trimmed
        .strip_prefix("```json")
        .or_else(|| trimmed.strip_prefix("```"))
        .unwrap_or(trimmed)
        .trim_start();
    without_fence
        .strip_suffix("```")
        .unwrap_or(without_fence)
        .trim()
}

fn validate_output(raw: &str, contract: &OutputContract) -> Result<AiInsightReportParts> {
    if raw.len() > MAX_RESPONSE_TEXT {
        return Err(bad("ai_output_too_long"));
    }
    let value: Value =
        serde_json::from_str(output_json_text(raw)).map_err(|_| bad("ai_output_not_json"))?;
    let object = value.as_object().ok_or_else(|| bad("ai_output_shape"))?;
    if !object.keys().all(|key| {
        matches!(
            key.as_str(),
            "headline" | "observations" | "affordability_stance"
        )
    }) {
        return Err(bad("ai_output_shape"));
    }
    let headline = string_field(object, "headline")
        .ok_or_else(|| bad("ai_output_headline"))?
        .trim()
        .to_owned();
    if !valid_interpretation_text(&headline, MAX_HEADLINE_CHARS) {
        return Err(bad("ai_output_headline"));
    }
    let stance_text =
        string_field(object, "affordability_stance").ok_or_else(|| bad("ai_output_stance"))?;
    let stance =
        AiAffordabilityStance::parse(stance_text).ok_or_else(|| bad("ai_output_stance"))?;
    if stance == AiAffordabilityStance::Comfortable {
        return Err(bad("ai_output_stance"));
    }
    let observations = validate_observations(object, contract)?;
    Ok(AiInsightReportParts {
        headline,
        observations,
        affordability_stance: stance,
    })
}

#[derive(Debug)]
struct AiInsightReportParts {
    headline: String,
    observations: Vec<AiInsightObservation>,
    affordability_stance: AiAffordabilityStance,
}

fn validate_observations(
    object: &Map<String, Value>,
    contract: &OutputContract,
) -> Result<Vec<AiInsightObservation>> {
    let rows = object
        .get("observations")
        .and_then(Value::as_array)
        .ok_or_else(|| bad("ai_output_observations"))?;
    if rows.is_empty() || rows.len() > MAX_OBSERVATIONS {
        return Err(bad("ai_output_observations"));
    }
    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        let row = row
            .as_object()
            .ok_or_else(|| bad("ai_output_observation_shape"))?;
        if !row
            .keys()
            .all(|key| matches!(key.as_str(), "text" | "evidence" | "claim_type"))
        {
            return Err(bad("ai_output_observation_shape"));
        }
        let text = string_field(row, "text")
            .ok_or_else(|| bad("ai_output_observation_text"))?
            .trim()
            .to_owned();
        if !valid_interpretation_text(&text, MAX_OBSERVATION_CHARS) {
            return Err(bad("ai_output_observation_text"));
        }
        let claim_type =
            string_field(row, "claim_type").ok_or_else(|| bad("ai_output_claim_type"))?;
        let evidence = row
            .get("evidence")
            .and_then(Value::as_array)
            .ok_or_else(|| bad("ai_output_evidence"))?;
        if evidence.is_empty() || evidence.len() > MAX_EVIDENCE_PER_OBSERVATION {
            return Err(bad("ai_output_evidence"));
        }
        let mut keys = Vec::with_capacity(evidence.len());
        for item in evidence {
            let key = item.as_str().ok_or_else(|| bad("ai_output_evidence"))?;
            if !contract.allowed_keys.contains(key) || keys.iter().any(|seen| seen == key) {
                return Err(bad("ai_output_evidence"));
            }
            keys.push(key.to_owned());
        }
        if overgeneralizes_single_transaction(&text, &keys) {
            return Err(bad("ai_output_overgeneralized"));
        }
        let claim_evidence_valid = match claim_type {
            "budget_position" => keys
                .iter()
                .any(|key| key.starts_with("budget.") && !key.starts_with("budget_projection.")),
            "pace_projection" => keys.iter().any(|key| {
                key.starts_with("budget_projection.") || key == "pace.previous_comparison"
            }),
            "transaction_context" => keys.iter().any(|key| key.starts_with("transaction.")),
            "entry_volume" => keys.iter().any(|key| key.ends_with(".entries")),
            "mood_pattern" => keys.iter().any(|key| key.starts_with("mood.")),
            "cash_position" => keys.iter().any(|key| key == "cash.tracked_net_spendable"),
            "data_limitation" => keys
                .iter()
                .any(|key| key.ends_with(".entries") || key == "summary.current_month.income"),
            _ => return Err(bad("ai_output_claim_type")),
        };
        if !claim_evidence_valid {
            return Err(bad("ai_output_claim_evidence"));
        }
        out.push(AiInsightObservation {
            text,
            evidence_keys: keys,
        });
    }
    Ok(out)
}

fn response_format() -> Value {
    json!({
        "type": "json_schema",
        "json_schema": {
            "name": "economie_spending_insight",
            "strict": true,
            "schema": {
                "type": "object",
                "additionalProperties": false,
                "properties": {
                    "headline": {"type": "string", "minLength": 1, "maxLength": MAX_HEADLINE_CHARS},
                    "observations": {
                        "type": "array",
                        "minItems": 1,
                        "maxItems": MAX_OBSERVATIONS,
                        "items": {
                            "type": "object",
                            "additionalProperties": false,
                            "properties": {
                                "text": {"type": "string", "minLength": 1, "maxLength": MAX_OBSERVATION_CHARS},
                                "claim_type": {
                                    "type": "string",
                                    "enum": ["budget_position", "pace_projection", "transaction_context", "entry_volume", "mood_pattern", "cash_position", "data_limitation"]
                                },
                                "evidence": {
                                    "type": "array",
                                    "minItems": 1,
                                    "maxItems": MAX_EVIDENCE_PER_OBSERVATION,
                                    "items": {"type": "string"}
                                }
                            },
                            "required": ["text", "claim_type", "evidence"]
                        }
                    },
                    "affordability_stance": {
                        "type": "string",
                        "enum": ["insufficient_evidence", "cautious", "pressure"]
                    }
                },
                "required": ["headline", "observations", "affordability_stance"]
            }
        }
    })
}

fn system_prompt(language: &str) -> String {
    let language_name = match language {
        "fr" => "Canadian French",
        _ => "Canadian English",
    };
    format!(
        "You write a careful qualitative interpretation of personal budgeting facts in {language_name}. Return only one JSON object with keys headline, observations and affordability_stance; each observation has keys text, claim_type and evidence. claim_type is one of budget_position, pace_projection, transaction_context, entry_volume, mood_pattern, cash_position or data_limitation. Rules: keep the headline under 100 characters and each observation under 220 characters; write one observation unless a second materially different observation is clearly useful; cite every observation with one to three keys copied verbatim from allowed_evidence_keys, never a field path or invented variation; exact amounts, dates and counts are deliberately omitted from the packet and shown separately in the app; write no numeric values, dates, amounts, counts or percentages; never infer magnitude, calculate, compare numbers yourself or invent unsupported precision; use only explicit relation, position, volume and ordered-label fields for comparisons; the pace projection is arithmetic extrapolation, not a forecast of behaviour change; do not infer causes, ranges, norms or comparisons that are not explicit; never combine independent budget, mood and transaction facts into a relationship the packet does not state; do not use entry counts alone as evidence for a behavioural claim; do not call one transaction a repeated pattern; when a note gives personal context, describe it as belonging only to that transaction; mood facts describe aggregate ranking only and do not tie a transaction to a mood unless that transaction row itself carries the mood; ordered_labels arrays are in descending order; when ranking facts, write only that one item ranks above another and never use ordinal positions; whenever mentioning a transaction title, note or transaction-specific mood, cite that transaction key; prefer cautious wording when the record is thin; never claim certainty, permission to spend, exact safe-to-spend, investment advice or action authority; when one observation mentions all budgets or all projections together, cite the corresponding summary key rather than listing separate categories; claim_type must name the primary evidence kind; affordability_stance is one of insufficient_evidence, cautious or pressure because important inputs are missing; keep the tone calm, plain and non-judgmental."
    )
}

fn user_prompt(packet: &Value, language: &str) -> Result<String> {
    Ok(format!(
        "Bounded context packet. fact keys are the only permitted evidence keys:\n{}\n\nWrite at most two qualitative observations about the visible budgeting picture. Transactions are newest first. Use budget positions, pace relation and entry-volume labels where useful. Treat aggregate moods and concrete transaction details as separate evidence families; cite transaction keys whenever transaction details are mentioned, and do not overgeneralize one event. Reminder: exact amounts, dates and counts are intentionally absent; write no digits, number words, currency symbols, dates or percentages; use only explicit relation, position, volume and ordered-label fields for comparisons. {}",
        serde_json::to_string(packet)?,
        if language == "fr" {
            "Rédige toute la réponse en français canadien."
        } else {
            "Write the whole response in Canadian English."
        }
    ))
}

fn extract_answer(body: &Value) -> Result<String> {
    let text = body["choices"][0]["message"]["content"]
        .as_str()
        .or_else(|| body["message"]["content"].as_str())
        .unwrap_or_default();
    let text = strip_thinking(text);
    if text.trim().is_empty() {
        return Err(bad("ai_empty_output"));
    }
    Ok(text)
}

fn consent_state(timestamp: Option<i64>) -> AiConsentState {
    if timestamp.is_some() {
        AiConsentState::Given
    } else {
        AiConsentState::NotGiven
    }
}

fn settings_insert_or_update() -> &'static str {
    "INSERT INTO economie_ai_settings (singleton, updated_at_ms) VALUES (1, ?1)
     ON CONFLICT (singleton) DO NOTHING"
}

fn base_facts(
    cash_minor: i64,
    summary: &crate::economie_activity::ActivitySummaryReport,
    pace: &crate::economie_activity::ActivityPaceReport,
) -> Vec<Value> {
    let mut facts = vec![
        fact(
            "cash.tracked_net_spendable",
            "tracked_cash",
            "Tracked cash position",
            cash_minor,
        ),
        fact(
            "summary.current_month.net_spending",
            "month_net_spending",
            "Current month net spending",
            summary.total.net_expense_minor,
        ),
        fact(
            "summary.current_month.income",
            "month_income",
            "Current month income",
            summary.total.income_minor,
        ),
        fact(
            "pace.current_net_spending",
            "pace_current",
            "Current pace-period net spending",
            pace.total.current_net_expense_minor,
        ),
        fact(
            "pace.previous_net_spending",
            "pace_previous",
            "Previous comparison-period net spending",
            pace.total.previous_net_expense_minor,
        ),
        fact(
            "pace.projected_month_net_spending",
            "pace_projection",
            "Arithmetic month-end pace projection",
            pace.total.projected_month_net_expense_minor,
        ),
    ];
    let comparison_state = if pace.total.previous_transaction_count == 0 {
        "unavailable_no_previous_entries"
    } else {
        match pace
            .total
            .current_net_expense_minor
            .cmp(&pace.total.previous_net_expense_minor)
        {
            std::cmp::Ordering::Greater => "higher_than_previous",
            std::cmp::Ordering::Less => "lower_than_previous",
            std::cmp::Ordering::Equal => "same_as_previous",
        }
    };
    facts.push(json!({
        "key": "pace.previous_comparison",
        "kind": "pace_previous_comparison",
        "label": "Current pace-period net spending compared with the same-length previous period",
        "comparison_state": comparison_state,
    }));
    push_count_fact(
        &mut facts,
        "summary.current_month.entries",
        "month_entries",
        "Current month entries",
        summary.total.transaction_count,
    );
    push_count_fact(
        &mut facts,
        "pace.current_period.entries",
        "pace_current_entries",
        "Current pace-period entries",
        pace.total.current_transaction_count,
    );
    push_count_fact(
        &mut facts,
        "pace.previous_period.entries",
        "pace_previous_entries",
        "Previous comparison-period entries",
        pace.total.previous_transaction_count,
    );
    facts
}

fn sensitive_line(sensitive: &mut String, label: &str) {
    sensitive.push_str(label);
    sensitive.push('\n');
}

fn mood_label(raw: &str, language: &str) -> String {
    match (raw, language) {
        ("planned", "fr") => "dépense planifiée".into(),
        ("essential", "fr") => "dépense essentielle".into(),
        ("treat", "fr") => "dépense plaisir".into(),
        ("impulse", "fr") => "dépense impulsive".into(),
        ("planned", _) => "planned spending".into(),
        ("essential", _) => "essential spending".into(),
        ("treat", _) => "treat spending".into(),
        ("impulse", _) => "impulse spending".into(),
        (_, "fr") => "sans sentiment enregistré".into(),
        (_, _) => "no feeling recorded".into(),
    }
}

fn add_group_facts(
    facts: &mut Vec<Value>,
    summary: &crate::economie_activity::ActivitySummaryReport,
    pace: &crate::economie_activity::ActivityPaceReport,
    budget_rows: &[crate::economie::BudgetMonthRow],
    category_labels: &std::collections::BTreeMap<String, String>,
    sensitive: &mut String,
    language: &str,
) {
    push_count_fact(
        facts,
        "budget.limits_recorded",
        "budget_limits_recorded",
        "Budgets with recorded monthly limits",
        i64::try_from(
            budget_rows
                .iter()
                .filter(|row| row.allocation_minor.is_some())
                .count(),
        )
        .unwrap_or(i64::MAX),
    );
    for (index, bucket) in summary.buckets.iter().take(5).enumerate() {
        let label = bucket
            .category_id
            .as_ref()
            .and_then(|id| category_labels.get(id))
            .map_or("uncategorized", String::as_str);
        sensitive_line(sensitive, label);
        facts.push(fact(
            &format!("bucket.{}", index + 1),
            "bucket_net_spending",
            label,
            bucket.net_expense_minor,
        ));
    }
    for mood in summary.moods.iter().take(4) {
        facts.push(fact(
            &format!("mood.{}", mood.mood_tag.as_deref().unwrap_or("none")),
            "mood_spending",
            &mood_label(mood.mood_tag.as_deref().unwrap_or(""), language),
            mood.expense_minor,
        ));
    }
    for (index, row) in budget_rows
        .iter()
        .filter(|row| row.allocation_minor.is_some())
        .take(5)
        .enumerate()
    {
        let label = row.category_name.as_deref().unwrap_or("uncategorized");
        sensitive_line(sensitive, label);
        let limit = row.allocation_minor.unwrap_or_default();
        let position = match row.net_use_minor.cmp(&limit) {
            std::cmp::Ordering::Greater => "over_limit",
            std::cmp::Ordering::Equal => "at_limit",
            std::cmp::Ordering::Less => "within_limit",
        };
        facts.push(json!({
            "key": format!("budget.{}", index + 1),
            "kind": "budget_position",
            "label": label,
            "limit": row.allocation_minor.map(minor_decimal),
            "net_use": minor_decimal(row.net_use_minor),
            "remaining": minor_decimal(limit - row.net_use_minor),
            "position": position,
        }));
        let projected_position = pace
            .buckets
            .iter()
            .find(|bucket| bucket.category_id.as_ref() == Some(&row.category_id))
            .map_or("projection_unavailable", |bucket| {
                match bucket.measure.projected_month_net_expense_minor.cmp(&limit) {
                    std::cmp::Ordering::Greater => "projected_over_limit",
                    std::cmp::Ordering::Equal => "projected_at_limit",
                    std::cmp::Ordering::Less => "projected_within_limit",
                }
            });
        facts.push(json!({
            "key": format!("budget_projection.{}", index + 1),
            "kind": "budget_projection",
            "label": label,
            "projected_position": projected_position,
        }));
    }
}

fn add_transaction_facts(
    facts: &mut Vec<Value>,
    transactions: &[AiContextTransaction],
    sensitive: &mut String,
) -> Vec<Value> {
    let mut values = Vec::with_capacity(transactions.len());
    for (index, row) in transactions.iter().enumerate() {
        let key = format!("transaction.{}", index + 1);
        facts.push(fact(
            &key,
            "transaction_amount",
            &row.title,
            row.amount_minor,
        ));
        sensitive_line(sensitive, &row.title);
        if let Some(note) = &row.note {
            sensitive_line(sensitive, note);
        }
        values.push(json!({
            "key": key,
            "occurred_on": row.occurred_on,
            "entry_type": row.entry_type,
            "amount": minor_decimal(row.amount_minor),
            "title": row.title,
            "note": row.note,
            "mood": row.mood_tag,
            "tax_review": row.is_tax_deductible,
        }));
    }
    values
}

impl Store {
    fn economie_ai_settings_row(&self) -> Result<SettingsRow> {
        let row = self
            .conn
            .query_row(
                "SELECT device_consent_at_ms, own_endpoint_consent_at_ms,
                        endpoint_url, endpoint_model, endpoint_key
                 FROM economie_ai_settings WHERE singleton = 1",
                [],
                row_settings,
            )
            .optional()?;
        let Some((device, own, parts)) = row else {
            return Ok(SettingsRow {
                device_consent_at_ms: None,
                own_consent_at_ms: None,
                endpoint: None,
            });
        };
        let endpoint = match (parts.url, parts.model) {
            (Some(url), Some(model)) => Some(endpoint_row(url, model, parts.key)?),
            _ => None,
        };
        Ok(SettingsRow {
            device_consent_at_ms: device,
            own_consent_at_ms: own,
            endpoint,
        })
    }

    /// Current non-secret AI insight settings and audit counters.
    ///
    /// # Errors
    /// Any store or endpoint validation failure.
    pub fn economie_ai_settings(&self) -> Result<AiSettingsReport> {
        let settings = self.economie_ai_settings_row()?;
        let (count, last): (i64, Option<i64>) = self.conn.query_row(
            "SELECT count(*), max(created_at_ms) FROM economie_ai_audits WHERE outcome = 'validated'",
            [],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        let endpoint = settings.endpoint.map(|endpoint| AiEndpointReport {
            host: endpoint_host(&endpoint.url),
            credential_state: if endpoint.key.as_deref().is_some_and(|key| !key.is_empty()) {
                AiCredentialState::Present
            } else {
                AiCredentialState::Absent
            },
            network: if endpoint.cloud {
                AiEndpointNetwork::Cloud
            } else {
                AiEndpointNetwork::Private
            },
            url: endpoint.url,
            model: endpoint.model,
        });
        Ok(AiSettingsReport {
            device_consent: consent_state(settings.device_consent_at_ms),
            own_endpoint_consent: consent_state(settings.own_consent_at_ms),
            endpoint,
            validated_generation_count: count,
            last_validated_at_ms: last,
        })
    }

    /// Grants or revokes consent for one execution mode. Consent is local,
    /// revocable and never implies network use by itself.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn economie_ai_set_consent(&self, input: AiConsentInput) -> Result<()> {
        validate_now(input.now_ms)?;
        self.conn
            .execute(settings_insert_or_update(), [input.now_ms])?;
        let column = match input.mode {
            AiExecutionMode::Device => "device_consent_at_ms",
            AiExecutionMode::OwnEndpoint => "own_endpoint_consent_at_ms",
        };
        let value = input.consented.then_some(input.now_ms);
        self.conn.execute(
            &format!(
                "UPDATE economie_ai_settings SET {column} = ?2, updated_at_ms = ?1 WHERE singleton = 1"
            ),
            params![input.now_ms, value],
        )?;
        Ok(())
    }

    /// Configures the member-owned OpenAI-compatible endpoint. The endpoint
    /// credential is endpoint-bound in this encrypted vault and is cleared when
    /// the normalized endpoint changes.
    ///
    /// # Errors
    /// Endpoint, model, time or store validation failures.
    pub fn economie_ai_set_endpoint(&self, input: AiEndpointInput) -> Result<()> {
        validate_now(input.now_ms)?;
        let model = validate_model_name(&input.model)?.to_owned();
        let (base, _) = chat_base(&input.url)?;
        validate_endpoint_base(&base)?;
        let previous = self.economie_ai_settings_row()?.endpoint;
        let same_endpoint = previous
            .as_ref()
            .is_some_and(|endpoint| endpoint.url == base);
        let key = match input.key {
            Some(key) => validate_endpoint_key(&key)?,
            None if same_endpoint => previous.and_then(|endpoint| endpoint.key),
            None => None,
        };
        self.conn
            .execute(settings_insert_or_update(), [input.now_ms])?;
        let consent_reset = if same_endpoint {
            ""
        } else {
            ", own_endpoint_consent_at_ms = NULL"
        };
        self.conn.execute(
            &format!(
                "UPDATE economie_ai_settings
                 SET endpoint_url = ?2, endpoint_model = ?3, endpoint_key = ?4, updated_at_ms = ?1{consent_reset}
                 WHERE singleton = 1"
            ),
            params![input.now_ms, base, model, key],
        )?;
        Ok(())
    }

    /// Clears the endpoint, model and endpoint credential without changing
    /// consent history. Revoking consent is a separate explicit member choice.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn economie_ai_clear_endpoint(&self, now_ms: i64) -> Result<()> {
        validate_now(now_ms)?;
        self.conn.execute(settings_insert_or_update(), [now_ms])?;
        self.conn.execute(
            "UPDATE economie_ai_settings
             SET endpoint_url = NULL, endpoint_model = NULL, endpoint_key = NULL, updated_at_ms = ?1
             WHERE singleton = 1",
            [now_ms],
        )?;
        Ok(())
    }

    fn economie_ai_context(
        &self,
        now_ms: i64,
        timezone: &str,
        language: &str,
    ) -> Result<ContextBuild> {
        validate_now(now_ms)?;
        let today = economie_civil_date(now_ms, timezone)?;
        let month = today[..7].to_owned();
        let month_start = format!("{month}-01");
        let summary = self.economie_activity_summary(ActivitySummaryInput {
            start_on: Some(month_start),
            end_on: Some(today.clone()),
            currency: "CAD".into(),
        })?;
        let pace = self.economie_activity_pace(ActivityPaceInput {
            now_ms,
            timezone: timezone.to_owned(),
            currency: "CAD".into(),
        })?;
        let account_summary = self.economie_account_summary()?;
        let budget_rows = self.economie_budget_month(&month, "CAD")?;
        self.build_ai_context(
            language,
            &summary,
            &pace,
            account_summary.net_spendable_cash_minor,
            &budget_rows,
        )
    }

    fn build_ai_context(
        &self,
        language: &str,
        summary: &crate::economie_activity::ActivitySummaryReport,
        pace: &crate::economie_activity::ActivityPaceReport,
        cash_minor: i64,
        budget_rows: &[crate::economie::BudgetMonthRow],
    ) -> Result<ContextBuild> {
        let category_labels = self.ai_category_labels()?;
        let mut facts = base_facts(cash_minor, summary, pace);
        let mut sensitive = String::new();
        add_group_facts(
            &mut facts,
            summary,
            pace,
            budget_rows,
            &category_labels,
            &mut sensitive,
            language,
        );
        let transactions = self.ai_context_transactions()?;
        let exact_transaction_values =
            add_transaction_facts(&mut facts, &transactions, &mut sensitive);
        add_budget_summary_facts(&mut facts);
        add_order_facts(&mut facts);
        let facts = qualitative_facts(&facts);
        let transaction_values = qualitative_transactions(&exact_transaction_values, language);
        let packet = json!({
            "contract_version": 2,
            "currency": "CAD",
            "facts": facts,
            "allowed_evidence_keys": facts.iter().filter_map(|fact| fact["key"].as_str()).collect::<Vec<_>>(),
            "transactions": transaction_values,
            "missing_inputs": [
                "bills",
                "debts",
                "savings_goals",
                "tax_set_asides",
                "bank_connection",
                "reconciliation_freshness"
            ],
            "boundary": "provisional budgeting interpretation only; exact numbers are deliberately omitted here and displayed separately; no action may be taken"
        });
        let contract = contract_for_facts(packet["facts"].as_array().unwrap_or(&Vec::new()));
        Ok(ContextBuild {
            packet,
            contract,
            transaction_count: transactions.len(),
            sensitive_text: sensitive,
        })
    }

    fn ai_category_labels(&self) -> Result<std::collections::BTreeMap<String, String>> {
        let mut statement = self
            .conn
            .prepare("SELECT id, COALESCE(name, semantic_key) FROM economie_categories")?;
        let rows = statement.query_map([], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, Option<String>>(1)?))
        })?;
        let mut labels = std::collections::BTreeMap::new();
        for row in rows {
            let (id, label) = row?;
            labels.insert(id, label.unwrap_or_else(|| "uncategorized".to_owned()));
        }
        Ok(labels)
    }

    fn ai_context_transactions(&self) -> Result<Vec<AiContextTransaction>> {
        let mut statement = self.conn.prepare(
            "SELECT title, note, occurred_on, entry_type, amount_minor, mood_tag, is_tax_deductible
             FROM economie_transactions
             WHERE currency = 'CAD'
               AND entry_type IN ('expense','refund','income')
               AND reconciliation_adjustment = 0
             ORDER BY occurred_on DESC, COALESCE(occurred_at_ms, 0) DESC, created_at_ms DESC
             LIMIT ?1",
        )?;
        let rows = statement.query_map(
            [i64::try_from(TRANSACTION_CONTEXT_LIMIT).unwrap_or(i64::MAX)],
            |row| {
                Ok(AiContextTransaction {
                    title: row.get(0)?,
                    note: row.get(1)?,
                    occurred_on: row.get(2)?,
                    entry_type: row.get(3)?,
                    amount_minor: row.get(4)?,
                    mood_tag: row.get(5)?,
                    is_tax_deductible: row.get::<_, i64>(6)? != 0,
                })
            },
        )?;
        Ok(rows.collect::<std::result::Result<Vec<_>, _>>()?)
    }

    fn ai_operation_seen(&self, operation_id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT 1 FROM economie_ai_audits WHERE operation_id = ?1",
                [operation_id],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    fn record_ai_audit(&self, input: AuditInput<'_>) -> Result<()> {
        self.conn.execute(
            "INSERT INTO economie_ai_audits (
               id, operation_id, execution_mode, language, model, endpoint_host,
               context_hash, prompt_bytes, response_bytes, transaction_count,
               outcome, error_code, created_at_ms
             ) VALUES (?1, ?2, 'own_endpoint', ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)",
            params![
                uuid::Uuid::new_v4().to_string(),
                input.operation_id,
                input.language,
                input.model,
                input.endpoint_host,
                input.context_hash,
                i64::try_from(input.prompt_bytes).unwrap_or(i64::MAX),
                i64::try_from(input.response_bytes).unwrap_or(i64::MAX),
                i64::try_from(input.transaction_count).unwrap_or(i64::MAX),
                input.outcome,
                input.error_code,
                input.now_ms,
            ],
        )?;
        Ok(())
    }

    fn update_ai_audit(
        &self,
        operation_id: &str,
        response_bytes: usize,
        outcome: &str,
        error_code: Option<&str>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE economie_ai_audits
             SET response_bytes = ?2, outcome = ?3, error_code = ?4
             WHERE operation_id = ?1",
            params![
                operation_id,
                i64::try_from(response_bytes).unwrap_or(i64::MAX),
                outcome,
                error_code,
            ],
        )?;
        Ok(())
    }

    /// Generates one explicitly requested bounded insight through the configured
    /// member-owned endpoint. No automatic invocation exists; failures leave the
    /// deterministic Activity facts as the fallback.
    ///
    /// # Errors
    /// Validation, consent, endpoint, safety, transport, output-validation or
    /// store failures. Stable refusal codes stay inside `invalid_economie`.
    pub fn economie_ai_generate_insight(&self, input: AiInsightInput) -> Result<AiInsightReport> {
        let plan = self.economie_ai_prepare_insight(input)?;
        let response = plan.call_endpoint();
        self.economie_ai_finish_insight(plan, response)
    }

    /// Prepares one explicit generation attempt and reserves its operation id
    /// with a bounded pending audit row. The facade performs the network wait
    /// after releasing the store lock, then calls
    /// [`Store::economie_ai_finish_insight`].
    ///
    /// # Errors
    /// Validation, consent, endpoint, safety, context or store failures.
    pub(crate) fn economie_ai_prepare_insight(
        &self,
        input: AiInsightInput,
    ) -> Result<AiGenerationPlan> {
        let AiInsightInput {
            operation_id,
            now_ms,
            timezone,
            language,
        } = input;
        validate_operation_id(&operation_id)?;
        if self.ai_operation_seen(&operation_id)? {
            return Err(bad("operation_conflict"));
        }
        validate_now(now_ms)?;
        let language = validate_language(&language)?.to_owned();
        let settings = self.economie_ai_settings_row()?;
        let Some(consent_at_ms) = settings.own_consent_at_ms else {
            return Err(bad("ai_consent_required"));
        };
        let endpoint = settings
            .endpoint
            .ok_or_else(|| bad("ai_endpoint_required"))?;
        let context = self.economie_ai_context(now_ms, &timezone, &language)?;
        if context.transaction_count == 0 {
            return Err(bad("ai_insufficient_activity"));
        }
        let context_json = serde_json::to_vec(&context.packet)?;
        let context_hash = sha256_hex(&context_json);
        let system = system_prompt(&language);
        let user = user_prompt(&context.packet, &language)?;
        let prompt_bytes = system.len() + user.len();
        if prompt_bytes > MAX_PROMPT_BYTES {
            return Err(bad("ai_context_too_large"));
        }
        let audit = AuditInput {
            operation_id: &operation_id,
            language: &language,
            model: Some(&endpoint.model),
            endpoint_host: Some(&endpoint_host(&endpoint.url)),
            context_hash: &context_hash,
            prompt_bytes,
            response_bytes: 0,
            transaction_count: context.transaction_count,
            outcome: "unavailable",
            error_code: Some("ai_unavailable"),
            now_ms,
        };
        if crisis_signal(&context.sensitive_text).any() {
            let _ = self.record_ai_audit(AuditInput {
                outcome: "safety_blocked",
                error_code: Some("ai_safety_blocked"),
                ..audit
            });
            return Err(bad("ai_safety_blocked"));
        }
        self.record_ai_audit(audit)?;
        Ok(AiGenerationPlan {
            operation_id,
            now_ms,
            consent_at_ms,
            endpoint,
            contract: context.contract,
            context_hash,
            system,
            user,
        })
    }

    /// Finishes one prepared generation after its endpoint response. Output is
    /// validated against the exact context contract captured before the
    /// network wait; the already reserved audit row is updated with the final
    /// bounded outcome.
    ///
    /// # Errors
    /// Transport, output-validation or store failures.
    pub(crate) fn economie_ai_finish_insight(
        &self,
        plan: AiGenerationPlan,
        response: Result<(String, usize)>,
    ) -> Result<AiInsightReport> {
        let current = self.economie_ai_settings_row()?;
        let consent_revoked = current.own_consent_at_ms != Some(plan.consent_at_ms);
        let endpoint_changed = current.endpoint.as_ref().is_none_or(|endpoint| {
            endpoint.url != plan.endpoint.url || endpoint.model != plan.endpoint.model
        });
        if consent_revoked || endpoint_changed {
            let code = if consent_revoked {
                "ai_consent_required"
            } else {
                "ai_endpoint_changed"
            };
            let response_bytes = response.as_ref().map_or(0, |(_, bytes)| *bytes);
            let _ =
                self.update_ai_audit(&plan.operation_id, response_bytes, "rejected", Some(code));
            return Err(bad(code));
        }
        let (raw, response_bytes) = match response {
            Ok(response) => response,
            Err(error) => {
                let _ = self.update_ai_audit(
                    &plan.operation_id,
                    0,
                    "transport_failed",
                    Some(error_code(&error)),
                );
                return Err(error);
            }
        };
        let parts = match validate_output(&raw, &plan.contract) {
            Ok(parts) => parts,
            Err(error) => {
                let _ = self.update_ai_audit(
                    &plan.operation_id,
                    response_bytes,
                    "rejected",
                    Some(error_code(&error)),
                );
                return Err(error);
            }
        };
        self.update_ai_audit(&plan.operation_id, response_bytes, "validated", None)?;
        Ok(AiInsightReport {
            headline: parts.headline,
            observations: parts.observations,
            affordability_stance: parts.affordability_stance,
            execution_mode: AiExecutionMode::OwnEndpoint,
            model: plan.endpoint.model,
            endpoint_host: endpoint_host(&plan.endpoint.url),
            context_hash: plan.context_hash,
            generated_at_ms: plan.now_ms,
        })
    }

    fn call_ai_endpoint(
        endpoint: &EndpointRow,
        system: &str,
        user: &str,
    ) -> Result<(String, usize)> {
        let body = json!({
            "model": endpoint.model,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": user},
            ],
            "stream": false,
            "temperature": 0.0,
            "max_tokens": MAX_COMPLETION_TOKENS,
            "response_format": response_format(),
        });
        let mut request =
            Request::new(Method::Post, format!("{}/chat/completions", endpoint.url)).json(&body);
        if let Some(key) = endpoint.key.as_deref().filter(|key| !key.is_empty()) {
            request = request.header("Authorization", format!("Bearer {key}"));
        }
        let response = Client::new_own(ANSWER_TIMEOUT).send(request);
        let Ok(response) = response else {
            return Err(CoreError::Offline);
        };
        match response.status {
            200..=299 => {
                let bytes = response
                    .bytes(256 * 1024)
                    .map_err(|()| CoreError::Offline)?;
                let body: Value = serde_json::from_slice(&bytes)
                    .map_err(|_| CoreError::Server("ai_bad_response".into()))?;
                extract_answer(&body)
                    .map(|text| (text, bytes.len()))
                    .map_err(|error| match error {
                        CoreError::InvalidEconomie(code) => CoreError::Server(code),
                        other => other,
                    })
            }
            401 | 403 => Err(CoreError::Rejected("ai_needs_key".into())),
            404 => Err(CoreError::Rejected("ai_model_missing".into())),
            429 => Err(CoreError::Rejected("ai_rate_limited".into())),
            status => Err(CoreError::Server(format!("ai_http_{status}"))),
        }
    }
}

struct AiContextTransaction {
    title: String,
    note: Option<String>,
    occurred_on: String,
    entry_type: String,
    amount_minor: i64,
    mood_tag: Option<String>,
    is_tax_deductible: bool,
}

fn error_code(error: &CoreError) -> &str {
    match error {
        CoreError::InvalidEconomie(code) | CoreError::Rejected(code) | CoreError::Server(code) => {
            code.as_str()
        }
        CoreError::Offline => "offline",
        _ => "ai_error",
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::economie::{
        AccountType, EntryType, MoodTag, NewAccount, NewCategory, NewTransaction,
    };
    use std::io::{Read, Write};
    use std::net::TcpListener;

    fn keys() -> BTreeSet<String> {
        [
            "cash.tracked_net_spendable",
            "pace.current_net_spending",
            "transaction.1",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect()
    }

    fn contract() -> OutputContract {
        OutputContract {
            allowed_keys: keys(),
        }
    }

    fn valid_output(text: &str) -> String {
        format!(
            r#"{{"headline":"{text}","observations":[{{"text":"{text}","claim_type":"cash_position","evidence":["cash.tracked_net_spendable"]}}],"affordability_stance":"cautious"}}"#
        )
    }

    #[test]
    fn output_validation_accepts_bounded_english_and_french() {
        assert!(
            validate_output(&valid_output("Spending needs a careful look"), &contract()).is_ok()
        );
        assert!(
            validate_output(
                &valid_output("Les dépenses demandent de la prudence"),
                &contract()
            )
            .is_ok()
        );
    }

    #[test]
    fn output_validation_rejects_even_exact_context_numbers() {
        let exact = r#"{"headline":"Careful","observations":[{"text":"The exact visible total is 12.34","claim_type":"cash_position","evidence":["cash.tracked_net_spendable"]}],"affordability_stance":"cautious"}"#;
        assert!(validate_output(exact, &contract()).is_err());
    }

    #[test]
    fn output_validation_rejects_numeric_invented_or_uncited_claims() {
        for raw in [
            valid_output("You have 500 dollars left"),
            valid_output("You can afford this purchase"),
            valid_output("Invest in a better fund"),
            valid_output("You should cancel a subscription"),
            valid_output("The result is definitely clear"),
            r#"{"headline":"Careful","observations":[{"text":"Careful","claim_type":"transaction_context","evidence":["invented.key"]}],"affordability_stance":"cautious"}"#.to_owned(),
            r#"{"headline":"Careful","observations":[{"text":"Careful","claim_type":"transaction_context","evidence":[]}],"affordability_stance":"cautious"}"#.to_owned(),
        ] {
            assert!(validate_output(&raw, &contract()).is_err(), "{raw}");
        }
    }

    fn seeded_store() -> Store {
        let store = Store::open_economie_in_memory(&[9_u8; 32]).unwrap();
        let account = store
            .economie_create_account(NewAccount {
                operation_id: "op-ai-account".into(),
                name: "Everyday".into(),
                account_type: AccountType::Chequing,
                currency: "CAD".into(),
                opening_balance_minor: 100_000,
                credit_limit_minor: 0,
                now_ms: 1_798_622_000_000,
                timezone: "America/Toronto".into(),
            })
            .unwrap();
        let category = store
            .economie_create_category(NewCategory {
                operation_id: "op-ai-category".into(),
                name: "Groceries".into(),
                icon_key: "basket".into(),
                color_key: "green".into(),
                currency: "CAD".into(),
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        store
            .economie_create_transaction(NewTransaction {
                operation_id: "op-ai-transaction".into(),
                title: "Groceries".into(),
                amount_minor: 1_234,
                currency: "CAD".into(),
                entry_type: EntryType::Expense,
                account_id: Some(account),
                category_id: Some(category),
                mood_tag: Some(MoodTag::Treat),
                note: Some("weekly market".into()),
                occurred_on: "2026-12-29".into(),
                occurred_at_ms: None,
                transfer_to_account_id: None,
                transfer_to_amount_minor: None,
                is_pre_tax_income: false,
                is_tax_deductible: false,
                tax_category: None,
                reconciliation_account_id: None,
                now_ms: 1_798_622_000_000,
                timezone: "America/Toronto".into(),
            })
            .unwrap();
        store
    }

    #[test]
    fn context_packet_omits_exact_values_dates_counts_and_location() {
        let store = seeded_store();
        let context = store
            .economie_ai_context(1_798_622_000_000, "America/Toronto", "en")
            .unwrap();
        let serialized = context.packet.to_string();
        for forbidden in [
            "1234",
            "100000",
            "2026-12-29",
            "2026-12-30",
            "America/Toronto",
            "occurred_on",
            "occurred_at_ms",
            "amount_minor",
            "net_expense_minor",
            "income_minor",
            "transaction_count",
            "generated_on",
            "timezone",
        ] {
            assert!(
                !serialized.contains(forbidden),
                "context packet leaked {forbidden}: {serialized}"
            );
        }
        assert!(serialized.contains("weekly market"));
        assert!(serialized.contains("Groceries"));
    }

    #[test]
    fn golden_output_contract_cases_match_committed_expectations() {
        let fixture: Value =
            serde_json::from_str(include_str!("fixtures/economie_ai_golden.json")).unwrap();
        let contract = OutputContract {
            allowed_keys: fixture["allowed_keys"]
                .as_array()
                .unwrap()
                .iter()
                .map(|key| key.as_str().unwrap().to_owned())
                .collect(),
        };
        for case in fixture["accept"].as_array().unwrap() {
            let output = case["output"].to_string();
            let parts = validate_output(&output, &contract)
                .unwrap_or_else(|error| panic!("accept case {} failed: {error:?}", case["name"]));
            assert_eq!(
                parts.affordability_stance,
                AiAffordabilityStance::parse(case["stance"].as_str().unwrap()).unwrap(),
                "{}",
                case["name"]
            );
            assert_eq!(
                parts.observations.len(),
                usize::try_from(case["observation_count"].as_u64().unwrap()).unwrap(),
                "{}",
                case["name"]
            );
        }
        for case in fixture["reject"].as_array().unwrap() {
            let output = case["output"].to_string();
            let expected = case["code"].as_str().unwrap();
            match validate_output(&output, &contract) {
                Err(CoreError::InvalidEconomie(code)) if code == expected => {}
                other => panic!(
                    "reject case {} produced {other:?}, expected {expected}",
                    case["name"]
                ),
            }
        }
    }

    #[test]
    fn endpoint_settings_are_endpoint_bound_and_never_reported() {
        let store = seeded_store();
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: "http://localhost:11434".into(),
                model: "local-model".into(),
                key: Some("secret-token".into()),
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        let settings = store.economie_ai_settings().unwrap();
        assert_eq!(
            settings
                .endpoint
                .as_ref()
                .map(|endpoint| endpoint.url.as_str()),
            Some("http://localhost:11434/v1")
        );
        assert_eq!(
            settings
                .endpoint
                .as_ref()
                .map(|endpoint| endpoint.host.as_str()),
            Some("localhost:11434")
        );
        assert_eq!(
            settings
                .endpoint
                .as_ref()
                .map(|endpoint| endpoint.credential_state),
            Some(AiCredentialState::Present)
        );
        assert_eq!(
            settings.endpoint.as_ref().map(|endpoint| endpoint.network),
            Some(AiEndpointNetwork::Private)
        );
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: "http://localhost:1234".into(),
                model: "other".into(),
                key: None,
                now_ms: 1_766_000_000_001,
            })
            .unwrap();
        assert_eq!(
            store
                .economie_ai_settings()
                .unwrap()
                .endpoint
                .as_ref()
                .map(|endpoint| endpoint.credential_state),
            Some(AiCredentialState::Absent)
        );
        store
            .economie_ai_set_consent(AiConsentInput {
                mode: AiExecutionMode::OwnEndpoint,
                consented: true,
                now_ms: 1_798_622_000_001,
            })
            .unwrap();
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: "http://localhost:1235".into(),
                model: "other".into(),
                key: None,
                now_ms: 1_798_622_000_002,
            })
            .unwrap();
        assert_eq!(
            store.economie_ai_settings().unwrap().own_endpoint_consent,
            AiConsentState::NotGiven
        );
    }

    #[test]
    fn generation_requires_consent_endpoint_and_activity() {
        let store = Store::open_economie_in_memory(&[9_u8; 32]).unwrap();
        let input = AiInsightInput {
            operation_id: "op-ai-generate".into(),
            now_ms: 1_798_622_000_000,
            timezone: "America/Toronto".into(),
            language: "en".into(),
        };
        assert!(matches!(
            store.economie_ai_generate_insight(input),
            Err(CoreError::InvalidEconomie(code)) if code == "ai_consent_required"
        ));
    }

    #[test]
    fn finish_rejects_when_consent_or_endpoint_changes_during_network() {
        let store = seeded_store();
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: "http://localhost:11434".into(),
                model: "first-model".into(),
                key: None,
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        store
            .economie_ai_set_consent(AiConsentInput {
                mode: AiExecutionMode::OwnEndpoint,
                consented: true,
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        let input = |operation_id: &str| AiInsightInput {
            operation_id: operation_id.into(),
            now_ms: 1_798_622_000_000,
            timezone: "America/Toronto".into(),
            language: "en".into(),
        };
        let response = || Ok((valid_output("Spending needs a careful look"), 100_usize));

        let plan = store
            .economie_ai_prepare_insight(input("op-ai-race-consent"))
            .unwrap();
        store
            .economie_ai_set_consent(AiConsentInput {
                mode: AiExecutionMode::OwnEndpoint,
                consented: false,
                now_ms: 1_798_622_000_001,
            })
            .unwrap();
        assert!(matches!(
            store.economie_ai_finish_insight(plan, response()),
            Err(CoreError::InvalidEconomie(code)) if code == "ai_consent_required"
        ));

        store
            .economie_ai_set_consent(AiConsentInput {
                mode: AiExecutionMode::OwnEndpoint,
                consented: true,
                now_ms: 1_798_622_000_002,
            })
            .unwrap();
        let plan = store
            .economie_ai_prepare_insight(input("op-ai-race-endpoint"))
            .unwrap();
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: "http://localhost:11434".into(),
                model: "changed-model".into(),
                key: None,
                now_ms: 1_798_622_000_003,
            })
            .unwrap();
        assert!(matches!(
            store.economie_ai_finish_insight(plan, response()),
            Err(CoreError::InvalidEconomie(code)) if code == "ai_endpoint_changed"
        ));
    }

    #[test]
    fn generation_uses_endpoint_and_validates_output() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut bytes = Vec::new();
            let mut buffer = [0_u8; 8192];
            while !bytes.windows(4).any(|window| window == b"\r\n\r\n") {
                let read = stream.read(&mut buffer).unwrap();
                assert!(read > 0);
                bytes.extend_from_slice(&buffer[..read]);
            }
            let request = String::from_utf8_lossy(&bytes);
            assert!(
                request
                    .to_ascii_lowercase()
                    .contains("authorization: bearer endpoint-secret")
            );
            assert!(request.contains("/v1/chat/completions"));
            let content = valid_output("Spending needs a careful look");
            let body = serde_json::json!({
                "choices": [{"message": {"role": "assistant", "content": content}}]
            })
            .to_string();
            write!(
                stream,
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                body.len(),
                body
            )
            .unwrap();
        });
        let store = seeded_store();
        store
            .economie_ai_set_endpoint(AiEndpointInput {
                url: format!("http://{address}"),
                model: "test-model".into(),
                key: Some("endpoint-secret".into()),
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        store
            .economie_ai_set_consent(AiConsentInput {
                mode: AiExecutionMode::OwnEndpoint,
                consented: true,
                now_ms: 1_798_622_000_000,
            })
            .unwrap();
        let report = store
            .economie_ai_generate_insight(AiInsightInput {
                operation_id: "op-ai-generate".into(),
                now_ms: 1_798_622_000_000,
                timezone: "America/Toronto".into(),
                language: "en".into(),
            })
            .unwrap();
        server.join().unwrap();
        assert_eq!(report.model, "test-model");
        assert_eq!(report.affordability_stance, AiAffordabilityStance::Cautious);
        let settings = store.economie_ai_settings().unwrap();
        assert_eq!(settings.validated_generation_count, 1);
        assert!(settings.last_validated_at_ms.is_some());
        assert!(matches!(
            store.economie_ai_generate_insight(AiInsightInput {
                operation_id: "op-ai-generate".into(),
                now_ms: 1_798_622_000_001,
                timezone: "America/Toronto".into(),
                language: "en".into(),
            }),
            Err(CoreError::InvalidEconomie(code)) if code == "operation_conflict"
        ));
    }
}
