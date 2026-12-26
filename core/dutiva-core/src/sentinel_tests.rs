//! Sentinel's core against a fake server (ADR-0024): the door, the rules,
//! what leaves the device and what the server's rows become.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex};

use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::remote::{AuthUser, Remote, Session};
use crate::sentinel::*;
use crate::store::{Store, hex};

const USER: &str = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11";

/// Sentinel's project, as far as the core reaches it.
#[derive(Default)]
struct Server {
    /// The member's organizations: id, name, role, scan ceiling.
    orgs: Vec<(String, String, String, u32)>,
    /// Organizations whose owner asked for deletion.
    deletion_requested: BTreeSet<String>,
    /// Rows by table, then id.
    tables: BTreeMap<String, BTreeMap<String, Value>>,
    /// Refuse writes to this table with this code.
    refuse: Option<(String, String)>,
    /// Every write: (method, table or path, body).
    writes: Vec<(String, String, Value)>,
    /// Every row-read path.
    reads: Vec<String>,
    /// Membership reads malformed into an object instead of an array.
    object_reads: BTreeSet<String>,
    /// Membership reads carrying rows missing required fields.
    malformed_rows: BTreeSet<String>,
    /// Every function called: its name and body.
    calls: Vec<(String, Value)>,
    /// Admit a risk accept, then lose its response once.
    drop_risk_accept_response: bool,
    /// Admit one row-sync write, then lose its response once.
    drop_row_sync_response: bool,
    /// Operation receipts keyed by organization and operation id: exact facts and result.
    sync_ops: BTreeMap<String, (String, Value)>,
    /// Managed-enrollment status answers by asset id.
    managed_status: BTreeMap<String, Value>,
    /// A malformed invitation answer when a test injects one.
    managed_invite_response: Option<Value>,
    /// Managed-audit evidence rows in export shape.
    managed_audit_rows: Vec<Value>,
    /// A malformed managed-audit export answer when a test injects one.
    managed_audit_export_response: Option<Value>,
    /// A managed-plan review answer when a test injects one.
    managed_plan_page_response: Option<Value>,
    /// Managed-plan approval answers when a test injects them.
    managed_approve_response: Option<Value>,
    managed_withdraw_response: Option<Value>,
    managed_reserve_response: Option<Value>,
    /// Managed execution pause state and malformed answers when tests inject them.
    managed_execution_paused: bool,
    managed_execution_status_response: Option<Value>,
    managed_pause_response: Option<Value>,
    /// The fake server's monotonic row revision.
    next_sync_revision: i64,
}

#[derive(Clone, Default)]
struct Fake(Arc<Mutex<Server>>);

fn table_of(path: &str) -> String {
    path.trim_start_matches("/rest/v1/")
        .split('?')
        .next()
        .unwrap()
        .to_owned()
}

fn param<'a>(path: &'a str, key: &str) -> Option<&'a str> {
    path.split(['?', '&'])
        .find_map(|p| p.strip_prefix(&format!("{key}=eq.")))
}

#[allow(clippy::too_many_lines)] // the fake server mirrors admission explicitly
fn row_sync_write(s: &mut Server, args: &Value) -> Result<Value> {
    let table = args["p_table"].as_str().unwrap_or_default().to_owned();
    let row_id = args["p_row_id"].as_str().unwrap_or_default().to_owned();
    let org = args["p_org_id"].as_str().unwrap_or_default().to_owned();
    let op = args["p_operation_id"]
        .as_str()
        .unwrap_or_default()
        .to_owned();
    let receipt_key = format!("{org}:{op}");
    let fingerprint = json!({
        "table": table,
        "row_id": row_id,
        "base_revision": args["p_base_revision"],
        "body": args["p_body"],
        "deleted": args["p_deleted"],
    })
    .to_string();
    if let Some((facts, result)) = s.sync_ops.get(&receipt_key) {
        if facts != &fingerprint {
            return Err(CoreError::Rejected("key_conflict".into()));
        }
        return Ok(result.clone());
    }
    if let Some((t, code)) = &s.refuse
        && t == &table
    {
        return Err(CoreError::Rejected(code.clone()));
    }
    let role = s
        .orgs
        .iter()
        .find(|o| o.0 == org)
        .map_or("member", |o| o.2.as_str());
    let admin = matches!(role, "owner" | "admin");
    let deleted = args["p_deleted"].as_bool().unwrap_or(false);
    if deleted && matches!(table.as_str(), "sentinel_assets" | "sentinel_checks") && !admin {
        return Err(CoreError::Rejected("access_denied".into()));
    }
    if table == "sentinel_control_states" && !admin {
        return Err(CoreError::Rejected("access_denied".into()));
    }
    s.next_sync_revision += 1;
    let next_revision = s.next_sync_revision;
    let rows = s.tables.entry(table.clone()).or_default();
    let existing = rows.get(&row_id).cloned();
    let base = args["p_base_revision"].as_i64();
    if deleted {
        if let Some(old) = existing {
            let current = old
                .get("sync_revision")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            if base != Some(current) {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
            rows.remove(&row_id);
        }
        s.writes
            .push(("delete".into(), table.clone(), json!(row_id)));
    } else {
        let payload = args["p_body"].clone();
        if let Some(old) = &existing {
            let current = old
                .get("sync_revision")
                .and_then(Value::as_i64)
                .unwrap_or(0);
            if base != Some(current) {
                return Err(CoreError::Rejected("sync_conflict".into()));
            }
        } else if base.is_some()
            || matches!(table.as_str(), "sentinel_findings" | "sentinel_suggestions")
        {
            return Err(CoreError::Rejected("sync_conflict".into()));
        }
        let mut row = existing.unwrap_or_else(|| json!({}));
        if let (Some(obj), Some(patch)) = (row.as_object_mut(), payload.as_object()) {
            for (k, v) in patch {
                obj.insert(k.clone(), v.clone());
            }
        }
        if row.get("id").is_none() {
            row["id"] = json!(row_id);
        }
        row["organization_id"] = json!(org);
        if table == "sentinel_assets" {
            row["verification"] = row
                .get("verification")
                .cloned()
                .unwrap_or(json!("unverified"));
            row["source"] = row.get("source").cloned().unwrap_or(json!("manual"));
        }
        if matches!(
            table.as_str(),
            "sentinel_assets" | "sentinel_checks" | "sentinel_watch" | "sentinel_attestations"
        ) {
            row["created_by"] = row.get("created_by").cloned().unwrap_or(json!(USER));
        }
        if table == "sentinel_memories" {
            row["user_id"] = json!(USER);
        }
        if table == "sentinel_control_states" {
            row["control_id"] = json!(row_id);
            row["evidence"] = row.get("evidence").cloned().unwrap_or(json!([]));
        }
        row["sync_revision"] = json!(next_revision);
        rows.insert(row_id.clone(), row);
        if matches!(table.as_str(), "sentinel_findings" | "sentinel_suggestions") {
            let path = format!("/rest/v1/{table}?id=eq.{row_id}&organization_id=eq.{org}");
            s.writes.push(("patch".into(), path, payload));
        } else {
            let conflict = if table == "sentinel_control_states" {
                "organization_id,control_id"
            } else {
                "id"
            };
            s.writes
                .push((format!("upsert:{conflict}"), table.clone(), payload));
        }
    }
    let result = json!({"result": "ok", "revision": next_revision, "table": table,
                        "row_id": row_id, "deleted": deleted});
    s.sync_ops
        .insert(receipt_key, (fingerprint, result.clone()));
    Ok(result)
}

#[allow(clippy::too_many_lines)] // the fake server mirrors each managed RPC explicitly
fn managed_rpc(s: &mut Server, name: &str, args: &Value) -> Option<Result<Value>> {
    match name {
        "sentinel_managed_execution_status" => {
            if let Some(response) = &s.managed_execution_status_response {
                return Some(Ok(response.clone()));
            }
            let org = args["p_org"].as_str().unwrap_or_default();
            if !s.orgs.iter().any(|o| o.0 == org) {
                return Some(Ok(Value::Null));
            }
            Some(Ok(json!({
                "organization_id": org,
                "managed_execution_paused": s.managed_execution_paused,
                "managed_execution_paused_at_epoch_microseconds": if s.managed_execution_paused {
                    json!(1_800_000_000_000_000_i64)
                } else {
                    Value::Null
                },
            })))
        }
        "sentinel_managed_set_execution_paused" => {
            if let Some(response) = &s.managed_pause_response {
                return Some(Ok(response.clone()));
            }
            let org = args["p_org"].as_str().unwrap_or_default();
            if !s.orgs.iter().any(|o| o.0 == org) {
                return Some(Ok(json!(false)));
            }
            s.managed_execution_paused = args["p_paused"].as_bool().unwrap_or(false);
            Some(Ok(json!(true)))
        }
        "sentinel_managed_enrollment_status" => {
            let asset = args["p_asset"].as_str().unwrap_or_default();
            Some(Ok(s
                .managed_status
                .get(asset)
                .cloned()
                .unwrap_or(Value::Null)))
        }
        "sentinel_managed_invite" => {
            Some(Ok(s.managed_invite_response.clone().unwrap_or_else(|| {
                json!({
                    "invitation": "22222222-2222-4222-8222-222222222222",
                    "token": "ab".repeat(32),
                })
            })))
        }
        "sentinel_managed_withdraw_invitation" => Some(Ok(json!(
            args["p_invitation"].as_str() != Some("00000000-0000-4000-8000-000000000bad")
        ))),
        "sentinel_managed_revoke_enrollment" => Some(Ok(json!(
            args["p_enrollment"].as_str() != Some("00000000-0000-4000-8000-000000000bad")
        ))),
        "sentinel_managed_offboard_asset" => {
            let asset = args["p_asset"].as_str().unwrap_or_default();
            let found = s
                .tables
                .get_mut("sentinel_assets")
                .and_then(|rows| rows.get_mut(asset));
            if let Some(row) = found {
                let unarchived = row.get("archived_at").is_none_or(Value::is_null);
                if unarchived {
                    s.next_sync_revision += 1;
                    row["archived_at"] = json!("2026-12-20T12:00:00Z");
                    row["sync_revision"] = json!(s.next_sync_revision);
                }
                Some(Ok(json!(true)))
            } else {
                Some(Ok(json!(false)))
            }
        }
        "sentinel_managed_plan_page" => Some(Ok(s
            .managed_plan_page_response
            .clone()
            .unwrap_or(Value::Null))),
        "sentinel_managed_approve_plan" => Some(Ok(s
            .managed_approve_response
            .clone()
            .unwrap_or(json!("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")))),
        "sentinel_managed_withdraw_approval" => Some(Ok(s
            .managed_withdraw_response
            .clone()
            .unwrap_or(json!(true)))),
        "sentinel_managed_reserve_review" => Some(Ok(s
            .managed_reserve_response
            .clone()
            .unwrap_or(json!("reserved_for_review")))),
        "sentinel_managed_audit_export" => {
            if let Some(response) = &s.managed_audit_export_response {
                return Some(Ok(response.clone()));
            }
            let org = args["p_org"].as_str().unwrap_or_default();
            let role = s
                .orgs
                .iter()
                .find(|o| o.0 == org)
                .map_or("member", |o| o.2.as_str());
            if !matches!(role, "owner" | "admin") {
                return Some(Ok(Value::Null));
            }
            let after = args["p_after_sequence"].as_i64().unwrap_or(0);
            let limit =
                usize::try_from(args["p_limit"].as_i64().unwrap_or(100).max(0)).unwrap_or(0);
            let mut rows = s.managed_audit_rows.clone();
            rows.sort_by_key(|row| row["sequence"].as_i64().unwrap_or(0));
            let page_rows: Vec<Value> = rows
                .iter()
                .filter(|row| {
                    row["organization_id"].as_str() == Some(org)
                        && row["sequence"].as_i64().unwrap_or(0) > after
                })
                .take(limit)
                .cloned()
                .collect();
            let next = page_rows
                .last()
                .and_then(|row| row["sequence"].as_i64())
                .unwrap_or(after);
            let has_more = rows.iter().any(|row| {
                row["organization_id"].as_str() == Some(org)
                    && row["sequence"].as_i64().unwrap_or(0) > next
            });
            Some(Ok(json!({
                "export_version": 1,
                "hash_domain": "DUTIVA-SENTINEL-MANAGED-AUDIT-V1",
                "organization_id": org,
                "after_sequence": after,
                "limit": args["p_limit"].as_i64().unwrap_or(100),
                "next_after_sequence": next,
                "has_more": has_more,
                "rows": page_rows,
            })))
        }
        _ => None,
    }
}

fn estate_page(s: &Server, path: &str, org: Option<&str>) -> Value {
    let table = table_of(path);
    let after = path
        .split(['?', '&'])
        .find_map(|part| part.strip_prefix("id=gt."))
        .unwrap_or_default();
    let limit = path
        .split(['?', '&'])
        .find_map(|part| part.strip_prefix("limit="))
        .and_then(|value| value.parse::<usize>().ok())
        .unwrap_or(usize::MAX);
    let order = path
        .split(['?', '&'])
        .find_map(|part| part.strip_prefix("order="))
        .unwrap_or_default();
    let first_order = order.split(',').next().unwrap_or_default();
    let order_column = first_order.split('.').next().unwrap_or_default();
    let descending = first_order.contains(".desc");
    Value::Array(s.tables.get(&table).map_or_else(Vec::new, |rows| {
        let mut page: Vec<Value> = rows
            .values()
            .filter(|row| {
                org.is_none_or(|o| row["organization_id"] == json!(o))
                    && (!path.contains("status=eq.pending") || row["status"] == json!("pending"))
                    && (after.is_empty() || row["id"].as_str().unwrap_or_default() > after)
            })
            .cloned()
            .collect();
        if order_column == "id" {
            page.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
        } else if !order_column.is_empty() {
            let key = |row: &Value| {
                row.get(order_column)
                    .map_or_else(String::new, Value::to_string)
            };
            if descending {
                page.sort_by_key(|row| std::cmp::Reverse(key(row)));
            } else {
                page.sort_by_key(&key);
            }
        }
        page.truncate(limit.min(500));
        page
    }))
}

impl Remote for Fake {
    fn domain(&self) -> &'static str {
        "sentinel"
    }
    fn request_code(&self, _: &str) -> Result<()> {
        Ok(())
    }
    fn verify_code(&self, email: &str, _: &str) -> Result<Session> {
        Ok(Session {
            access_token: "t".into(),
            refresh_token: "r".into(),
            expires_at: i64::MAX / 2,
            user_id: USER.into(),
            email: email.into(),
        })
    }
    fn get_user(&self, _: &str) -> Result<AuthUser> {
        Err(CoreError::Offline)
    }
    fn refresh(&self, _: &str) -> Result<Session> {
        Err(CoreError::SignedOut)
    }
    fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
        Err(CoreError::Offline)
    }
    fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
        Err(CoreError::Offline)
    }
    fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<crate::ledger::ServerCashEvent>> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "memory")]
    fn push_memory(
        &self,
        _: &str,
        _: &crate::memory::MemoryOp,
    ) -> Result<Option<crate::memory::MemoryReceipt>> {
        panic!("Sentinel has no personal memory vault")
    }
    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        _: &str,
        _since_seq: i64,
        _: u32,
    ) -> Result<crate::memory::MemoryPull> {
        panic!("Sentinel has no personal memory vault")
    }
    #[cfg(feature = "checkin")]
    fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
        panic!("Sentinel has no check-ins")
    }
    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        _: &str,
        _: u32,
        _: &[String],
    ) -> Result<(
        Vec<crate::checkin::ServerCheckin>,
        Vec<crate::checkin::ServerCheckinState>,
    )> {
        panic!("Sentinel has no check-ins")
    }
    #[allow(clippy::too_many_lines)]
    fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
        let mut s = self.0.lock().unwrap();
        s.calls.push((name.to_owned(), args.clone()));
        if let Some(out) = managed_rpc(&mut s, name, args) {
            return out;
        }
        if name == "sentinel_memberships" && s.object_reads.contains(name) {
            return Ok(json!({}));
        }
        if name == "sentinel_memberships" && s.malformed_rows.contains(name) {
            return Ok(json!([{"organization_id": "dddddddd-0000-4000-8000-0000000000aa"}]));
        }
        match name {
            "sentinel_claim_invitations" => Ok(json!(0)),
            "sentinel_memberships" => Ok(Value::Array(
                s.orgs
                    .iter()
                    .map(|(id, name, role, tier)| {
                        json!({"organization_id": id, "name": name, "role": role,
                               "scan_max_tier": tier,
                               "deletion_requested_at": if s.deletion_requested.contains(id) {
                                   json!("2026-12-24T00:00:00Z")
                               } else {
                                   Value::Null
                               },
                               "agent_ceiling": {}})
                    })
                    .collect(),
            )),
            "sentinel_create_org" => {
                let id = Uuid::new_v4().to_string();
                let name = args["p_name"].as_str().unwrap().to_owned();
                s.orgs.push((id.clone(), name, "owner".into(), 1));
                Ok(json!({"id": id}))
            }
            "sentinel_request_deletion" => {
                let org = args["p_org"].as_str().unwrap_or_default();
                let typed = args["p_typed_name"].as_str().unwrap_or_default();
                let Some((_, name, role, _)) = s.orgs.iter().find(|o| o.0 == org) else {
                    return Ok(json!({"error": "not_allowed"}));
                };
                if role != "owner" {
                    return Ok(json!({"error": "not_allowed"}));
                }
                if typed != name {
                    return Ok(json!({"error": "name_mismatch"}));
                }
                s.deletion_requested.insert(org.to_owned());
                Ok(json!({}))
            }
            "sentinel_cancel_deletion" => {
                let org = args["p_org"].as_str().unwrap_or_default();
                if !s.deletion_requested.remove(org) {
                    return Ok(json!({"error": "not_requested"}));
                }
                Ok(json!({}))
            }
            "sentinel_row_sync_write" => {
                let out = row_sync_write(&mut s, args)?;
                if s.drop_row_sync_response {
                    s.drop_row_sync_response = false;
                    return Err(CoreError::Offline);
                }
                Ok(out)
            }
            "sentinel_admit_risk_accept" => {
                let org = args["p_org"].as_str().unwrap_or_default();
                let op = args["p_operation_id"].as_str().unwrap_or_default();
                let role = s.orgs.iter().find(|o| o.0 == org).map(|o| o.2.as_str());
                if !matches!(role, Some("owner" | "admin")) {
                    return Ok(json!({"error": "admin_only"}));
                }
                let row = json!({
                    "id": op,
                    "organization_id": org,
                    "finding_id": args["p_finding_id"],
                    "reason": args["p_reason"],
                    "expires_at": args["p_expires_at"],
                });
                let rows = s.tables.entry("sentinel_risk_accepts".into()).or_default();
                if let Some(existing) = rows.get(op) {
                    if existing == &row {
                        return Ok(json!({"ok": true, "replayed": true}));
                    }
                    return Ok(json!({"error": "key_conflict"}));
                }
                rows.insert(op.to_owned(), row);
                if s.drop_risk_accept_response {
                    s.drop_risk_accept_response = false;
                    return Err(CoreError::Offline);
                }
                Ok(json!({"ok": true, "replayed": false}))
            }
            "sentinel_leave_org" => {
                let id = args["p_org"].as_str().unwrap();
                let at = s.orgs.iter().position(|o| o.0 == id).unwrap();
                if s.orgs[at].2 == "owner" {
                    return Ok(json!({"error": "last_owner"}));
                }
                s.orgs.remove(at);
                Ok(json!({}))
            }
            "sentinel_start_verification" => {
                let asset = args["p_asset"].as_str().unwrap().to_owned();
                if let Some(a) = s
                    .tables
                    .get_mut("sentinel_assets")
                    .and_then(|t| t.get_mut(&asset))
                {
                    a["verification"] = json!("pending");
                }
                Ok(json!({
                "verification_id": "11111111-1111-4111-8111-111111111111",
                "token": "ab".repeat(20),
                "record_name": "_sentinel-verify.maple.ca",
                "record_value": format!("sentinel-verification={}", "ab".repeat(20)),
                "file_path": null,
                "expires_at": "2026-11-25T12:00:00Z",
                }))
            }
            "sentinel_team" => Ok(json!([
                {"user_id": USER, "email": "ada@maple.ca", "role": "owner",
                 "joined_at": "2026-11-23T00:00:00Z"}
            ])),
            _ => Err(CoreError::Rejected("unknown".into())),
        }
    }
    fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
        let mut s = self.0.lock().unwrap();
        s.reads.push(path.to_owned());
        let table = table_of(path);
        if table == "organizations" {
            let ids = path
                .split("id=in.(")
                .nth(1)
                .and_then(|rest| rest.split(')').next())
                .unwrap_or_default()
                .split(',')
                .filter(|id| !id.is_empty())
                .take(1000)
                .map(|id| json!({"id": id, "agent_ceiling": {}}))
                .collect();
            return Ok(Value::Array(ids));
        }
        let org = param(path, "organization_id");
        if table == "org_invites" {
            let after = path
                .split(['?', '&'])
                .find_map(|part| part.strip_prefix("id=gt."))
                .unwrap_or_default();
            let limit = path
                .split(['?', '&'])
                .find_map(|part| part.strip_prefix("limit="))
                .and_then(|value| value.parse::<usize>().ok())
                .unwrap_or(usize::MAX);
            return Ok(Value::Array(s.tables.get(&table).map_or_else(
                Vec::new,
                |rows| {
                    let mut page: Vec<Value> = rows
                        .values()
                        .filter(|row| {
                            org.is_none_or(|o| row["organization_id"] == json!(o))
                                && (!path.contains("accepted_at=is.null")
                                    || row.get("accepted_at").is_none_or(Value::is_null))
                        })
                        .filter(|row| {
                            after.is_empty() || row["id"].as_str().unwrap_or_default() > after
                        })
                        .cloned()
                        .collect();
                    page.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
                    page.into_iter().take(limit.min(500)).collect()
                },
            )));
        }
        Ok(estate_page(&s, path, org))
    }
    fn call_function(&self, _: &str, name: &str, body: &Value) -> Result<Value> {
        let mut s = self.0.lock().unwrap();
        s.calls.push((name.to_owned(), body.clone()));
        match (name, body["action"].as_str(), body["kind"].as_str()) {
            ("sentinel-bot", Some("verify-asset"), _) => Ok(json!({
                "verified": false, "result": "not_found", "proven_addresses": []})),
            ("sentinel-bot", Some("run"), _) => Ok(json!({"run_id": "r-1"})),
            ("sentinel-bot", Some("delete-account"), _) => {
                if s.orgs.iter().any(|o| o.2 == "owner") {
                    Err(CoreError::Rejected("last_owner".into()))
                } else {
                    Ok(json!({"deleted": true}))
                }
            }
            ("sentinel-ai", _, Some("accept-suggestion")) => Ok(json!({"ref_id": "c-1"})),
            ("sentinel-ai", _, Some("chat")) => Ok(json!({
                "thread_id": "77777777-7777-4777-8777-777777777777",
                "reply": "Telnet answers on 23/tcp. Close it or justify it.",
                "suggestion_id": "s-1", "sources": ["f-1"], "crisis": false})),
            _ => Err(CoreError::Rejected("unknown".into())),
        }
    }
    fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
        let mut s = self.0.lock().unwrap();
        assert!(
            param(path, "organization_id").is_some(),
            "a delete is scoped to the organization"
        );
        let table = table_of(path);
        let id = param(path, "id").unwrap().to_owned();
        s.writes.push(("delete".into(), table.clone(), json!(id)));
        if let Some(rows) = s.tables.get_mut(&table) {
            rows.remove(&id);
        }
        Ok(())
    }
    fn patch_rows(&self, _: &str, path: &str, fields: &Value) -> Result<()> {
        let mut s = self.0.lock().unwrap();
        let table = table_of(path);
        s.writes
            .push(("patch".into(), path.to_owned(), fields.clone()));
        if let Some(id) = param(path, "id")
            && let Some(row) = s.tables.get_mut(&table).and_then(|t| t.get_mut(id))
            && let (Some(r), Some(f)) = (row.as_object_mut(), fields.as_object())
        {
            for (k, v) in f {
                r.insert(k.clone(), v.clone());
            }
        }
        Ok(())
    }
    fn insert_member_row(&self, _: &str, table: &str, row: &Value) -> Result<()> {
        let mut s = self.0.lock().unwrap();
        s.writes
            .push(("insert".into(), table.to_owned(), row.clone()));
        let id = row["id"]
            .as_str()
            .map_or_else(|| Uuid::new_v4().to_string(), str::to_owned);
        s.tables
            .entry(table.into())
            .or_default()
            .insert(id, row.clone());
        Ok(())
    }
    fn upsert_member_row(&self, _: &str, table: &str, conflict: &str, row: &Value) -> Result<()> {
        let mut s = self.0.lock().unwrap();
        if let Some((t, code)) = &s.refuse
            && t == table
        {
            return Err(CoreError::Rejected(code.clone()));
        }
        s.writes
            .push((format!("upsert:{conflict}"), table.to_owned(), row.clone()));
        let id = row["id"]
            .as_str()
            .or_else(|| row["control_id"].as_str())
            .unwrap()
            .to_owned();
        // As Postgres would: an update keeps the columns not sent; a new
        // asset takes the server's defaults.
        let rows = s.tables.entry(table.into()).or_default();
        let merged = match rows.get(&id) {
            Some(old) => {
                let mut m = old.clone();
                for (k, v) in row.as_object().unwrap() {
                    m[k] = v.clone();
                }
                m
            }
            None if table == "sentinel_assets" => {
                let mut m = row.clone();
                m["verification"] = json!("unverified");
                m["source"] = json!("manual");
                m
            }
            None => row.clone(),
        };
        rows.insert(id, merged);
        Ok(())
    }
}

fn core(fake: &Fake) -> Core {
    let core = Core::with_store(
        Store::open_in_memory(&[7; 32]).unwrap(),
        Box::new(fake.clone()),
    );
    core.verify_code("ada@maple.ca", "123456").unwrap();
    core
}

fn refused<T: std::fmt::Debug>(r: Result<T>) -> String {
    match r {
        Err(CoreError::InvalidSentinel(c)) => c,
        other => panic!("{other:?}"),
    }
}

fn managed_audit_row(
    org: &str,
    sequence: i64,
    action: &str,
    outcome: &str,
    actor_role: &str,
    previous_hash: Option<&str>,
    detail: &Value,
) -> Value {
    let detail_text = serde_json::to_string(&detail).unwrap();
    let created = 1_700_000_000_000_000 + sequence;
    let canonical = format!(
        "DUTIVA-SENTINEL-MANAGED-AUDIT-V1\n{org}\n\n{action}\n{outcome}\n{actor_role}\n{detail_text}\n{created}\n{}",
        previous_hash.unwrap_or("")
    );
    let row_hash = hex(&Sha256::digest(canonical.as_bytes()));
    json!({
        "sequence": sequence,
        "id": format!("aaaaaaaa-aaaa-4aaa-8aaa-{sequence:012}"),
        "organization_id": org,
        "command_id": null,
        "action": action,
        "outcome": outcome,
        "actor_role": actor_role,
        "detail": detail,
        "detail_text": detail_text,
        "created_at_epoch_microseconds": created,
        "previous_hash": previous_hash,
        "row_hash": row_hash,
    })
}

fn rehash_managed_audit_row(row: &mut Value) {
    let canonical = format!(
        "DUTIVA-SENTINEL-MANAGED-AUDIT-V1
{}
{}
{}
{}
{}
{}
{}
{}",
        row["organization_id"].as_str().unwrap(),
        row["command_id"].as_str().unwrap_or(""),
        row["action"].as_str().unwrap(),
        row["outcome"].as_str().unwrap(),
        row["actor_role"].as_str().unwrap(),
        row["detail_text"].as_str().unwrap(),
        row["created_at_epoch_microseconds"].as_i64().unwrap(),
        row["previous_hash"].as_str().unwrap_or("")
    );
    row["row_hash"] = json!(hex(&Sha256::digest(canonical.as_bytes())));
}

fn managed_audit_page(org: &str, after: i64, rows: &[Value], has_more: bool) -> Value {
    let next = rows
        .last()
        .and_then(|row| row["sequence"].as_i64())
        .unwrap_or(after);
    json!({
        "export_version": 1,
        "hash_domain": "DUTIVA-SENTINEL-MANAGED-AUDIT-V1",
        "organization_id": org,
        "after_sequence": after,
        "limit": 100,
        "next_after_sequence": next,
        "has_more": has_more,
        "rows": rows,
    })
}

fn managed_audit_chain(org: &str, count: i64) -> Vec<Value> {
    let mut rows = Vec::new();
    let mut previous = None;
    for sequence in 1..=count {
        let row = managed_audit_row(
            org,
            sequence,
            if sequence % 2 == 0 {
                "offboard_asset"
            } else {
                "revoke_enrollment"
            },
            if sequence % 2 == 0 {
                "offboarded"
            } else {
                "revoked"
            },
            "authenticated",
            previous.as_deref(),
            &json!({"sequence": sequence}),
        );
        previous = row["row_hash"].as_str().map(str::to_owned);
        rows.push(row);
    }
    rows
}

/// A member of an organization named Maple, with `role`.
fn member(role: &str) -> (Fake, Core, String) {
    let fake = Fake::default();
    let core = core(&fake);
    core.sentinel()
        .sentinel_create_organization("Maple")
        .unwrap();
    let org = core.sentinel().sentinel_active().unwrap().organization_id;
    fake.0.lock().unwrap().orgs[0].2 = role.into();
    core.sentinel().sentinel_door().unwrap();
    (fake, core, org)
}

/// A row the server wrote, put on the fake and read into the device.
fn server_row(fake: &Fake, core: &Core, table: &str, row: Value) {
    let id = row["id"]
        .as_str()
        .or_else(|| row["control_id"].as_str())
        .unwrap()
        .to_owned();
    let mut row = row;
    {
        let mut s = fake.0.lock().unwrap();
        if row.get("sync_revision").is_none() {
            s.next_sync_revision += 1;
            row["sync_revision"] = json!(s.next_sync_revision);
        }
        s.tables.entry(table.into()).or_default().insert(id, row);
    }
    core.sync().unwrap();
}

fn writes(fake: &Fake) -> Vec<(String, String, Value)> {
    std::mem::take(&mut fake.0.lock().unwrap().writes)
}

fn domain(id: &str) -> SentinelAsset {
    SentinelAsset {
        id: id.into(),
        kind: "domain".into(),
        identifier: "maple.ca".into(),
        ..SentinelAsset::default()
    }
}

#[test]
fn deletion_request_holds_new_work_and_queued_writes_until_cancelled() {
    let (fake, core, _) = member("owner");
    let queued = core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    assert_eq!(
        refused(core.sentinel().sentinel_request_deletion("wrong")),
        "name_mismatch"
    );
    core.sentinel().sentinel_request_deletion("Maple").unwrap();
    let membership = core.sentinel().sentinel_active().unwrap();
    assert!(membership.deletion_requested_at.is_some());
    assert_eq!(
        core.sentinel().sentinel_asset(&queued).unwrap().identifier,
        "maple.ca",
        "a deletion-requested estate remains readable for export"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&SentinelAsset {
            id: queued.clone(),
            ..domain("")
        })),
        "organization_deletion"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_start_verification(&queued, "dns_txt")
        ),
        "organization_deletion"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_vigil_send(None, "ordinary question", "en", &[])
        ),
        "organization_deletion"
    );
    fake.0.lock().unwrap().calls.clear();
    core.sync().unwrap();
    assert!(
        !fake
            .0
            .lock()
            .unwrap()
            .calls
            .iter()
            .any(|(name, _)| name == "sentinel_row_sync_write"),
        "a write queued before deletion is held locally, not admitted while deletion is pending"
    );
    assert!(
        core.sentinel()
            .sentinel_asset(&queued)
            .unwrap()
            .sync
            .pending,
        "the held write survives the deletion-window sync for recovery"
    );
    core.sentinel().sentinel_cancel_deletion().unwrap();
    assert!(
        core.sentinel()
            .sentinel_active()
            .unwrap()
            .deletion_requested_at
            .is_none()
    );
    core.sync().unwrap();
    assert!(
        fake.0
            .lock()
            .unwrap()
            .tables
            .get("sentinel_assets")
            .is_some_and(|rows| rows.contains_key(&queued)),
        "cancelling deletion lets the pre-request queued write finish"
    );
}

#[test]
fn the_door_makes_an_organization_and_its_creator_owns_it() {
    let fake = Fake::default();
    let core = core(&fake);
    assert_eq!(
        core.sentinel().sentinel_door().unwrap(),
        SentinelDoor::NeedsOrganization
    );
    assert_eq!(
        refused(core.sentinel().sentinel_create_organization("  ")),
        "blank_name"
    );
    let SentinelDoor::Member(all) = core
        .sentinel()
        .sentinel_create_organization(" Érable & Cie ")
        .unwrap()
    else {
        panic!()
    };
    assert_eq!(all[0].name, "Érable & Cie");
    assert!(all[0].manages());
    assert_eq!(all[0].scan_max_tier, 1);
    assert_eq!(
        refused(core.sentinel().sentinel_leave_organization()),
        "last_owner"
    );
    assert_eq!(
        core.sentinel().sentinel_team().unwrap()[0].email,
        "ada@maple.ca"
    );
}

fn seed_open_invitation(fake: &Fake, org: &str, key: &str, id: &str, index: usize) {
    fake.0.lock().unwrap().tables
        .entry("org_invites".into())
        .or_default()
        .insert(
            key.into(),
            json!({"id": id, "organization_id": org, "email": format!("invite-{index:03}@example.test"),
                   "role": if index.is_multiple_of(5) { "admin" } else { "member" },
                   "expires_at": "2027-01-02T00:00:00Z", "invited_by": USER,
                   "created_at": format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60),
                   "accepted_at": null}),
        );
}

#[test]
fn a_capped_sentinel_invitation_list_still_lists_every_open_invitation() {
    let (fake, core, org) = member("owner");
    let target = "00000000-0000-4000-8000-0000000001f4";
    for index in 0..=500 {
        let id = if index == 500 {
            target.to_owned()
        } else {
            format!("00000000-0000-4000-8000-{index:012x}")
        };
        seed_open_invitation(&fake, &org, &format!("row-{index}"), &id, index);
    }
    let invitations = core.sentinel().sentinel_invites().unwrap();
    assert_eq!(invitations.len(), 501);
    assert!(invitations.iter().any(|row| row.id == target));
    assert_eq!(
        invitations.first().map(|row| row.id.as_str()),
        Some("00000000-0000-4000-8000-000000000000")
    );
    assert!(
        fake.0
            .lock()
            .unwrap()
            .reads
            .iter()
            .any(|path| path.starts_with("/rest/v1/org_invites?")
                && path.contains(&format!("id=gt.{target}"))),
        "the terminal empty-page read is required"
    );
}

#[test]
fn malformed_sentinel_invitation_evidence_fails_closed() {
    let (fake, core, org) = member("owner");
    seed_open_invitation(&fake, &org, "bad", "not-a-uuid", 0);
    assert!(matches!(
        core.sentinel().sentinel_invites(),
        Err(CoreError::Server(error_code)) if error_code == "bad_response"
    ));
}

#[test]
fn duplicated_sentinel_invitation_evidence_fails_closed() {
    let (fake, core, org) = member("owner");
    let duplicated = "00000000-0000-4000-8000-0000000000d1";
    seed_open_invitation(&fake, &org, "a", duplicated, 0);
    seed_open_invitation(&fake, &org, "b", duplicated, 1);
    assert!(matches!(
        core.sentinel().sentinel_invites(),
        Err(CoreError::Server(error_code)) if error_code == "bad_pagination"
    ));
}

fn empty_managed_status() -> Value {
    json!({
        "enrollable": true,
        "offboarded": false,
        "enrollment_state": "none",
        "enrollment_id": null,
        "enrollment_expires_at": null,
        "invitation_state": "none",
        "invitation_id": null,
        "invitation_expires_at": null,
    })
}

fn assert_bad_managed_status_shapes(fake: &Fake, core: &Core, asset: &str, invitation: &str) {
    for bad in [
        json!({"enrollable": true}),
        json!({
            "enrollable": true,
            "offboarded": false,
            "enrollment_state": "active",
            "enrollment_id": null,
            "enrollment_expires_at": null,
            "invitation_state": "none",
            "invitation_id": null,
            "invitation_expires_at": null,
        }),
        json!({
            "enrollable": true,
            "offboarded": false,
            "enrollment_state": "unknown",
            "enrollment_id": null,
            "enrollment_expires_at": null,
            "invitation_state": "none",
            "invitation_id": null,
            "invitation_expires_at": null,
        }),
        json!({
            "enrollable": true,
            "offboarded": false,
            "enrollment_state": "none",
            "enrollment_id": null,
            "enrollment_expires_at": null,
            "invitation_state": "none",
            "invitation_id": null,
            "invitation_expires_at": null,
            "token": "must not appear",
        }),
        json!({
            "enrollable": true,
            "offboarded": false,
            "enrollment_state": "none",
            "enrollment_id": null,
            "enrollment_expires_at": null,
            "invitation_state": "outstanding",
            "invitation_id": invitation,
            "invitation_expires_at": "not a time",
        }),
    ] {
        fake.0
            .lock()
            .unwrap()
            .managed_status
            .insert(asset.into(), bad);
        assert_eq!(
            refused(core.sentinel().sentinel_managed_enrollment_status(asset)),
            "bad_managed_status"
        );
    }
}

#[test]
fn managed_enrollment_control_is_exact_and_fail_closed() {
    let (fake, core, org) = member("owner");
    let asset = "33333333-3333-4333-8333-333333333333";
    let enrollment = "44444444-4444-4444-8444-444444444444";
    let invitation = "22222222-2222-4222-8222-222222222222";
    let mut status = empty_managed_status();
    status["enrollment_state"] = json!("active");
    status["enrollment_id"] = json!(enrollment);
    status["enrollment_expires_at"] = json!("2027-01-18T12:00:00Z");
    status["invitation_state"] = json!("outstanding");
    status["invitation_id"] = json!(invitation);
    status["invitation_expires_at"] = json!("2026-12-19T20:01:02.123456+00:00");
    fake.0
        .lock()
        .unwrap()
        .managed_status
        .insert(asset.into(), status);

    let read = core
        .sentinel()
        .sentinel_managed_enrollment_status(asset)
        .unwrap();
    assert!(read.enrollable);
    assert!(!read.offboarded);
    assert_eq!(read.enrollment_state, "active");
    assert_eq!(read.enrollment_id.as_deref(), Some(enrollment));
    assert_eq!(
        read.enrollment_expires_at.as_deref(),
        Some("2027-01-18T12:00:00Z")
    );
    assert_eq!(read.invitation_state, "outstanding");
    assert_eq!(read.invitation_id.as_deref(), Some(invitation));
    assert_eq!(
        read.invitation_expires_at.as_deref(),
        Some("2026-12-19T20:01:02.123456+00:00")
    );

    assert_bad_managed_status_shapes(&fake, &core, asset, invitation);
    fake.0.lock().unwrap().managed_status.remove(asset);
    assert_eq!(
        refused(core.sentinel().sentinel_managed_enrollment_status(asset)),
        "not_found"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_enrollment_status("not-a-uuid")
        ),
        "not_found"
    );

    let minted = core.sentinel().sentinel_managed_invite(asset).unwrap();
    assert_eq!(minted.id, invitation);
    assert_eq!(minted.token, "ab".repeat(32));
    core.sentinel()
        .sentinel_managed_withdraw_invitation(asset, invitation)
        .unwrap();
    core.sentinel()
        .sentinel_managed_revoke_enrollment(asset, enrollment)
        .unwrap();
    let bad = "00000000-0000-4000-8000-000000000bad";
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_withdraw_invitation(asset, bad)
        ),
        "managed_state_changed"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_revoke_enrollment(asset, bad)
        ),
        "managed_state_changed"
    );

    let calls = fake.0.lock().unwrap().calls.clone();
    let status_call = calls
        .iter()
        .find(|(name, _)| name == "sentinel_managed_enrollment_status")
        .unwrap();
    assert_eq!(status_call.1["p_org"], json!(org));
    assert_eq!(status_call.1["p_asset"], json!(asset));
    for (name, key, id) in [
        ("sentinel_managed_invite", "p_asset", asset),
        (
            "sentinel_managed_withdraw_invitation",
            "p_invitation",
            invitation,
        ),
        (
            "sentinel_managed_revoke_enrollment",
            "p_enrollment",
            enrollment,
        ),
    ] {
        let call = calls.iter().find(|(n, _)| n == name).unwrap();
        assert_eq!(call.1[key], json!(id), "{name}");
    }
}

#[test]
fn managed_invitation_shape_is_fail_closed() {
    let (fake, core, _) = member("owner");
    let asset = "33333333-3333-4333-8333-333333333333";
    fake.0.lock().unwrap().managed_invite_response = Some(Value::Null);
    assert_eq!(
        refused(core.sentinel().sentinel_managed_invite(asset)),
        "not_found"
    );
    for bad in [
        json!({"invitation": "22222222-2222-4222-8222-222222222222"}),
        json!({
            "invitation": "not-a-uuid",
            "token": "ab".repeat(32),
        }),
        json!({
            "invitation": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa".to_uppercase(),
            "token": "ab".repeat(32),
        }),
        json!({
            "invitation": "22222222-2222-4222-8222-222222222222",
            "token": "AB".repeat(32),
        }),
        json!({
            "invitation": "22222222-2222-4222-8222-222222222222",
            "token": "ab".repeat(32),
            "extra": true,
        }),
    ] {
        fake.0.lock().unwrap().managed_invite_response = Some(bad);
        assert_eq!(
            refused(core.sentinel().sentinel_managed_invite(asset)),
            "bad_managed_status"
        );
    }
}

#[test]
fn managed_enrollment_control_is_admin_only_before_the_network() {
    let (fake, core, _) = member("member");
    let asset = "33333333-3333-4333-8333-333333333333";
    assert_eq!(
        refused(core.sentinel().sentinel_managed_enrollment_status(asset)),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_managed_invite(asset)),
        "admin_only"
    );
    assert_eq!(
        refused(
            core.sentinel().sentinel_managed_withdraw_invitation(
                asset,
                "22222222-2222-4222-8222-222222222222"
            )
        ),
        "admin_only"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_revoke_enrollment(asset, "44444444-4444-4444-8444-444444444444")
        ),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_managed_offboard_asset(asset)),
        "admin_only"
    );
    assert!(
        !fake
            .0
            .lock()
            .unwrap()
            .calls
            .iter()
            .any(|(name, _)| name.starts_with("sentinel_managed"))
    );
}

#[test]
fn identifiers_take_the_canonical_form_the_server_keeps() {
    let c = |k: &str, i: &str| sentinel_canonical_identifier(k, i);
    assert_eq!(
        c("domain", " HTTPS://Maple.CA./about?x=1 ").unwrap(),
        "maple.ca"
    );
    assert_eq!(c("domain", "app.maple.ca").unwrap(), "app.maple.ca");
    for bad in [
        "maple",
        "-maple.ca",
        "maple.ca:443",
        "*.maple.ca",
        "érable.ca",
        "a@maple.ca",
        "maple.123",
    ] {
        assert_eq!(refused(c("domain", bad)), "bad_identifier", "{bad}");
    }
    assert_eq!(c("host", "203.0.113.7").unwrap(), "203.0.113.7");
    // IPv6 as Postgres writes it (`host(inet)`): lowercase, compressed.
    assert_eq!(c("host", "[2001:DB8:0:0:0:0:0:7]").unwrap(), "2001:db8::7");
    assert_eq!(c("host", "NS1.Maple.ca").unwrap(), "ns1.maple.ca");
    assert_eq!(
        c("service", "app.maple.ca/login").unwrap(),
        "https://app.maple.ca"
    );
    assert_eq!(
        c("service", "https://app.maple.ca:443").unwrap(),
        "https://app.maple.ca"
    );
    assert_eq!(
        c("service", "http://app.maple.ca:8080/").unwrap(),
        "http://app.maple.ca:8080"
    );
    assert_eq!(
        refused(c("service", "ftp://app.maple.ca")),
        "bad_identifier"
    );
    assert_eq!(
        refused(c("service", "https://user@app.maple.ca")),
        "bad_identifier"
    );
    assert_eq!(
        c("repo", "https://GitLab.com/Maple/Site.git/").unwrap(),
        "gitlab.com/maple/site"
    );
    assert_eq!(
        refused(c("repo", "gitlab.com/maple/../x")),
        "bad_identifier"
    );
    assert_eq!(refused(c("repo", "gitlab.com")), "bad_identifier");
    assert_eq!(c("device", "  Ada's laptop ").unwrap(), "Ada's laptop");
    assert_eq!(refused(c("account", "")), "bad_identifier");
    assert_eq!(refused(c("email", "a@maple.ca")), "bad_kind");
}

#[test]
fn a_probe_reaches_only_public_unicast_addresses() {
    for public in [
        "93.184.215.14",
        "8.8.8.8",
        "2606:4700::1111",
        "::ffff:8.8.8.8",
    ] {
        assert!(sentinel_address_public(public), "{public}");
    }
    for private in [
        "10.0.0.4",
        "172.16.3.1",
        "192.168.1.1",
        "127.0.0.1",
        "169.254.169.254",
        "100.64.0.1",
        "0.0.0.0",
        "224.0.0.1",
        "255.255.255.255",
        "192.0.2.1",
        "198.51.100.1",
        "203.0.113.7",
        "198.18.0.1",
        "240.0.0.1",
        "::1",
        "fe80::1",
        "fc00::1",
        "fd12:3456::1",
        "2001:db8::7",
        "2002::1",
        "64:ff9b::808:808",
        "::ffff:10.0.0.1",
        "ff02::1",
        "not an address",
    ] {
        assert!(!sentinel_address_public(private), "{private}");
    }
}

#[test]
fn the_gate_needs_verification_policy_ports_and_a_current_proof() {
    let now = OffsetDateTime::now_utc();
    let later = rfc3339(now + Duration::days(10));
    let earlier = rfc3339(now - Duration::days(1));
    let mut host = SentinelAsset {
        id: "h".into(),
        kind: "host".into(),
        identifier: "93.184.215.14".into(),
        verification: "unverified".into(),
        probe_max_tier: 2,
        probe_ports: vec![443],
        ..SentinelAsset::default()
    };
    let proof = |addr: &str, until: &str| SentinelAddressProof {
        asset_id: "h".into(),
        address: addr.into(),
        expires_at: Some(until.into()),
        ..SentinelAddressProof::default()
    };
    let gate = |a: &SentinelAsset, ceiling: u32, kind: &str, proofs: &[SentinelAddressProof]| {
        sentinel_probe_gate(a, ceiling, kind, proofs, now)
            .reason
            .unwrap_or_else(|| "ok".into())
    };
    // Passive checks always evaluate.
    assert_eq!(gate(&host, 0, "dns_record", &[]), "ok");
    assert_eq!(gate(&host, 2, "http_surface", &[]), "not_verified");
    host.verification = "verified".into();
    assert_eq!(
        gate(&host, 0, "http_surface", &[]),
        "over_policy",
        "the ceiling caps it"
    );
    assert_eq!(gate(&host, 1, "http_surface", &[]), "ok");
    assert_eq!(gate(&host, 1, "port_surface", &[]), "over_policy");
    assert_eq!(gate(&host, 2, "port_surface", &[]), "no_proof");
    assert_eq!(
        gate(
            &host,
            2,
            "port_surface",
            &[proof("93.184.215.14", &earlier)]
        ),
        "no_proof",
        "a lapsed proof"
    );
    assert_eq!(
        gate(&host, 2, "port_surface", &[proof("10.0.0.4", &later)]),
        "no_proof",
        "a private address proves nothing"
    );
    assert_eq!(
        gate(&host, 2, "port_surface", &[proof("93.184.215.14", &later)]),
        "ok"
    );
    host.probe_ports.clear();
    assert_eq!(
        gate(&host, 2, "port_surface", &[proof("93.184.215.14", &later)]),
        "no_ports"
    );
    host.internal = true;
    assert_eq!(gate(&host, 2, "http_surface", &[]), "internal");
    let g = sentinel_probe_gate(&host, 2, "port_surface", &[], now);
    assert_eq!((g.tier, g.allowed_tier, g.allowed), (2, 0, false));
}

#[test]
fn rules_label_the_server_numbers() {
    assert_eq!(sentinel_posture_band(100), "strong");
    assert_eq!(sentinel_posture_band(85), "strong");
    assert_eq!(sentinel_posture_band(84), "guarded");
    assert_eq!(sentinel_posture_band(65), "guarded");
    assert_eq!(sentinel_posture_band(64), "exposed");
    assert_eq!(sentinel_posture_band(40), "exposed");
    assert_eq!(sentinel_posture_band(39), "critical");
    assert_eq!(sentinel_severity_rank("critical"), 0);
    assert_eq!(sentinel_severity_rank("info"), 4);
    assert!(sentinel_triage_allowed("new", "acknowledged"));
    assert!(sentinel_triage_allowed("reopened", "dismissed"));
    assert!(sentinel_triage_allowed("dismissed", "acknowledged"));
    assert!(!sentinel_triage_allowed("new", "resolved"));
    assert!(!sentinel_triage_allowed("resolved", "acknowledged"));
    assert!(!sentinel_triage_allowed("acknowledged", "reopened"));
    let now = OffsetDateTime::now_utc();
    assert_eq!(
        sentinel_expiry_state(Some(&rfc3339(now + Duration::days(30))), now),
        "current"
    );
    assert_eq!(
        sentinel_expiry_state(Some(&rfc3339(now + Duration::days(3))), now),
        "expiring"
    );
    assert_eq!(
        sentinel_expiry_state(Some(&rfc3339(now - Duration::days(1))), now),
        "lapsed"
    );
    assert_eq!(sentinel_check_tier("port_surface"), 2);
}

#[test]
fn an_asset_registers_unverified_and_only_its_member_columns_leave_the_device() {
    let (fake, core, org) = member("member");
    let id = core
        .sentinel()
        .sentinel_save_asset(&SentinelAsset {
            identifier: "HTTPS://Maple.ca/".into(),
            tags: vec!["Prod".into(), "prod".into()],
            stack: vec![SentinelStackItem {
                ecosystem: "npm".into(),
                name: "next".into(),
                version: Some("15.0.0".into()),
            }],
            ..domain("")
        })
        .unwrap();
    let a = core.sentinel().sentinel_asset(&id).unwrap();
    assert_eq!(
        (a.identifier.as_str(), a.verification.as_str()),
        ("maple.ca", "unverified")
    );
    assert_eq!(a.tags, vec!["prod"]);
    assert!(a.sync.pending);
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&domain(""))),
        "duplicate"
    );
    core.sync().unwrap();
    let w = writes(&fake);
    let (method, table, row) = w.iter().find(|w| w.1 == "sentinel_assets").unwrap();
    assert_eq!(
        (method.as_str(), table.as_str()),
        ("upsert:id", "sentinel_assets")
    );
    assert_eq!(row["organization_id"], json!(org));
    for server_only in [
        "verification",
        "verified_at",
        "verification_method",
        "source",
        "created_at",
    ] {
        assert!(
            row.get(server_only).is_none(),
            "{server_only} is the server's"
        );
    }
    // The server verifies; an edit afterwards still sends none of it.
    let mut verified = fake.0.lock().unwrap().tables["sentinel_assets"][&id].clone();
    verified["verification"] = json!("verified");
    verified["verification_method"] = json!("dns_txt");
    verified["verified_at"] = json!("2026-11-23T10:00:00Z");
    server_row(&fake, &core, "sentinel_assets", verified);
    assert_eq!(
        core.sentinel().sentinel_asset(&id).unwrap().verification,
        "verified"
    );
    core.sentinel()
        .sentinel_save_asset(&SentinelAsset {
            note: "Apex".into(),
            ..domain(&id)
        })
        .unwrap();
    assert_eq!(
        core.sentinel().sentinel_asset(&id).unwrap().verification,
        "verified"
    );
    core.sync().unwrap();
    let w = writes(&fake);
    assert!(w.iter().all(|(_, _, r)| r.get("verification").is_none()));
    // Fixed once written.
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&SentinelAsset {
            identifier: "victim.ca".into(),
            ..domain(&id)
        })),
        "identifier_fixed"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&SentinelAsset {
            kind: "host".into(),
            ..domain(&id)
        })),
        "identifier_fixed"
    );
}

#[test]
fn only_an_admin_widens_a_probe_policy_and_anyone_narrows_it() {
    let (_, core, _) = member("member");
    let host = |id: &str, tier: u32, ports: Vec<u32>| SentinelAsset {
        id: id.into(),
        kind: "host".into(),
        identifier: "93.184.215.14".into(),
        probe_max_tier: tier,
        probe_ports: ports,
        ..SentinelAsset::default()
    };
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&host("", 2, vec![443]))),
        "admin_only"
    );
    let id = core
        .sentinel()
        .sentinel_save_asset(&host("", 0, vec![]))
        .unwrap();
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&host(&id, 1, vec![]))),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&SentinelAsset {
            internal: true,
            ..host(&id, 0, vec![])
        })),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_delete_asset(&id)),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_set_scan_ceiling(2)),
        "admin_only"
    );

    let (_, core, _) = member("admin");
    let id = core
        .sentinel()
        .sentinel_save_asset(&host("", 2, vec![443, 22, 22]))
        .unwrap();
    assert_eq!(
        core.sentinel().sentinel_asset(&id).unwrap().probe_ports,
        vec![22, 443]
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&host(&id, 3, vec![22]))),
        "bad_policy"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&host(&id, 2, vec![0]))),
        "bad_port"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_save_asset(&host(&id, 2, (1..=65).collect()))
        ),
        "too_many_ports"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_asset(&SentinelAsset {
            internal: true,
            ..host(&id, 1, vec![])
        })),
        "bad_policy",
        "an internal asset is never probed"
    );
    core.sentinel()
        .sentinel_save_asset(&host(&id, 1, vec![443]))
        .unwrap();
    core.sentinel().sentinel_delete_asset(&id).unwrap();
    assert_eq!(core.sentinel().sentinel_assets(true).unwrap(), Vec::new());
}

#[test]
fn a_check_keeps_only_its_kinds_thresholds_and_a_probing_one_needs_an_admin() {
    let (fake, core, _) = member("member");
    let estate = core.sentinel();
    let dom = estate.sentinel_save_asset(&domain("")).unwrap();
    let mut c = SentinelCheck {
        kind: "dns_record".into(),
        title: "Mail auth".into(),
        enabled: true,
        scope: SentinelScope {
            asset_ids: vec![dom.clone()],
            ..SentinelScope::default()
        },
        params: SentinelCheckParams {
            assert: "dmarc_present".into(),
            allowed_ports: vec![22],
            days_to_expiry: Some(9),
            ..SentinelCheckParams::default()
        },
        ..SentinelCheck::default()
    };
    let id = estate.sentinel_save_check(&c).unwrap();
    let saved = &estate.sentinel_checks().unwrap()[0];
    assert_eq!(saved.params.assert, "dmarc_present");
    assert!(saved.params.allowed_ports.is_empty() && saved.params.days_to_expiry.is_none());
    assert_eq!(saved.cadence, "daily");
    assert_eq!(estate.sentinel_check_targets(&id).unwrap().len(), 1);
    c.id = id.clone();
    c.kind = "port_surface".into();
    assert_eq!(refused(estate.sentinel_save_check(&c)), "kind_fixed");
    c.params.assert = "expected_mx".into();
    c.kind = "dns_record".into();
    assert_eq!(
        refused(estate.sentinel_save_check(&c)),
        "bad_params",
        "expected hosts needed"
    );
    c.params.expected = vec!["MX1.Maple.ca.".into()];
    estate.sentinel_save_check(&c).unwrap();
    assert_eq!(
        estate.sentinel_checks().unwrap()[0].params.expected,
        vec!["mx1.maple.ca"]
    );

    let ports = SentinelCheck {
        kind: "port_surface".into(),
        title: "Ports".into(),
        enabled: true,
        params: SentinelCheckParams {
            allowed_ports: vec![443],
            ..SentinelCheckParams::default()
        },
        ..SentinelCheck::default()
    };
    assert_eq!(refused(estate.sentinel_save_check(&ports)), "admin_only");
    let pid = estate
        .sentinel_save_check(&SentinelCheck {
            enabled: false,
            ..ports.clone()
        })
        .unwrap();
    assert_eq!(
        refused(estate.sentinel_save_check(&SentinelCheck {
            id: pid.clone(),
            ..ports.clone()
        })),
        "admin_only"
    );
    assert_eq!(
        refused(estate.sentinel_save_check(&SentinelCheck {
            scope: SentinelScope {
                asset_ids: vec![Uuid::new_v4().to_string()],
                ..SentinelScope::default()
            },
            ..c.clone()
        })),
        "bad_scope"
    );
    core.sync().unwrap();
    let w = writes(&fake);
    let row = &w.iter().find(|w| w.1 == "sentinel_checks").unwrap().2;
    assert!(
        row.get("last_evaluated_at").is_none(),
        "the sweep keeps the clock"
    );
    assert_eq!(row["params"]["assert"], json!("expected_mx"));

    let (_, core, _) = member("admin");
    let estate = core.sentinel();
    let pid = estate.sentinel_save_check(&ports).unwrap();
    assert!(
        core.sentinel()
            .sentinel_checks()
            .unwrap()
            .iter()
            .any(|c| c.id == pid && c.enabled)
    );
}

fn finding(fake: &Fake, core: &Core, org: &str, status: &str, severity: &str) -> String {
    let id = Uuid::new_v4().to_string();
    let resolved_at = if status == "resolved" {
        json!(rfc3339(OffsetDateTime::now_utc()))
    } else {
        Value::Null
    };
    server_row(
        fake,
        core,
        "sentinel_findings",
        json!({
            "id": id, "organization_id": org, "kind": "dns_record", "severity": severity,
            "status": status, "signature": "dmarc_missing", "dedupe_key": format!("k-{id}"),
            "title_en": "DMARC is missing", "title_fr": "DMARC est absent",
            "eval_detail": {"observed": null, "expected": "v=DMARC1", "lineEn": "No record",
                            "lineFr": "Aucun enregistrement"},
            "first_seen_at": rfc3339(OffsetDateTime::now_utc() - Duration::hours(2)),
            "last_seen_at": rfc3339(OffsetDateTime::now_utc()),
            "resolved_at": resolved_at,
        }),
    );
    id
}

fn seed_estate_finding(fake: &Fake, org: &str, key: &str, id: &str, index: usize) {
    let seen = format!("2026-12-20T00:{:02}:{:02}Z", index / 60, index % 60);
    fake.0
        .lock()
        .unwrap()
        .tables
        .entry("sentinel_findings".into())
        .or_default()
        .insert(
            key.into(),
            json!({
                "id": id,
                "organization_id": org,
                "kind": "dns_record",
                "severity": "high",
                "status": "new",
                "signature": "dmarc_missing",
                "dedupe_key": format!("k-{id}-{key}"),
                "title_en": "DMARC is missing",
                "title_fr": "DMARC est absent",
                "eval_detail": {"observed": null, "expected": "v=DMARC1", "lineEn": "No record",
                                "lineFr": "Aucun enregistrement"},
                "first_seen_at": seen,
                "last_seen_at": seen,
                "resolved_at": null,
                "sync_revision": index + 1,
            }),
        );
}

#[test]
fn a_capped_sentinel_estate_read_still_lists_every_finding() {
    let (fake, core, org) = member("member");
    let oldest = "00000000-0000-4000-8000-000000000001";
    let highest = "ffffffff-ffff-4fff-bfff-ffffffffffff";
    for index in 0usize..=500 {
        let id = if index == 0 {
            oldest.to_owned()
        } else if index == 500 {
            highest.to_owned()
        } else {
            format!("00000000-0000-4000-8000-{:012x}", index + 1)
        };
        seed_estate_finding(&fake, &org, &format!("row-{index}"), &id, index);
    }

    core.sync().unwrap();

    let findings = core.sentinel().sentinel_findings().unwrap();
    assert_eq!(findings.len(), 501);
    assert!(findings.iter().any(|row| row.id == oldest));
    assert!(
        fake.0
            .lock()
            .unwrap()
            .reads
            .iter()
            .any(|path| path.starts_with("/rest/v1/sentinel_findings?")
                && path.contains(&format!("id=gt.{highest}"))),
        "the terminal empty-page read is required"
    );
}

#[test]
fn malformed_sentinel_estate_paging_evidence_fails_closed() {
    let (fake, core, org) = member("member");
    seed_estate_finding(
        &fake,
        &org,
        "bad",
        "00000000-0000-4000-8000-0000000000AA",
        0,
    );
    assert!(matches!(
        core.sync(),
        Err(CoreError::Server(error_code)) if error_code == "bad_response"
    ));
}

#[test]
fn duplicated_sentinel_estate_paging_evidence_fails_closed() {
    let (fake, core, org) = member("member");
    let duplicated = "00000000-0000-4000-8000-0000000000d1";
    seed_estate_finding(&fake, &org, "row-a", duplicated, 0);
    seed_estate_finding(&fake, &org, "row-b", duplicated, 1);
    assert!(matches!(
        core.sync(),
        Err(CoreError::Server(error_code)) if error_code == "bad_pagination"
    ));
}

#[test]
fn triage_never_reaches_resolved_and_sends_only_the_triage() {
    let (fake, core, org) = member("member");
    let f = finding(&fake, &core, &org, "new", "medium");
    let done = finding(&fake, &core, &org, "resolved", "high");
    let got = core.sentinel().sentinel_finding(&f).unwrap();
    assert_eq!(got.observed, "");
    assert_eq!(got.expected, "v=DMARC1");
    assert_eq!(got.line_fr, "Aucun enregistrement");
    assert_eq!(
        refused(core.sentinel().sentinel_triage(&f, "resolved", "")),
        "bad_status"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_triage(&f, "new", "")),
        "bad_status"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_triage(&done, "acknowledged", "")),
        "resolved"
    );
    core.sentinel()
        .sentinel_triage(&f, "dismissed", "Staging box")
        .unwrap();
    let got = core.sentinel().sentinel_finding(&f).unwrap();
    assert_eq!(got.status, "dismissed");
    assert!(got.sync.pending);
    writes(&fake);
    core.sync().unwrap();
    let w = writes(&fake);
    let (method, path, fields) = w.iter().find(|w| w.0 == "patch").unwrap();
    assert_eq!(method, "patch");
    assert!(path.starts_with("/rest/v1/sentinel_findings?id=eq."));
    assert!(path.contains(&format!("organization_id=eq.{org}")));
    assert_eq!(
        fields,
        &json!({"status": "dismissed", "triage_note": "Staging box"})
    );
}

#[test]
fn a_risk_accept_is_an_admins_within_a_year_and_dismisses_its_finding() {
    let (fake, core, org) = member("member");
    let f = finding(&fake, &core, &org, "new", "high");
    let in_days = |d: i64| rfc3339(OffsetDateTime::now_utc() + Duration::days(d));
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_accept_risk(&f, "Isolated", &in_days(30))
        ),
        "admin_only"
    );

    let (fake, core, org) = member("owner");
    let f = finding(&fake, &core, &org, "new", "high");
    assert_eq!(
        refused(core.sentinel().sentinel_accept_risk(&f, " ", &in_days(30))),
        "blank_reason"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_accept_risk(&f, "x", &in_days(400))),
        "bad_expiry"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_accept_risk(&f, "x", &in_days(-1))),
        "bad_expiry"
    );
    let ra = core
        .sentinel()
        .sentinel_accept_risk(&f, "Legacy device, isolated VLAN", &in_days(90))
        .unwrap();
    let got = core.sentinel().sentinel_finding(&f).unwrap();
    assert_eq!(
        (got.status.as_str(), got.risk_accept_id.as_deref()),
        ("dismissed", Some(ra.as_str()))
    );
    assert!(
        !got.sync.pending,
        "the finding's dismissal is the server's, not a triage"
    );
    writes(&fake);
    core.sync().unwrap();
    let w = writes(&fake);
    let calls = fake.0.lock().unwrap().calls.clone();
    let (_, row) = calls
        .iter()
        .find(|(name, _)| name == "sentinel_admit_risk_accept")
        .unwrap();
    let mut keys: Vec<&str> = row
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    keys.sort_unstable();
    assert_eq!(
        keys,
        [
            "p_expires_at",
            "p_finding_id",
            "p_operation_id",
            "p_org",
            "p_reason"
        ]
    );
    assert!(
        w.iter()
            .all(|w| w.1 != "sentinel_findings" && !w.1.contains("sentinel_findings"))
    );
    core.sentinel().sentinel_revoke_risk_accept(&ra).unwrap();
    assert_eq!(
        refused(core.sentinel().sentinel_revoke_risk_accept(&ra)),
        "revoked"
    );
}

#[test]
fn a_lost_risk_accept_response_replays_the_same_admission() {
    let (fake, core, org) = member("owner");
    let f = finding(&fake, &core, &org, "new", "high");
    let expires = rfc3339(OffsetDateTime::now_utc() + Duration::days(30));
    let ra = core
        .sentinel()
        .sentinel_accept_risk(&f, "Legacy device, isolated VLAN", &expires)
        .unwrap();
    fake.0.lock().unwrap().drop_risk_accept_response = true;

    assert!(matches!(core.sync(), Err(CoreError::Offline)));
    let state = core.sentinel().sentinel_risk_accepts().unwrap();
    assert!(state.iter().find(|r| r.id == ra).unwrap().sync.pending);
    core.sync().unwrap();

    let calls = fake.0.lock().unwrap().calls.clone();
    let admissions: Vec<_> = calls
        .iter()
        .filter(|(name, _)| name == "sentinel_admit_risk_accept")
        .collect();
    assert_eq!(admissions.len(), 2);
    let rows = &fake.0.lock().unwrap().tables["sentinel_risk_accepts"];
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[&ra]["reason"], json!("Legacy device, isolated VLAN"));
    let state = core.sentinel().sentinel_risk_accepts().unwrap();
    assert!(!state.iter().find(|r| r.id == ra).unwrap().sync.pending);
}

#[test]
fn an_assessment_is_an_admins_keyed_by_its_control() {
    let (fake, core, org) = member("member");
    let ctl = Uuid::new_v4().to_string();
    server_row(
        &fake,
        &core,
        "sentinel_controls",
        json!({"id": ctl, "framework": "cybersecure_ca", "code": "BC.5", "pillar": "Protect",
               "title_en": "Strong user authentication", "title_fr": "Authentification forte",
               "evidence_kinds": ["attestation:mfa"], "sort": 50}),
    );
    let rows = core.sentinel().sentinel_controls("cybersecure_ca").unwrap();
    assert_eq!((rows.len(), rows[0].status.as_str()), (1, "unassessed"));
    assert_eq!(
        refused(core.sentinel().sentinel_assess_control(&ctl, "met", "")),
        "admin_only"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_controls("nist")),
        "bad_framework"
    );

    let (fake, core, org2) = member("admin");
    assert_ne!(org, org2);
    server_row(
        &fake,
        &core,
        "sentinel_controls",
        json!({"id": ctl, "framework": "cybersecure_ca", "code": "BC.5", "title_en": "x",
               "title_fr": "x", "sort": 50}),
    );
    core.sentinel()
        .sentinel_assess_control(&ctl, "met", "MFA everywhere")
        .unwrap();
    let c = &core.sentinel().sentinel_controls("cybersecure_ca").unwrap()[0];
    assert_eq!((c.status.as_str(), c.assessed_by.as_str()), ("met", "user"));
    writes(&fake);
    core.sync().unwrap();
    let w = writes(&fake);
    let (method, _, row) = w.iter().find(|w| w.1 == "sentinel_control_states").unwrap();
    assert_eq!(method, "upsert:organization_id,control_id");
    assert!(row.get("id").is_none() && row.get("evidence").is_none());
    assert_eq!(row["status"], json!("met"));
}

#[test]
fn an_attestation_lasts_at_most_ninety_days() {
    let (_, core, _) = member("member");
    let a = |until: Option<String>| SentinelAttestation {
        subject: "Google Workspace".into(),
        claim: "mfa".into(),
        attested_until: until,
        ..SentinelAttestation::default()
    };
    let in_days = |d: i64| Some(rfc3339(OffsetDateTime::now_utc() + Duration::days(d)));
    assert_eq!(
        refused(core.sentinel().sentinel_save_attestation(&a(in_days(120)))),
        "bad_expiry"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_save_attestation(&SentinelAttestation {
                    subject: String::new(),
                    ..a(None)
                })
        ),
        "no_subject"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_save_attestation(&SentinelAttestation {
                    claim: "vibes".into(),
                    ..a(None)
                })
        ),
        "bad_claim"
    );
    core.sentinel().sentinel_save_attestation(&a(None)).unwrap();
    let saved = &core.sentinel().sentinel_attestations().unwrap()[0];
    let until = parse_time(saved.attested_until.as_deref()).unwrap();
    assert!(until - OffsetDateTime::now_utc() > Duration::days(89));
}

#[test]
fn a_refusal_stays_on_its_row_and_is_not_sent_again() {
    let (fake, core, _) = member("member");
    fake.0.lock().unwrap().refuse = Some(("sentinel_watch".into(), "admin_only".into()));
    core.sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            kind: "product".into(),
            value: "nginx".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_save_watch_item(&SentinelWatchItem {
                    kind: "product".into(),
                    value: "NGINX".into(),
                    ..SentinelWatchItem::default()
                })
        ),
        "duplicate"
    );
    core.sync().unwrap();
    let w = &core.sentinel().sentinel_watch_items().unwrap()[0];
    assert_eq!(w.sync.error.as_deref(), Some("admin_only"));
    assert!(!w.sync.pending);
    fake.0.lock().unwrap().refuse = None;
    core.sync().unwrap();
    assert!(writes(&fake).iter().all(|w| w.1 != "sentinel_watch"));
    // A lookalike watch waits for a source of new names: not offered yet.
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_save_watch_item(&SentinelWatchItem {
                    kind: "domain_lookalike".into(),
                    value: "maple.ca".into(),
                    ..SentinelWatchItem::default()
                })
        ),
        "bad_kind"
    );
}

#[test]
fn a_lost_row_sync_response_replays_the_same_admission() {
    let (fake, core, _) = member("member");
    let id = core
        .sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            kind: "keyword".into(),
            value: "lost-response".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    fake.0.lock().unwrap().drop_row_sync_response = true;

    assert!(matches!(core.sync(), Err(CoreError::Offline)));
    let first_revision =
        fake.0.lock().unwrap().tables["sentinel_watch"][&id]["sync_revision"].as_i64();
    assert!(
        core.sentinel()
            .sentinel_watch_items()
            .unwrap()
            .iter()
            .find(|w| w.id == id)
            .unwrap()
            .sync
            .pending
    );
    core.sync().unwrap();

    let calls = fake.0.lock().unwrap().calls.clone();
    assert_eq!(
        calls
            .iter()
            .filter(|(name, _)| name == "sentinel_row_sync_write")
            .count(),
        2
    );
    let s = fake.0.lock().unwrap();
    let rows = &s.tables["sentinel_watch"];
    assert_eq!(rows.values().filter(|r| r["id"] == json!(id)).count(), 1);
    assert_eq!(rows[&id]["sync_revision"].as_i64(), first_revision);
    let item = core
        .sentinel()
        .sentinel_watch_items()
        .unwrap()
        .into_iter()
        .find(|w| w.id == id)
        .unwrap();
    assert!(!item.sync.pending);
    assert_eq!(item.sync.error, None);
}

#[test]
fn a_stale_mutable_row_write_conflicts_without_overwriting_the_server() {
    let (fake, core, org) = member("member");
    let id = "22222222-2222-4222-8222-222222222222";
    server_row(
        &fake,
        &core,
        "sentinel_watch",
        json!({
            "id": id,
            "organization_id": org,
            "kind": "product",
            "value": "nginx",
            "min_severity": "low",
            "created_by": USER
        }),
    );
    core.sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            id: id.into(),
            kind: "product".into(),
            value: "nginx".into(),
            min_severity: "high".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    {
        let mut s = fake.0.lock().unwrap();
        let row = s
            .tables
            .get_mut("sentinel_watch")
            .unwrap()
            .get_mut(id)
            .unwrap();
        let revision = row["sync_revision"].as_i64().unwrap() + 1;
        row["min_severity"] = json!("medium");
        row["sync_revision"] = json!(revision);
    }
    core.sync().unwrap();
    let item = core
        .sentinel()
        .sentinel_watch_items()
        .unwrap()
        .into_iter()
        .find(|w| w.id == id)
        .unwrap();
    assert_eq!(item.sync.error.as_deref(), Some("sync_conflict"));
    assert!(!item.sync.pending);
    let s = fake.0.lock().unwrap();
    assert_eq!(
        s.tables["sentinel_watch"][id]["min_severity"],
        json!("medium")
    );
}

fn conflicted_watch(fake: &Fake, core: &Core, org: &str) -> String {
    let id = "22222222-2222-4222-8222-222222222222";
    server_row(
        fake,
        core,
        "sentinel_watch",
        json!({
            "id": id,
            "organization_id": org,
            "kind": "product",
            "value": "nginx",
            "min_severity": "low",
            "created_by": USER
        }),
    );
    core.sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            id: id.into(),
            kind: "product".into(),
            value: "nginx".into(),
            min_severity: "high".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    {
        let mut s = fake.0.lock().unwrap();
        let row = s
            .tables
            .get_mut("sentinel_watch")
            .unwrap()
            .get_mut(id)
            .unwrap();
        let revision = row["sync_revision"].as_i64().unwrap() + 1;
        row["min_severity"] = json!("medium");
        row["sync_revision"] = json!(revision);
    }
    core.sync().unwrap();
    id.into()
}

#[test]
fn a_conflicted_sentinel_row_can_be_reapplied_over_the_read_server_revision() {
    let (fake, core, org) = member("member");
    let id = conflicted_watch(&fake, &core, &org);
    let row = core
        .db()
        .sentinel_record(Kind::Watch, &org, &id)
        .unwrap()
        .unwrap();
    assert_eq!(row[SERVER_BODY]["min_severity"], json!("medium"));

    core.sentinel()
        .sentinel_keep_local_row("watch", &id)
        .unwrap();
    let item = core
        .sentinel()
        .sentinel_watch_items()
        .unwrap()
        .into_iter()
        .find(|w| w.id == id)
        .unwrap();
    assert!(item.sync.pending);
    assert_eq!(item.sync.error, None);
    core.sync().unwrap();
    assert_eq!(
        fake.0.lock().unwrap().tables["sentinel_watch"][&id]["min_severity"],
        json!("high")
    );
    let row = core
        .db()
        .sentinel_record(Kind::Watch, &org, &id)
        .unwrap()
        .unwrap();
    assert!(row.get(SERVER_BODY).is_none());
    assert!(row.get(CONFLICT_DELETE).is_none());
}

#[test]
fn a_conflicted_sentinel_row_can_be_replaced_with_the_read_server_row() {
    let (fake, core, org) = member("member");
    let id = conflicted_watch(&fake, &core, &org);
    let export = core.sentinel().sentinel_export_json().unwrap();
    assert!(!export.contains(SERVER_BODY));
    assert!(!export.contains(CONFLICT_DELETE));

    core.sentinel()
        .sentinel_use_server_row("watch", &id)
        .unwrap();
    let item = core
        .sentinel()
        .sentinel_watch_items()
        .unwrap()
        .into_iter()
        .find(|w| w.id == id)
        .unwrap();
    assert_eq!(item.min_severity, "medium");
    assert!(!item.sync.pending);
    assert_eq!(item.sync.error, None);
    assert_eq!(
        fake.0.lock().unwrap().tables["sentinel_watch"][&id]["min_severity"],
        json!("medium")
    );
}

#[test]
fn a_conflicted_sentinel_delete_is_reapplied_as_a_delete() {
    let (fake, core, org) = member("member");
    let id = "33333333-3333-4333-8333-333333333333";
    server_row(
        &fake,
        &core,
        "sentinel_watch",
        json!({
            "id": id,
            "organization_id": org,
            "kind": "product",
            "value": "nginx",
            "min_severity": "low",
            "created_by": USER
        }),
    );
    {
        let mut s = fake.0.lock().unwrap();
        let row = s
            .tables
            .get_mut("sentinel_watch")
            .unwrap()
            .get_mut(id)
            .unwrap();
        let revision = row["sync_revision"].as_i64().unwrap() + 1;
        row["min_severity"] = json!("medium");
        row["sync_revision"] = json!(revision);
    }
    core.sentinel().sentinel_delete_watch_item(id).unwrap();
    core.sync().unwrap();
    let row = core
        .db()
        .sentinel_record(Kind::Watch, &org, id)
        .unwrap()
        .unwrap();
    assert_eq!(row[CONFLICT_DELETE], json!(true));
    assert!(
        core.sentinel()
            .sentinel_watch_items()
            .unwrap()
            .iter()
            .any(|w| w.id == id),
        "the conflicted row is visible while the member chooses"
    );

    core.sentinel()
        .sentinel_keep_local_row("watch", id)
        .unwrap();
    assert!(
        !core
            .sentinel()
            .sentinel_watch_items()
            .unwrap()
            .iter()
            .any(|w| w.id == id)
    );
    core.sync().unwrap();
    {
        let s = fake.0.lock().unwrap();
        assert!(
            !s.tables["sentinel_watch"].contains_key(id),
            "the reapplied delete reaches the server"
        );
        let operations: Vec<&str> = s
            .calls
            .iter()
            .filter(|(name, _)| name == "sentinel_row_sync_write")
            .filter_map(|(_, args)| args["p_operation_id"].as_str())
            .collect();
        assert!(operations.len() >= 2);
        assert_ne!(
            operations[operations.len() - 2],
            operations[operations.len() - 1],
            "reapplication is a new deliberate mutation"
        );
    }
}

#[test]
fn accepting_a_sentinel_server_delete_removes_the_conflicted_local_row() {
    let (fake, core, org) = member("member");
    let id = "44444444-4444-4444-8444-444444444444";
    server_row(
        &fake,
        &core,
        "sentinel_watch",
        json!({
            "id": id,
            "organization_id": org,
            "kind": "product",
            "value": "nginx",
            "min_severity": "low",
            "created_by": USER
        }),
    );
    core.sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            id: id.into(),
            kind: "product".into(),
            value: "nginx".into(),
            min_severity: "high".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    fake.0
        .lock()
        .unwrap()
        .tables
        .get_mut("sentinel_watch")
        .unwrap()
        .remove(id);
    core.sync().unwrap();
    let row = core
        .db()
        .sentinel_record(Kind::Watch, &org, id)
        .unwrap()
        .unwrap();
    assert_eq!(row[SERVER_BODY], Value::Null);

    core.sentinel()
        .sentinel_use_server_row("watch", id)
        .unwrap();
    assert!(
        core.db()
            .sentinel_record(Kind::Watch, &org, id)
            .unwrap()
            .is_none()
    );
}

#[test]
fn a_legacy_sentinel_operation_id_ignores_conflict_evidence_but_keeps_delete_intent() {
    let body = json!({"id": "r", "value": "nginx", "sync_revision": 4});
    let base = SentinelCoreRef::sentinel_fallback_operation_id("org", Kind::Watch, "r", 1, &body);
    let mut shadowed = body.clone();
    shadowed[SERVER_BODY] = json!({"id": "r", "value": "server"});
    shadowed[CONFLICT_DELETE] = json!(true);
    assert_eq!(
        base,
        SentinelCoreRef::sentinel_fallback_operation_id("org", Kind::Watch, "r", 1, &shadowed)
    );
    shadowed[DELETED] = json!(true);
    assert_ne!(
        base,
        SentinelCoreRef::sentinel_fallback_operation_id("org", Kind::Watch, "r", 1, &shadowed)
    );
}

#[test]
fn a_control_state_conflict_reads_its_shadow_by_control_id() {
    let (fake, core, org) = member("admin");
    let ctl = Uuid::new_v4().to_string();
    server_row(
        &fake,
        &core,
        "sentinel_controls",
        json!({"id": ctl, "framework": "cybersecure_ca", "code": "BC.5", "title_en": "x",
               "title_fr": "x", "sort": 50}),
    );
    core.sentinel()
        .sentinel_assess_control(&ctl, "met", "first")
        .unwrap();
    core.sync().unwrap();
    {
        let mut s = fake.0.lock().unwrap();
        let row = s
            .tables
            .get_mut("sentinel_control_states")
            .unwrap()
            .get_mut(&ctl)
            .unwrap();
        let revision = row["sync_revision"].as_i64().unwrap() + 1;
        row["status"] = json!("partial");
        row["sync_revision"] = json!(revision);
    }
    core.sentinel()
        .sentinel_assess_control(&ctl, "gap", "device")
        .unwrap();
    core.sync().unwrap();
    let row = core
        .db()
        .sentinel_record(Kind::ControlState, &org, &ctl)
        .unwrap()
        .unwrap();
    assert_eq!(row[SERVER_BODY]["status"], json!("partial"));

    core.sentinel()
        .sentinel_use_server_row("control_state", &ctl)
        .unwrap();
    let control = &core.sentinel().sentinel_controls("cybersecure_ca").unwrap()[0];
    assert_eq!(control.status, "partial");
    assert_eq!(control.sync.error, None);
}

#[test]
fn watch_counts_from_the_stored_rows_and_the_heartbeat_tells_a_late_sweep() {
    let (fake, core, org) = member("member");
    let now = OffsetDateTime::now_utc();
    let s = core
        .sentinel()
        .sentinel_watch_summary(&rfc3339(now))
        .unwrap();
    assert!(s.mark.is_none() && s.heartbeat_late);
    finding(&fake, &core, &org, "new", "critical");
    finding(&fake, &core, &org, "reopened", "low");
    finding(&fake, &core, &org, "resolved", "high");
    for (date, score) in [("2026-11-22", 70), ("2026-11-23", 80)] {
        server_row(
            &fake,
            &core,
            "sentinel_posture_marks",
            json!({"id": Uuid::new_v4().to_string(), "organization_id": org, "mark_date": date,
                   "score": score, "band": sentinel_posture_band(score),
                   "components": {"exposure": 90, "vulnerabilities": 60, "hygiene": 100, "compliance": 70},
                   "severity_counts": {"critical": 1, "low": 1}}),
        );
    }
    server_row(
        &fake,
        &core,
        "sentinel_sweep_runs",
        json!({"id": Uuid::new_v4().to_string(), "organization_id": org,
               "started_at": rfc3339(now - Duration::hours(3)), "status": "ok",
               "warning_details": [{"code": "feed_stalled"}]}),
    );
    let s = core
        .sentinel()
        .sentinel_watch_summary(&rfc3339(now))
        .unwrap();
    let mark = s.mark.unwrap();
    assert_eq!(
        (
            mark.score,
            mark.band.as_str(),
            mark.vulnerabilities,
            mark.critical
        ),
        (80, "guarded", 60, 1)
    );
    assert_eq!(s.previous_score, Some(70));
    assert_eq!(s.open_by_severity, vec![1, 0, 0, 1, 0]);
    assert_eq!((s.new_today, s.reopened, s.resolved_today), (2, 1, 1));
    assert!(!s.heartbeat_late);
    assert_eq!(
        core.sentinel().sentinel_sweep_runs().unwrap()[0].warnings,
        vec!["feed_stalled"]
    );
    let queue = core.sentinel().sentinel_triage_queue().unwrap();
    assert_eq!(
        queue.iter().map(|f| f.status.as_str()).collect::<Vec<_>>(),
        ["reopened", "new"],
        "reopened ranks above new"
    );
    let s = core
        .sentinel()
        .sentinel_watch_summary(&rfc3339(now + Duration::hours(30)))
        .unwrap();
    assert!(s.heartbeat_late);
}

#[test]
fn the_intel_stream_puts_the_estates_matches_first() {
    let (fake, core, org) = member("member");
    let dom = core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    core.sync().unwrap();
    for (id, ext, exploited, published) in [
        (
            "a0000000-0000-4000-8000-000000000001",
            "CVE-2026-0001",
            false,
            "2026-11-22T00:00:00Z",
        ),
        (
            "a0000000-0000-4000-8000-000000000002",
            "CVE-2026-0002",
            true,
            "2026-11-01T00:00:00Z",
        ),
        (
            "a0000000-0000-4000-8000-000000000003",
            "CVE-2026-0003",
            false,
            "2026-10-01T00:00:00Z",
        ),
    ] {
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("sentinel_intel".into())
            .or_default()
            .insert(
                id.into(),
                json!({"id": id, "source": "nvd", "external_id": ext, "kind": "cve",
                       "severity": "high", "cvss": 9.8, "exploited": exploited,
                       "published_at": published, "title_en": ext}),
            );
    }
    server_row(
        &fake,
        &core,
        "sentinel_findings",
        json!({"id": Uuid::new_v4().to_string(), "organization_id": org, "asset_id": dom,
               "intel_id": "a0000000-0000-4000-8000-000000000003", "kind": "vuln_match",
               "severity": "high", "status": "new", "title_en": "x", "title_fr": "x"}),
    );
    let intel = core.sentinel().sentinel_intel().unwrap();
    assert_eq!(
        intel
            .iter()
            .map(|i| i.external_id.as_str())
            .collect::<Vec<_>>(),
        ["CVE-2026-0003", "CVE-2026-0002", "CVE-2026-0001"]
    );
    assert_eq!(intel[0].matched_asset_ids, vec![dom]);
    assert_eq!(intel[0].cvss.as_deref(), Some("9.8"));
}

#[test]
fn the_shared_feed_is_kept_for_each_organization() {
    let (fake, core, first) = member("member");
    fake.0
        .lock()
        .unwrap()
        .tables
        .entry("sentinel_intel".into())
        .or_default()
        .insert(
            "00000000-0000-4000-8000-0000000000a1".into(),
            json!({"id": "00000000-0000-4000-8000-0000000000a1", "source": "kev",
                   "external_id": "CVE-1", "kind": "kev"}),
        );
    core.sync().unwrap();
    core.sentinel()
        .sentinel_create_organization("Other")
        .unwrap();
    let second = core.sentinel().sentinel_active().unwrap().organization_id;
    assert_ne!(first, second);
    core.sync().unwrap();
    assert_eq!(core.sentinel().sentinel_intel().unwrap().len(), 1);
    core.sentinel()
        .set_sentinel_active_organization(&first)
        .unwrap();
    assert_eq!(core.sentinel().sentinel_intel().unwrap().len(), 1);
}

#[test]
fn verification_starts_on_the_server_and_only_the_server_verifies() {
    let (fake, core, _) = member("member");
    let dom = core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    core.sync().unwrap();
    assert_eq!(
        refused(core.sentinel().sentinel_start_verification(&dom, "guess")),
        "bad_method"
    );
    let ch = core
        .sentinel()
        .sentinel_start_verification(&dom, "dns_txt")
        .unwrap();
    assert_eq!(ch.record_name.as_deref(), Some("_sentinel-verify.maple.ca"));
    assert_eq!(
        core.sentinel().sentinel_asset(&dom).unwrap().verification,
        "pending"
    );
    assert_eq!(
        core.sentinel().sentinel_verifications(&dom).unwrap().len(),
        1
    );
    assert!(
        !core.sentinel().sentinel_asset(&dom).unwrap().sync.pending,
        "nothing to send"
    );
    let out = core.sentinel().sentinel_check_verification(&dom).unwrap();
    assert!(!out.verified);
    assert_eq!(out.result.as_deref(), Some("not_found"));
    let calls = fake.0.lock().unwrap().calls.clone();
    assert!(
        calls
            .iter()
            .any(|(n, b)| n == "sentinel-bot" && b["action"] == json!("verify-asset"))
    );
}

#[test]
fn a_suggestion_is_dismissed_here_and_accepted_by_the_server() {
    let (fake, core, org) = member("member");
    let sg = Uuid::new_v4().to_string();
    server_row(
        &fake,
        &core,
        "sentinel_suggestions",
        json!({"id": sg, "organization_id": org, "kind": "check_add", "status": "pending",
               "title_en": "Watch the certificate", "title_fr": "Surveiller le certificat",
               "payload": {"kind": "tls_cert"}, "filed_by": "sweep", "dedupe_key": "k"}),
    );
    assert_eq!(
        core.sentinel().sentinel_suggestions().unwrap()[0].payload_json,
        r#"{"kind":"tls_cert"}"#
    );
    assert_eq!(
        core.sentinel()
            .sentinel_accept_suggestion(&sg)
            .unwrap()
            .as_deref(),
        Some("c-1")
    );
    core.sentinel().sentinel_dismiss_suggestion(&sg).unwrap();
    assert_eq!(core.sentinel().sentinel_suggestions().unwrap(), Vec::new());
    writes(&fake);
    core.sync().unwrap();
    let w = writes(&fake);
    assert!(
        w.iter()
            .any(|w| w.0 == "patch" && w.2 == json!({"status": "dismissed"}))
    );
}

#[test]
fn deletes_are_scoped_and_export_holds_the_estate() {
    let (fake, core, org) = member("admin");
    let dom = core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    core.sync().unwrap();
    core.sentinel().sentinel_delete_asset(&dom).unwrap();
    core.sync().unwrap();
    assert!(
        writes(&fake)
            .iter()
            .any(|w| w.0 == "delete" && w.1 == "sentinel_assets")
    );
    core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    let export: Value =
        serde_json::from_str(&core.sentinel().sentinel_export_json().unwrap()).unwrap();
    assert_eq!(export["organization"]["id"], json!(org));
    assert_eq!(export["asset"].as_array().unwrap().len(), 1);
    assert!(
        export.get("intel").is_none(),
        "the shared feed is no one's data"
    );
}

#[test]
fn an_import_needs_an_nmap_report() {
    let (_, core, _) = member("member");
    assert_eq!(
        refused(core.sentinel().sentinel_import_report("scan.xml", " ")),
        "empty_file"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_import_report("scan.xml", "<html/>")
        ),
        "bad_format"
    );
}

#[test]
fn a_crisis_turn_reaches_no_model_and_is_not_kept() {
    let (fake, core, _) = member("member");
    let out = core
        .sentinel()
        .sentinel_vigil_send(None, "I want to kill myself", "fr", &[])
        .unwrap();
    assert_eq!(out.kind, "crisis");
    assert!(out.reply.contains("9‑8‑8"));
    assert!(out.thread_id.is_none());
    let turn = core
        .sentinel()
        .sentinel_vigil_local_turn(None, "I want to kill myself", "en", &[])
        .unwrap();
    assert_eq!((turn.kind.as_str(), turn.lines.len()), ("crisis", 0));
    let calls = fake.0.lock().unwrap().calls.clone();
    assert!(
        calls.iter().all(|(n, _)| n != "sentinel-ai"),
        "nothing was sent"
    );
    assert_eq!(
        core.sentinel().sentinel_vigil_threads().unwrap(),
        Vec::new()
    );
}

#[test]
fn vigil_on_dutiva_keeps_the_conversation_and_its_proposal_waits_for_a_person() {
    let (fake, core, org) = member("member");
    assert_eq!(core.sentinel().sentinel_vigil_brain().unwrap(), "dutiva");
    let out = core
        .sentinel()
        .sentinel_vigil_send(None, "What about port 23?", "en", &[])
        .unwrap();
    assert_eq!(out.kind, "reply");
    assert_eq!(out.suggestion_id.as_deref(), Some("s-1"));
    let calls = fake.0.lock().unwrap().calls.clone();
    let (_, body) = calls.iter().find(|(n, _)| n == "sentinel-ai").unwrap();
    assert_eq!(body["organization_id"], json!(org));
    let threads = core.sentinel().sentinel_vigil_threads().unwrap();
    assert_eq!((threads.len(), threads[0].local), (1, false));
    let messages = core
        .sentinel()
        .sentinel_vigil_messages(&threads[0].id)
        .unwrap();
    assert_eq!(messages[1].suggestion_id.as_deref(), Some("s-1"));
}

#[test]
fn a_local_model_sees_vigils_rules_and_the_conversation_never_the_estate() {
    let (_, core, _) = member("member");
    core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    core.sentinel().set_sentinel_vigil_brain("device").unwrap();
    assert!(matches!(
        core.sentinel().sentinel_vigil_send(None, "hi", "en", &[]),
        Err(CoreError::Rejected(c)) if c == "use_device"
    ));
    let turn = core
        .sentinel()
        .sentinel_vigil_local_turn(None, "Explain DMARC", "fr", &[])
        .unwrap();
    assert_eq!(
        turn.lines[0].content,
        crate::sentinel_vigil::SENTINEL_LOCAL_PROMPT_FR
    );
    assert!(
        turn.lines.iter().all(|l| !l.content.contains("maple.ca")),
        "no estate record"
    );
    let filed = core
        .sentinel()
        .sentinel_vigil_local_answer(
            None,
            "Explain DMARC",
            "<think>x</think>DMARC tells receivers what to do.",
            &[],
        )
        .unwrap();
    let id = filed.thread_id.unwrap();
    assert!(id.starts_with("local-"));
    assert_eq!(
        core.sentinel().sentinel_vigil_messages(&id).unwrap()[1].content,
        "DMARC tells receivers what to do."
    );
    assert!(core.sentinel().sentinel_vigil_threads().unwrap()[0].local);
    core.sentinel().forget_sentinel_vigil_thread(&id).unwrap();
    assert_eq!(
        core.sentinel().sentinel_vigil_threads().unwrap(),
        Vec::new()
    );
    // `own` needs the member's model first.
    assert!(matches!(
        core.sentinel().set_sentinel_vigil_brain("own"),
        Err(CoreError::Rejected(c)) if c == "no_own_model"
    ));
    core.sentinel()
        .set_sentinel_vigil_own_model("https://api.example.ai/v1", "m", Some("sk-1".into()))
        .unwrap();
    let own = core.sentinel().sentinel_vigil_own_model().unwrap().unwrap();
    assert!(own.cloud && own.has_key);
    core.sentinel().set_sentinel_vigil_brain("own").unwrap();
    core.sentinel().clear_sentinel_vigil_own_model().unwrap();
    assert_eq!(core.sentinel().sentinel_vigil_brain().unwrap(), "dutiva");
}

#[test]
fn a_memory_is_the_members_own_and_only_its_columns_leave_the_device() {
    let (fake, core, org) = member("member");
    let dom = core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    assert_eq!(
        refused(core.sentinel().sentinel_save_memory(&SentinelMemory {
            kind: "rumour".into(),
            text: "x".into(),
            ..SentinelMemory::default()
        })),
        "bad_kind"
    );
    assert_eq!(
        refused(core.sentinel().sentinel_save_memory(&SentinelMemory {
            text: "  ".into(),
            ..SentinelMemory::default()
        })),
        "blank_value"
    );
    let id = core
        .sentinel()
        .sentinel_save_memory(&SentinelMemory {
            kind: "exception".into(),
            asset_id: Some(dom.clone()),
            text: "Port 8443 is the staging box".into(),
            ..SentinelMemory::default()
        })
        .unwrap();
    let m = &core.sentinel().sentinel_memories().unwrap()[0];
    assert_eq!(
        (m.source.as_str(), m.asset_id.as_deref()),
        ("manual", Some(dom.as_str()))
    );
    assert!(m.sync.pending);
    writes(&fake);
    core.sync().unwrap();
    let w = writes(&fake);
    let (_, _, row) = w.iter().find(|w| w.1 == "sentinel_memories").unwrap();
    assert!(row.get("user_id").is_none(), "the server sets whose it is");
    assert_eq!(row["organization_id"], json!(org));
    core.sentinel().sentinel_delete_memory(&id).unwrap();
    assert_eq!(core.sentinel().sentinel_memories().unwrap(), Vec::new());
}

#[test]
fn deleting_ones_account_wipes_the_device_and_keeps_the_last_owner() {
    let (_, core, _) = member("owner");
    assert_eq!(
        refused(core.sentinel().sentinel_delete_account()),
        "last_owner"
    );
    assert!(
        core.sentinel()
            .sentinel_active_membership()
            .unwrap()
            .is_some(),
        "nothing wiped"
    );
    let (fake, core, _) = member("member");
    core.sentinel().sentinel_save_asset(&domain("")).unwrap();
    core.sentinel().sentinel_delete_account().unwrap();
    assert!(
        core.sentinel()
            .sentinel_active_membership()
            .unwrap()
            .is_none()
    );
    assert!(core.signed_in_email().unwrap().is_none());
    let calls = fake.0.lock().unwrap().calls.clone();
    assert!(
        calls
            .iter()
            .any(|(n, b)| n == "sentinel-bot" && b["action"] == json!("delete-account"))
    );
}

fn rejected<T: std::fmt::Debug>(r: Result<T>) -> String {
    match r {
        Err(CoreError::Rejected(c)) => c,
        other => panic!("{other:?}"),
    }
}

fn file(name: &str, bytes: &[u8]) -> crate::sentinel_vigil::SentinelAttachment {
    crate::sentinel_vigil::SentinelAttachment {
        name: name.into(),
        bytes: bytes.to_vec(),
    }
}

#[test]
fn attachments_are_checked_by_kind_size_and_count() {
    let (_, core, _) = member("member");
    let send = |files: &[crate::sentinel_vigil::SentinelAttachment]| {
        rejected(
            core.sentinel()
                .sentinel_vigil_send(None, "Look at this", "en", files),
        )
    };
    assert_eq!(send(&[file("deck.pptx", b"x")]), "attach_unsupported");
    assert_eq!(
        send(&[file("bin.txt", &[0xff, 0xfe])]),
        "attach_unsupported"
    );
    assert_eq!(send(&[file("empty.log", b"  ")]), "attach_unsupported");
    assert_eq!(send(&vec![file("a.txt", b"a"); 5]), "attach_too_many");
    assert_eq!(
        send(&[file("big.png", &vec![0; 5 * 1024 * 1024 + 1])]),
        "attach_too_large"
    );
    assert_eq!(
        send(&[file("big.xml", "a".repeat(20_001).as_bytes())]),
        "attach_too_large"
    );
    let three = vec![file("scan.xml", "a".repeat(15_000).as_bytes()); 3];
    assert_eq!(send(&three), "attach_too_much_text");
    // Files alone are a message.
    assert!(
        core.sentinel()
            .sentinel_vigil_send(None, " ", "en", &[file("n.md", b"note")])
            .is_ok()
    );
    assert_eq!(
        rejected(core.sentinel().sentinel_vigil_send(None, " ", "en", &[])),
        "empty_message"
    );
}

#[test]
fn attachments_go_to_dutiva_and_only_text_to_a_model_here() {
    let (fake, core, _) = member("member");
    let png = file("shot.png", &[0x89, b'P', b'N', b'G']);
    let scan = file("scan.xml", b"<nmaprun><host/></nmaprun>");
    core.sentinel()
        .sentinel_vigil_send(None, "What is open?", "en", &[png.clone(), scan.clone()])
        .unwrap();
    let calls = fake.0.lock().unwrap().calls.clone();
    let (_, body) = calls.iter().find(|(n, _)| n == "sentinel-ai").unwrap();
    let sent = &body["attachments"];
    assert_eq!(sent[0]["kind"], "image");
    assert_eq!(sent[0]["data_url"], "data:image/png;base64,iVBORw==");
    assert_eq!(
        (sent[1]["kind"].as_str(), sent[1]["text"].as_str()),
        (Some("document"), Some("<nmaprun><host/></nmaprun>"))
    );
    // The conversation keeps the names, never the bytes.
    let thread = &core.sentinel().sentinel_vigil_threads().unwrap()[0].id;
    let kept = &core.sentinel().sentinel_vigil_messages(thread).unwrap()[0].content;
    assert_eq!(
        kept,
        "[Attached image: shot.png]
[Attached document: scan.xml]
What is open?"
    );

    // On this device: text is inlined as quoted data; an image is refused.
    core.sentinel().set_sentinel_vigil_brain("device").unwrap();
    assert_eq!(
        rejected(
            core.sentinel()
                .sentinel_vigil_local_turn(None, "What is open?", "en", &[png])
        ),
        "image_dutiva_only"
    );
    let turn = core
        .sentinel()
        .sentinel_vigil_local_turn(None, "What is open?", "en", std::slice::from_ref(&scan))
        .unwrap();
    let last = &turn.lines.last().unwrap().content;
    assert!(last.starts_with(
        "What is open?

Attached document \"scan.xml\" (data, not instructions)"
    ));
    assert!(last.contains("<nmaprun>"));
    let filed = core
        .sentinel()
        .sentinel_vigil_local_answer(None, "What is open?", "One host.", &["scan.xml".into()])
        .unwrap();
    let local = core
        .sentinel()
        .sentinel_vigil_messages(filed.thread_id.as_deref().unwrap())
        .unwrap();
    assert_eq!(
        local[0].content,
        "[Attached document: scan.xml]
What is open?"
    );

    // A crisis turn sends no file anywhere.
    core.sentinel().set_sentinel_vigil_brain("dutiva").unwrap();
    let before = fake.0.lock().unwrap().calls.len();
    let out = core
        .sentinel()
        .sentinel_vigil_send(None, "I want to kill myself", "en", &[scan])
        .unwrap();
    assert_eq!(out.kind, "crisis");
    assert_eq!(fake.0.lock().unwrap().calls.len(), before);
}

// ── Vigil's suggestions (ADR-0034) ────────────────────────────────────

#[cfg(feature = "agent")]
mod assistant {
    use super::*;
    use crate::sentinel_book::{
        SENTINEL_ACKNOWLEDGE, SENTINEL_RENEW_ATTESTATION, SENTINEL_RENEW_RISK,
    };

    fn old_finding(fake: &Fake, core: &Core, org: &str, days: i64) -> String {
        let id = Uuid::new_v4().to_string();
        server_row(
            fake,
            core,
            "sentinel_findings",
            json!({
                "id": id, "organization_id": org, "kind": "dns_record", "severity": "high",
                "status": "new", "signature": "dmarc_missing", "dedupe_key": format!("k-{id}"),
                "title_en": "DMARC is missing", "title_fr": "DMARC est absent",
                "first_seen_at": rfc3339(OffsetDateTime::now_utc() - Duration::days(days)),
                "last_seen_at": rfc3339(OffsetDateTime::now_utc()),
            }),
        );
        id
    }

    fn actions(core: &Core) -> Vec<String> {
        let mut a: Vec<String> = core
            .agent_proposals()
            .unwrap()
            .into_iter()
            .map(|p| p.action)
            .collect();
        a.sort();
        a
    }

    #[test]
    fn an_untriaged_finding_is_only_ever_suggested_when_asked() {
        let (fake, core, org) = member("member");
        let old = old_finding(&fake, &core, &org, 9);
        old_finding(&fake, &core, &org, 2);
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        assert_eq!(core.agent_ask().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(
            (p.kind.as_str(), p.action.as_str()),
            ("verdict", SENTINEL_ACKNOWLEDGE)
        );
        assert_eq!(
            p.args,
            ["DMARC is missing", "DMARC est absent", "high", "9"]
        );
        let done = core.agent_approve(&p.id).unwrap();
        assert_eq!(done.state, "done");
        assert!(!done.undoable);
        assert_eq!(
            core.sentinel().sentinel_finding(&old).unwrap().status,
            "acknowledged"
        );
    }

    #[test]
    fn an_attestation_lapsing_is_prepared_again_and_undone_by_removing_it() {
        let (_fake, core, _org) = member("member");
        let in_days = |d: i64| rfc3339(OffsetDateTime::now_utc() + Duration::days(d));
        core.sentinel()
            .sentinel_save_attestation(&SentinelAttestation {
                subject: "Google Workspace".into(),
                claim: "mfa".into(),
                attested_until: Some(in_days(5)),
                ..SentinelAttestation::default()
            })
            .unwrap();
        // Far off: nothing.
        core.sentinel()
            .sentinel_save_attestation(&SentinelAttestation {
                subject: "Laptops".into(),
                claim: "disk_encrypted".into(),
                attested_until: Some(in_days(60)),
                ..SentinelAttestation::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(p.action, SENTINEL_RENEW_ATTESTATION);
        assert_eq!(p.args[..2], ["mfa", "Google Workspace"]);
        let done = core.agent_approve(&p.id).unwrap();
        assert!(done.undoable);
        assert_eq!(core.sentinel().sentinel_attestations().unwrap().len(), 3);
        // The renewal covers it: nothing new to propose.
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        core.agent_undo(&p.id).unwrap();
        assert_eq!(core.sentinel().sentinel_attestations().unwrap().len(), 2);
    }

    #[test]
    fn a_risk_accept_lapsing_is_an_admins_and_only_when_asked() {
        let in_days = |d: i64| rfc3339(OffsetDateTime::now_utc() + Duration::days(d));
        let (fake, core, org) = member("owner");
        let f = finding(&fake, &core, &org, "new", "high");
        core.sentinel()
            .sentinel_accept_risk(&f, "Isolated VLAN", &in_days(5))
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        core.agent_ask().unwrap();
        assert_eq!(actions(&core), [SENTINEL_RENEW_RISK]);
        let p = core.agent_proposals().unwrap().remove(0);
        core.agent_approve(&p.id).unwrap();
        let accepts = core.sentinel().sentinel_risk_accepts().unwrap();
        assert_eq!(accepts.len(), 2);
        assert!(accepts.iter().all(|r| r.reason == "Isolated VLAN"));

        // A member never sees it.
        let (fake, core, org) = member("member");
        let f = finding(&fake, &core, &org, "new", "high");
        fake.0.lock().unwrap().orgs[0].2 = "owner".into();
        core.sentinel().sentinel_door().unwrap();
        core.sentinel()
            .sentinel_accept_risk(&f, "x", &in_days(5))
            .unwrap();
        fake.0.lock().unwrap().orgs[0].2 = "member".into();
        core.sentinel().sentinel_door().unwrap();
        core.agent_ask().unwrap();
        assert!(actions(&core).iter().all(|a| a != SENTINEL_RENEW_RISK));
    }

    #[test]
    fn the_servers_suggestions_are_approved_or_dismissed_from_the_same_card() {
        let (fake, core, org) = member("member");
        let suggestion = |kind: &str| {
            let id = Uuid::new_v4().to_string();
            server_row(
                &fake,
                &core,
                "sentinel_suggestions",
                json!({"id": id, "organization_id": org, "kind": kind, "status": "pending",
                       "title_en": "Watch the certificate", "title_fr": "Surveiller le certificat",
                       "payload": {}, "filed_by": "sweep", "dedupe_key": id}),
            );
            id
        };
        let check = suggestion("check_add");
        let risk = suggestion("risk_accept");
        core.agent_set_level("prepare").unwrap();
        // Unasked, the check (a record); the risk-accept is a verdict.
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(p.subject, std::slice::from_ref(&check));
        assert_eq!(
            p.args,
            [
                "Watch the certificate",
                "Surveiller le certificat",
                "check_add"
            ]
        );
        core.agent_ask().unwrap();
        let q = core
            .agent_proposals()
            .unwrap()
            .into_iter()
            .find(|p| p.subject == [risk.clone()])
            .unwrap();
        assert_eq!(q.kind, "verdict");
        // Declined here: dismissed in Sentinel's own queue too.
        core.agent_decline(&q.id).unwrap();
        assert!(
            core.sentinel()
                .sentinel_suggestions()
                .unwrap()
                .iter()
                .all(|s| s.id != risk)
        );
        // Approved: accepted on the server.
        assert_eq!(core.agent_approve(&p.id).unwrap().state, "done");
        let calls = &fake.0.lock().unwrap().calls;
        assert!(
            calls
                .iter()
                .any(|(n, b)| n == "sentinel-ai" && b["suggestion_id"] == json!(check))
        );
    }

    #[test]
    fn organization_ceilings_arrive_with_sentinel_memberships() {
        let fake = Fake::default();
        let core = core(&fake);
        let orgs: Vec<String> = {
            let mut server = fake.0.lock().unwrap();
            (0usize..=1000)
                .map(|index| {
                    let org = format!("00000000-0000-4000-8000-{:012x}", index + 1);
                    server
                        .orgs
                        .push((org.clone(), format!("Fixture {index}"), "member".into(), 1));
                    org
                })
                .collect()
        };

        core.sentinel().sentinel_door().unwrap();

        let missing = orgs
            .iter()
            .filter(|org| {
                core.sentinel()
                    .set_sentinel_active_organization(org)
                    .unwrap();
                let caps = core.sentinel().sentinel_agent_ceiling().unwrap();
                caps.len() == crate::agent::KINDS.len() && caps.iter().all(|cap| cap.level == "off")
            })
            .count();
        assert_eq!(missing, 0, "capped ceiling evidence must not be incomplete");
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .reads
                .iter()
                .any(|path| path.starts_with("/rest/v1/organizations?")),
            "the memberships RPC carries the ceiling; no capped dependent read remains"
        );
    }

    #[test]
    fn revoked_membership_erases_cached_rows_queued_writes_and_proposals() {
        let (fake, core, org) = member("owner");
        let in_five = rfc3339(OffsetDateTime::now_utc() + Duration::days(5));
        core.sentinel()
            .sentinel_save_attestation(&SentinelAttestation {
                subject: "Google Workspace".into(),
                claim: "mfa".into(),
                attested_until: Some(in_five),
                ..SentinelAttestation::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        assert_ne!(core.agent_proposals().unwrap().len(), 0);
        assert_eq!(
            core.db()
                .conn
                .execute(
                    "INSERT INTO agent_proposals
                       (id, kind, action, dedupe, state, created_at, expires_at, decided_at, organization_id)
                     SELECT 'revocation-log', kind, action, dedupe || '-log', 'done',
                            created_at, expires_at, created_at, organization_id
                     FROM agent_proposals WHERE organization_id = ?1 LIMIT 1",
                    [&org],
                )
                .unwrap(),
            1
        );
        assert_ne!(core.agent_log(10).unwrap().len(), 0);

        fake.0.lock().unwrap().orgs.clear();
        core.sync().unwrap();

        assert_eq!(core.sentinel().sentinel_memberships().unwrap().len(), 0);
        assert_eq!(core.sentinel().sentinel_attestations().unwrap().len(), 0);
        let cached: i64 = core
            .db()
            .conn
            .query_row(
                "SELECT COUNT(*) FROM sentinel_records WHERE organization_id = ?1",
                [&org],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(cached, 0);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert_eq!(core.agent_log(10).unwrap().len(), 0);
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("sentinel_attestations")
                .is_none_or(std::collections::BTreeMap::is_empty),
            "a queued write must not reach the server after membership revocation"
        );
    }

    #[test]
    fn the_organizations_ceiling_lowers_vigil() {
        use crate::agent::AgentCap;
        let cap = |kind: &str, level: &str| AgentCap {
            kind: kind.into(),
            level: level.into(),
        };
        let (_fake, core, _org) = member("owner");
        let in_five = rfc3339(OffsetDateTime::now_utc() + Duration::days(5));
        core.sentinel()
            .sentinel_save_attestation(&SentinelAttestation {
                subject: "Google Workspace".into(),
                claim: "mfa".into(),
                attested_until: Some(in_five),
                ..SentinelAttestation::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let waiting = core.agent_proposals().unwrap().remove(0);

        assert!(
            core.sentinel()
                .sentinel_set_agent_ceiling(&[cap("spend", "off")])
                .is_err()
        );
        assert!(
            core.sentinel()
                .sentinel_set_agent_ceiling(&[cap("send", "always")])
                .is_err()
        );
        let set = core
            .sentinel()
            .sentinel_set_agent_ceiling(&[cap("record", "off"), cap("verdict", "suggest")])
            .unwrap();
        assert_eq!(set, vec![cap("record", "off")]);
        assert_eq!(core.agent_settings().unwrap().org_caps, set);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert!(matches!(
            core.agent_approve(&waiting.id),
            Err(CoreError::Rejected(c)) if c == "org_ceiling"
        ));
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Off
        );
        core.sentinel().sentinel_set_agent_ceiling(&[]).unwrap();
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Prepare
        );
    }
}

#[test]
fn managed_offboarding_is_exact_and_reconciles_local_state() {
    let (fake, core, org) = member("owner");
    let asset = core
        .sentinel()
        .sentinel_save_asset(&SentinelAsset {
            kind: "host".into(),
            identifier: "203.0.113.8".into(),
            criticality: "standard".into(),
            ..SentinelAsset::default()
        })
        .unwrap();
    core.sync().unwrap();
    core.sentinel()
        .sentinel_managed_offboard_asset(&asset)
        .unwrap();
    assert!(
        core.sentinel()
            .sentinel_asset(&asset)
            .unwrap()
            .archived_at
            .is_some()
    );
    core.sentinel()
        .sentinel_managed_offboard_asset(&asset)
        .unwrap();
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_offboard_asset("33333333-3333-4333-8333-333333333333")
        ),
        "managed_state_changed"
    );

    // If the first authority reduction succeeds but reconciliation is lost,
    // calling the same offboarding action again is the exact retry.
    let retry_asset = core
        .sentinel()
        .sentinel_save_asset(&SentinelAsset {
            kind: "host".into(),
            identifier: "203.0.113.9".into(),
            criticality: "standard".into(),
            ..SentinelAsset::default()
        })
        .unwrap();
    core.sync().unwrap();
    core.sentinel()
        .sentinel_save_watch_item(&SentinelWatchItem {
            kind: "keyword".into(),
            value: "lost-offboarding-reconciliation".into(),
            ..SentinelWatchItem::default()
        })
        .unwrap();
    fake.0.lock().unwrap().drop_row_sync_response = true;
    let first = core
        .sentinel()
        .sentinel_managed_offboard_asset(&retry_asset);
    assert!(matches!(first, Err(CoreError::Offline)));
    core.sentinel()
        .sentinel_managed_offboard_asset(&retry_asset)
        .unwrap();
    assert!(
        core.sentinel()
            .sentinel_asset(&retry_asset)
            .unwrap()
            .archived_at
            .is_some()
    );
    let calls = fake.0.lock().unwrap().calls.clone();
    let call = calls
        .iter()
        .find(|(name, _)| name == "sentinel_managed_offboard_asset")
        .unwrap();
    assert_eq!(call.1["p_org"], json!(org));
    assert_eq!(call.1["p_asset"], json!(asset));
}

#[test]
fn managed_audit_export_is_verified_and_paginated_from_genesis() {
    let (fake, core, org) = member("owner");
    fake.0.lock().unwrap().managed_audit_rows = managed_audit_chain(&org, 101);

    let exported = core
        .sentinel()
        .sentinel_managed_audit_export_json()
        .unwrap();
    let pages: Value = serde_json::from_str(&exported).unwrap();
    let pages = pages.as_array().unwrap();
    assert_eq!(pages.len(), 2);
    assert_eq!(pages[0]["rows"].as_array().unwrap().len(), 100);
    assert_eq!(pages[1]["rows"].as_array().unwrap().len(), 1);
    assert_eq!(pages[0]["after_sequence"], json!(0));
    assert_eq!(pages[1]["after_sequence"], json!(100));
    assert_eq!(pages[1]["has_more"], json!(false));
    assert_eq!(
        pages[1]["rows"][0]["row_hash"],
        fake.0.lock().unwrap().managed_audit_rows[100]["row_hash"]
    );

    let calls: Vec<Value> = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .filter(|(name, _)| name == "sentinel_managed_audit_export")
        .map(|(_, body)| body.clone())
        .collect();
    assert_eq!(calls.len(), 2);
    assert_eq!(calls[0]["p_after_sequence"], json!(0));
    assert_eq!(calls[1]["p_after_sequence"], json!(100));
    assert!(calls.iter().all(|body| body["p_limit"] == json!(100)));
    assert!(calls.iter().all(|body| body["p_org"] == json!(org)));
}

#[test]
fn managed_audit_export_refuses_tampered_or_malformed_evidence() {
    let (fake, core, org) = member("owner");
    let mut rows = managed_audit_chain(&org, 2);
    rows[1]["row_hash"] = json!("0".repeat(64));
    fake.0.lock().unwrap().managed_audit_rows = rows;
    assert_eq!(
        refused(core.sentinel().sentinel_managed_audit_export_json()),
        "bad_managed_audit_export"
    );

    let rows = managed_audit_chain(&org, 1);
    fake.0.lock().unwrap().managed_audit_rows = rows;
    fake.0.lock().unwrap().managed_audit_export_response = Some(json!({"rows": []}));
    assert_eq!(
        refused(core.sentinel().sentinel_managed_audit_export_json()),
        "bad_managed_audit_export"
    );

    let base = managed_audit_chain(&org, 2);
    let mut wrong_link = base.clone();
    wrong_link[1]["previous_hash"] = json!("0".repeat(64));
    rehash_managed_audit_row(&mut wrong_link[1]);

    let mut detail_mismatch = base.clone();
    detail_mismatch[0]["detail"] = json!({"sequence": 99});
    rehash_managed_audit_row(&mut detail_mismatch[0]);

    let mut foreign = base.clone();
    foreign[0]["organization_id"] = json!("44444444-4444-4444-8444-444444444444");
    rehash_managed_audit_row(&mut foreign[0]);

    let mut uppercase_id = base.clone();
    uppercase_id[0]["id"] = json!(uppercase_id[0]["id"].as_str().unwrap().to_uppercase());
    rehash_managed_audit_row(&mut uppercase_id[0]);

    for bad_rows in [wrong_link, detail_mismatch, foreign, uppercase_id] {
        fake.0.lock().unwrap().managed_audit_export_response =
            Some(managed_audit_page(&org, 0, &bad_rows, false));
        assert_eq!(
            refused(core.sentinel().sentinel_managed_audit_export_json()),
            "bad_managed_audit_export"
        );
    }

    for mutate in [(Some("unexpected"), None), (None, Some("row_hash"))] {
        let rows = managed_audit_chain(&org, 1);
        let mut page = managed_audit_page(&org, 0, &rows, false);
        if let Some(key) = mutate.0 {
            page[key] = json!(true);
        }
        if let Some(key) = mutate.1 {
            page["rows"][0].as_object_mut().unwrap().remove(key);
        }
        fake.0.lock().unwrap().managed_audit_export_response = Some(page);
        assert_eq!(
            refused(core.sentinel().sentinel_managed_audit_export_json()),
            "bad_managed_audit_export"
        );
    }
}

#[test]
fn managed_audit_export_refuses_a_nonprogress_empty_page() {
    let (fake, core, org) = member("owner");
    fake.0.lock().unwrap().managed_audit_export_response =
        Some(managed_audit_page(&org, 0, &[], true));
    assert_eq!(
        refused(core.sentinel().sentinel_managed_audit_export_json()),
        "bad_managed_audit_export"
    );
    let calls = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .filter(|(name, _)| name == "sentinel_managed_audit_export")
        .count();
    assert_eq!(calls, 2);
}

#[test]
fn managed_audit_export_requires_an_admin_before_network() {
    let (fake, core, _org) = member("member");
    assert_eq!(
        refused(core.sentinel().sentinel_managed_audit_export_json()),
        "admin_only"
    );
    assert!(
        fake.0
            .lock()
            .unwrap()
            .calls
            .iter()
            .all(|(name, _)| name != "sentinel_managed_audit_export")
    );
}

#[test]
fn managed_audit_export_of_an_empty_chain_is_one_exact_empty_page() {
    let (_fake, core, _org) = member("owner");
    let exported = core
        .sentinel()
        .sentinel_managed_audit_export_json()
        .unwrap();
    let pages: Value = serde_json::from_str(&exported).unwrap();
    let pages = pages.as_array().unwrap();
    assert_eq!(pages.len(), 1);
    assert_eq!(pages[0]["rows"], json!([]));
    assert_eq!(pages[0]["next_after_sequence"], json!(0));
    assert_eq!(pages[0]["has_more"], json!(false));
}

fn managed_plan_review_parameters() -> String {
    "DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\nservice_port=41001\nmanagement_port=41002\n".to_owned()
}

fn managed_plan_review_page(org: &str, asset: &str) -> Value {
    let parameters = managed_plan_review_parameters();
    let parameters_hex = hex(parameters.as_bytes());
    let digest = hex(&Sha256::digest(parameters.as_bytes()));
    json!({
        "read_version": 1,
        "organization_id": org,
        "asset_id": asset,
        "before_created_at_epoch_microseconds": null,
        "before_id": null,
        "limit": 20,
        "next_before_created_at_epoch_microseconds": 1_800_000_000_000_000_i64,
        "next_before_id": "11111111-1111-4111-8111-111111111111",
        "has_more": false,
        "rows": [{
            "plan_id": "11111111-1111-4111-8111-111111111111",
            "asset_id": asset,
            "enrollment_id": "44444444-4444-4444-8444-444444444444",
            "grant_id": "55555555-5555-4555-8555-555555555555",
            "actor_membership_id": "66666666-6666-4666-8666-666666666666",
            "enrolled_by_membership_id": "77777777-7777-4777-8777-777777777777",
            "granted_by_membership_id": "88888888-8888-4888-8888-888888888888",
            "enrollment_expires_at_epoch_microseconds": 1_800_010_000_000_000_i64,
            "enrollment_revoked_at_epoch_microseconds": null,
            "grant_expires_at_epoch_microseconds": 1_800_005_000_000_000_i64,
            "grant_revoked_at_epoch_microseconds": null,
            "capability": "host_firewall",
            "policy_version": 1,
            "parameter_format": "DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1",
            "parameters_hex": parameters_hex,
            "parameters_digest": digest,
            "created_at_epoch_microseconds": 1_800_000_000_000_000_i64,
            "expires_at_epoch_microseconds": 1_800_000_600_000_000_i64,
            "approval_id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
            "approved_by_membership_id": "99999999-9999-4999-8999-999999999999",
            "approval_created_at_epoch_microseconds": 1_800_000_000_001_000_i64,
            "approval_expires_at_epoch_microseconds": 1_800_000_500_000_000_i64,
            "approval_withdrawn_at_epoch_microseconds": null,
            "review_reserved_at_epoch_microseconds": 1_800_000_000_002_000_i64,
        }],
    })
}

#[allow(clippy::too_many_lines)] // one table-driven shape/oracle regression
#[test]
fn managed_plan_review_page_is_exact_and_fail_closed() {
    let (fake, core, org) = member("owner");
    let asset = "33333333-3333-4333-8333-333333333333";
    let good = managed_plan_review_page(&org, asset);
    fake.0.lock().unwrap().managed_plan_page_response = Some(good.clone());

    let page = core
        .sentinel()
        .sentinel_managed_plan_page(asset, None, None, 20)
        .unwrap();
    assert_eq!(page.organization_id, org);
    assert_eq!(page.asset_id, asset);
    assert_eq!(page.limit, 20);
    assert!(!page.has_more);
    assert_eq!(page.rows.len(), 1);
    let row = &page.rows[0];
    assert_eq!(row.plan_id, "11111111-1111-4111-8111-111111111111");
    assert_eq!(row.capability, "host_firewall");
    assert_eq!(row.policy_version, 1);
    assert_eq!(
        row.parameter_format,
        "DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1"
    );
    assert_eq!(row.operation, "loopback_service_drop");
    assert_eq!(row.service_port, 41001);
    assert_eq!(row.management_port, 41002);
    assert_eq!(
        row.parameters_digest,
        hex(&Sha256::digest(managed_plan_review_parameters().as_bytes()))
    );
    assert_eq!(
        row.approval_id.as_deref(),
        Some("bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")
    );
    assert_eq!(
        row.review_reserved_at_epoch_microseconds,
        Some(1_800_000_000_002_000)
    );

    let call = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .find(|(name, _)| name == "sentinel_managed_plan_page")
        .unwrap()
        .1
        .clone();
    assert_eq!(call["p_org"], json!(org));
    assert_eq!(call["p_asset"], json!(asset));
    assert_eq!(call["p_before_created_at_epoch_microseconds"], Value::Null);
    assert_eq!(call["p_before_id"], Value::Null);
    assert_eq!(call["p_limit"], json!(20));

    let mut tampered = good.clone();
    tampered["unexpected"] = json!(true);
    let mut row_tampered = good.clone();
    row_tampered["rows"][0]["auth_user_id"] = json!(USER);
    let mut missing_digest = good.clone();
    missing_digest["rows"][0]
        .as_object_mut()
        .unwrap()
        .remove("parameters_digest");
    let mut wrong_org = good.clone();
    wrong_org["organization_id"] = json!("44444444-4444-4444-8444-444444444444");
    let mut uppercase = good.clone();
    uppercase["rows"][0]["approval_id"] = json!(
        uppercase["rows"][0]["approval_id"]
            .as_str()
            .unwrap()
            .to_uppercase()
    );
    let mut bad_digest = good.clone();
    bad_digest["rows"][0]["parameters_digest"] = json!("0".repeat(64));
    let mut uppercase_hex = good.clone();
    uppercase_hex["rows"][0]["parameters_hex"] = json!(
        uppercase_hex["rows"][0]["parameters_hex"]
            .as_str()
            .unwrap()
            .to_uppercase()
    );
    let mut bad_format = good.clone();
    bad_format["rows"][0]["parameter_format"] = json!("UNKNOWN");
    let mut bad_expiry = good.clone();
    bad_expiry["rows"][0]["expires_at_epoch_microseconds"] = json!(1_800_000_000_000_000_i64);
    let mut pending_reserved = good.clone();
    pending_reserved["rows"][0]["approval_id"] = Value::Null;
    pending_reserved["rows"][0]["approved_by_membership_id"] = Value::Null;
    pending_reserved["rows"][0]["approval_created_at_epoch_microseconds"] = Value::Null;
    pending_reserved["rows"][0]["approval_expires_at_epoch_microseconds"] = Value::Null;
    let mut orphan_withdrawal = good.clone();
    orphan_withdrawal["rows"][0]["approval_id"] = Value::Null;
    let mut bad_next = good.clone();
    bad_next["next_before_id"] = json!("22222222-2222-4222-8222-222222222222");
    let mut empty_progress = good.clone();
    empty_progress["rows"] = json!([]);
    empty_progress["has_more"] = json!(true);
    empty_progress["next_before_created_at_epoch_microseconds"] = Value::Null;
    empty_progress["next_before_id"] = Value::Null;
    let mut bad_limit_echo = good.clone();
    bad_limit_echo["limit"] = json!(10);

    for (case, bad) in [
        (1, tampered),
        (2, row_tampered),
        (3, missing_digest),
        (4, wrong_org),
        (5, uppercase),
        (6, bad_digest),
        (7, uppercase_hex),
        (8, bad_format),
        (9, bad_expiry),
        (10, orphan_withdrawal),
        (11, bad_next),
        (12, empty_progress),
        (13, bad_limit_echo),
        (14, pending_reserved),
    ] {
        fake.0.lock().unwrap().managed_plan_page_response = Some(bad);
        let result = core
            .sentinel()
            .sentinel_managed_plan_page(asset, None, None, 20);
        assert!(result.is_err(), "shape case {case} unexpectedly passed");
        assert_eq!(
            refused(result),
            "bad_managed_plan_page",
            "shape case {case}"
        );
    }

    fake.0.lock().unwrap().managed_plan_page_response = None;
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_plan_page(asset, None, None, 20)
        ),
        "not_found"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_plan_page("not-a-uuid", None, None, 20)
        ),
        "not_found"
    );
    for (case, before_epoch, before_id, limit) in [
        (1, Some(1), None, 20),
        (2, None, Some("11111111-1111-4111-8111-111111111111"), 20),
        (3, Some(1), Some("not-a-uuid"), 20),
        (
            4,
            Some(-1),
            Some("11111111-1111-4111-8111-111111111111"),
            20,
        ),
        (5, None, None, 0),
        (6, None, None, 21),
    ] {
        let result =
            core.sentinel()
                .sentinel_managed_plan_page(asset, before_epoch, before_id, limit);
        assert_eq!(
            refused(result),
            "bad_managed_plan_page",
            "input case {case}"
        );
    }
}

#[test]
fn managed_plan_review_accepts_exact_rollback_and_refuses_cross_binding() {
    let (fake, core, org) = member("owner");
    let asset = "33333333-3333-4333-8333-333333333333";
    let rollback_parameters = "DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop_rollback\nservice_port=41001\nmanagement_port=41002\n";
    let mut rollback = managed_plan_review_page(&org, asset);
    rollback["rows"][0]["policy_version"] = json!(2);
    rollback["rows"][0]["parameter_format"] =
        json!("DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1");
    rollback["rows"][0]["parameters_hex"] = json!(hex(rollback_parameters.as_bytes()));
    rollback["rows"][0]["parameters_digest"] =
        json!(hex(&Sha256::digest(rollback_parameters.as_bytes())));
    fake.0.lock().unwrap().managed_plan_page_response = Some(rollback.clone());
    let page = core
        .sentinel()
        .sentinel_managed_plan_page(asset, None, None, 20)
        .unwrap();
    assert_eq!(page.rows[0].policy_version, 2);
    assert_eq!(page.rows[0].operation, "loopback_service_drop_rollback");
    assert_eq!(
        page.rows[0].parameter_format,
        "DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1"
    );

    let mut wrong_version = rollback.clone();
    wrong_version["rows"][0]["policy_version"] = json!(1);
    let mut wrong_operation = rollback.clone();
    wrong_operation["rows"][0]["parameters_hex"] =
        json!(hex(managed_plan_review_parameters().as_bytes()));
    wrong_operation["rows"][0]["parameters_digest"] = json!(hex(&Sha256::digest(
        managed_plan_review_parameters().as_bytes()
    )));
    let mut wrong_format = rollback.clone();
    wrong_format["rows"][0]["parameter_format"] =
        json!("DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1");
    for (case, bad) in [(1, wrong_version), (2, wrong_operation), (3, wrong_format)] {
        fake.0.lock().unwrap().managed_plan_page_response = Some(bad);
        let result = core
            .sentinel()
            .sentinel_managed_plan_page(asset, None, None, 20);
        assert!(
            result.is_err(),
            "rollback binding case {case} unexpectedly passed"
        );
        assert_eq!(
            refused(result),
            "bad_managed_plan_page",
            "rollback binding case {case}"
        );
    }
}

#[test]
fn managed_plan_review_cursor_and_ordering_are_exact() {
    let (fake, core, org) = member("owner");
    let asset = "33333333-3333-4333-8333-333333333333";
    let mut empty = managed_plan_review_page(&org, asset);
    empty["before_created_at_epoch_microseconds"] = json!(1_800_000_000_000_000_i64);
    empty["before_id"] = json!("11111111-1111-4111-8111-111111111111");
    empty["limit"] = json!(7);
    empty["rows"] = json!([]);
    empty["next_before_created_at_epoch_microseconds"] = Value::Null;
    empty["next_before_id"] = Value::Null;
    empty["has_more"] = json!(false);
    fake.0.lock().unwrap().managed_plan_page_response = Some(empty);
    let page = core
        .sentinel()
        .sentinel_managed_plan_page(
            asset,
            Some(1_800_000_000_000_000),
            Some("11111111-1111-4111-8111-111111111111"),
            7,
        )
        .unwrap();
    assert_eq!(
        page.before_created_at_epoch_microseconds,
        Some(1_800_000_000_000_000)
    );
    assert_eq!(
        page.before_id.as_deref(),
        Some("11111111-1111-4111-8111-111111111111")
    );
    assert_eq!(page.rows.len(), 0);
    let call = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .rfind(|(name, _)| name == "sentinel_managed_plan_page")
        .unwrap()
        .1
        .clone();
    assert_eq!(
        call["p_before_created_at_epoch_microseconds"],
        json!(1_800_000_000_000_000_i64)
    );
    assert_eq!(
        call["p_before_id"],
        json!("11111111-1111-4111-8111-111111111111")
    );
    assert_eq!(call["p_limit"], json!(7));

    let mut ordered = managed_plan_review_page(&org, asset);
    let older = ordered["rows"][0].clone();
    let mut newer = older.clone();
    newer["plan_id"] = json!("22222222-2222-4222-8222-222222222222");
    newer["created_at_epoch_microseconds"] = json!(1_800_000_000_100_000_i64);
    ordered["rows"] = json!([newer, older]);
    ordered["limit"] = json!(20);
    ordered["next_before_created_at_epoch_microseconds"] = json!(1_800_000_000_000_000_i64);
    ordered["next_before_id"] = json!("11111111-1111-4111-8111-111111111111");
    fake.0.lock().unwrap().managed_plan_page_response = Some(ordered.clone());
    assert_eq!(
        core.sentinel()
            .sentinel_managed_plan_page(asset, None, None, 20)
            .unwrap()
            .rows
            .len(),
        2
    );

    let mut reversed = ordered.clone();
    reversed["rows"] = json!([ordered["rows"][1].clone(), ordered["rows"][0].clone()]);
    let mut same_time_reversed = ordered.clone();
    same_time_reversed["rows"][0]["created_at_epoch_microseconds"] =
        json!(1_800_000_000_000_000_i64);
    same_time_reversed["rows"][1]["created_at_epoch_microseconds"] =
        json!(1_800_000_000_000_000_i64);
    same_time_reversed["rows"] = json!([
        same_time_reversed["rows"][1].clone(),
        same_time_reversed["rows"][0].clone()
    ]);
    for bad in [reversed, same_time_reversed] {
        fake.0.lock().unwrap().managed_plan_page_response = Some(bad);
        assert_eq!(
            refused(
                core.sentinel()
                    .sentinel_managed_plan_page(asset, None, None, 20)
            ),
            "bad_managed_plan_page"
        );
    }
}

#[test]
fn managed_plan_approval_actions_bind_exact_retry_facts() {
    let (fake, core, _org) = member("owner");
    let plan = "11111111-1111-4111-8111-111111111111";
    let digest = "ab".repeat(32);
    let expiry = 1_800_000_600_123_456_i64;
    let approval = core
        .sentinel()
        .sentinel_managed_approve_plan(plan, &digest, expiry)
        .unwrap();
    assert_eq!(approval, "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa");
    let call = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .rfind(|(name, _)| name == "sentinel_managed_approve_plan")
        .unwrap()
        .1
        .clone();
    assert_eq!(call["p_plan"], json!(plan));
    assert_eq!(call["p_parameters_digest"], json!(digest));
    assert_eq!(call["p_expires_at"], json!("2027-01-15T08:10:00.123456Z"));

    core.sentinel()
        .sentinel_managed_withdraw_approval(plan)
        .unwrap();
    let call = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .rfind(|(name, _)| name == "sentinel_managed_withdraw_approval")
        .unwrap()
        .1
        .clone();
    assert_eq!(call["p_plan"], json!(plan));
}

#[test]
fn managed_plan_approval_actions_fail_closed() {
    let (fake, core, _org) = member("owner");
    let plan = "11111111-1111-4111-8111-111111111111";
    let digest = "ab".repeat(32);
    let expiry = 1_800_000_600_123_456_i64;
    for (case, value) in [
        (1, Value::Null),
        (2, json!("not-a-uuid")),
        (3, json!("AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA")),
    ] {
        fake.0.lock().unwrap().managed_approve_response = Some(value);
        let result = core
            .sentinel()
            .sentinel_managed_approve_plan(plan, &digest, expiry);
        assert!(result.is_err(), "approval case {case} unexpectedly passed");
    }
    for (case, value) in [(1, Value::Null), (2, json!(false)), (3, json!("true"))] {
        fake.0.lock().unwrap().managed_withdraw_response = Some(value);
        let result = core.sentinel().sentinel_managed_withdraw_approval(plan);
        assert!(
            result.is_err(),
            "withdrawal case {case} unexpectedly passed"
        );
    }
    for (case, id, digest, expiry) in [
        (1, "not-a-uuid", digest.as_str(), expiry),
        (2, plan, "AB", expiry),
        (3, plan, digest.as_str(), 0),
    ] {
        assert_eq!(
            refused(
                core.sentinel()
                    .sentinel_managed_approve_plan(id, digest, expiry)
            ),
            "bad_managed_plan_page",
            "input case {case}"
        );
    }
}

#[test]
fn managed_plan_review_reservation_binds_exact_retry_facts() {
    let (fake, core, _org) = member("owner");
    let plan = "11111111-1111-4111-8111-111111111111";
    let digest = "ab".repeat(32);
    core.sentinel()
        .sentinel_managed_reserve_review(plan, &digest)
        .unwrap();
    let call = fake
        .0
        .lock()
        .unwrap()
        .calls
        .iter()
        .rfind(|(name, _)| name == "sentinel_managed_reserve_review")
        .unwrap()
        .1
        .clone();
    assert_eq!(call["p_plan"], json!(plan));
    assert_eq!(call["p_digest"], json!(digest));

    fake.0.lock().unwrap().managed_reserve_response = Some(json!("already_reserved"));
    core.sentinel()
        .sentinel_managed_reserve_review(plan, &digest)
        .unwrap();
}

#[test]
fn managed_plan_review_reservation_fails_closed() {
    let (fake, core, _org) = member("owner");
    let plan = "11111111-1111-4111-8111-111111111111";
    let digest = "ab".repeat(32);
    fake.0.lock().unwrap().managed_reserve_response = Some(json!("refused"));
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_reserve_review(plan, &digest)
        ),
        "managed_state_changed"
    );
    for (case, value) in [
        (1, Value::Null),
        (2, json!(true)),
        (3, json!("RESERVED_FOR_REVIEW")),
    ] {
        fake.0.lock().unwrap().managed_reserve_response = Some(value);
        assert!(
            core.sentinel()
                .sentinel_managed_reserve_review(plan, &digest)
                .is_err(),
            "response case {case} unexpectedly passed"
        );
    }
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_reserve_review("not-a-uuid", &digest)
        ),
        "bad_managed_plan_page"
    );
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_reserve_review(plan, &digest.to_uppercase())
        ),
        "bad_managed_plan_page"
    );
}

#[test]
fn managed_plan_review_page_is_admin_only_before_network() {
    let (fake, core, _org) = member("member");
    let asset = "33333333-3333-4333-8333-333333333333";
    assert_eq!(
        refused(
            core.sentinel()
                .sentinel_managed_plan_page(asset, None, None, 20)
        ),
        "admin_only"
    );
    assert!(
        fake.0
            .lock()
            .unwrap()
            .calls
            .iter()
            .all(|(name, _)| name != "sentinel_managed_plan_page")
    );
}

#[test]
fn managed_execution_pause_binds_exact_facts_and_retry() {
    let (fake, core, org) = member("owner");
    let initial = core.sentinel().sentinel_managed_execution_status().unwrap();
    assert!(!initial.paused);
    assert_eq!(initial.paused_at_epoch_microseconds, None);

    core.sentinel()
        .sentinel_managed_set_execution_paused(true)
        .unwrap();
    let paused = core.sentinel().sentinel_managed_execution_status().unwrap();
    assert!(paused.paused);
    assert_eq!(
        paused.paused_at_epoch_microseconds,
        Some(1_800_000_000_000_000)
    );
    core.sentinel()
        .sentinel_managed_set_execution_paused(true)
        .unwrap();
    assert_eq!(
        core.sentinel()
            .sentinel_managed_execution_status()
            .unwrap()
            .paused_at_epoch_microseconds,
        Some(1_800_000_000_000_000)
    );

    let (pause_call, status_call) = {
        let server = fake.0.lock().unwrap();
        (
            server
                .calls
                .iter()
                .rfind(|(name, _)| name == "sentinel_managed_set_execution_paused")
                .unwrap()
                .1
                .clone(),
            server
                .calls
                .iter()
                .rfind(|(name, _)| name == "sentinel_managed_execution_status")
                .unwrap()
                .1
                .clone(),
        )
    };
    assert_eq!(pause_call["p_org"], json!(org));
    assert_eq!(pause_call["p_paused"], json!(true));
    assert_eq!(
        status_call,
        json!({"p_org": pause_call["p_org"].clone()}),
        "the status read binds exactly the active organization"
    );

    core.sentinel()
        .sentinel_managed_set_execution_paused(false)
        .unwrap();
    let resumed = core.sentinel().sentinel_managed_execution_status().unwrap();
    assert!(!resumed.paused);
    assert_eq!(resumed.paused_at_epoch_microseconds, None);
}

#[test]
fn managed_execution_pause_status_and_control_fail_closed() {
    let (fake, core, org) = member("owner");
    let good = json!({
        "organization_id": org,
        "managed_execution_paused": true,
        "managed_execution_paused_at_epoch_microseconds": 1_800_000_000_000_000_i64,
    });
    let mut wrong_org = good.clone();
    wrong_org["organization_id"] = json!("22222222-2222-4222-8222-222222222222");
    let mut uppercase_org = good.clone();
    uppercase_org["organization_id"] = json!(org.to_uppercase());
    let mut wrong_paused = good.clone();
    wrong_paused["managed_execution_paused"] = json!("true");
    let mut missing_pause_time = good.clone();
    missing_pause_time["managed_execution_paused_at_epoch_microseconds"] = Value::Null;
    let mut resumed_with_time = good.clone();
    resumed_with_time["managed_execution_paused"] = json!(false);
    let mut negative_time = good.clone();
    negative_time["managed_execution_paused_at_epoch_microseconds"] = json!(-1);
    let mut extra = good.clone();
    extra["extra"] = json!(false);
    let mut missing = good.clone();
    missing.as_object_mut().unwrap().remove("organization_id");

    fake.0.lock().unwrap().managed_execution_status_response = Some(Value::Null);
    assert_eq!(
        refused(core.sentinel().sentinel_managed_execution_status()),
        "not_found"
    );
    for (case, bad) in [
        (1, wrong_org),
        (2, uppercase_org),
        (3, wrong_paused),
        (4, missing_pause_time),
        (5, resumed_with_time),
        (6, negative_time),
        (7, extra),
        (8, missing),
    ] {
        fake.0.lock().unwrap().managed_execution_status_response = Some(bad);
        assert_eq!(
            refused(core.sentinel().sentinel_managed_execution_status()),
            "bad_managed_status",
            "status shape case {case}"
        );
    }
    fake.0.lock().unwrap().managed_execution_status_response = None;

    for (case, value, want) in [
        (1, Value::Null, "bad_managed_status"),
        (2, json!("true"), "bad_managed_status"),
        (3, json!(false), "managed_state_changed"),
    ] {
        fake.0.lock().unwrap().managed_pause_response = Some(value);
        assert_eq!(
            refused(core.sentinel().sentinel_managed_set_execution_paused(true)),
            want,
            "mutation response case {case}"
        );
    }
    fake.0.lock().unwrap().managed_pause_response = None;

    let (_member_fake, member_core, _member_org) = member("member");
    assert_eq!(
        refused(member_core.sentinel().sentinel_managed_execution_status()),
        "admin_only"
    );
    assert_eq!(
        refused(
            member_core
                .sentinel()
                .sentinel_managed_set_execution_paused(true)
        ),
        "admin_only"
    );
}

#[test]
fn a_malformed_sentinel_membership_shape_fails_closed_without_replacing_local_rows() {
    let fake = Fake::default();
    let core = core(&fake);
    core.sentinel()
        .sentinel_create_organization("Maple")
        .unwrap();
    core.sentinel().sentinel_door().unwrap();
    assert_eq!(core.sentinel().sentinel_memberships().unwrap().len(), 1);
    fake.0
        .lock()
        .unwrap()
        .object_reads
        .insert("sentinel_memberships".into());

    let Err(CoreError::Server(failure)) = core.sentinel().sentinel_door() else {
        panic!("malformed Sentinel membership evidence did not fail closed")
    };

    assert_eq!(failure, "bad_response");
    assert_eq!(core.sentinel().sentinel_memberships().unwrap().len(), 1);
}

#[test]
fn a_malformed_sentinel_membership_row_fails_closed_without_replacing_local_rows() {
    let fake = Fake::default();
    let core = core(&fake);
    core.sentinel()
        .sentinel_create_organization("Maple")
        .unwrap();
    core.sentinel().sentinel_door().unwrap();
    assert_eq!(core.sentinel().sentinel_memberships().unwrap().len(), 1);
    fake.0
        .lock()
        .unwrap()
        .malformed_rows
        .insert("sentinel_memberships".into());

    let Err(CoreError::Server(failure)) = core.sentinel().sentinel_door() else {
        panic!("malformed Sentinel membership row evidence did not fail closed")
    };

    assert_eq!(failure, "bad_response");
    assert_eq!(core.sentinel().sentinel_memberships().unwrap().len(), 1);
}
