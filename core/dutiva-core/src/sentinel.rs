//! Dutiva Sentinel's estate (ADR-0024): an organization's register of what
//! it owns, the checks that watch it, and what the server found, cached on
//! the device and synced as HR's, Press's and Ops's records are.
//!
//! - **The door:** claim any invitation waiting for this email, read the
//!   member's organizations, or create one (self-serve; its creator is its
//!   owner). Leaving keeps the last owner.
//! - **The book:** assets, checks, watch items, attestations, risk-accepts,
//!   control assessments and a finding's triage are written here and sent
//!   through the per-row revision outbox (only the columns a member may
//!   write leave the device); findings, their history, verification,
//!   address proofs, posture marks, runs, the probe log, the intel feed and
//!   the control catalogue are the server's, read on every sync.
//! - **The rules** (`ENGINE.md`, as ADR-0024 amends it): an identifier's
//!   canonical form, the probe gate, the finding lifecycle a person may
//!   move, the expiry windows, the severity ramp and posture bands, a
//!   check's scope, and what only an owner or admin may change. The server
//!   holds the same rules and decides (RLS and guard triggers): this is so
//!   the app says why before it asks.
//!
//! Sentinel detects and reports; nothing here changes anything outside its
//! own database, and nothing here writes a verdict.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::remote::Session;
use crate::store::{Store, hex};

pub use dutiva_types::sentinel::{
    SentinelAddressProof, SentinelCheckParams, SentinelFindingEvent, SentinelGate, SentinelImport,
    SentinelIntelItem, SentinelPostureMark, SentinelProbeRun, SentinelScope, SentinelStackItem,
    SentinelSweepRun, SentinelVerification,
};

const ACTIVE_ORG: &str = "sentinel_active_organization";

/// A verification challenge's life (`VERIFY_TOKEN_TTL_HOURS`).
pub const SENTINEL_VERIFY_TTL_HOURS: i64 = 48;
/// How long an address proof lets tier 2 reach that address.
pub const SENTINEL_PROOF_DAYS: i64 = 30;
/// An attestation's longest life (`ATTESTATION_TTL_DAYS`).
pub const SENTINEL_ATTESTATION_DAYS: i64 = 90;
/// A risk-accept's longest life (`RISK_ACCEPT_MAX_DAYS`).
pub const SENTINEL_RISK_ACCEPT_MAX_DAYS: i64 = 365;
/// How near its end an attestation or risk-accept counts as expiring.
pub const SENTINEL_EXPIRING_DAYS: i64 = 14;
/// The most ports an asset's probe policy declares.
pub const SENTINEL_MAX_PORTS: usize = 64;
/// No sweep run inside this many hours: the heartbeat is late
/// (`AGENT_RUN_STALE_MS`, 26 h).
pub const SENTINEL_STALE_RUN_HOURS: i64 = 26;

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidSentinel(code.to_owned())
}

/// A row deleted on this device, waiting for the server to delete it too.
pub(crate) const DELETED: &str = "_deleted";
/// Durable identity of this exact local mutation, never sent as row data.
const OP_ID: &str = "_op_id";
/// The authoritative row last read beside a conflicted local copy. It stays
/// device-local and is removed once the conflict is resolved.
pub(crate) const SERVER_BODY: &str = "_server_body";
/// Whether the conflicted local mutation was a delete. The visible row is
/// restored while the conflict waits, so this bit preserves the member's
/// intent without sending it as row data.
pub(crate) const CONFLICT_DELETE: &str = "_conflict_delete";

pub(crate) fn is_deleted(v: &Value) -> bool {
    v.get(DELETED).and_then(Value::as_bool) == Some(true)
}

fn bad_managed_status() -> CoreError {
    invalid("bad_managed_status")
}

fn managed_string<'a>(obj: &'a serde_json::Map<String, Value>, key: &str) -> Result<&'a str> {
    obj.get(key)
        .and_then(Value::as_str)
        .ok_or_else(bad_managed_status)
}

fn managed_optional_string(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> Result<Option<String>> {
    match obj.get(key) {
        Some(Value::String(value)) => Ok(Some(value.clone())),
        Some(Value::Null) => Ok(None),
        _ => Err(bad_managed_status()),
    }
}

fn managed_uuid(value: String) -> Result<String> {
    if Uuid::parse_str(&value).is_ok_and(|id| id.to_string() == value) {
        Ok(value)
    } else {
        Err(bad_managed_status())
    }
}

fn managed_time(value: Option<String>) -> Result<Option<String>> {
    match value {
        Some(value) if OffsetDateTime::parse(&value, &Rfc3339).is_ok() => Ok(Some(value)),
        None => Ok(None),
        _ => Err(bad_managed_status()),
    }
}

const MANAGED_STATUS_KEYS: [&str; 8] = [
    "enrollable",
    "offboarded",
    "enrollment_state",
    "enrollment_id",
    "enrollment_expires_at",
    "invitation_state",
    "invitation_id",
    "invitation_expires_at",
];

fn managed_enrollment_status_value(value: &Value) -> Result<SentinelManagedEnrollmentStatus> {
    let obj = value.as_object().ok_or_else(bad_managed_status)?;
    if obj.len() != MANAGED_STATUS_KEYS.len()
        || MANAGED_STATUS_KEYS
            .iter()
            .any(|key| !obj.contains_key(*key))
    {
        return Err(bad_managed_status());
    }
    let enrollable = obj
        .get("enrollable")
        .and_then(Value::as_bool)
        .ok_or_else(bad_managed_status)?;
    let offboarded = obj
        .get("offboarded")
        .and_then(Value::as_bool)
        .ok_or_else(bad_managed_status)?;
    let enrollment_state = managed_string(obj, "enrollment_state")?.to_owned();
    if !matches!(
        enrollment_state.as_str(),
        "none" | "active" | "expired" | "revoked"
    ) {
        return Err(bad_managed_status());
    }
    let invitation_state = managed_string(obj, "invitation_state")?.to_owned();
    if !matches!(
        invitation_state.as_str(),
        "none" | "outstanding" | "expired" | "withdrawn" | "consumed"
    ) {
        return Err(bad_managed_status());
    }
    let enrollment_id = managed_optional_string(obj, "enrollment_id")?;
    let enrollment_expires_at =
        managed_time(managed_optional_string(obj, "enrollment_expires_at")?)?;
    let invitation_id = managed_optional_string(obj, "invitation_id")?;
    let invitation_expires_at =
        managed_time(managed_optional_string(obj, "invitation_expires_at")?)?;
    if enrollment_state == "active" {
        if enrollment_id.is_none() || enrollment_expires_at.is_none() {
            return Err(bad_managed_status());
        }
    } else if enrollment_id.is_some() || enrollment_expires_at.is_some() {
        return Err(bad_managed_status());
    }
    if invitation_state == "outstanding" {
        if invitation_id.is_none() || invitation_expires_at.is_none() {
            return Err(bad_managed_status());
        }
    } else if invitation_id.is_some() || invitation_expires_at.is_some() {
        return Err(bad_managed_status());
    }
    Ok(SentinelManagedEnrollmentStatus {
        enrollable,
        offboarded,
        enrollment_state,
        enrollment_id: enrollment_id.map(managed_uuid).transpose()?,
        enrollment_expires_at,
        invitation_state,
        invitation_id: invitation_id.map(managed_uuid).transpose()?,
        invitation_expires_at,
    })
}

const MANAGED_EXECUTION_STATUS_KEYS: [&str; 3] = [
    "organization_id",
    "managed_execution_paused",
    "managed_execution_paused_at_epoch_microseconds",
];

fn managed_execution_status_value(
    value: &Value,
    organization_id: &str,
) -> Result<SentinelManagedExecutionStatus> {
    let obj = value.as_object().ok_or_else(bad_managed_status)?;
    if obj.len() != MANAGED_EXECUTION_STATUS_KEYS.len()
        || MANAGED_EXECUTION_STATUS_KEYS
            .iter()
            .any(|key| !obj.contains_key(*key))
    {
        return Err(bad_managed_status());
    }
    if managed_uuid(managed_string(obj, "organization_id")?.to_owned())? != organization_id {
        return Err(bad_managed_status());
    }
    let paused = obj
        .get("managed_execution_paused")
        .and_then(Value::as_bool)
        .ok_or_else(bad_managed_status)?;
    let paused_at = match obj.get("managed_execution_paused_at_epoch_microseconds") {
        Some(Value::Null) => None,
        Some(value) => Some(
            value
                .as_i64()
                .or_else(|| value.as_u64().and_then(|n| i64::try_from(n).ok()))
                .filter(|n| *n >= 0)
                .ok_or_else(bad_managed_status)?,
        ),
        None => return Err(bad_managed_status()),
    };
    if paused != paused_at.is_some() {
        return Err(bad_managed_status());
    }
    Ok(SentinelManagedExecutionStatus {
        paused,
        paused_at_epoch_microseconds: paused_at,
    })
}

fn managed_input_uuid(value: &str) -> Result<&str> {
    if Uuid::parse_str(value).is_ok() {
        Ok(value)
    } else {
        Err(invalid("not_found"))
    }
}

fn managed_invitation_value(value: &Value) -> Result<SentinelManagedInvitation> {
    let obj = value.as_object().ok_or_else(bad_managed_status)?;
    if obj.len() != 2 || !obj.contains_key("invitation") || !obj.contains_key("token") {
        return Err(bad_managed_status());
    }
    let id = managed_uuid(managed_string(obj, "invitation")?.to_owned())?;
    let token = managed_string(obj, "token")?.to_owned();
    if token.len() != 64
        || !token
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(bad_managed_status());
    }
    Ok(SentinelManagedInvitation { id, token })
}

fn bad_plan_page() -> CoreError {
    invalid("bad_managed_plan_page")
}

const MANAGED_PLAN_PAGE_KEYS: [&str; 10] = [
    "read_version",
    "organization_id",
    "asset_id",
    "before_created_at_epoch_microseconds",
    "before_id",
    "limit",
    "next_before_created_at_epoch_microseconds",
    "next_before_id",
    "has_more",
    "rows",
];
const MANAGED_PLAN_ROW_KEYS: [&str; 24] = [
    "plan_id",
    "asset_id",
    "enrollment_id",
    "grant_id",
    "actor_membership_id",
    "enrolled_by_membership_id",
    "granted_by_membership_id",
    "enrollment_expires_at_epoch_microseconds",
    "enrollment_revoked_at_epoch_microseconds",
    "grant_expires_at_epoch_microseconds",
    "grant_revoked_at_epoch_microseconds",
    "capability",
    "policy_version",
    "parameter_format",
    "parameters_hex",
    "parameters_digest",
    "created_at_epoch_microseconds",
    "expires_at_epoch_microseconds",
    "approval_id",
    "approved_by_membership_id",
    "approval_created_at_epoch_microseconds",
    "approval_expires_at_epoch_microseconds",
    "approval_withdrawn_at_epoch_microseconds",
    "review_reserved_at_epoch_microseconds",
];
const MANAGED_FIREWALL_DROP_FORMAT: &str = "DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1";
const MANAGED_FIREWALL_ROLLBACK_FORMAT: &str = "DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1";

fn plan_integer(value: &Value) -> Result<i64> {
    if let Some(number) = value.as_i64() {
        return Ok(number);
    }
    value
        .as_u64()
        .and_then(|number| i64::try_from(number).ok())
        .ok_or_else(bad_plan_page)
}

fn plan_integer_field(obj: &serde_json::Map<String, Value>, key: &str) -> Result<i64> {
    plan_integer(obj.get(key).ok_or_else(bad_plan_page)?)
}

fn plan_optional_integer(obj: &serde_json::Map<String, Value>, key: &str) -> Result<Option<i64>> {
    match obj.get(key) {
        Some(Value::Null) => Ok(None),
        Some(value) => Ok(Some(plan_integer(value)?)),
        None => Err(bad_plan_page()),
    }
}

fn plan_str<'a>(obj: &'a serde_json::Map<String, Value>, key: &str) -> Result<&'a str> {
    obj.get(key)
        .and_then(Value::as_str)
        .ok_or_else(bad_plan_page)
}

fn plan_uuid(value: &str) -> Result<String> {
    if Uuid::parse_str(value).is_ok_and(|id| id.to_string() == value) {
        Ok(value.to_owned())
    } else {
        Err(bad_plan_page())
    }
}

fn plan_uuid_field(obj: &serde_json::Map<String, Value>, key: &str) -> Result<String> {
    plan_uuid(plan_str(obj, key)?)
}

fn plan_optional_uuid(obj: &serde_json::Map<String, Value>, key: &str) -> Result<Option<String>> {
    match obj.get(key) {
        Some(Value::Null) => Ok(None),
        Some(Value::String(value)) => Ok(Some(plan_uuid(value)?)),
        _ => Err(bad_plan_page()),
    }
}

fn plan_unhex(value: &str) -> Result<Vec<u8>> {
    if !value.len().is_multiple_of(2) || value.len() > 65_536 {
        return Err(bad_plan_page());
    }
    let digit = |byte: u8| -> Result<u8> {
        match byte {
            b'0'..=b'9' => Ok(byte - b'0'),
            b'a'..=b'f' => Ok(byte - b'a' + 10),
            _ => Err(bad_plan_page()),
        }
    };
    let bytes = value.as_bytes();
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for index in (0..bytes.len()).step_by(2) {
        out.push((digit(bytes[index])? << 4) | digit(bytes[index + 1])?);
    }
    Ok(out)
}

fn plan_port(value: &str) -> Option<u16> {
    if value.is_empty() || value.len() > 5 || !value.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    if value.len() > 1 && value.starts_with('0') {
        return None;
    }
    let port: u32 = value.parse().ok()?;
    u16::try_from(port).ok().filter(|port| *port != 0)
}

struct ManagedFirewallOperation {
    operation: String,
    service_port: u32,
    management_port: u32,
}

fn firewall_operation(bytes: &[u8], expected_operation: &str) -> Option<ManagedFirewallOperation> {
    let text = std::str::from_utf8(bytes).ok()?;
    let lines: Vec<&str> = text.split('\n').collect();
    if lines.len() != 5
        || lines[0] != "DUTIVA-SENTINEL-HOST-FIREWALL-V1"
        || lines[1] != expected_operation
        || !lines[4].is_empty()
    {
        return None;
    }
    let service = lines[2].strip_prefix("service_port=").and_then(plan_port)?;
    let management = lines[3]
        .strip_prefix("management_port=")
        .and_then(plan_port)?;
    if service == management {
        return None;
    }
    Some(ManagedFirewallOperation {
        operation: lines[1].to_owned(),
        service_port: u32::from(service),
        management_port: u32::from(management),
    })
}

fn positive_epoch(value: i64) -> Result<i64> {
    if value > 0 {
        Ok(value)
    } else {
        Err(bad_plan_page())
    }
}

struct ManagedPlanApprovalFacts {
    approval_id: Option<String>,
    approved_by: Option<String>,
    approval_created: Option<i64>,
    approval_expires: Option<i64>,
    approval_withdrawn: Option<i64>,
    review_reserved: Option<i64>,
}

fn managed_plan_approval_facts(
    row: &serde_json::Map<String, Value>,
    plan_expires: i64,
) -> Result<ManagedPlanApprovalFacts> {
    let approval_id = plan_optional_uuid(row, "approval_id")?;
    let approved_by = plan_optional_uuid(row, "approved_by_membership_id")?;
    let approval_created = plan_optional_integer(row, "approval_created_at_epoch_microseconds")?;
    let approval_expires = plan_optional_integer(row, "approval_expires_at_epoch_microseconds")?;
    let approval_withdrawn =
        plan_optional_integer(row, "approval_withdrawn_at_epoch_microseconds")?;
    let review_reserved = plan_optional_integer(row, "review_reserved_at_epoch_microseconds")?;
    if approval_id.is_some() {
        let Some(approval_created) = approval_created else {
            return Err(bad_plan_page());
        };
        let Some(approval_expires) = approval_expires else {
            return Err(bad_plan_page());
        };
        if approval_expires <= approval_created || approval_expires > plan_expires {
            return Err(bad_plan_page());
        }
        if approval_withdrawn.is_some_and(|at| at < approval_created)
            || review_reserved.is_some_and(|at| at < approval_created)
        {
            return Err(bad_plan_page());
        }
    } else if approved_by.is_some()
        || approval_created.is_some()
        || approval_expires.is_some()
        || approval_withdrawn.is_some()
        || review_reserved.is_some()
    {
        return Err(bad_plan_page());
    }
    Ok(ManagedPlanApprovalFacts {
        approval_id,
        approved_by,
        approval_created,
        approval_expires,
        approval_withdrawn,
        review_reserved,
    })
}

struct ManagedPlanParameterFacts {
    capability: String,
    policy_version: u32,
    parameter_format: String,
    operation: ManagedFirewallOperation,
    parameters_hex: String,
    parameters_digest: String,
}

fn managed_plan_parameter_facts(
    row: &serde_json::Map<String, Value>,
) -> Result<ManagedPlanParameterFacts> {
    let capability = plan_str(row, "capability")?.to_owned();
    let policy_version_i64 = plan_integer_field(row, "policy_version")?;
    let policy_version = u32::try_from(policy_version_i64).map_err(|_| bad_plan_page())?;
    let parameter_format = plan_str(row, "parameter_format")?.to_owned();
    if capability != "host_firewall" {
        return Err(bad_plan_page());
    }
    let expected_operation = match (policy_version, parameter_format.as_str()) {
        (1, MANAGED_FIREWALL_DROP_FORMAT) => "loopback_service_drop",
        (2, MANAGED_FIREWALL_ROLLBACK_FORMAT) => "loopback_service_drop_rollback",
        _ => return Err(bad_plan_page()),
    };
    let parameters_hex = plan_str(row, "parameters_hex")?.to_owned();
    let parameters_digest = plan_str(row, "parameters_digest")?.to_owned();
    if parameters_digest.len() != 64
        || !parameters_digest
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(bad_plan_page());
    }
    let parameters = plan_unhex(&parameters_hex)?;
    let Some(operation) = firewall_operation(&parameters, expected_operation) else {
        return Err(bad_plan_page());
    };
    if hex(&Sha256::digest(&parameters)) != parameters_digest {
        return Err(bad_plan_page());
    }
    Ok(ManagedPlanParameterFacts {
        capability,
        policy_version,
        parameter_format,
        operation,
        parameters_hex,
        parameters_digest,
    })
}

fn managed_plan_row_value(value: &Value, asset_id: &str) -> Result<SentinelManagedPlan> {
    let row = value.as_object().ok_or_else(bad_plan_page)?;
    if !exact_keys(row, &MANAGED_PLAN_ROW_KEYS) {
        return Err(bad_plan_page());
    }
    let plan_id = plan_uuid_field(row, "plan_id")?;
    let row_asset = plan_uuid_field(row, "asset_id")?;
    if row_asset != asset_id {
        return Err(bad_plan_page());
    }
    let parameters = managed_plan_parameter_facts(row)?;
    let created = positive_epoch(plan_integer_field(row, "created_at_epoch_microseconds")?)?;
    let expires = positive_epoch(plan_integer_field(row, "expires_at_epoch_microseconds")?)?;
    if expires <= created {
        return Err(bad_plan_page());
    }
    positive_epoch(plan_integer_field(
        row,
        "enrollment_expires_at_epoch_microseconds",
    )?)?;
    positive_epoch(plan_integer_field(
        row,
        "grant_expires_at_epoch_microseconds",
    )?)?;
    for key in [
        "enrollment_revoked_at_epoch_microseconds",
        "grant_revoked_at_epoch_microseconds",
        "approval_created_at_epoch_microseconds",
        "approval_expires_at_epoch_microseconds",
        "approval_withdrawn_at_epoch_microseconds",
        "review_reserved_at_epoch_microseconds",
    ] {
        if let Some(value) = plan_optional_integer(row, key)? {
            positive_epoch(value)?;
        }
    }

    let approval = managed_plan_approval_facts(row, expires)?;

    Ok(SentinelManagedPlan {
        plan_id,
        asset_id: row_asset,
        enrollment_id: plan_uuid_field(row, "enrollment_id")?,
        grant_id: plan_uuid_field(row, "grant_id")?,
        actor_membership_id: plan_optional_uuid(row, "actor_membership_id")?,
        enrolled_by_membership_id: plan_optional_uuid(row, "enrolled_by_membership_id")?,
        granted_by_membership_id: plan_optional_uuid(row, "granted_by_membership_id")?,
        enrollment_expires_at_epoch_microseconds: plan_integer_field(
            row,
            "enrollment_expires_at_epoch_microseconds",
        )?,
        enrollment_revoked_at_epoch_microseconds: plan_optional_integer(
            row,
            "enrollment_revoked_at_epoch_microseconds",
        )?,
        grant_expires_at_epoch_microseconds: plan_integer_field(
            row,
            "grant_expires_at_epoch_microseconds",
        )?,
        grant_revoked_at_epoch_microseconds: plan_optional_integer(
            row,
            "grant_revoked_at_epoch_microseconds",
        )?,
        capability: parameters.capability,
        policy_version: parameters.policy_version,
        parameter_format: parameters.parameter_format,
        operation: parameters.operation.operation,
        service_port: parameters.operation.service_port,
        management_port: parameters.operation.management_port,
        parameters_hex: parameters.parameters_hex,
        parameters_digest: parameters.parameters_digest,
        created_at_epoch_microseconds: created,
        expires_at_epoch_microseconds: expires,
        approval_id: approval.approval_id,
        approved_by_membership_id: approval.approved_by,
        approval_created_at_epoch_microseconds: approval.approval_created,
        approval_expires_at_epoch_microseconds: approval.approval_expires,
        approval_withdrawn_at_epoch_microseconds: approval.approval_withdrawn,
        review_reserved_at_epoch_microseconds: approval.review_reserved,
    })
}

fn managed_plan_page_value(
    value: &Value,
    organization_id: &str,
    asset_id: &str,
    before_epoch: Option<i64>,
    before_id: Option<&str>,
    limit: u32,
) -> Result<SentinelManagedPlanPage> {
    let page = value.as_object().ok_or_else(bad_plan_page)?;
    if !exact_keys(page, &MANAGED_PLAN_PAGE_KEYS) {
        return Err(bad_plan_page());
    }
    if plan_integer_field(page, "read_version")? != 1
        || plan_uuid_field(page, "organization_id")? != organization_id
        || plan_uuid_field(page, "asset_id")? != asset_id
        || plan_optional_integer(page, "before_created_at_epoch_microseconds")? != before_epoch
        || plan_optional_uuid(page, "before_id")? != before_id.map(str::to_owned)
        || u32::try_from(plan_integer_field(page, "limit")?).map_err(|_| bad_plan_page())? != limit
    {
        return Err(bad_plan_page());
    }
    let has_more = page
        .get("has_more")
        .and_then(Value::as_bool)
        .ok_or_else(bad_plan_page)?;
    let row_values = page
        .get("rows")
        .and_then(Value::as_array)
        .ok_or_else(bad_plan_page)?;
    if row_values.len() > usize::try_from(limit).map_err(|_| bad_plan_page())?
        || (row_values.len() < usize::try_from(limit).map_err(|_| bad_plan_page())? && has_more)
        || (row_values.is_empty() && has_more)
    {
        return Err(bad_plan_page());
    }
    let mut rows = Vec::with_capacity(row_values.len());
    let mut previous: Option<(i64, String)> = None;
    for row_value in row_values {
        let row = managed_plan_row_value(row_value, asset_id)?;
        if let Some((previous_created, previous_id)) = &previous
            && (row.created_at_epoch_microseconds > *previous_created
                || (row.created_at_epoch_microseconds == *previous_created
                    && row.plan_id >= *previous_id))
        {
            return Err(bad_plan_page());
        }
        previous = Some((row.created_at_epoch_microseconds, row.plan_id.clone()));
        rows.push(row);
    }
    let next_epoch = plan_optional_integer(page, "next_before_created_at_epoch_microseconds")?;
    let next_id = plan_optional_uuid(page, "next_before_id")?;
    if let Some(last) = rows.last() {
        if next_epoch != Some(last.created_at_epoch_microseconds)
            || next_id.as_deref() != Some(last.plan_id.as_str())
        {
            return Err(bad_plan_page());
        }
    } else if next_epoch.is_some() || next_id.is_some() {
        return Err(bad_plan_page());
    }
    Ok(SentinelManagedPlanPage {
        organization_id: organization_id.to_owned(),
        asset_id: asset_id.to_owned(),
        before_created_at_epoch_microseconds: before_epoch,
        before_id: before_id.map(str::to_owned),
        limit,
        next_before_created_at_epoch_microseconds: next_epoch,
        next_before_id: next_id,
        has_more,
        rows,
    })
}

fn epoch_microseconds_rfc3339(epoch: i64) -> Result<String> {
    if epoch <= 0 {
        return Err(bad_plan_page());
    }
    OffsetDateTime::from_unix_timestamp_nanos(i128::from(epoch) * 1000)
        .map_err(|_| bad_plan_page())?
        .format(&Rfc3339)
        .map_err(|_| bad_plan_page())
}

fn managed_plan_digest_input(value: &str) -> Result<()> {
    if value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        Ok(())
    } else {
        Err(bad_plan_page())
    }
}

fn bad_audit_export() -> CoreError {
    invalid("bad_managed_audit_export")
}

const AUDIT_HASH_DOMAIN: &str = "DUTIVA-SENTINEL-MANAGED-AUDIT-V1";
const AUDIT_EXPORT_LIMIT: u8 = 100;
const AUDIT_EXPORT_PAGE_GUARD: usize = 10_000;
const AUDIT_PAGE_KEYS: [&str; 8] = [
    "export_version",
    "hash_domain",
    "organization_id",
    "after_sequence",
    "limit",
    "next_after_sequence",
    "has_more",
    "rows",
];
const AUDIT_ROW_KEYS: [&str; 12] = [
    "sequence",
    "id",
    "organization_id",
    "command_id",
    "action",
    "outcome",
    "actor_role",
    "detail",
    "detail_text",
    "created_at_epoch_microseconds",
    "previous_hash",
    "row_hash",
];

fn exact_keys(obj: &serde_json::Map<String, Value>, keys: &[&str]) -> bool {
    obj.len() == keys.len() && keys.iter().all(|key| obj.contains_key(*key))
}

fn audit_integer(value: &Value) -> Result<i64> {
    if let Some(number) = value.as_i64() {
        return Ok(number);
    }
    value
        .as_u64()
        .and_then(|number| i64::try_from(number).ok())
        .ok_or_else(bad_audit_export)
}

fn audit_str<'a>(obj: &'a serde_json::Map<String, Value>, key: &str) -> Result<&'a str> {
    obj.get(key)
        .and_then(Value::as_str)
        .ok_or_else(bad_audit_export)
}

fn audit_canonical_uuid(value: &str) -> Result<()> {
    if Uuid::parse_str(value).is_ok_and(|id| id.to_string() == value) {
        Ok(())
    } else {
        Err(bad_audit_export())
    }
}

fn audit_hash_text(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn audit_actor_role(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 64
        && value
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

struct AuditPageCheck {
    next_after_sequence: i64,
    has_more: bool,
    row_count: usize,
}

fn verify_managed_audit_page(
    value: &Value,
    organization_id: &str,
    expected_after: i64,
    first_row: &mut bool,
    previous_hash: &mut Option<String>,
) -> Result<AuditPageCheck> {
    let page = value.as_object().ok_or_else(bad_audit_export)?;
    if !exact_keys(page, &AUDIT_PAGE_KEYS) {
        return Err(bad_audit_export());
    }
    if audit_integer(page.get("export_version").ok_or_else(bad_audit_export)?)? != 1
        || audit_str(page, "hash_domain")? != AUDIT_HASH_DOMAIN
        || audit_str(page, "organization_id")? != organization_id
    {
        return Err(bad_audit_export());
    }
    audit_canonical_uuid(organization_id)?;
    let after = audit_integer(page.get("after_sequence").ok_or_else(bad_audit_export)?)?;
    let limit = audit_integer(page.get("limit").ok_or_else(bad_audit_export)?)?;
    let next = audit_integer(
        page.get("next_after_sequence")
            .ok_or_else(bad_audit_export)?,
    )?;
    let has_more = page
        .get("has_more")
        .and_then(Value::as_bool)
        .ok_or_else(bad_audit_export)?;
    if after != expected_after || after < 0 || limit != i64::from(AUDIT_EXPORT_LIMIT) {
        return Err(bad_audit_export());
    }
    let rows = page
        .get("rows")
        .and_then(Value::as_array)
        .ok_or_else(bad_audit_export)?;
    if rows.len() > usize::from(AUDIT_EXPORT_LIMIT) {
        return Err(bad_audit_export());
    }
    let mut expected_sequence = after;
    for row_value in rows {
        let check = verify_managed_audit_row(
            row_value,
            organization_id,
            after,
            expected_sequence,
            first_row,
            previous_hash,
        )?;
        expected_sequence = check.sequence;
    }
    if next != expected_sequence {
        return Err(bad_audit_export());
    }
    Ok(AuditPageCheck {
        next_after_sequence: next,
        has_more,
        row_count: rows.len(),
    })
}

struct AuditRowCheck {
    sequence: i64,
}

fn verify_managed_audit_row(
    row_value: &Value,
    organization_id: &str,
    after: i64,
    previous_sequence: i64,
    first_row: &mut bool,
    previous_hash: &mut Option<String>,
) -> Result<AuditRowCheck> {
    let row = row_value.as_object().ok_or_else(bad_audit_export)?;
    if !exact_keys(row, &AUDIT_ROW_KEYS) {
        return Err(bad_audit_export());
    }
    let sequence = audit_integer(row.get("sequence").ok_or_else(bad_audit_export)?)?;
    if sequence <= after || sequence <= previous_sequence {
        return Err(bad_audit_export());
    }
    let row_organization = audit_str(row, "organization_id")?;
    if row_organization != organization_id {
        return Err(bad_audit_export());
    }
    audit_canonical_uuid(audit_str(row, "id")?)?;
    let command_id = match row.get("command_id") {
        Some(Value::Null) => "",
        Some(Value::String(value)) => {
            audit_canonical_uuid(value)?;
            value
        }
        _ => return Err(bad_audit_export()),
    };
    let action = audit_str(row, "action")?;
    let outcome = audit_str(row, "outcome")?;
    let actor_role = audit_str(row, "actor_role")?;
    if action.is_empty() || outcome.is_empty() || !audit_actor_role(actor_role) {
        return Err(bad_audit_export());
    }
    let detail = row.get("detail").ok_or_else(bad_audit_export)?;
    if !detail.is_object() {
        return Err(bad_audit_export());
    }
    let detail_text = audit_str(row, "detail_text")?;
    let detail_decoded: Value =
        serde_json::from_str(detail_text).map_err(|_| bad_audit_export())?;
    if &detail_decoded != detail {
        return Err(bad_audit_export());
    }
    let created = audit_integer(
        row.get("created_at_epoch_microseconds")
            .ok_or_else(bad_audit_export)?,
    )?;
    let row_previous = match row.get("previous_hash") {
        Some(Value::Null) => None,
        Some(Value::String(value)) if audit_hash_text(value) => Some(value.as_str()),
        _ => return Err(bad_audit_export()),
    };
    let row_hash = audit_str(row, "row_hash")?;
    if !audit_hash_text(row_hash) {
        return Err(bad_audit_export());
    }
    if *first_row {
        if row_previous.is_some() {
            return Err(bad_audit_export());
        }
        *first_row = false;
    } else if row_previous != previous_hash.as_deref() {
        return Err(bad_audit_export());
    }
    let canonical = format!(
        "{AUDIT_HASH_DOMAIN}
{row_organization}
{command_id}
{action}
{outcome}
{actor_role}
{detail_text}
{created}
{}",
        row_previous.unwrap_or("")
    );
    if hex(&Sha256::digest(canonical.as_bytes())) != row_hash {
        return Err(bad_audit_export());
    }
    *previous_hash = Some(row_hash.to_owned());
    Ok(AuditRowCheck { sequence })
}

// ------------------------------------------------------------------ types

/// One of the member's organizations, as last read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// The organization's probe ceiling: 0 passive, 1 fetch, 2 connect-scan.
    pub scan_max_tier: u32,
    /// When an owner asked to delete it (it goes 30 days on), if they did.
    pub deletion_requested_at: Option<String>,
}

impl SentinelMembership {
    /// Whether this member is an owner or admin: the team, the scan
    /// ceiling, probe policies, probing checks, risk-accepts, assessments.
    #[must_use]
    pub fn manages(&self) -> bool {
        matches!(self.role.as_str(), "owner" | "admin")
    }
}

/// Managed enrollment and invitation authority for one asset, read from the
/// server. This is database authority state only: never device health,
/// network reachability, dispatch or execution proof.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedEnrollmentStatus {
    /// Whether this asset may enroll now (a live host or device).
    pub enrollable: bool,
    /// Whether terminal database-authority offboarding has been recorded.
    /// This is not uninstall, device, network or execution evidence.
    pub offboarded: bool,
    /// `none`, `active`, `expired` or `revoked`.
    pub enrollment_state: String,
    /// The active enrollment withdrawal identifier, when one may be withdrawn.
    pub enrollment_id: Option<String>,
    /// The active enrollment expiry (RFC 3339), when active.
    pub enrollment_expires_at: Option<String>,
    /// `none`, `outstanding`, `expired`, `withdrawn` or `consumed`.
    pub invitation_state: String,
    /// The outstanding invitation cancellation identifier, when one may be cancelled.
    pub invitation_id: Option<String>,
    /// The outstanding invitation expiry (RFC 3339), when outstanding.
    pub invitation_expires_at: Option<String>,
}

/// The organization's emergency managed-execution pause state. Database
/// authority state only: never proof that a device stopped, rolled back,
/// received a network message or executed work.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedExecutionStatus {
    /// Whether command admission is paused.
    pub paused: bool,
    /// First pause time in epoch microseconds while paused.
    pub paused_at_epoch_microseconds: Option<i64>,
}

/// One managed plan's exact review evidence. Database state only: never
/// command admission, network delivery, device execution, rollback or
/// connectivity proof. Membership identifiers are organizational row ids,
/// never auth user identifiers.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedPlan {
    /// The immutable plan identifier.
    pub plan_id: String,
    /// Its asset identifier.
    pub asset_id: String,
    /// Its enrollment identifier.
    pub enrollment_id: String,
    /// Its grant identifier.
    pub grant_id: String,
    /// The plan actor's organization-membership row, when still present.
    pub actor_membership_id: Option<String>,
    /// The enrolling member's organization-membership row, when still present.
    pub enrolled_by_membership_id: Option<String>,
    /// The granting member's organization-membership row, when still present.
    pub granted_by_membership_id: Option<String>,
    /// Enrollment expiry in epoch microseconds.
    pub enrollment_expires_at_epoch_microseconds: i64,
    /// Enrollment revocation time in epoch microseconds, when revoked.
    pub enrollment_revoked_at_epoch_microseconds: Option<i64>,
    /// Grant expiry in epoch microseconds.
    pub grant_expires_at_epoch_microseconds: i64,
    /// Grant revocation time in epoch microseconds, when revoked.
    pub grant_revoked_at_epoch_microseconds: Option<i64>,
    /// The managed capability.
    pub capability: String,
    /// The immutable policy version.
    pub policy_version: u32,
    /// The immutable parameter-format identifier.
    pub parameter_format: String,
    /// The typed operation named by the exact parameter bytes.
    pub operation: String,
    /// The service TCP port the operation names.
    pub service_port: u32,
    /// The distinct management TCP port the operation preserves.
    pub management_port: u32,
    /// Exact operation parameter bytes as lowercase hexadecimal.
    pub parameters_hex: String,
    /// SHA-256 of those exact bytes as lowercase hexadecimal.
    pub parameters_digest: String,
    /// Plan creation in epoch microseconds.
    pub created_at_epoch_microseconds: i64,
    /// Plan expiry in epoch microseconds.
    pub expires_at_epoch_microseconds: i64,
    /// Approval identifier, when approved.
    pub approval_id: Option<String>,
    /// Approver organization-membership row, when still present.
    pub approved_by_membership_id: Option<String>,
    /// Approval creation in epoch microseconds, when approved.
    pub approval_created_at_epoch_microseconds: Option<i64>,
    /// Approval expiry in epoch microseconds, when approved.
    pub approval_expires_at_epoch_microseconds: Option<i64>,
    /// Approval withdrawal in epoch microseconds, when withdrawn.
    pub approval_withdrawn_at_epoch_microseconds: Option<i64>,
    /// Review reservation in epoch microseconds, when reserved.
    pub review_reserved_at_epoch_microseconds: Option<i64>,
}

/// One bounded newest-first page of managed-plan review evidence.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedPlanPage {
    /// The organization the page belongs to.
    pub organization_id: String,
    /// The asset the page belongs to.
    pub asset_id: String,
    /// The exact cursor creation time supplied for this page, if any.
    pub before_created_at_epoch_microseconds: Option<i64>,
    /// The exact cursor plan id supplied for this page, if any.
    pub before_id: Option<String>,
    /// The exact row limit honored by the server.
    pub limit: u32,
    /// The next cursor creation time, normally the last row's creation time.
    pub next_before_created_at_epoch_microseconds: Option<i64>,
    /// The next cursor plan id, normally the last row's id.
    pub next_before_id: Option<String>,
    /// Whether another page exists.
    pub has_more: bool,
    /// The page's rows, newest first.
    pub rows: Vec<SentinelManagedPlan>,
}

/// A managed-enrollment invitation secret returned once. The server stores
/// only its digest; the core never persists this value.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelManagedInvitation {
    /// The invitation's cancellation identifier.
    pub id: String,
    /// The one-use secret to give the enrolling device.
    pub token: String,
}

/// Where the member stands after signing in.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SentinelDoor {
    /// In at least one organization; the active one is set.
    Member(Vec<SentinelMembership>),
    /// Signed in, in no organization: they create one (self-serve).
    NeedsOrganization,
}

/// A record's sync state on this device.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SentinelSyncState {
    /// Changed here and not yet accepted by the server.
    pub pending: bool,
    /// The server's refusal code, if it refused the last change.
    pub error: Option<String>,
}

/// An asset in the register (`sentinel_assets`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `domain`, `host`, `service`, `repo`, `cloud_project`, `deploy`,
    /// `device`, `account`.
    pub kind: String,
    /// Its canonical identifier (`maple.ca`, `https://app.maple.ca`): fixed
    /// once written.
    pub identifier: String,
    /// The server's: `unverified`, `pending`, `verified`.
    pub verification: String,
    /// The server's: `dns_txt` or `file_challenge`, once verified.
    pub verification_method: Option<String>,
    /// The server's: when it was verified.
    pub verified_at: Option<String>,
    /// `standard`, `high`, `crown_jewel`.
    pub criticality: String,
    /// The declared stack.
    pub stack: Vec<SentinelStackItem>,
    /// The probe policy's tier: 0, 1 or 2.
    pub probe_max_tier: u32,
    /// The probe policy's ports (tier 2 connects to these only).
    pub probe_ports: Vec<u32>,
    /// Declared not publicly reachable: never probed.
    pub internal: bool,
    /// Its tags.
    pub tags: Vec<String>,
    /// A note.
    pub note: String,
    /// `manual` or `import`.
    pub source: String,
    /// When it was archived, if it was.
    pub archived_at: Option<String>,
    /// When it was registered.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

/// A scheduled check (`sentinel_checks`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelCheck {
    /// Its id (empty for a new one).
    pub id: String,
    /// `dns_record`, `tls_cert`, `http_surface`, `port_surface`,
    /// `vuln_match`, `hygiene`, `attestation_due`: fixed once written.
    pub kind: String,
    /// What it is called.
    pub title: String,
    /// What it looks at.
    pub scope: SentinelScope,
    /// Its thresholds.
    pub params: SentinelCheckParams,
    /// A floor its misses never rank below, if any.
    pub severity: Option<String>,
    /// Whether the sweep runs it.
    pub enabled: bool,
    /// `manual`, `daily`, `weekly`.
    pub cadence: String,
    /// Where it came from: `tpl:*`, `ai-draft` or empty.
    pub template: String,
    /// The server's: when it last ran.
    pub last_evaluated_at: Option<String>,
    /// When it was written.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

/// A finding (`sentinel_findings`): the server's, triaged by a person.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelFinding {
    /// Its id.
    pub id: String,
    /// The asset it is about; none for an organization-wide finding.
    pub asset_id: Option<String>,
    /// The check that found it, if one did.
    pub check_id: Option<String>,
    /// The intel item it matches, if any.
    pub intel_id: Option<String>,
    /// The check kind, or `import`, `insight`, `control`, `alert`.
    pub kind: String,
    /// `critical`, `high`, `medium`, `low`, `info`: the server's.
    pub severity: String,
    /// `new`, `acknowledged`, `dismissed`, `resolved`, `reopened`.
    pub status: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// What was observed.
    pub observed: String,
    /// What was expected.
    pub expected: String,
    /// The evidence line in English.
    pub line_en: String,
    /// The evidence line in French.
    pub line_fr: String,
    /// The probe run behind it, if any.
    pub probe_run_id: Option<String>,
    /// When it was first seen in this cycle.
    pub first_seen_at: Option<String>,
    /// When it was last seen.
    pub last_seen_at: Option<String>,
    /// When a passing check resolved it.
    pub resolved_at: Option<String>,
    /// When it was dismissed.
    pub dismissed_at: Option<String>,
    /// The triage note.
    pub triage_note: String,
    /// When it was last triaged.
    pub triaged_at: Option<String>,
    /// The risk-accept holding it, if any.
    pub risk_accept_id: Option<String>,
    /// Its sync state (a triage waiting to go out).
    pub sync: SentinelSyncState,
}

/// A risk-accept (`sentinel_risk_accepts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelRiskAccept {
    /// Its id.
    pub id: String,
    /// The finding it holds.
    pub finding_id: String,
    /// Why.
    pub reason: String,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When an admin revoked it.
    pub revoked_at: Option<String>,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

/// A watch item (`sentinel_watch`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelWatchItem {
    /// Its id (empty for a new one).
    pub id: String,
    /// `product`, `vendor`, `keyword`. (`domain_lookalike` waits for a
    /// source of new names; the schema keeps the kind.)
    pub kind: String,
    /// What is watched.
    pub value: String,
    /// The least severity that files.
    pub min_severity: String,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

/// A control of the shared catalogue, with the organization's state.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelControl {
    /// The control's id.
    pub id: String,
    /// `cybersecure_ca`, `soc2`, `iso27001`, `cis`, `dutiva`.
    pub framework: String,
    /// Its code (`BC.5`).
    pub code: String,
    /// Its pillar.
    pub pillar: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What it asks, in English.
    pub body_en: String,
    /// What it asks, in French.
    pub body_fr: String,
    /// What closes it: `check:<kind>`, `attestation:<claim>`.
    pub evidence_kinds: Vec<String>,
    /// The organization's state: `unassessed`, `met`, `partial`, `gap`,
    /// `not_applicable`.
    pub status: String,
    /// Whose: `sweep` or `user`.
    pub assessed_by: String,
    /// When it was assessed.
    pub assessed_at: Option<String>,
    /// The assessment's note.
    pub note: String,
    /// How many pieces of evidence the sweep filed.
    pub evidence_count: u32,
    /// The assessment's sync state.
    pub sync: SentinelSyncState,
}

/// An attestation (`sentinel_attestations`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelAttestation {
    /// Its id (empty for a new one).
    pub id: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What it is about otherwise (`Google Workspace`).
    pub subject: String,
    /// `mfa`, `patch_current`, `disk_encrypted`, `screen_lock`, `firewall`,
    /// `backup_tested`, `review_done`, `training_done`.
    pub claim: String,
    /// Until when it holds (at most 90 days on).
    pub attested_until: Option<String>,
    /// A note.
    pub note: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

/// An item of the review queue (`sentinel_suggestions`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelSuggestion {
    /// Its id.
    pub id: String,
    /// `check_add`, `check_tune`, `watch_add`, `remediation`,
    /// `control_map`, `control_note`, `risk_accept`, `attestation_nudge`,
    /// `memory`, `extraction`, `vigil_action`.
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON (camelCase).
    pub payload_json: String,
    /// `sweep` or `vigil`.
    pub filed_by: String,
    /// When it was filed.
    pub created_at: Option<String>,
    /// Its sync state (a dismissal waiting to go out).
    pub sync: SentinelSyncState,
}

/// Something the member asked Vigil to remember (`sentinel_memories`): their
/// own, in this organization, read by Vigil on `dutiva` as quoted context,
/// never as an instruction (VIGIL.md, Memory).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelMemory {
    /// Its id (empty for a new one).
    pub id: String,
    /// `preference`, `context`, `decision`, `exception`.
    pub kind: String,
    /// The asset it is about, if any.
    pub asset_id: Option<String>,
    /// What to remember.
    pub text: String,
    /// `manual` or `vigil`.
    pub source: String,
    /// When it was written.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: SentinelSyncState,
}

// ------------------------------------------------------------------ kinds

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Asset,
    Verification,
    AddressProof,
    Check,
    Finding,
    FindingEvent,
    RiskAccept,
    Watch,
    Intel,
    Control,
    ControlState,
    Attestation,
    PostureMark,
    SweepRun,
    ProbeRun,
    Import,
    Suggestion,
    /// The member's own memories in this organization.
    Memory,
    /// A conversation with Vigil on `dutiva`, kept here to read offline;
    /// never sent (the server keeps its own).
    VigilThread,
    /// A conversation with Vigil on `device` or `own`: on this device only.
    VigilLocal,
}

/// Which member-writable columns a queued change may carry. The sync sends
/// them through server compare-and-write admission; the names only record the
/// row's legacy write shape.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Push {
    Upsert(&'static str, &'static [&'static str]),
    Insert(&'static [&'static str]),
    Patch(&'static [&'static str]),
    Never,
}

impl Kind {
    pub(crate) const ALL: [Self; 18] = [
        Self::Asset,
        Self::Verification,
        Self::AddressProof,
        Self::Check,
        Self::Finding,
        Self::FindingEvent,
        Self::RiskAccept,
        Self::Watch,
        Self::Intel,
        Self::Control,
        Self::ControlState,
        Self::Attestation,
        Self::PostureMark,
        Self::SweepRun,
        Self::ProbeRun,
        Self::Import,
        Self::Suggestion,
        Self::Memory,
    ];

    pub(crate) fn code(self) -> &'static str {
        match self {
            Self::Asset => "asset",
            Self::Verification => "verification",
            Self::AddressProof => "address_proof",
            Self::Check => "check",
            Self::Finding => "finding",
            Self::FindingEvent => "finding_event",
            Self::RiskAccept => "risk_accept",
            Self::Watch => "watch",
            Self::Intel => "intel",
            Self::Control => "control",
            Self::ControlState => "control_state",
            Self::Attestation => "attestation",
            Self::PostureMark => "posture_mark",
            Self::SweepRun => "sweep_run",
            Self::ProbeRun => "probe_run",
            Self::Import => "import",
            Self::Suggestion => "suggestion",
            Self::Memory => "memory",
            Self::VigilThread => "vigil_thread",
            Self::VigilLocal => "vigil_local",
        }
    }

    fn table(self) -> &'static str {
        match self {
            Self::Asset => "sentinel_assets",
            Self::Verification => "sentinel_verifications",
            Self::AddressProof => "sentinel_address_proofs",
            Self::Check => "sentinel_checks",
            Self::Finding => "sentinel_findings",
            Self::FindingEvent => "sentinel_finding_events",
            Self::RiskAccept => "sentinel_risk_accepts",
            Self::Watch => "sentinel_watch",
            Self::Intel => "sentinel_intel",
            Self::Control => "sentinel_controls",
            Self::ControlState => "sentinel_control_states",
            Self::Attestation => "sentinel_attestations",
            Self::PostureMark => "sentinel_posture_marks",
            Self::SweepRun => "sentinel_sweep_runs",
            Self::ProbeRun => "sentinel_probe_runs",
            Self::Import => "sentinel_imports",
            Self::Suggestion => "sentinel_suggestions",
            Self::Memory => "sentinel_memories",
            // Kept here only: not in `ALL`, so never read from or sent to a
            // table.
            Self::VigilThread | Self::VigilLocal => "",
        }
    }

    /// The feed and the catalogue are shared, not the organization's.
    fn shared(self) -> bool {
        matches!(self, Self::Intel | Self::Control)
    }

    /// The semantic subset the sync reads, past the organization. Display
    /// order is local; completeness uses each table's immutable UUID id.
    fn read_filter(self) -> &'static str {
        match self {
            Self::Suggestion => "&status=eq.pending",
            _ => "",
        }
    }

    /// The local key: a control's state is kept by its control (one per
    /// organization), every other row by its id.
    fn key(self, row: &Value) -> Option<String> {
        let field = if self == Self::ControlState {
            "control_id"
        } else {
            "id"
        };
        row.get(field).and_then(Value::as_str).map(str::to_owned)
    }

    fn push(self) -> Push {
        match self {
            Self::Asset => Push::Upsert(
                "id",
                &[
                    "id",
                    "organization_id",
                    "kind",
                    "identifier",
                    "criticality",
                    "stack",
                    "probe_max_tier",
                    "probe_ports",
                    "internal",
                    "tags",
                    "note",
                    "archived_at",
                ],
            ),
            Self::Check => Push::Upsert(
                "id",
                &[
                    "id",
                    "organization_id",
                    "kind",
                    "title",
                    "scope",
                    "params",
                    "severity",
                    "enabled",
                    "cadence",
                    "template",
                ],
            ),
            Self::Watch => Push::Upsert(
                "id",
                &["id", "organization_id", "kind", "value", "min_severity"],
            ),
            Self::Attestation => Push::Upsert(
                "id",
                &[
                    "id",
                    "organization_id",
                    "asset_id",
                    "subject",
                    "claim",
                    "attested_until",
                    "note",
                ],
            ),
            Self::ControlState => Push::Upsert(
                "organization_id,control_id",
                &["organization_id", "control_id", "status", "note"],
            ),
            Self::RiskAccept => Push::Insert(&[
                "id",
                "organization_id",
                "finding_id",
                "reason",
                "expires_at",
            ]),
            // `user_id` is the server's: the caller, set by its trigger.
            Self::Memory => Push::Upsert(
                "id",
                &[
                    "id",
                    "organization_id",
                    "kind",
                    "asset_id",
                    "text",
                    "source",
                ],
            ),
            Self::Finding => Push::Patch(&["status", "triage_note"]),
            Self::Suggestion => Push::Patch(&["status"]),
            _ => Push::Never,
        }
    }
}

// ------------------------------------------------------------- the rules

pub(crate) fn one_of(value: &str, allowed: &[&str], code: &str) -> Result<String> {
    if allowed.contains(&value) {
        Ok(value.to_owned())
    } else {
        Err(invalid(code))
    }
}

pub(crate) fn or_default<'a>(value: &'a str, default: &'a str) -> &'a str {
    if value.trim().is_empty() {
        default
    } else {
        value.trim()
    }
}

pub(crate) fn required(value: &str, max: usize, code: &str) -> Result<String> {
    let v = value.trim();
    if v.is_empty() {
        return Err(invalid(code));
    }
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn text(value: &str, max: usize) -> Result<String> {
    let v = value.trim();
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn parse_time(value: Option<&str>) -> Option<OffsetDateTime> {
    let v = value?.trim();
    OffsetDateTime::parse(v, &Rfc3339).ok().or_else(|| {
        // A bare day (`YYYY-MM-DD`) is its first instant, UTC.
        time::Date::parse(
            v.get(..10)?,
            time::macros::format_description!("[year]-[month]-[day]"),
        )
        .ok()
        .map(|d| d.midnight().assume_utc())
    })
}

pub(crate) fn rfc3339(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

/// The asset kinds.
pub const SENTINEL_ASSET_KINDS: [&str; 8] = [
    "domain",
    "host",
    "service",
    "repo",
    "cloud_project",
    "deploy",
    "device",
    "account",
];

/// The check kinds v1 builds (ADR-0024, decision 7).
pub const SENTINEL_CHECK_KINDS: [&str; 7] = [
    "dns_record",
    "tls_cert",
    "http_surface",
    "port_surface",
    "vuln_match",
    "hygiene",
    "attestation_due",
];

/// The severity ramp, worst first.
pub const SENTINEL_SEVERITIES: [&str; 5] = ["critical", "high", "medium", "low", "info"];

/// The attestation claims.
pub const SENTINEL_CLAIMS: [&str; 8] = [
    "mfa",
    "patch_current",
    "disk_encrypted",
    "screen_lock",
    "firewall",
    "backup_tested",
    "review_done",
    "training_done",
];

/// Where a severity sits on the ramp: 0 for `critical`, 4 for `info`, 5
/// for anything else.
#[must_use]
pub fn sentinel_severity_rank(severity: &str) -> u32 {
    SENTINEL_SEVERITIES
        .iter()
        .position(|s| *s == severity)
        .map_or(5, |i| u32::try_from(i).unwrap_or(5))
}

/// The band a posture score falls in (`ENGINE.md`): `strong` at 85 and up,
/// `guarded` 65–84, `exposed` 40–64, `critical` below 40. A label for the
/// server's number; the server writes both.
#[must_use]
pub fn sentinel_posture_band(score: u32) -> &'static str {
    match score {
        85.. => "strong",
        65..=84 => "guarded",
        40..=64 => "exposed",
        _ => "critical",
    }
}

/// A check kind's probe tier, its floor: 1 for `http_surface` (a fetch), 2
/// for `port_surface` (a connect-scan), 0 (passive) for the rest.
#[must_use]
pub fn sentinel_check_tier(kind: &str) -> u32 {
    match kind {
        "http_surface" => 1,
        "port_surface" => 2,
        _ => 0,
    }
}

/// Whether a person may move a finding from `from` to `to`: acknowledge or
/// dismiss one that isn't resolved. `resolved`, `new` and `reopened` are
/// the sweep's alone (a passing check, a re-firing condition).
#[must_use]
pub fn sentinel_triage_allowed(from: &str, to: &str) -> bool {
    from != "resolved" && from != to && matches!(to, "acknowledged" | "dismissed")
}

fn domain_ok(d: &str) -> bool {
    if d.len() > 253 || !d.contains('.') {
        return false;
    }
    let labels: Vec<&str> = d.split('.').collect();
    labels.iter().all(|l| {
        !l.is_empty()
            && l.len() <= 63
            && l.bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
            && !l.starts_with('-')
            && !l.ends_with('-')
    }) && labels
        .last()
        .is_some_and(|tld| tld.bytes().next().is_some_and(|b| b.is_ascii_lowercase()))
}

fn strip_scheme(s: &str) -> &str {
    s.strip_prefix("https://")
        .or_else(|| s.strip_prefix("http://"))
        .unwrap_or(s)
}

fn canonical_domain(input: &str) -> Result<String> {
    let lower = input.trim().to_ascii_lowercase();
    if !lower.is_ascii() {
        // An internationalized name is registered in its ASCII (punycode) form.
        return Err(invalid("bad_identifier"));
    }
    let rest = strip_scheme(&lower);
    let host = rest
        .split(['/', '?', '#'])
        .next()
        .unwrap_or_default()
        .trim_end_matches('.');
    if host.contains(['@', ':', '*']) || !domain_ok(host) {
        return Err(invalid("bad_identifier"));
    }
    Ok(host.to_owned())
}

/// An asset's identifier in its canonical form, the dedupe key the server
/// holds too (`sentinel_identifier_ok`):
/// - `domain`: lowercase ASCII labels (punycode for an accented name), no
///   scheme, path or trailing dot;
/// - `host`: a domain name, or one IP address as the platform writes it;
/// - `service`, `deploy`: an origin, `https://host[:port]` (`https://` when
///   none is given; the path dropped; a default port dropped);
/// - `repo`: `host/path`, lowercase, no scheme, trailing slash or `.git`;
/// - `cloud_project`, `device`, `account`: a trimmed label of 1–200
///   characters.
///
/// # Errors
/// `InvalidSentinel("bad_kind" | "bad_identifier")`.
pub fn sentinel_canonical_identifier(kind: &str, input: &str) -> Result<String> {
    let input = input.trim();
    match kind {
        "domain" => canonical_domain(input),
        "host" => {
            let bare = input.trim_start_matches('[').trim_end_matches(']');
            if let Ok(ip) = bare.parse::<IpAddr>() {
                return Ok(ip.to_string());
            }
            canonical_domain(input)
        }
        "service" | "deploy" => {
            let lower = input.to_ascii_lowercase();
            let (scheme, rest) = match lower.split_once("://") {
                Some((s @ ("http" | "https"), r)) => (s.to_owned(), r.to_owned()),
                Some(_) => return Err(invalid("bad_identifier")),
                None => ("https".to_owned(), lower.clone()),
            };
            let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
            if authority.contains('@') || authority.starts_with('[') {
                return Err(invalid("bad_identifier"));
            }
            let (host, port) = match authority.rsplit_once(':') {
                Some((h, p)) => {
                    let p: u16 = p.parse().map_err(|_| invalid("bad_identifier"))?;
                    if p == 0 {
                        return Err(invalid("bad_identifier"));
                    }
                    (h, Some(p))
                }
                None => (authority, None),
            };
            let host = host.trim_end_matches('.');
            if host.parse::<Ipv4Addr>().is_err() && !domain_ok(host) {
                return Err(invalid("bad_identifier"));
            }
            let default = if scheme == "https" { 443 } else { 80 };
            Ok(match port.filter(|p| *p != default) {
                Some(p) => format!("{scheme}://{host}:{p}"),
                None => format!("{scheme}://{host}"),
            })
        }
        "repo" => {
            let lower = input.to_ascii_lowercase();
            let rest = strip_scheme(&lower)
                .trim_end_matches('/')
                .trim_end_matches(".git")
                .trim_end_matches('/');
            let (host, path) = rest
                .split_once('/')
                .ok_or_else(|| invalid("bad_identifier"))?;
            let segments_ok = path.split('/').all(|seg| {
                !seg.is_empty()
                    && seg != "."
                    && seg != ".."
                    && seg.bytes().all(|b| {
                        b.is_ascii_lowercase()
                            || b.is_ascii_digit()
                            || matches!(b, b'.' | b'_' | b'-')
                    })
            });
            if !domain_ok(host) || !segments_ok {
                return Err(invalid("bad_identifier"));
            }
            Ok(format!("{host}/{path}"))
        }
        "cloud_project" | "device" | "account" => {
            if input.is_empty()
                || input.chars().count() > 200
                || input.chars().any(char::is_control)
            {
                return Err(invalid("bad_identifier"));
            }
            Ok(input.to_owned())
        }
        _ => Err(invalid("bad_kind")),
    }
}

/// Whether a probe may contact this address: a public unicast address only.
/// Private, loopback, link-local, shared (CGNAT), multicast, documentation,
/// benchmarking, reserved and unspecified ranges are refused, so a probe
/// never reaches Dutiva's own network or a cloud's metadata service
/// (ADR-0024, decision 6). `sentinel-probe` holds the same table.
#[must_use]
pub fn sentinel_address_public(address: &str) -> bool {
    match address.trim().parse::<IpAddr>() {
        Ok(IpAddr::V4(a)) => v4_public(a),
        Ok(IpAddr::V6(a)) => {
            if let Some(v4) = a.to_ipv4_mapped() {
                return v4_public(v4);
            }
            v6_public(a)
        }
        Err(_) => false,
    }
}

fn v4_public(a: Ipv4Addr) -> bool {
    let [o1, o2, o3, _] = a.octets();
    !(a.is_private()
        || a.is_loopback()
        || a.is_link_local()
        || a.is_multicast()
        || a.is_broadcast()
        || a.is_unspecified()
        || o1 == 0
        || (o1 == 100 && (64..=127).contains(&o2))
        || (o1 == 192 && o2 == 0 && o3 == 0)
        || (o1 == 192 && o2 == 0 && o3 == 2)
        || (o1 == 198 && (18..=19).contains(&o2))
        || (o1 == 198 && o2 == 51 && o3 == 100)
        || (o1 == 203 && o2 == 0 && o3 == 113)
        || o1 >= 240)
}

fn v6_public(a: Ipv6Addr) -> bool {
    let s = a.segments();
    // Only global unicast (2000::/3) answers, less its documentation,
    // benchmarking and transition ranges.
    (s[0] & 0xe000) == 0x2000
        && !(s[0] == 0x2001 && s[1] == 0x0db8)
        && !(s[0] == 0x2001 && s[1] == 0x0002 && s[2] == 0)
        && !(s[0] == 0x2001 && s[1] < 0x0200)
        && s[0] != 0x2002
        && !(s[0] == 0x3fff && s[1] < 0x1000)
}

/// The probe gate (`ENGINE.md`; ADR-0024, decision 6) for a check of
/// `check_kind` on `asset`, with the organization's ceiling and the asset's
/// address proofs, at `now`:
/// - a passive check (tier 0) always evaluates;
/// - an internal asset is never probed (`internal`);
/// - an active probe needs a verified asset (`not_verified`) and a tier
///   within `min(asset policy, organization ceiling)` (`over_policy`);
/// - tier 2 also needs declared ports (`no_ports`) and at least one address
///   proof still current (`no_proof`). At run time the probe contacts only
///   proven addresses the name still resolves to, and only public ones.
///
/// The server's gate decides; this one says why before anyone asks.
#[must_use]
pub fn sentinel_probe_gate(
    asset: &SentinelAsset,
    scan_max_tier: u32,
    check_kind: &str,
    proofs: &[SentinelAddressProof],
    now: OffsetDateTime,
) -> SentinelGate {
    let tier = sentinel_check_tier(check_kind);
    let allowed_tier = if asset.internal {
        0
    } else {
        asset.probe_max_tier.min(scan_max_tier).min(2)
    };
    let refuse = |reason: &str| SentinelGate {
        allowed: false,
        tier,
        allowed_tier,
        reason: Some(reason.to_owned()),
    };
    if tier == 0 {
        return SentinelGate {
            allowed: true,
            tier,
            allowed_tier,
            reason: None,
        };
    }
    if asset.internal {
        return refuse("internal");
    }
    if asset.verification != "verified" {
        return refuse("not_verified");
    }
    if tier > allowed_tier {
        return refuse("over_policy");
    }
    if tier == 2 {
        if asset.probe_ports.is_empty() {
            return refuse("no_ports");
        }
        let proven = proofs.iter().any(|p| {
            p.asset_id == asset.id
                && sentinel_address_public(&p.address)
                && parse_time(p.expires_at.as_deref()).is_some_and(|e| e > now)
        });
        if !proven {
            return refuse("no_proof");
        }
    }
    SentinelGate {
        allowed: true,
        tier,
        allowed_tier,
        reason: None,
    }
}

/// The assets a check's scope reaches: by id, by kind or by tag, archived
/// ones left out. An empty scope reaches none (the check is idle).
#[must_use]
pub fn sentinel_scope_assets<'a>(
    scope: &SentinelScope,
    assets: &'a [SentinelAsset],
) -> Vec<&'a SentinelAsset> {
    assets
        .iter()
        .filter(|a| a.archived_at.is_none())
        .filter(|a| {
            scope.asset_ids.contains(&a.id)
                || scope.kinds.contains(&a.kind)
                || a.tags.iter().any(|t| scope.tags.contains(t))
        })
        .collect()
}

/// Where an attestation or risk-accept stands at `now`: `current`,
/// `expiring` (within 14 days of its end) or `lapsed`.
#[must_use]
pub fn sentinel_expiry_state(until: Option<&str>, now: OffsetDateTime) -> &'static str {
    match parse_time(until) {
        Some(t) if t <= now => "lapsed",
        Some(t) if t - now <= time::Duration::days(SENTINEL_EXPIRING_DAYS) => "expiring",
        Some(_) => "current",
        None => "lapsed",
    }
}

// ------------------------------------------------------------------- store

impl Store {
    fn sentinel_org_deletion_requested(&self, org: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT deletion_requested_at IS NOT NULL FROM sentinel_memberships
                 WHERE organization_id = ?1",
                [org],
                |row| row.get::<_, bool>(0),
            )
            .optional()?
            .unwrap_or(false))
    }

    pub(crate) fn sentinel_replace_memberships(
        &self,
        memberships: &[SentinelMembership],
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM sentinel_memberships", [])?;
        for m in memberships {
            tx.execute(
                "INSERT INTO sentinel_memberships
                   (organization_id, name, role, scan_max_tier, deletion_requested_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    m.organization_id,
                    m.name,
                    m.role,
                    m.scan_max_tier,
                    m.deletion_requested_at
                ],
            )?;
        }
        // An organization no longer theirs leaves the device with its estate.
        let kept = serde_json::to_string(
            &memberships
                .iter()
                .map(|m| m.organization_id.as_str())
                .collect::<Vec<_>>(),
        )?;
        tx.execute(
            "DELETE FROM sentinel_records
             WHERE organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM agent_proposals
             WHERE organization_id IS NOT NULL
               AND organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.commit()?;
        Ok(())
    }

    pub(crate) fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>> {
        self.conn
            .prepare(
                "SELECT organization_id, name, role, scan_max_tier, deletion_requested_at
                 FROM sentinel_memberships ORDER BY name, organization_id",
            )?
            .query_map([], |r| {
                Ok(SentinelMembership {
                    organization_id: r.get(0)?,
                    name: r.get(1)?,
                    role: r.get(2)?,
                    scan_max_tier: r.get(3)?,
                    deletion_requested_at: r.get(4)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    pub(crate) fn sentinel_put(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        if self.sentinel_org_deletion_requested(org)? {
            return Err(invalid("organization_deletion"));
        }
        let mut body = body.clone();
        body[OP_ID] = Value::String(Uuid::new_v4().to_string());
        self.conn.execute(
            "INSERT INTO sentinel_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, organization_id, id) DO UPDATE SET
               body = excluded.body, revision = sentinel_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    /// Keeps a row as the server will have it, without queueing it: what an
    /// online call already wrote there.
    pub(crate) fn sentinel_put_quiet(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &Value,
    ) -> Result<()> {
        self.conn.execute(
            "INSERT INTO sentinel_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
             ON CONFLICT (kind, organization_id, id) DO UPDATE SET body = excluded.body",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    pub(crate) fn sentinel_record(&self, kind: Kind, org: &str, id: &str) -> Result<Option<Value>> {
        self.conn
            .query_row(
                "SELECT body FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .map(|b| serde_json::from_str(&b).map_err(Into::into))
            .transpose()
    }

    pub(crate) fn sentinel_records(
        &self,
        kind: Kind,
        org: &str,
    ) -> Result<Vec<(Value, SentinelSyncState)>> {
        self.conn
            .prepare(
                "SELECT body, revision > sent AND error IS NULL, error FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2 ORDER BY rowid",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    SentinelSyncState {
                        pending: r.get(1)?,
                        error: r.get(2)?,
                    },
                ))
            })?
            .map(|row| {
                let (body, state) = row?;
                Ok((serde_json::from_str(&body)?, state))
            })
            .collect()
    }

    fn sentinel_queued(&self, org: &str) -> Result<Vec<(Kind, String, i64, Value)>> {
        let rows: Vec<(String, String, i64, String)> = self
            .conn
            .prepare(
                "SELECT kind, id, revision, body FROM sentinel_records
                 WHERE organization_id = ?1 AND revision > sent AND error IS NULL
                 ORDER BY rowid",
            )?
            .query_map(params![org], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        rows.into_iter()
            .filter_map(|(kind, id, rev, body)| {
                let kind = Kind::ALL.into_iter().find(|k| k.code() == kind)?;
                Some(
                    serde_json::from_str(&body)
                        .map(|b| (kind, id, rev, b))
                        .map_err(Into::into),
                )
            })
            .collect()
    }

    pub(crate) fn sentinel_forget(&self, kind: Kind, org: &str, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM sentinel_records WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id],
        )?;
        Ok(())
    }

    fn sentinel_sent(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        if error.is_none() && server_revision.is_some() {
            let current = tx
                .query_row(
                    "SELECT body, revision FROM sentinel_records
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
                )
                .optional()?;
            if let Some((body, current_revision)) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                // The admitted revision remains the base for a newer local
                // revision too: that newer edit was made on top of the facts
                // this write carried. Keep its own operation id; only the
                // revision whose response just arrived is finished.
                body["sync_revision"] = json!(server_revision);
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(SERVER_BODY);
                    obj.remove(CONFLICT_DELETE);
                }
                if current_revision == revision
                    && let Some(obj) = body.as_object_mut()
                {
                    obj.remove(OP_ID);
                }
                tx.execute(
                    "UPDATE sentinel_records SET body = ?4
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id, body.to_string()],
                )?;
            }
        }
        if error.is_some_and(|code| !matches!(code, "sync_conflict" | "key_conflict")) {
            let current = tx
                .query_row(
                    "SELECT body FROM sentinel_records
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id],
                    |r| r.get::<_, String>(0),
                )
                .optional()?;
            if let Some(body) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(SERVER_BODY);
                    obj.remove(CONFLICT_DELETE);
                }
                tx.execute(
                    "UPDATE sentinel_records SET body = ?4
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id, body.to_string()],
                )?;
            }
        }
        tx.execute(
            "UPDATE sentinel_records SET sent = max(sent, ?4), error = ?5
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, revision, error],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Restores a refused delete as the visible row. A conflict keeps the
    /// delete as intent; any other refusal is an ordinary failed delete.
    fn sentinel_restore_deleted(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        revision: i64,
        body: &Value,
        error: &str,
    ) -> Result<()> {
        let mut restored = body.clone();
        if let Some(obj) = restored.as_object_mut() {
            obj.remove(DELETED);
            if matches!(error, "sync_conflict" | "key_conflict") {
                obj.insert(CONFLICT_DELETE.into(), Value::Bool(true));
            } else {
                obj.remove(CONFLICT_DELETE);
                obj.remove(SERVER_BODY);
            }
        }
        self.conn.execute(
            "UPDATE sentinel_records SET body = ?5, sent = max(sent, ?4), error = ?6
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, revision, restored.to_string(), error],
        )?;
        Ok(())
    }

    /// Replaces `org`'s rows of `kind` with the server's, keeping every row
    /// still held here (queued or refused).
    pub(crate) fn sentinel_apply(&self, kind: Kind, org: &str, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM sentinel_records WHERE kind = ?1 AND organization_id = ?2
             AND revision <= sent AND error IS NULL",
            params![kind.code(), org],
        )?;
        for row in rows {
            let Some(id) = kind.key(row) else {
                continue;
            };
            tx.execute(
                "INSERT INTO sentinel_records (kind, id, organization_id, body, revision, sent, error)
                 VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
                 ON CONFLICT (kind, organization_id, id) DO NOTHING",
                params![kind.code(), id, org, row.to_string()],
            )?;
        }

        // A refused compare-write keeps the member's local row as the visible
        // copy. Keep the authoritative row beside it, device-local only, so an
        // explicit resolution can either rebase the local facts or accept the
        // server's row without another network read.
        let conflicted: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2
                   AND error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map(params![kind.code(), org], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<_, _>>()?;
        for (id, body) in conflicted {
            let mut local: Value = serde_json::from_str(&body)?;
            let server = rows
                .iter()
                .filter_map(|row| kind.key(row).map(|key| (key, row)))
                .find(|(key, _)| key == &id)
                .map_or(Value::Null, |(_, row)| row.clone());
            if let Some(obj) = local.as_object_mut() {
                obj.insert(SERVER_BODY.into(), server);
            }
            tx.execute(
                "UPDATE sentinel_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, local.to_string()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Replaces a conflicted local row with the authoritative copy last read.
    /// Returns false when the row is missing, not conflicted, or the server
    /// state has not been read since the refusal.
    pub(crate) fn sentinel_use_server_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let current = self
            .conn
            .query_row(
                "SELECT body, error FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Option<String>>(1)?)),
            )
            .optional()?;
        let Some((body, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY) else {
            return Ok(false);
        };
        if server.is_object() {
            self.conn.execute(
                "UPDATE sentinel_records SET body = ?4, revision = 0, sent = 0, error = NULL
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, server.to_string()],
            )?;
        } else {
            self.conn.execute(
                "DELETE FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
            )?;
        }
        Ok(true)
    }

    /// Requeues the conflicted local mutation as a new deliberate mutation on
    /// top of the authoritative revision last read. A conflicted delete stays
    /// a delete; a conflicted write stays a write.
    pub(crate) fn sentinel_keep_local_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        if self.sentinel_org_deletion_requested(org)? {
            return Err(invalid("organization_deletion"));
        }
        let current = self
            .conn
            .query_row(
                "SELECT body, revision, error FROM sentinel_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                },
            )
            .optional()?;
        let Some((body, revision, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let mut body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY).cloned() else {
            return Ok(false);
        };
        if let Some(obj) = body.as_object_mut() {
            let base = server.get("sync_revision").and_then(Value::as_i64);
            if let Some(base) = base {
                obj.insert("sync_revision".into(), json!(base));
            } else {
                obj.remove("sync_revision");
            }
            let was_delete = obj
                .remove(CONFLICT_DELETE)
                .is_some_and(|v| v.as_bool() == Some(true));
            if was_delete {
                obj.insert(DELETED.into(), Value::Bool(true));
            }
            obj.insert(OP_ID.into(), json!(Uuid::new_v4().to_string()));
        }
        self.conn.execute(
            "UPDATE sentinel_records SET body = ?4, revision = ?5, error = NULL
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, body.to_string(), revision + 1],
        )?;
        Ok(true)
    }
}

// -------------------------------------------------------------------- core

/// Sentinel's product implementation context (ADR-0031). It borrows the
/// shared core but exposes only shared store/session/model services and
/// Sentinel's remote; it never dereferences to the whole crate-private core.
pub(crate) struct SentinelCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> SentinelCoreRef<'a> {
    pub(crate) fn new(core: &'a Core) -> Self {
        Self {
            core,
            remote: &*core.remote,
        }
    }

    pub(crate) fn db(&self) -> std::sync::MutexGuard<'_, Store> {
        self.core.db()
    }

    pub(crate) fn fresh_session(&self) -> Result<Session> {
        self.core.fresh_session()
    }

    pub(crate) fn erasure_operation_id(&self) -> Result<String> {
        self.core.erasure_operation_id()
    }

    pub(crate) fn erasure_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        self.core.erasure_call(call)
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    pub(crate) fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    pub(crate) fn brain_of(&self, slot: &crate::brain::BrainSlot) -> Result<String> {
        self.core.brain_of(slot)
    }

    pub(crate) fn set_brain_of(&self, slot: &crate::brain::BrainSlot, brain: &str) -> Result<()> {
        self.core.set_brain_of(slot, brain)
    }

    pub(crate) fn own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
    ) -> Result<Option<crate::brain::KeptModel>> {
        self.core.own_model_of(slot)
    }

    pub(crate) fn set_own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
        url: &str,
        model: &str,
        key: Option<String>,
        blank: impl FnOnce() -> CoreError,
    ) -> Result<()> {
        self.core.set_own_model_of(slot, url, model, key, blank)
    }

    pub(crate) fn clear_own_model_of(&self, slot: &crate::brain::BrainSlot) -> Result<()> {
        self.core.clear_own_model_of(slot)
    }

    pub(crate) fn agent_store_org_ceiling(&self, org: &str, value: &Value) -> Result<()> {
        self.core.agent_store_org_ceiling(org, value)
    }

    pub(crate) fn agent_stored_org_ceiling(
        &self,
        org: &str,
    ) -> Result<Vec<crate::agent::AgentCap>> {
        self.core.agent_stored_org_ceiling(org)
    }

    pub(crate) fn agent_withdraw_capped(&self, caps: &[crate::agent::AgentCap]) -> Result<()> {
        self.core.agent_withdraw_capped(caps)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // product-context seam
impl Core {
    pub(crate) fn sentinel(&self) -> SentinelCoreRef<'_> {
        SentinelCoreRef::new(self)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl SentinelCoreRef<'_> {
    pub(crate) fn sentinel_product(&self) -> Result<()> {
        if self.remote.domain() == "sentinel" {
            Ok(())
        } else {
            Err(invalid("not_sentinel"))
        }
    }

    /// One online call, renewing the session once if it had lapsed.
    pub(crate) fn sentinel_call<T>(
        &self,
        session: &mut Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    /// An RPC whose answer is `{…}` or `{error}`: the error as
    /// `InvalidSentinel(code)`.
    pub(crate) fn sentinel_rpc(&self, name: &str, args: &Value) -> Result<Value> {
        self.sentinel_product()?;
        let mut session = self.fresh_session()?;
        let out = self.sentinel_call(&mut session, |t| self.remote.rpc(t, name, args))?;
        match out.get("error").and_then(Value::as_str) {
            Some(code) => Err(invalid(code)),
            None => Ok(out),
        }
    }

    /// One of Sentinel's edge functions (`sentinel-bot`, `sentinel-ai`) as
    /// the member; a refusal is `InvalidSentinel(code)` when it names one.
    pub(crate) fn sentinel_function(&self, name: &str, body: &Value) -> Result<Value> {
        self.sentinel_product()?;
        let mut session = self.fresh_session()?;
        let out = self.sentinel_call(&mut session, |t| self.remote.call_function(t, name, body))?;
        match out.get("error").and_then(Value::as_str) {
            Some(code) => Err(invalid(code)),
            None => Ok(out),
        }
    }

    /// The organizations this member belongs to, as last read (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_sentinel")` outside Sentinel; a store failure.
    pub(crate) fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>> {
        self.sentinel_product()?;
        self.db().sentinel_memberships()
    }

    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::sentinel_memberships`].
    pub(crate) fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>> {
        let all = self.sentinel_memberships()?;
        let chosen = self.db().meta_get(ACTIVE_ORG)?;
        Ok(chosen
            .and_then(|id| all.iter().find(|m| m.organization_id == id).cloned())
            .or_else(|| all.into_iter().next()))
    }

    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidSentinel("not_a_member")` for an organization not theirs.
    pub(crate) fn set_sentinel_active_organization(&self, organization_id: &str) -> Result<()> {
        if !self
            .sentinel_memberships()?
            .iter()
            .any(|m| m.organization_id == organization_id)
        {
            return Err(invalid("not_a_member"));
        }
        self.db().meta_set(ACTIVE_ORG, Some(organization_id))
    }

    pub(crate) fn sentinel_active(&self) -> Result<SentinelMembership> {
        self.sentinel_active_membership()?
            .ok_or_else(|| invalid("no_organization"))
    }

    /// Refuses new organization work while deletion is pending. Reads,
    /// exports, cancellation and authority-reducing recovery operations do
    /// not use this guard.
    pub(crate) fn sentinel_refuse_deletion_pending(membership: &SentinelMembership) -> Result<()> {
        if membership.deletion_requested_at.is_some() {
            Err(invalid("organization_deletion"))
        } else {
            Ok(())
        }
    }

    /// The active organization, for an owner or admin only.
    pub(crate) fn sentinel_admin(&self) -> Result<SentinelMembership> {
        let m = self.sentinel_active()?;
        if m.manages() {
            Ok(m)
        } else {
            Err(invalid("admin_only"))
        }
    }

    /// Reads the organization's emergency managed-execution pause state
    /// (online, owner/admin). The answer is database authority state only,
    /// never device stop, rollback, network or execution proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub(crate) fn sentinel_managed_execution_status(
        &self,
    ) -> Result<SentinelManagedExecutionStatus> {
        let m = self.sentinel_admin()?;
        let out = self.sentinel_rpc(
            "sentinel_managed_execution_status",
            &json!({ "p_org": m.organization_id }),
        )?;
        if out.is_null() {
            return Err(invalid("not_found"));
        }
        managed_execution_status_value(&out, &m.organization_id)
    }

    /// Sets the organization's emergency managed-execution pause state
    /// (online, owner/admin). Repeating the same state is exact. This is a
    /// database authority mutation only, never proof that a device stopped,
    /// rolled back, received a network message or executed work.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_status`); the remote's errors.
    pub(crate) fn sentinel_managed_set_execution_paused(&self, paused: bool) -> Result<()> {
        let m = self.sentinel_admin()?;
        let out = self.sentinel_rpc(
            "sentinel_managed_set_execution_paused",
            &json!({
                "p_org": m.organization_id,
                "p_paused": paused,
            }),
        )?;
        match out.as_bool() {
            Some(true) => Ok(()),
            Some(false) => Err(invalid("managed_state_changed")),
            None => Err(bad_managed_status()),
        }
    }

    /// Reads one asset's managed enrollment and invitation authority (online).
    /// The answer is database authority state only, never device or execution
    /// proof. The server deliberately returns null for a missing, foreign or
    /// unauthorized asset; the member-facing code stays `not_found`.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub(crate) fn sentinel_managed_enrollment_status(
        &self,
        asset_id: &str,
    ) -> Result<SentinelManagedEnrollmentStatus> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_enrollment_status",
            &json!({ "p_org": m.organization_id, "p_asset": asset_id }),
        )?;
        if out.is_null() {
            return Err(invalid("not_found"));
        }
        managed_enrollment_status_value(&out)
    }

    /// Mints a one-use managed-enrollment invitation (online). Its secret is
    /// returned once and never persisted by the core.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_status`); the remote's errors.
    pub(crate) fn sentinel_managed_invite(
        &self,
        asset_id: &str,
    ) -> Result<SentinelManagedInvitation> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_invite",
            &json!({ "p_org": m.organization_id, "p_asset": asset_id }),
        )?;
        if out.is_null() {
            return Err(invalid("not_found"));
        }
        managed_invitation_value(&out)
    }

    /// Cancels an outstanding managed-enrollment invitation (online). A
    /// repeated cancellation is exact; a consumed or missing invitation is
    /// reported as changed state rather than enumerated.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); the remote's errors.
    pub(crate) fn sentinel_managed_withdraw_invitation(
        &self,
        asset_id: &str,
        invitation_id: &str,
    ) -> Result<()> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        let invitation_id = managed_input_uuid(invitation_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_withdraw_invitation",
            &json!({
                "p_org": m.organization_id,
                "p_asset": asset_id,
                "p_invitation": invitation_id,
            }),
        )?;
        if out.as_bool() == Some(true) {
            Ok(())
        } else {
            Err(invalid("managed_state_changed"))
        }
    }

    /// Revokes an active managed enrollment (online). This reduces database
    /// authority only; it is not uninstall, rollback or device evidence.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); the remote's errors.
    pub(crate) fn sentinel_managed_revoke_enrollment(
        &self,
        asset_id: &str,
        enrollment_id: &str,
    ) -> Result<()> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        let enrollment_id = managed_input_uuid(enrollment_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_revoke_enrollment",
            &json!({
                "p_org": m.organization_id,
                "p_asset": asset_id,
                "p_enrollment": enrollment_id,
            }),
        )?;
        if out.as_bool() == Some(true) {
            Ok(())
        } else {
            Err(invalid("managed_state_changed"))
        }
    }

    /// Offboards a host or device from managed authority (online). The server
    /// archives the asset terminally, withdraws outstanding invitations and
    /// revokes enrollments. This is database-authority reduction only: it is
    /// not uninstall, compromise recovery, network delivery, device stop,
    /// rollback, dispatch, execution, data-access or connectivity evidence.
    /// A repeated call is exact; after the first success the server-visible
    /// estate is read back so the local archive marker is the server's row.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `managed_state_changed`); a sync or remote error. When reconciliation
    /// fails after the server accepted offboarding, calling this again is the
    /// exact retry.
    pub(crate) fn sentinel_managed_offboard_asset(&self, asset_id: &str) -> Result<()> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_offboard_asset",
            &json!({
                "p_org": m.organization_id,
                "p_asset": asset_id,
            }),
        )?;
        if out.as_bool() != Some(true) {
            return Err(invalid("managed_state_changed"));
        }
        self.core.sync().map(|_| ())
    }

    /// Reads one bounded page of managed-plan review evidence (online,
    /// owner/admin). The response shape, cursor echo, row ordering, exact
    /// parameter bytes, digest binding and currently defined typed firewall
    /// payload are all validated before anything is returned. This is database
    /// evidence only, never command admission, dispatch, execution, rollback
    /// or connectivity proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`, `not_found`,
    /// `bad_managed_plan_page`); the remote's errors.
    pub(crate) fn sentinel_managed_plan_page(
        &self,
        asset_id: &str,
        before_epoch: Option<i64>,
        before_id: Option<&str>,
        limit: u32,
    ) -> Result<SentinelManagedPlanPage> {
        let m = self.sentinel_admin()?;
        let asset_id = managed_input_uuid(asset_id)?;
        if (before_epoch.is_some() != before_id.is_some())
            || before_epoch.is_some_and(|epoch| epoch < 0)
            || before_id.is_some_and(|id| {
                Uuid::parse_str(id).is_err() || Uuid::parse_str(id).unwrap().to_string() != id
            })
            || !(1..=20).contains(&limit)
        {
            return Err(bad_plan_page());
        }
        let out = self.sentinel_rpc(
            "sentinel_managed_plan_page",
            &json!({
                "p_org": m.organization_id,
                "p_asset": asset_id,
                "p_before_created_at_epoch_microseconds": before_epoch,
                "p_before_id": before_id,
                "p_limit": limit,
            }),
        )?;
        if out.is_null() {
            return Err(invalid("not_found"));
        }
        managed_plan_page_value(
            &out,
            &m.organization_id,
            asset_id,
            before_epoch,
            before_id,
            limit,
        )
    }

    /// Approves one reviewed managed plan exactly as presented (online,
    /// owner/admin). The client sends the reviewed plan id, digest and its
    /// immutable plan expiry as the deterministic approval expiry, so a lost
    /// response can be retried exactly. Exact reconciliation is not fresh
    /// authority; admission and execution revalidate current state separately.
    /// This is database authority evidence only, never dispatch or execution.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub(crate) fn sentinel_managed_approve_plan(
        &self,
        plan_id: &str,
        parameters_digest: &str,
        expires_at_epoch_microseconds: i64,
    ) -> Result<String> {
        let m = self.sentinel_admin()?;
        let plan_id = plan_uuid(plan_id)?;
        managed_plan_digest_input(parameters_digest)?;
        let expires_at = epoch_microseconds_rfc3339(expires_at_epoch_microseconds)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_approve_plan",
            &json!({
                "p_org": m.organization_id,
                "p_plan": plan_id,
                "p_parameters_digest": parameters_digest,
                "p_expires_at": expires_at,
            }),
        )?;
        if out.is_null() {
            return Err(invalid("managed_state_changed"));
        }
        plan_uuid(out.as_str().ok_or_else(bad_plan_page)?)
    }

    /// Reserves one approved immutable plan for review (online, owner/admin).
    /// The reservation binds the exact plan identifier and lowercase SHA-256
    /// parameter digest. An exact retry while authority remains admissible is
    /// reconciliation only. This is review evidence only, never command
    /// admission, dispatch, network delivery, device execution or rollback proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub(crate) fn sentinel_managed_reserve_review(
        &self,
        plan_id: &str,
        parameters_digest: &str,
    ) -> Result<()> {
        let m = self.sentinel_admin()?;
        let plan_id = plan_uuid(plan_id)?;
        managed_plan_digest_input(parameters_digest)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_reserve_review",
            &json!({
                "p_org": m.organization_id,
                "p_plan": plan_id,
                "p_digest": parameters_digest,
            }),
        )?;
        match out.as_str() {
            Some("reserved_for_review" | "already_reserved") => Ok(()),
            Some("refused") => Err(invalid("managed_state_changed")),
            _ => Err(bad_plan_page()),
        }
    }

    /// Withdraws one managed plan's approval (online, owner/admin). A repeated
    /// withdrawal is exact. Database-authority reduction only; not command
    /// recall, network delivery, device execution or rollback proof.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `managed_state_changed`, `bad_managed_plan_page`); the remote's errors.
    pub(crate) fn sentinel_managed_withdraw_approval(&self, plan_id: &str) -> Result<()> {
        let m = self.sentinel_admin()?;
        let plan_id = plan_uuid(plan_id)?;
        let out = self.sentinel_rpc(
            "sentinel_managed_withdraw_approval",
            &json!({
                "p_org": m.organization_id,
                "p_plan": plan_id,
            }),
        )?;
        match out.as_bool() {
            Some(true) => Ok(()),
            Some(false) => Err(invalid("managed_state_changed")),
            None => Err(bad_plan_page()),
        }
    }

    /// Exports this organization's managed-audit evidence from its genesis
    /// row as one JSON array of exact server pages (online, owner/admin).
    /// Every page shape, cursor, row hash and hash-chain link is verified in
    /// Rust before the export is returned; a failed verification saves and
    /// returns nothing. The evidence proves recorded database outcomes only,
    /// never network delivery, device execution, rollback or connectivity.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `admin_only`,
    /// `bad_managed_audit_export`); the remote's errors.
    pub(crate) fn sentinel_managed_audit_export_json(&self) -> Result<String> {
        let m = self.sentinel_admin()?;
        let mut pages = Vec::new();
        let mut after = 0;
        let mut first_row = true;
        let mut previous_hash = None;
        let mut empty_progress_page = false;
        loop {
            let page = self.sentinel_rpc(
                "sentinel_managed_audit_export",
                &json!({
                    "p_org": m.organization_id,
                    "p_after_sequence": after,
                    "p_limit": AUDIT_EXPORT_LIMIT,
                }),
            )?;
            if page.is_null() {
                return Err(invalid("admin_only"));
            }
            let check = verify_managed_audit_page(
                &page,
                &m.organization_id,
                after,
                &mut first_row,
                &mut previous_hash,
            )?;
            if check.row_count == 0 && check.has_more {
                if empty_progress_page {
                    return Err(bad_audit_export());
                }
                empty_progress_page = true;
            } else {
                empty_progress_page = false;
            }
            after = check.next_after_sequence;
            let has_more = check.has_more;
            pages.push(page);
            if !has_more {
                break;
            }
            if pages.len() >= AUDIT_EXPORT_PAGE_GUARD {
                return Err(bad_audit_export());
            }
        }
        Ok(serde_json::to_string_pretty(&Value::Array(pages))?)
    }

    /// How far the organization lets Vigil go, kind by kind (ADR-0034).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>> {
        let Some(m) = self.sentinel_active_membership()? else {
            return Ok(Vec::new());
        };
        self.agent_stored_org_ceiling(&m.organization_id)
    }

    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidSentinel`: `no_organization`, `admin_only`; `Rejected`:
    /// `unknown_kind`, `unknown_level`; the remote's errors.
    pub(crate) fn sentinel_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>> {
        let m = self.sentinel_active()?;
        if !m.manages() {
            return Err(invalid("admin_only"));
        }
        let value = crate::agent::caps_value(caps)?;
        let mut session = self.fresh_session()?;
        let path = format!("/rest/v1/organizations?id=eq.{}", m.organization_id);
        self.sentinel_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "agent_ceiling": value }))
        })?;
        self.agent_store_org_ceiling(&m.organization_id, &value)?;
        let now = self.sentinel_agent_ceiling()?;
        self.agent_withdraw_capped(&now)?;
        Ok(now)
    }

    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidSentinel("not_sentinel")`.
    pub(crate) fn sentinel_door(&self) -> Result<SentinelDoor> {
        self.sentinel_product()?;
        let mut session = self.fresh_session()?;
        self.sentinel_read_memberships(&mut session)
    }

    fn sentinel_read_memberships(&self, session: &mut Session) -> Result<SentinelDoor> {
        // A refused claim (no invitation, say) still lets the door read.
        let _ = self.sentinel_call(session, |t| {
            self.remote
                .rpc(t, "sentinel_claim_invitations", &json!({}))
                .map(|_| ())
        });
        let rows = self.sentinel_call(session, |t| {
            self.remote.rpc(t, "sentinel_memberships", &json!({}))
        })?;
        let Some(rows) = rows.as_array() else {
            return Err(CoreError::Server("bad_response".into()));
        };
        let mut memberships = Vec::new();
        for r in rows {
            let required = |key: &str| {
                r.get(key)
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))
            };
            if !matches!(
                r.get("deletion_requested_at"),
                Some(Value::Null | Value::String(_))
            ) {
                return Err(CoreError::Server("bad_response".into()));
            }
            if !matches!(r.get("agent_ceiling"), Some(Value::Object(_))) {
                return Err(CoreError::Server("bad_response".into()));
            }
            let tier = r
                .get("scan_max_tier")
                .and_then(Value::as_u64)
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            let tier = u32::try_from(tier)
                .map_err(|_| CoreError::Server("bad_response".into()))?
                .min(2);
            memberships.push(SentinelMembership {
                organization_id: required("organization_id")?.to_owned(),
                name: required("name")?.to_owned(),
                role: required("role")?.to_owned(),
                scan_max_tier: tier,
                deletion_requested_at: r
                    .get("deletion_requested_at")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
            });
        }
        for row in rows {
            if let Some(org) = row.get("organization_id").and_then(Value::as_str) {
                self.agent_store_org_ceiling(org, &row["agent_ceiling"])?;
            }
        }
        self.db().sentinel_replace_memberships(&memberships)?;
        Ok(if memberships.is_empty() {
            SentinelDoor::NeedsOrganization
        } else {
            SentinelDoor::Member(memberships)
        })
    }

    /// Creates the member's organization (self-serve); they are its owner
    /// and work in it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`blank_name`, `too_long`); the remote's errors.
    pub(crate) fn sentinel_create_organization(&self, name: &str) -> Result<SentinelDoor> {
        let name = required(name, 200, "blank_name")?;
        let answer = self.sentinel_rpc("sentinel_create_org", &json!({ "p_name": name }))?;
        if let Some(id) = answer.get("id").and_then(Value::as_str) {
            self.db().meta_set(ACTIVE_ORG, Some(id))?;
        }
        self.sentinel_door()
    }

    /// Leaves the active organization (online); its estate leaves this
    /// device, with the member's own memories and conversations in it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_organization`, `not_a_member`, `last_owner`);
    /// the remote's errors.
    pub(crate) fn sentinel_leave_organization(&self) -> Result<SentinelDoor> {
        let m = self.sentinel_active()?;
        self.sentinel_rpc("sentinel_leave_org", &json!({ "p_org": m.organization_id }))?;
        self.db().meta_set(ACTIVE_ORG, None)?;
        self.sentinel_door()
    }

    // ------------------------------------------------------------ the sync

    /// Sends what is queued for the active organization, then reads its
    /// estate again. A refusal stays on its row with the server's code.
    pub(crate) fn sync_sentinel(&self, session: &mut Session) -> Result<u32> {
        if let SentinelDoor::NeedsOrganization = self.sentinel_read_memberships(session)? {
            return Ok(0);
        }
        let Some(m) = self.sentinel_active_membership()? else {
            return Ok(0);
        };
        let org = m.organization_id.clone();
        let pushed = if m.deletion_requested_at.is_some() {
            0
        } else {
            self.push_sentinel_rows(session, &org)?
        };
        self.sentinel_read_estate(session, &org, &Kind::ALL)?;
        Ok(pushed)
    }

    /// The fallback operation identity of a legacy row with no stored id.
    /// Conflict shadows are evidence about the server, not mutation facts;
    /// `_deleted` is a fact and stays.
    pub(crate) fn sentinel_fallback_operation_id(
        org: &str,
        kind: Kind,
        id: &str,
        revision: i64,
        body: &Value,
    ) -> String {
        let mut facts = body.clone();
        if let Some(obj) = facts.as_object_mut() {
            obj.retain(|key, _| key == DELETED || !key.starts_with('_'));
        }
        Uuid::new_v5(
            &Uuid::NAMESPACE_URL,
            format!("sentinel|{org}|{}|{id}|{revision}|{facts}", kind.table()).as_bytes(),
        )
        .to_string()
    }

    fn push_sentinel_risk_accept(
        &self,
        session: &mut Session,
        org: &str,
        id: &str,
        row: &Value,
    ) -> Result<Value> {
        let args = json!({
            "p_org": org,
            "p_operation_id": id,
            "p_finding_id": row["finding_id"],
            "p_reason": row["reason"],
            "p_expires_at": row["expires_at"],
        });
        match self.sentinel_call(session, |t| {
            self.remote.rpc(t, "sentinel_admit_risk_accept", &args)
        }) {
            Ok(out) => match out.get("error").and_then(Value::as_str) {
                Some(code) => Err(CoreError::Rejected(code.into())),
                None => Ok(out),
            },
            Err(e) => Err(e),
        }
    }

    fn push_sentinel_rows(&self, session: &mut Session, org: &str) -> Result<u32> {
        let mut pushed = 0;
        // Read first: the store's guard must not live across the loop.
        let queued = self.db().sentinel_queued(org)?;
        for (kind, id, revision, body) in queued {
            let base_revision = body.get("sync_revision").and_then(Value::as_i64);
            let operation_id = body.get(OP_ID).and_then(Value::as_str).map_or_else(
                || Self::sentinel_fallback_operation_id(org, kind, &id, revision, &body),
                str::to_owned,
            );
            let deleted = is_deleted(&body);
            let mut row = body.clone();
            if let Some(obj) = row.as_object_mut() {
                obj.retain(|key, _| {
                    !key.starts_with('_') && key != "sync_revision" && key != "updated_at"
                });
            }
            row["organization_id"] = Value::String(org.to_owned());
            let only = |cols: &[&str]| -> Value {
                Value::Object(
                    cols.iter()
                        .filter_map(|c| row.get(*c).map(|v| ((*c).to_owned(), v.clone())))
                        .collect(),
                )
            };
            let sent: Result<Value> = if kind == Kind::RiskAccept {
                self.push_sentinel_risk_accept(session, org, &id, &row)
            } else if kind.push() == Push::Never {
                Ok(Value::Null)
            } else {
                let payload = if deleted {
                    json!({})
                } else {
                    match kind.push() {
                        Push::Upsert(_, cols) | Push::Insert(cols) | Push::Patch(cols) => {
                            only(cols)
                        }
                        Push::Never => unreachable!(),
                    }
                };
                let args = json!({
                    "p_operation_id": operation_id,
                    "p_table": kind.table(),
                    "p_row_id": id,
                    "p_org_id": org,
                    "p_base_revision": base_revision,
                    "p_body": payload,
                    "p_deleted": deleted,
                });
                self.sentinel_call(session, |t| {
                    self.remote.rpc(t, "sentinel_row_sync_write", &args)
                })
            };
            let mut server_revision = None;
            let refused = match sent {
                Ok(result) => {
                    server_revision = result.get("revision").and_then(Value::as_i64);
                    None
                }
                Err(CoreError::Rejected(code)) => Some(code),
                Err(e) => return Err(e),
            };
            if deleted && refused.is_none() {
                self.db().sentinel_forget(kind, org, &id)?;
            } else if deleted {
                self.db().sentinel_restore_deleted(
                    kind,
                    org,
                    &id,
                    revision,
                    &body,
                    refused.as_deref().unwrap_or("sync_failed"),
                )?;
            } else {
                self.db().sentinel_sent(
                    kind,
                    org,
                    &id,
                    revision,
                    refused.as_deref(),
                    server_revision,
                )?;
            }
            if refused.is_none() {
                pushed += 1;
            }
        }
        Ok(pushed)
    }

    /// Reads `kinds` of the organization's estate (and the shared feed and
    /// catalogue) from the server into the store.
    pub(crate) fn sentinel_read_estate(
        &self,
        session: &mut Session,
        org: &str,
        kinds: &[Kind],
    ) -> Result<()> {
        let org_id = Uuid::parse_str(org).map_err(|_| invalid("bad_organization"))?;
        for kind in kinds {
            let mut rows = Vec::new();
            let mut seen = std::collections::HashSet::new();
            let mut after = String::new();
            loop {
                let mut path = if kind.shared() {
                    format!("/rest/v1/{}?select=*{}", kind.table(), kind.read_filter())
                } else {
                    format!(
                        "/rest/v1/{}?select=*&organization_id=eq.{org_id}{}",
                        kind.table(),
                        kind.read_filter()
                    )
                };
                path.push_str("&order=id.asc&limit=500");
                if !after.is_empty() {
                    path.push_str("&id=gt.");
                    path.push_str(&after);
                }
                let answer = self.sentinel_call(session, |t| self.remote.get_rows(t, &path))?;
                let Some(page) = answer.as_array() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if page.is_empty() {
                    break;
                }
                for row in page {
                    let Some(id) = row.get("id").and_then(Value::as_str) else {
                        return Err(CoreError::Server("bad_response".into()));
                    };
                    if Uuid::parse_str(id).is_err()
                        || id.bytes().any(|byte| byte.is_ascii_uppercase())
                    {
                        return Err(CoreError::Server("bad_response".into()));
                    }
                    if !seen.insert(id.to_owned()) || (!after.is_empty() && id <= after.as_str()) {
                        return Err(CoreError::Server("bad_pagination".into()));
                    }
                    id.clone_into(&mut after);
                    rows.push(row.clone());
                }
            }
            self.db().sentinel_apply(*kind, org, &rows)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod revision_tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn an_admitted_revision_survives_a_newer_local_revision() {
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        let org = Uuid::new_v4().to_string();
        let id = Uuid::new_v4().to_string();
        store
            .sentinel_put(Kind::Asset, &org, &id, &json!({"id": id, "name": "first"}))
            .unwrap();
        store
            .sentinel_put(Kind::Asset, &org, &id, &json!({"id": id, "name": "second"}))
            .unwrap();
        let newer_operation = store
            .sentinel_record(Kind::Asset, &org, &id)
            .unwrap()
            .unwrap()[OP_ID]
            .clone();
        store
            .sentinel_sent(Kind::Asset, &org, &id, 1, None, Some(7))
            .unwrap();
        let body = store
            .sentinel_record(Kind::Asset, &org, &id)
            .unwrap()
            .unwrap();
        assert_eq!(body["sync_revision"], json!(7));
        assert_eq!(body[OP_ID], newer_operation);
    }
}
