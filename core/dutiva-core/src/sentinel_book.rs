//! Sentinel's book (ADR-0024): what a member reads and writes of the
//! organization's estate, and the online acts around it.
//!
//! - **Written here, queued:** assets (canonical identifiers, the declared
//!   stack, the probe policy), checks and their thresholds, watch items,
//!   attestations, a finding's triage, risk-accepts, control assessments,
//!   dismissing a suggestion. Each passes the rules of `sentinel.rs` first.
//! - **Read here:** findings in triage order, their history, the intel feed
//!   with the estate's matches first, the compliance ledger, posture marks,
//!   runs, the probe log, imports, the review queue, and what Watch shows.
//! - **Online:** starting and checking a verification, running the checks,
//!   importing a scan report, accepting a suggestion, the team, the scan
//!   ceiling, revoking a risk-accept, deleting the organization, export.

use serde_json::{Value, json};
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::api::now_rfc3339;
use crate::error::{CoreError, Result};
use crate::sentinel::{
    CONFLICT_DELETE, DELETED, Kind, SENTINEL_ASSET_KINDS, SENTINEL_ATTESTATION_DAYS,
    SENTINEL_CHECK_KINDS, SENTINEL_CLAIMS, SENTINEL_MAX_PORTS, SENTINEL_RISK_ACCEPT_MAX_DAYS,
    SENTINEL_SEVERITIES, SENTINEL_STALE_RUN_HOURS, SERVER_BODY, SentinelAddressProof,
    SentinelAsset, SentinelAttestation, SentinelCheck, SentinelCheckParams, SentinelControl,
    SentinelCoreRef, SentinelFinding, SentinelFindingEvent, SentinelGate, SentinelImport,
    SentinelIntelItem, SentinelMemory, SentinelPostureMark, SentinelProbeRun, SentinelRiskAccept,
    SentinelScope, SentinelStackItem, SentinelSuggestion, SentinelSweepRun, SentinelSyncState,
    SentinelVerification, SentinelWatchItem, invalid, is_deleted, one_of, or_default, parse_time,
    required, rfc3339, sentinel_canonical_identifier, sentinel_check_tier, sentinel_expiry_state,
    sentinel_probe_gate, sentinel_severity_rank, sentinel_triage_allowed, text,
};

pub use dutiva_types::sentinel::{
    SentinelChallenge, SentinelInvite, SentinelTeamMember, SentinelVerifyOutcome,
    SentinelWatchSummary,
};

const ECOSYSTEMS: [&str; 11] = [
    "npm",
    "pypi",
    "maven",
    "nuget",
    "go",
    "crates",
    "rubygems",
    "packagist",
    "deb",
    "rpm",
    "product",
];

const DNS_ASSERTS: [&str; 7] = [
    "spf_present",
    "dmarc_present",
    "dkim_present",
    "dnssec",
    "expected_mx",
    "expected_ns",
    "no_dangling_cname",
];

const HYGIENE_ASSERTS: [&str; 5] = [
    "mfa",
    "patch_window",
    "disk_encrypted",
    "screen_lock",
    "firewall",
];

const HEADERS: [&str; 6] = [
    "content-security-policy",
    "strict-transport-security",
    "x-content-type-options",
    "frame-ancestors",
    "referrer-policy",
    "permissions-policy",
];

fn uuid_text(id: &str) -> Result<String> {
    Uuid::parse_str(id.trim())
        .map(|u| u.to_string())
        .map_err(|_| invalid("not_found"))
}

fn count(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

fn num(v: &Value, key: &str) -> u32 {
    v.get(key)
        .and_then(Value::as_u64)
        .and_then(|n| u32::try_from(n).ok())
        .unwrap_or(0)
}

fn opt_str(v: &Value, key: &str) -> Option<String> {
    v.get(key).and_then(Value::as_str).map(str::to_owned)
}

fn str_of(v: &Value, key: &str) -> String {
    opt_str(v, key).unwrap_or_default()
}

/// A stored list's items; none when it isn't a list.
fn items(v: &Value) -> &[Value] {
    v.as_array().map_or(&[], Vec::as_slice)
}

fn strings(v: &Value) -> Vec<String> {
    items(v)
        .iter()
        .filter_map(|x| x.as_str().map(str::to_owned))
        .collect()
}

/// A stored value as text: a string as it is, a list or number as JSON,
/// nothing as empty.
fn value_text(v: &Value) -> String {
    match v {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        other => other.to_string(),
    }
}

fn finding_of(v: &Value, sync: SentinelSyncState) -> SentinelFinding {
    let d = &v["eval_detail"];
    SentinelFinding {
        id: str_of(v, "id"),
        asset_id: opt_str(v, "asset_id"),
        check_id: opt_str(v, "check_id"),
        intel_id: opt_str(v, "intel_id"),
        kind: str_of(v, "kind"),
        severity: str_of(v, "severity"),
        status: str_of(v, "status"),
        title_en: str_of(v, "title_en"),
        title_fr: str_of(v, "title_fr"),
        body_en: str_of(v, "body_en"),
        body_fr: str_of(v, "body_fr"),
        observed: value_text(&d["observed"]),
        expected: value_text(&d["expected"]),
        line_en: d["lineEn"].as_str().unwrap_or_default().to_owned(),
        line_fr: d["lineFr"].as_str().unwrap_or_default().to_owned(),
        probe_run_id: opt_str(v, "probe_run_id"),
        first_seen_at: opt_str(v, "first_seen_at"),
        last_seen_at: opt_str(v, "last_seen_at"),
        resolved_at: opt_str(v, "resolved_at"),
        dismissed_at: opt_str(v, "dismissed_at"),
        triage_note: str_of(v, "triage_note"),
        triaged_at: opt_str(v, "triaged_at"),
        risk_accept_id: opt_str(v, "risk_accept_id"),
        sync,
    }
}

/// Triage order: reopened above new (the estate said this once already),
/// then the rest open, then the closed; worst severity first; most recently
/// seen first.
fn triage_order(a: &SentinelFinding, b: &SentinelFinding) -> std::cmp::Ordering {
    let lane = |s: &str| match s {
        "reopened" => 0,
        "new" => 1,
        "acknowledged" => 2,
        "dismissed" => 3,
        _ => 4,
    };
    lane(&a.status)
        .cmp(&lane(&b.status))
        .then_with(|| sentinel_severity_rank(&a.severity).cmp(&sentinel_severity_rank(&b.severity)))
        .then_with(|| b.last_seen_at.cmp(&a.last_seen_at))
}

fn is_open(status: &str) -> bool {
    matches!(status, "new" | "acknowledged" | "reopened")
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl SentinelCoreRef<'_> {
    fn sentinel_list<T: serde::de::DeserializeOwned>(
        &self,
        kind: Kind,
        with_state: impl Fn(&mut T, SentinelSyncState),
    ) -> Result<Vec<T>> {
        Ok(self
            .sentinel_values(kind)?
            .into_iter()
            .filter_map(|(v, s)| {
                let mut t: T = serde_json::from_value(v).ok()?;
                with_state(&mut t, s);
                Some(t)
            })
            .collect())
    }

    fn sentinel_values(&self, kind: Kind) -> Result<Vec<(Value, SentinelSyncState)>> {
        self.sentinel_product()?;
        let Some(m) = self.sentinel_active_membership()? else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .sentinel_records(kind, &m.organization_id)?
            .into_iter()
            .filter(|(v, _)| !is_deleted(v))
            .collect())
    }

    fn sentinel_get_value(&self, kind: Kind, id: &str) -> Result<Value> {
        let m = self.sentinel_active()?;
        self.db()
            .sentinel_record(kind, &m.organization_id, id.trim())?
            .filter(|v| !is_deleted(v))
            .ok_or_else(|| invalid("not_found"))
    }

    /// Saves over the row as last read, so columns the app does not edit
    /// survive; a new record gets an id and its creation time.
    fn sentinel_save(&self, kind: Kind, id: &str, fields: Value) -> Result<String> {
        let m = self.sentinel_active()?;
        let org = m.organization_id;
        let id = if id.trim().is_empty() {
            Uuid::new_v4().to_string()
        } else {
            let id = uuid_text(id)?;
            self.sentinel_get_value(kind, &id)?;
            id
        };
        let mut body = self
            .db()
            .sentinel_record(kind, &org, &id)?
            .unwrap_or_else(|| json!({}));
        if let (Some(base), Value::Object(over)) = (body.as_object_mut(), fields) {
            for (k, v) in over {
                base.insert(k, v);
            }
        }
        if body.get("created_at").is_none_or(Value::is_null) {
            body["created_at"] = Value::String(now_rfc3339());
        }
        if let Some(obj) = body.as_object_mut() {
            // Editing the visible row is a new deliberate update, not a
            // continuation of an older conflicted delete or its resolution
            // evidence. A fresh conflict, if one happens, captures fresh
            // evidence after the server read.
            obj.remove(CONFLICT_DELETE);
            obj.remove(SERVER_BODY);
        }
        body["id"] = Value::String(id.clone());
        self.db().sentinel_put(kind, &org, &id, &body)?;
        Ok(id)
    }

    fn sentinel_delete(&self, kind: Kind, id: &str) -> Result<()> {
        let m = self.sentinel_active()?;
        let id = uuid_text(id)?;
        let mut body = self.sentinel_get_value(kind, &id)?;
        body[DELETED] = Value::Bool(true);
        self.db().sentinel_put(kind, &m.organization_id, &id, &body)
    }

    // ---------------------------------------------------------- the estate

    /// The register (offline): by kind, then identifier; archived assets
    /// only when asked for.
    ///
    /// # Errors
    /// A store failure; `InvalidSentinel("not_sentinel")`.
    pub(crate) fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>> {
        let mut out: Vec<SentinelAsset> =
            self.sentinel_list(Kind::Asset, |a: &mut SentinelAsset, s| {
                a.sync = s;
            })?;
        out.retain(|a| include_archived || a.archived_at.is_none());
        out.sort_by(|a, b| {
            let rank = |k: &str| SENTINEL_ASSET_KINDS.iter().position(|x| *x == k);
            rank(&a.kind)
                .cmp(&rank(&b.kind))
                .then_with(|| a.identifier.cmp(&b.identifier))
        });
        Ok(out)
    }

    /// One asset (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_asset(&self, id: &str) -> Result<SentinelAsset> {
        let id = uuid_text(id)?;
        self.sentinel_assets(true)?
            .into_iter()
            .find(|a| a.id == id)
            .ok_or_else(|| invalid("not_found"))
    }

    /// Registers or edits an asset (offline, queued). A new one arrives
    /// unverified; its identifier is put in canonical form and kept once per
    /// kind in the organization, then fixed. Widening the probe policy
    /// (a higher tier, a port added) or declaring an asset internal is an
    /// owner's or admin's; anyone narrows it. An internal asset is never
    /// probed, so its tier stays 0.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `bad_identifier`, `identifier_fixed`,
    /// `duplicate`, `bad_criticality`, `bad_stack`, `bad_policy`,
    /// `bad_port`, `too_many_ports`, `bad_tag`, `too_long`, `admin_only`,
    /// `not_found`, `no_organization`).
    pub(crate) fn sentinel_save_asset(&self, a: &SentinelAsset) -> Result<String> {
        let m = self.sentinel_active()?;
        let kind = one_of(a.kind.trim(), &SENTINEL_ASSET_KINDS, "bad_kind")?;
        let before = if a.id.trim().is_empty() {
            None
        } else {
            Some(self.sentinel_asset(&a.id)?)
        };
        let identifier = match &before {
            Some(b) => {
                if b.kind != kind {
                    return Err(invalid("identifier_fixed"));
                }
                if !a.identifier.trim().is_empty()
                    && sentinel_canonical_identifier(&kind, &a.identifier)? != b.identifier
                {
                    return Err(invalid("identifier_fixed"));
                }
                b.identifier.clone()
            }
            None => sentinel_canonical_identifier(&kind, &a.identifier)?,
        };
        let me = a.id.trim().to_owned();
        if self
            .sentinel_assets(true)?
            .iter()
            .any(|o| o.kind == kind && o.identifier == identifier && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        let criticality = one_of(
            or_default(&a.criticality, "standard"),
            &["standard", "high", "crown_jewel"],
            "bad_criticality",
        )?;
        if a.stack.len() > 200 {
            return Err(invalid("bad_stack"));
        }
        let mut stack = Vec::new();
        for item in &a.stack {
            let ecosystem = one_of(item.ecosystem.trim(), &ECOSYSTEMS, "bad_stack")?;
            let name = required(&item.name, 200, "bad_stack")?;
            let version = item
                .version
                .as_deref()
                .map(|v| text(v, 100))
                .transpose()?
                .filter(|v| !v.is_empty());
            stack.push(SentinelStackItem {
                ecosystem,
                name,
                version,
            });
        }
        if a.probe_max_tier > 2 {
            return Err(invalid("bad_policy"));
        }
        let mut ports = a.probe_ports.clone();
        ports.sort_unstable();
        ports.dedup();
        if ports.iter().any(|p| *p == 0 || *p > 65535) {
            return Err(invalid("bad_port"));
        }
        if ports.len() > SENTINEL_MAX_PORTS {
            return Err(invalid("too_many_ports"));
        }
        if a.internal && a.probe_max_tier > 0 {
            return Err(invalid("bad_policy"));
        }
        let (old_tier, old_ports, old_internal) =
            before.as_ref().map_or((0, Vec::new(), false), |b| {
                (b.probe_max_tier, b.probe_ports.clone(), b.internal)
            });
        let widens = a.probe_max_tier > old_tier
            || ports.iter().any(|p| !old_ports.contains(p))
            || a.internal != old_internal;
        if widens && !m.manages() {
            return Err(invalid("admin_only"));
        }
        if a.tags.len() > 20 {
            return Err(invalid("bad_tag"));
        }
        let mut tags = Vec::new();
        for t in &a.tags {
            let t = required(&t.to_lowercase(), 40, "bad_tag")?;
            if !tags.contains(&t) {
                tags.push(t);
            }
        }
        let mut fields = json!({
            "kind": kind, "identifier": identifier, "criticality": criticality,
            "stack": stack, "probe_max_tier": a.probe_max_tier, "probe_ports": ports,
            "internal": a.internal, "tags": tags, "note": text(&a.note, 4000)?,
        });
        if before.is_none() {
            fields["verification"] = json!("unverified");
            fields["source"] = json!("manual");
            fields["archived_at"] = Value::Null;
        }
        self.sentinel_save(Kind::Asset, &a.id, fields)
    }

    /// Archives an asset (or brings it back), offline: an archived asset
    /// leaves the checks' scope.
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_archive_asset(&self, id: &str, archived: bool) -> Result<()> {
        let a = self.sentinel_asset(id)?;
        let at = if archived {
            Value::String(now_rfc3339())
        } else {
            Value::Null
        };
        self.sentinel_save(Kind::Asset, &a.id, json!({ "archived_at": at }))?;
        Ok(())
    }

    /// Deletes an asset and everything filed about it (offline, queued): an
    /// owner's or admin's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`).
    pub(crate) fn sentinel_delete_asset(&self, id: &str) -> Result<()> {
        self.sentinel_admin()?;
        self.sentinel_delete(Kind::Asset, id)
    }

    /// An asset's verification challenges, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_verifications(
        &self,
        asset_id: &str,
    ) -> Result<Vec<SentinelVerification>> {
        let mut out: Vec<SentinelVerification> =
            self.sentinel_list(Kind::Verification, |_: &mut SentinelVerification, _| {})?;
        out.retain(|v| v.asset_id == asset_id);
        out.sort_by(|a, b| b.issued_at.cmp(&a.issued_at));
        Ok(out)
    }

    /// An asset's address proofs (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_address_proofs(
        &self,
        asset_id: &str,
    ) -> Result<Vec<SentinelAddressProof>> {
        let mut out: Vec<SentinelAddressProof> =
            self.sentinel_list(Kind::AddressProof, |_: &mut SentinelAddressProof, _| {})?;
        out.retain(|p| p.asset_id == asset_id);
        out.sort_by(|a, b| a.address.cmp(&b.address));
        Ok(out)
    }

    /// Starts proving an asset (online): the server mints the challenge and
    /// the asset is pending. `dns_txt` for a domain; `file_challenge` for a
    /// host, service or deploy (a host's proof is also its addresses').
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_method`, `verified`, `archived`, `not_found`,
    /// `organization_deletion`); the remote's errors.
    pub(crate) fn sentinel_start_verification(
        &self,
        asset_id: &str,
        method: &str,
    ) -> Result<SentinelChallenge> {
        let a = self.sentinel_asset(asset_id)?;
        let method = one_of(method, &["dns_txt", "file_challenge"], "bad_method")?;
        let m = self.sentinel_active()?;
        Self::sentinel_refuse_deletion_pending(&m)?;
        let out = self.sentinel_rpc(
            "sentinel_start_verification",
            &json!({ "p_asset": a.id, "p_method": method }),
        )?;
        let challenge = SentinelChallenge {
            verification_id: str_of(&out, "verification_id"),
            token: str_of(&out, "token"),
            record_name: opt_str(&out, "record_name"),
            record_value: opt_str(&out, "record_value"),
            file_path: opt_str(&out, "file_path"),
            expires_at: opt_str(&out, "expires_at"),
        };
        // As the server now has it, until the next sync reads it.
        let org = self.sentinel_active()?.organization_id;
        let mut body = self.sentinel_get_value(Kind::Asset, &a.id)?;
        if body["verification"] == json!("unverified") {
            body["verification"] = json!("pending");
            self.db()
                .sentinel_put_quiet(Kind::Asset, &org, &a.id, &body)?;
        }
        self.db().sentinel_put_quiet(
            Kind::Verification,
            &org,
            &challenge.verification_id,
            &json!({
                "id": challenge.verification_id, "asset_id": a.id, "method": method,
                "token": challenge.token, "issued_at": now_rfc3339(),
                "expires_at": challenge.expires_at,
            }),
        )?;
        Ok(challenge)
    }

    /// Asks the server to look for the asset's challenge now (online:
    /// `sentinel-bot`'s `verify-asset`), then reads the asset again. Only
    /// the server writes `verified`.
    ///
    /// # Errors
    /// `InvalidSentinel` (`no_challenge`, `not_found`, `rate_limited`); the
    /// remote's errors.
    pub(crate) fn sentinel_check_verification(
        &self,
        asset_id: &str,
    ) -> Result<SentinelVerifyOutcome> {
        let a = self.sentinel_asset(asset_id)?;
        let out = self.sentinel_function(
            "sentinel-bot",
            &json!({ "action": "verify-asset", "step": "check", "asset_id": a.id }),
        )?;
        self.sentinel_refresh(&[Kind::Asset, Kind::Verification, Kind::AddressProof])?;
        Ok(SentinelVerifyOutcome {
            verified: out["verified"].as_bool().unwrap_or(false),
            result: opt_str(&out, "result"),
            proven_addresses: strings(&out["proven_addresses"]),
        })
    }

    pub(crate) fn sentinel_refresh(&self, kinds: &[Kind]) -> Result<()> {
        let m = self.sentinel_active()?;
        let mut session = self.fresh_session()?;
        self.sentinel_read_estate(&mut session, &m.organization_id, kinds)
    }

    // ------------------------------------------------------------- checks

    /// The checks (offline): by kind, then title.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>> {
        let mut out: Vec<SentinelCheck> =
            self.sentinel_list(Kind::Check, |c: &mut SentinelCheck, s| {
                c.sync = s;
            })?;
        out.sort_by(|a, b| a.kind.cmp(&b.kind).then_with(|| a.title.cmp(&b.title)));
        Ok(out)
    }

    /// Writes a check (offline, queued), keeping only its kind's thresholds.
    /// Its kind is fixed once written. A probing check (`http_surface`,
    /// `port_surface`) is turned on only by an owner or admin; anyone turns
    /// one off.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `kind_fixed`, `blank_title`,
    /// `too_long`, `bad_cadence`, `bad_severity`, `bad_scope`, `bad_params`,
    /// `admin_only`, `not_found`, `no_organization`).
    pub(crate) fn sentinel_save_check(&self, c: &SentinelCheck) -> Result<String> {
        let m = self.sentinel_active()?;
        let kind = one_of(c.kind.trim(), &SENTINEL_CHECK_KINDS, "bad_kind")?;
        let was_enabled = if c.id.trim().is_empty() {
            false
        } else {
            let before: SentinelCheck =
                serde_json::from_value(self.sentinel_get_value(Kind::Check, &uuid_text(&c.id)?)?)
                    .map_err(|_| invalid("not_found"))?;
            if before.kind != kind {
                return Err(invalid("kind_fixed"));
            }
            before.enabled
        };
        if c.enabled && !was_enabled && sentinel_check_tier(&kind) >= 1 && !m.manages() {
            return Err(invalid("admin_only"));
        }
        let cadence = one_of(
            or_default(&c.cadence, "daily"),
            &["manual", "daily", "weekly"],
            "bad_cadence",
        )?;
        let severity = c
            .severity
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| one_of(s, &SENTINEL_SEVERITIES, "bad_severity"))
            .transpose()?;
        let assets = self.sentinel_assets(true)?;
        let mut scope = SentinelScope::default();
        for id in &c.scope.asset_ids {
            let id = uuid_text(id).map_err(|_| invalid("bad_scope"))?;
            if !assets.iter().any(|a| a.id == id) {
                return Err(invalid("bad_scope"));
            }
            if !scope.asset_ids.contains(&id) {
                scope.asset_ids.push(id);
            }
        }
        for k in &c.scope.kinds {
            let k = one_of(k.trim(), &SENTINEL_ASSET_KINDS, "bad_scope")?;
            if !scope.kinds.contains(&k) {
                scope.kinds.push(k);
            }
        }
        for t in &c.scope.tags {
            let t = required(&t.to_lowercase(), 40, "bad_scope")?;
            if !scope.tags.contains(&t) {
                scope.tags.push(t);
            }
        }
        if scope.asset_ids.len() + scope.kinds.len() + scope.tags.len() > 200 {
            return Err(invalid("bad_scope"));
        }
        let params = check_params(&kind, &c.params)?;
        self.sentinel_save(
            Kind::Check,
            &c.id,
            json!({
                "kind": kind, "title": required(&c.title, 200, "blank_title")?,
                "scope": scope, "params": params, "severity": severity,
                "enabled": c.enabled, "cadence": cadence,
                "template": text(&c.template, 80)?,
            }),
        )
    }

    /// Deletes a check (offline, queued): an owner's or admin's. Its
    /// findings stay, without it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`).
    pub(crate) fn sentinel_delete_check(&self, id: &str) -> Result<()> {
        self.sentinel_admin()?;
        self.sentinel_delete(Kind::Check, id)
    }

    /// The assets a check reaches now (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_check_targets(&self, check_id: &str) -> Result<Vec<SentinelAsset>> {
        let c: SentinelCheck =
            serde_json::from_value(self.sentinel_get_value(Kind::Check, &uuid_text(check_id)?)?)
                .map_err(|_| invalid("not_found"))?;
        let assets = self.sentinel_assets(false)?;
        Ok(crate::sentinel::sentinel_scope_assets(&c.scope, &assets)
            .into_iter()
            .cloned()
            .collect())
    }

    /// Whether a check of `check_kind` may probe an asset now, and why not
    /// (offline; the server decides at run time).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_found`, `bad_kind`, `no_organization`).
    pub(crate) fn sentinel_gate(&self, asset_id: &str, check_kind: &str) -> Result<SentinelGate> {
        let m = self.sentinel_active()?;
        let kind = one_of(check_kind, &SENTINEL_CHECK_KINDS, "bad_kind")?;
        let asset = self.sentinel_asset(asset_id)?;
        let proofs = self.sentinel_address_proofs(&asset.id)?;
        Ok(sentinel_probe_gate(
            &asset,
            m.scan_max_tier,
            &kind,
            &proofs,
            OffsetDateTime::now_utc(),
        ))
    }

    // ----------------------------------------------------------- findings

    /// The findings in triage order (offline): reopened, new, acknowledged,
    /// dismissed, resolved; worst first within each.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>> {
        let mut out: Vec<SentinelFinding> = self
            .sentinel_values(Kind::Finding)?
            .into_iter()
            .map(|(v, s)| finding_of(&v, s))
            .collect();
        out.sort_by(triage_order);
        Ok(out)
    }

    /// One finding (offline).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_finding(&self, id: &str) -> Result<SentinelFinding> {
        let id = uuid_text(id)?;
        self.sentinel_findings()?
            .into_iter()
            .find(|f| f.id == id)
            .ok_or_else(|| invalid("not_found"))
    }

    /// A finding's history, oldest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_finding_events(
        &self,
        finding_id: &str,
    ) -> Result<Vec<SentinelFindingEvent>> {
        let mut out: Vec<SentinelFindingEvent> =
            self.sentinel_list(Kind::FindingEvent, |_: &mut SentinelFindingEvent, _| {})?;
        out.retain(|e| e.finding_id == finding_id);
        out.sort_by(|a, b| a.at.cmp(&b.at));
        Ok(out)
    }

    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`,
    /// with a note. Never `resolved`: that is a passing check's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_status`, `resolved`, `too_long`, `not_found`).
    pub(crate) fn sentinel_triage(&self, id: &str, status: &str, note: &str) -> Result<()> {
        let f = self.sentinel_finding(id)?;
        if f.status == "resolved" {
            return Err(invalid("resolved"));
        }
        if !sentinel_triage_allowed(&f.status, status) {
            return Err(invalid("bad_status"));
        }
        let mut fields = json!({ "status": status, "triage_note": text(note, 4000)?,
                                 "triaged_at": now_rfc3339() });
        if status == "dismissed" {
            fields["dismissed_at"] = Value::String(now_rfc3339());
        }
        self.sentinel_save(Kind::Finding, &f.id, fields)?;
        Ok(())
    }

    /// Accepts a finding's risk until `expires_at` (offline, queued): an
    /// owner's or admin's, reasoned, within 365 days, on a finding not
    /// resolved. The server then dismisses the finding; when the accept
    /// lapses, a condition still true reopens.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `blank_reason`, `too_long`,
    /// `bad_expiry`, `resolved`, `not_found`).
    pub(crate) fn sentinel_accept_risk(
        &self,
        finding_id: &str,
        reason: &str,
        expires_at: &str,
    ) -> Result<String> {
        let m = self.sentinel_admin()?;
        let f = self.sentinel_finding(finding_id)?;
        if f.status == "resolved" {
            return Err(invalid("resolved"));
        }
        let reason = required(reason, 4000, "blank_reason")?;
        let now = OffsetDateTime::now_utc();
        let until = parse_time(Some(expires_at)).ok_or_else(|| invalid("bad_expiry"))?;
        if until <= now || until > now + Duration::days(SENTINEL_RISK_ACCEPT_MAX_DAYS) {
            return Err(invalid("bad_expiry"));
        }
        let id = Uuid::new_v4().to_string();
        let org = m.organization_id;
        self.db().sentinel_put(
            Kind::RiskAccept,
            &org,
            &id,
            &json!({ "id": id, "finding_id": f.id, "reason": reason,
                     "expires_at": rfc3339(until), "created_at": now_rfc3339() }),
        )?;
        // As the server's trigger will have it, until the next sync.
        let mut body = self.sentinel_get_value(Kind::Finding, &f.id)?;
        body["status"] = json!("dismissed");
        body["risk_accept_id"] = json!(id);
        body["dismissed_at"] = json!(now_rfc3339());
        self.db()
            .sentinel_put_quiet(Kind::Finding, &org, &f.id, &body)?;
        Ok(id)
    }

    /// The organization's risk-accepts, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>> {
        let mut out: Vec<SentinelRiskAccept> =
            self.sentinel_list(Kind::RiskAccept, |r: &mut SentinelRiskAccept, s| {
                r.sync = s;
            })?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep
    /// re-arms the finding if its condition still holds.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `revoked`, `not_found`); the
    /// remote's errors.
    pub(crate) fn sentinel_revoke_risk_accept(&self, id: &str) -> Result<()> {
        let m = self.sentinel_admin()?;
        let id = uuid_text(id)?;
        let r: SentinelRiskAccept =
            serde_json::from_value(self.sentinel_get_value(Kind::RiskAccept, &id)?)
                .map_err(|_| invalid("not_found"))?;
        if r.revoked_at.is_some() {
            return Err(invalid("revoked"));
        }
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/sentinel_risk_accepts?id=eq.{id}&organization_id=eq.{org}");
        let at = now_rfc3339();
        let mut session = self.fresh_session()?;
        self.sentinel_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "revoked_at": at }))
        })?;
        let mut body = self.sentinel_get_value(Kind::RiskAccept, &id)?;
        body["revoked_at"] = json!(at);
        self.db()
            .sentinel_put_quiet(Kind::RiskAccept, &m.organization_id, &id, &body)
    }

    // -------------------------------------------------------------- watch

    /// The watch list (offline): by kind, then value.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>> {
        let mut out: Vec<SentinelWatchItem> =
            self.sentinel_list(Kind::Watch, |w: &mut SentinelWatchItem, s| {
                w.sync = s;
            })?;
        out.sort_by(|a, b| a.kind.cmp(&b.kind).then_with(|| a.value.cmp(&b.value)));
        Ok(out)
    }

    /// Adds or edits a watch item (offline, queued): a product, vendor or
    /// keyword, each value once per kind. A lookalike-domain watch waits for
    /// a source of newly seen names, so it is not offered yet (`bad_kind`).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `blank_value`, `too_long`,
    /// `bad_severity`, `duplicate`, `not_found`).
    pub(crate) fn sentinel_save_watch_item(&self, w: &SentinelWatchItem) -> Result<String> {
        let kind = one_of(w.kind.trim(), &["product", "vendor", "keyword"], "bad_kind")?;
        let value = required(&w.value, 200, "blank_value")?;
        let me = w.id.trim().to_owned();
        if self
            .sentinel_watch_items()?
            .iter()
            .any(|o| o.kind == kind && o.value.eq_ignore_ascii_case(&value) && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        let min = one_of(
            or_default(&w.min_severity, "medium"),
            &SENTINEL_SEVERITIES,
            "bad_severity",
        )?;
        self.sentinel_save(
            Kind::Watch,
            &w.id,
            json!({ "kind": kind, "value": value, "min_severity": min }),
        )
    }

    /// Removes a watch item (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_delete_watch_item(&self, id: &str) -> Result<()> {
        self.sentinel_delete(Kind::Watch, id)
    }

    // -------------------------------------------------------------- intel

    /// The intel stream (offline): items the estate's open findings cite
    /// first (with the assets), then exploited ones, then the newest.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>> {
        let findings = self.sentinel_findings()?;
        let mut out: Vec<SentinelIntelItem> = self
            .sentinel_values(Kind::Intel)?
            .into_iter()
            .map(|(v, _)| {
                let id = str_of(&v, "id");
                let mut matched: Vec<String> = findings
                    .iter()
                    .filter(|f| is_open(&f.status) && f.intel_id.as_deref() == Some(id.as_str()))
                    .filter_map(|f| f.asset_id.clone())
                    .collect();
                matched.sort();
                matched.dedup();
                SentinelIntelItem {
                    source: str_of(&v, "source"),
                    external_id: str_of(&v, "external_id"),
                    kind: str_of(&v, "kind"),
                    severity: str_of(&v, "severity"),
                    // A score as published, never through a float.
                    cvss: match &v["cvss"] {
                        Value::Number(n) => Some(n.to_string()),
                        Value::String(s) => Some(s.clone()),
                        _ => None,
                    },
                    exploited: v["exploited"].as_bool().unwrap_or(false),
                    published_at: opt_str(&v, "published_at"),
                    url: str_of(&v, "url"),
                    title_en: str_of(&v, "title_en"),
                    title_fr: str_of(&v, "title_fr"),
                    summary: str_of(&v, "summary"),
                    matched_asset_ids: matched,
                    id,
                }
            })
            .collect();
        out.sort_by(|a, b| {
            a.matched_asset_ids
                .is_empty()
                .cmp(&b.matched_asset_ids.is_empty())
                .then_with(|| b.exploited.cmp(&a.exploited))
                .then_with(|| b.published_at.cmp(&a.published_at))
        });
        Ok(out)
    }

    // --------------------------------------------------- the ledger

    /// A framework's controls with the organization's state (offline), in
    /// the catalogue's order.
    ///
    /// # Errors
    /// `InvalidSentinel("bad_framework")`; a store failure.
    pub(crate) fn sentinel_controls(&self, framework: &str) -> Result<Vec<SentinelControl>> {
        let framework = one_of(
            framework,
            &["cybersecure_ca", "soc2", "iso27001", "cis", "dutiva"],
            "bad_framework",
        )?;
        let states = self.sentinel_values(Kind::ControlState)?;
        let mut rows: Vec<(i64, SentinelControl)> = self
            .sentinel_values(Kind::Control)?
            .into_iter()
            .filter(|(v, _)| v["framework"] == json!(framework))
            .map(|(v, _)| {
                let id = str_of(&v, "id");
                let state = states.iter().find(|(s, _)| s["control_id"] == json!(id));
                let (sv, sync) = state
                    .cloned()
                    .unwrap_or((Value::Null, SentinelSyncState::default()));
                (
                    v["sort"].as_i64().unwrap_or(0),
                    SentinelControl {
                        framework: str_of(&v, "framework"),
                        code: str_of(&v, "code"),
                        pillar: str_of(&v, "pillar"),
                        title_en: str_of(&v, "title_en"),
                        title_fr: str_of(&v, "title_fr"),
                        body_en: str_of(&v, "body_en"),
                        body_fr: str_of(&v, "body_fr"),
                        evidence_kinds: strings(&v["evidence_kinds"]),
                        status: opt_str(&sv, "status").unwrap_or_else(|| "unassessed".into()),
                        assessed_by: opt_str(&sv, "assessed_by").unwrap_or_else(|| "sweep".into()),
                        assessed_at: opt_str(&sv, "assessed_at"),
                        note: str_of(&sv, "note"),
                        evidence_count: count(sv["evidence"].as_array().map_or(0, Vec::len)),
                        sync,
                        id,
                    },
                )
            })
            .collect();
        rows.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.code.cmp(&b.1.code)));
        Ok(rows.into_iter().map(|(_, c)| c).collect())
    }

    /// Assesses a control (offline, queued): an owner's or admin's. The
    /// sweep's roll folds it in; a gap the evidence shows outranks it.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_status`, `too_long`,
    /// `not_found`).
    pub(crate) fn sentinel_assess_control(
        &self,
        control_id: &str,
        status: &str,
        note: &str,
    ) -> Result<()> {
        let m = self.sentinel_admin()?;
        let control_id = uuid_text(control_id)?;
        if !self
            .sentinel_values(Kind::Control)?
            .iter()
            .any(|(v, _)| v["id"] == json!(control_id))
        {
            return Err(invalid("not_found"));
        }
        let status = one_of(
            status,
            &["unassessed", "met", "partial", "gap", "not_applicable"],
            "bad_status",
        )?;
        let org = m.organization_id;
        let mut body = self
            .db()
            .sentinel_record(Kind::ControlState, &org, &control_id)?
            .unwrap_or_else(|| json!({ "control_id": control_id, "evidence": [] }));
        body["status"] = json!(status);
        body["note"] = json!(text(note, 4000)?);
        body["assessed_by"] = json!("user");
        body["assessed_at"] = json!(now_rfc3339());
        if let Some(obj) = body.as_object_mut() {
            obj.remove(CONFLICT_DELETE);
            obj.remove(SERVER_BODY);
        }
        self.db()
            .sentinel_put(Kind::ControlState, &org, &control_id, &body)
    }

    /// The attestations (offline): soonest to lapse first.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>> {
        let mut out: Vec<SentinelAttestation> =
            self.sentinel_list(Kind::Attestation, |a: &mut SentinelAttestation, s| {
                a.sync = s;
            })?;
        out.sort_by(|a, b| a.attested_until.cmp(&b.attested_until));
        Ok(out)
    }

    /// Records or edits an attestation (offline, queued): about an asset or
    /// a named subject, holding at most 90 days (90 when no end is given).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_claim`, `no_subject`, `too_long`,
    /// `bad_expiry`, `not_found`).
    pub(crate) fn sentinel_save_attestation(&self, a: &SentinelAttestation) -> Result<String> {
        let claim = one_of(a.claim.trim(), &SENTINEL_CLAIMS, "bad_claim")?;
        let asset_id = match a
            .asset_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            Some(id) => Some(self.sentinel_asset(id)?.id),
            None => None,
        };
        let subject = text(&a.subject, 200)?;
        if asset_id.is_none() && subject.is_empty() {
            return Err(invalid("no_subject"));
        }
        let now = OffsetDateTime::now_utc();
        let until = match a
            .attested_until
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            Some(u) => parse_time(Some(u)).ok_or_else(|| invalid("bad_expiry"))?,
            None => now + Duration::days(SENTINEL_ATTESTATION_DAYS),
        };
        if until <= now || until > now + Duration::days(SENTINEL_ATTESTATION_DAYS) {
            return Err(invalid("bad_expiry"));
        }
        self.sentinel_save(
            Kind::Attestation,
            &a.id,
            json!({ "asset_id": asset_id, "subject": subject, "claim": claim,
                    "attested_until": rfc3339(until), "note": text(&a.note, 4000)? }),
        )
    }

    /// Removes an attestation (offline, queued): its maker's or an admin's
    /// (the server decides).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_delete_attestation(&self, id: &str) -> Result<()> {
        self.sentinel_delete(Kind::Attestation, id)
    }

    // ------------------------------------------------- what the sweep wrote

    /// The posture marks, newest first (offline): the Standing curve.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>> {
        let mut out: Vec<SentinelPostureMark> = self
            .sentinel_values(Kind::PostureMark)?
            .into_iter()
            .map(|(v, _)| {
                let c = &v["components"];
                let n = &v["severity_counts"];
                SentinelPostureMark {
                    mark_date: str_of(&v, "mark_date"),
                    score: num(&v, "score").min(100),
                    band: str_of(&v, "band"),
                    exposure: num(c, "exposure"),
                    vulnerabilities: num(c, "vulnerabilities"),
                    hygiene: num(c, "hygiene"),
                    compliance: num(c, "compliance"),
                    critical: num(n, "critical"),
                    high: num(n, "high"),
                    medium: num(n, "medium"),
                    low: num(n, "low"),
                    info: num(n, "info"),
                }
            })
            .collect();
        out.sort_by(|a, b| b.mark_date.cmp(&a.mark_date));
        Ok(out)
    }

    /// The sweep's runs, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>> {
        let mut out: Vec<SentinelSweepRun> = self
            .sentinel_values(Kind::SweepRun)?
            .into_iter()
            .map(|(v, _)| SentinelSweepRun {
                id: str_of(&v, "id"),
                trigger: str_of(&v, "trigger"),
                started_at: opt_str(&v, "started_at"),
                checks_evaluated: num(&v, "checks_evaluated"),
                findings_new: num(&v, "findings_new"),
                findings_resolved: num(&v, "findings_resolved"),
                warnings: items(&v["warning_details"])
                    .iter()
                    .filter_map(|w| opt_str(w, "code"))
                    .collect(),
                duration_ms: v["duration_ms"]
                    .as_u64()
                    .and_then(|n| u32::try_from(n).ok()),
                status: str_of(&v, "status"),
            })
            .collect();
        out.sort_by(|a, b| b.started_at.cmp(&a.started_at));
        Ok(out)
    }

    /// The probe log, newest first (offline): an asset's, or all.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_probe_runs(
        &self,
        asset_id: Option<&str>,
    ) -> Result<Vec<SentinelProbeRun>> {
        let mut out: Vec<SentinelProbeRun> = self
            .sentinel_values(Kind::ProbeRun)?
            .into_iter()
            .map(|(v, _)| SentinelProbeRun {
                id: str_of(&v, "id"),
                check_id: opt_str(&v, "check_id"),
                asset_id: str_of(&v, "asset_id"),
                tier: num(&v, "tier"),
                target: str_of(&v, "target"),
                addresses: strings(&v["addresses"]),
                ports: items(&v["ports"])
                    .iter()
                    .filter_map(|p| p.as_u64().and_then(|p| u32::try_from(p).ok()))
                    .collect(),
                actor: str_of(&v, "actor"),
                status: str_of(&v, "status"),
                reason: opt_str(&v, "reason"),
                ran_at: opt_str(&v, "ran_at"),
                duration_ms: v["duration_ms"]
                    .as_u64()
                    .and_then(|n| u32::try_from(n).ok()),
            })
            .filter(|p| asset_id.is_none_or(|a| p.asset_id == a))
            .collect();
        out.sort_by(|a, b| b.ran_at.cmp(&a.ran_at));
        Ok(out)
    }

    /// The imported reports, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_imports(&self) -> Result<Vec<SentinelImport>> {
        let mut out: Vec<SentinelImport> = self
            .sentinel_values(Kind::Import)?
            .into_iter()
            .map(|(v, _)| {
                let r = &v["report"];
                SentinelImport {
                    id: str_of(&v, "id"),
                    format: str_of(&v, "format"),
                    file_name: str_of(&v, "file_name"),
                    status: str_of(&v, "status"),
                    hosts: num(r, "hosts"),
                    ports: num(r, "ports"),
                    findings: num(r, "findings"),
                    errors: strings(&r["errors"]),
                    created_at: opt_str(&v, "created_at"),
                }
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    // ------------------------------------------------------ the review queue

    /// The review queue, newest first (offline): pending items only.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>> {
        let mut out: Vec<SentinelSuggestion> = self
            .sentinel_values(Kind::Suggestion)?
            .into_iter()
            .filter(|(v, _)| v["status"] == json!("pending"))
            .map(|(v, sync)| SentinelSuggestion {
                id: str_of(&v, "id"),
                kind: str_of(&v, "kind"),
                title_en: str_of(&v, "title_en"),
                title_fr: str_of(&v, "title_fr"),
                payload_json: v["payload"].to_string(),
                filed_by: str_of(&v, "filed_by"),
                created_at: opt_str(&v, "created_at"),
                sync,
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Dismisses a suggestion (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_dismiss_suggestion(&self, id: &str) -> Result<()> {
        let id = uuid_text(id)?;
        let v = self.sentinel_get_value(Kind::Suggestion, &id)?;
        if v["status"] != json!("pending") {
            return Err(invalid("not_found"));
        }
        self.sentinel_save(Kind::Suggestion, &id, json!({ "status": "dismissed" }))?;
        Ok(())
    }

    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`):
    /// the server writes what it proposed (a drafted check arrives
    /// disabled), then the estate is read again. The id of what it wrote.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_found`, `admin_only`, `stale`); the remote's
    /// errors.
    pub(crate) fn sentinel_accept_suggestion(&self, id: &str) -> Result<Option<String>> {
        let id = uuid_text(id)?;
        self.sentinel_get_value(Kind::Suggestion, &id)?;
        let out = self.sentinel_function(
            "sentinel-ai",
            &json!({ "kind": "accept-suggestion", "suggestion_id": id }),
        )?;
        let m = self.sentinel_active()?;
        let mut session = self.fresh_session()?;
        self.sentinel_read_estate(&mut session, &m.organization_id, &Kind::ALL)?;
        Ok(opt_str(&out, "ref_id"))
    }

    // ------------------------------------------------------------- Watch

    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    ///
    /// # Errors
    /// `InvalidSentinel("bad_date")`; a store failure.
    pub(crate) fn sentinel_watch_summary(&self, now: &str) -> Result<SentinelWatchSummary> {
        let now = parse_time(Some(now)).ok_or_else(|| invalid("bad_date"))?;
        let day_ago = now - Duration::hours(24);
        let marks = self.sentinel_posture_marks()?;
        let findings = self.sentinel_findings()?;
        let since = |t: &Option<String>| parse_time(t.as_deref()).is_some_and(|t| t > day_ago);
        let mut open_by_severity = vec![0_u32; 5];
        for f in findings.iter().filter(|f| is_open(&f.status)) {
            if let Some(slot) = usize::try_from(sentinel_severity_rank(&f.severity))
                .ok()
                .and_then(|i| open_by_severity.get_mut(i))
            {
                *slot += 1;
            }
        }
        let runs = self.sentinel_sweep_runs()?;
        let last_run_at = runs.first().and_then(|r| r.started_at.clone());
        let heartbeat_late = parse_time(last_run_at.as_deref())
            .is_none_or(|t| now - t > Duration::hours(SENTINEL_STALE_RUN_HOURS));
        Ok(SentinelWatchSummary {
            previous_score: marks.get(1).map(|m| m.score),
            mark: marks.into_iter().next(),
            open_by_severity,
            new_today: count(
                findings
                    .iter()
                    .filter(|f| is_open(&f.status) && since(&f.first_seen_at))
                    .count(),
            ),
            reopened: count(findings.iter().filter(|f| f.status == "reopened").count()),
            resolved_today: count(
                findings
                    .iter()
                    .filter(|f| f.status == "resolved" && since(&f.resolved_at))
                    .count(),
            ),
            attestations_expiring: count(
                self.sentinel_attestations()?
                    .iter()
                    .filter(|a| {
                        sentinel_expiry_state(a.attested_until.as_deref(), now) == "expiring"
                    })
                    .count(),
            ),
            risk_accepts_expiring: count(
                self.sentinel_risk_accepts()?
                    .iter()
                    .filter(|r| {
                        r.revoked_at.is_none()
                            && sentinel_expiry_state(r.expires_at.as_deref(), now) == "expiring"
                    })
                    .count(),
            ),
            pending_suggestions: count(self.sentinel_suggestions()?.len()),
            unverified_assets: count(
                self.sentinel_assets(false)?
                    .iter()
                    .filter(|a| a.verification != "verified" && !a.internal)
                    .count(),
            ),
            last_run_at,
            heartbeat_late,
        })
    }

    /// The triage queue Watch shows: open findings not yet acknowledged
    /// (reopened, then new), worst first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>> {
        let mut out = self.sentinel_findings()?;
        out.retain(|f| matches!(f.status.as_str(), "new" | "reopened"));
        Ok(out)
    }

    // -------------------------------------------------------- online acts

    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep
    /// of the organization, rate-limited per member, then the estate read
    /// again. The run's id.
    ///
    /// # Errors
    /// `InvalidSentinel("rate_limited")`; the remote's errors.
    pub(crate) fn sentinel_run_checks(&self) -> Result<Option<String>> {
        let m = self.sentinel_active()?;
        let out = self.sentinel_function(
            "sentinel-bot",
            &json!({ "action": "run", "organization_id": m.organization_id }),
        )?;
        let mut session = self.fresh_session()?;
        self.sentinel_read_estate(&mut session, &m.organization_id, &Kind::ALL)?;
        Ok(opt_str(&out, "run_id"))
    }

    /// Imports a scan report the organization ran itself (online,
    /// `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows
    /// fold into findings through the same dedupe; a malformed file applies
    /// nothing and says why. The import's record.
    ///
    /// # Errors
    /// `InvalidSentinel` (`empty_file`, `file_too_large`, `bad_format`,
    /// `unreadable_file`); the remote's errors.
    pub(crate) fn sentinel_import_report(
        &self,
        file_name: &str,
        content: &str,
    ) -> Result<SentinelImport> {
        let m = self.sentinel_active()?;
        if content.trim().is_empty() {
            return Err(invalid("empty_file"));
        }
        if content.len() > 5 * 1024 * 1024 {
            return Err(invalid("file_too_large"));
        }
        if !content.contains("<nmaprun") {
            return Err(invalid("bad_format"));
        }
        let out = self.sentinel_function(
            "sentinel-bot",
            &json!({ "action": "import-report", "organization_id": m.organization_id,
                     "format": "nmap_xml", "file_name": text(file_name, 300)?,
                     "content": content }),
        )?;
        let mut session = self.fresh_session()?;
        self.sentinel_read_estate(
            &mut session,
            &m.organization_id,
            &[Kind::Import, Kind::Finding, Kind::FindingEvent, Kind::Asset],
        )?;
        let id = str_of(&out, "import_id");
        self.sentinel_imports()?
            .into_iter()
            .find(|i| i.id == id)
            .ok_or_else(|| invalid("not_found"))
    }

    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or
    /// admin's.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_policy`); the remote's errors.
    pub(crate) fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<()> {
        let m = self.sentinel_admin()?;
        if tier > 2 {
            return Err(invalid("bad_policy"));
        }
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/organizations?id=eq.{org}");
        let mut session = self.fresh_session()?;
        self.sentinel_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "scan_max_tier": tier }))
        })?;
        self.sentinel_door()?;
        Ok(())
    }

    /// The team (online): every member with their email and role.
    ///
    /// # Errors
    /// `InvalidSentinel("not_a_member")`; the remote's errors.
    pub(crate) fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>> {
        let m = self.sentinel_active()?;
        let out = self.sentinel_rpc("sentinel_team", &json!({ "p_org": m.organization_id }))?;
        Ok(items(&out)
            .iter()
            .map(|r| SentinelTeamMember {
                user_id: str_of(r, "user_id"),
                email: str_of(r, "email"),
                role: str_of(r, "role"),
                joined_at: opt_str(r, "joined_at"),
            })
            .collect())
    }

    /// Every open invitation row, paging by the immutable primary key until
    /// the server's empty terminal page. Display order is applied locally.
    fn sentinel_invitation_rows(&self, org: Uuid) -> Result<Vec<Value>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        let mut session = self.fresh_session()?;
        loop {
            let mut path = format!(
                "/rest/v1/org_invites?select=id,email,role,expires_at,created_at&organization_id=eq.{org}&accepted_at=is.null&order=id.asc&limit=500"
            );
            if !after.is_empty() {
                path.push_str("&id=gt.");
                path.push_str(&after);
            }
            let answer = self.sentinel_call(&mut session, |t| self.remote.get_rows(t, &path))?;
            let Some(page) = answer.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let id = row
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let created_at = row
                    .get("created_at")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if Uuid::parse_str(id).is_err()
                    || id.bytes().any(|byte| byte.is_ascii_uppercase())
                    || !crate::supabase::rfc3339_cursor(created_at)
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
        rows.sort_by(|a, b| {
            (
                a["created_at"].as_str().unwrap_or_default(),
                a["id"].as_str().unwrap_or_default(),
            )
                .cmp(&(
                    b["created_at"].as_str().unwrap_or_default(),
                    b["id"].as_str().unwrap_or_default(),
                ))
        });
        Ok(rows)
    }

    /// The invitations waiting to be claimed (online): an owner's or
    /// admin's view.
    ///
    /// # Errors
    /// `InvalidSentinel("admin_only")`; the remote's errors.
    pub(crate) fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>> {
        let m = self.sentinel_admin()?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let rows = self.sentinel_invitation_rows(org)?;
        Ok(rows
            .iter()
            .map(|r| SentinelInvite {
                id: str_of(r, "id"),
                email: str_of(r, "email"),
                role: str_of(r, "role"),
                expires_at: opt_str(r, "expires_at"),
            })
            .collect())
    }

    /// Invites someone by email (online): an owner's or admin's; `admin` or
    /// `member`. Whoever signs in with that address joins.
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `bad_email`, `bad_role`); the
    /// remote's errors (`23505`: already invited).
    pub(crate) fn sentinel_invite(&self, email: &str, role: &str) -> Result<()> {
        let m = self.sentinel_admin()?;
        let email = email.trim().to_lowercase();
        let ok = email.len() <= 254
            && !email.contains(char::is_whitespace)
            && email.split_once('@').is_some_and(|(a, d)| {
                !a.is_empty() && d.contains('.') && !d.starts_with('.') && !d.ends_with('.')
            });
        if !ok {
            return Err(invalid("bad_email"));
        }
        let role = one_of(role, &["admin", "member"], "bad_role")?;
        let mut session = self.fresh_session()?;
        let user = session.user_id.clone();
        self.sentinel_call(&mut session, |t| {
            self.remote.insert_member_row(
                t,
                "org_invites",
                &json!({ "organization_id": m.organization_id, "email": email,
                         "role": role, "invited_by": user }),
            )
        })
    }

    /// Withdraws an invitation (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`admin_only`, `not_found`); the remote's errors.
    pub(crate) fn sentinel_withdraw_invite(&self, id: &str) -> Result<()> {
        let m = self.sentinel_admin()?;
        let id = uuid_text(id)?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/org_invites?id=eq.{id}&organization_id=eq.{org}");
        let mut session = self.fresh_session()?;
        self.sentinel_call(&mut session, |t| self.remote.delete_rows(t, &path))
    }

    /// Changes a member's role (online). Only an owner names or demotes an
    /// owner; the last owner stays.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_found`, `bad_role`,
    /// `last_owner`); the remote's errors.
    pub(crate) fn sentinel_set_role(&self, user_id: &str, role: &str) -> Result<()> {
        let m = self.sentinel_active()?;
        self.sentinel_rpc(
            "sentinel_set_role",
            &json!({ "p_org": m.organization_id, "p_user": uuid_text(user_id)?, "p_role": role }),
        )?;
        Ok(())
    }

    /// Removes a member (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_found`, `last_owner`); the
    /// remote's errors.
    pub(crate) fn sentinel_remove_member(&self, user_id: &str) -> Result<()> {
        let m = self.sentinel_active()?;
        self.sentinel_rpc(
            "sentinel_remove_member",
            &json!({ "p_org": m.organization_id, "p_user": uuid_text(user_id)? }),
        )?;
        Ok(())
    }

    /// Asks to delete the organization (online): an owner's, typing its
    /// name; it goes 30 days on unless an owner takes it back.
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `name_mismatch`); the remote's
    /// errors.
    pub(crate) fn sentinel_request_deletion(&self, typed_name: &str) -> Result<()> {
        let m = self.sentinel_active()?;
        self.sentinel_rpc(
            "sentinel_request_deletion",
            &json!({ "p_org": m.organization_id, "p_typed_name": typed_name.trim() }),
        )?;
        self.sentinel_door()?;
        Ok(())
    }

    /// Takes back a deletion request (online).
    ///
    /// # Errors
    /// `InvalidSentinel` (`not_allowed`, `not_requested`); the remote's
    /// errors.
    pub(crate) fn sentinel_cancel_deletion(&self) -> Result<()> {
        let m = self.sentinel_active()?;
        self.sentinel_rpc(
            "sentinel_cancel_deletion",
            &json!({ "p_org": m.organization_id }),
        )?;
        self.sentinel_door()?;
        Ok(())
    }

    /// What the member asked Vigil to remember in this organization, newest
    /// first (offline). Only their own: no one else's is on this device.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>> {
        let mut out: Vec<SentinelMemory> =
            self.sentinel_list(Kind::Memory, |m: &mut SentinelMemory, s| {
                m.sync = s;
            })?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Keeps something for Vigil to remember (offline, queued): a
    /// preference, context, decision or exception, about an asset or the
    /// whole estate. It shapes Vigil's words; it never suppresses a finding
    /// (that is a dismissal or a risk-accept).
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `blank_value`, `too_long`,
    /// `not_found`, `no_organization`).
    pub(crate) fn sentinel_save_memory(&self, m: &SentinelMemory) -> Result<String> {
        let kind = one_of(
            or_default(&m.kind, "context"),
            &["preference", "context", "decision", "exception"],
            "bad_kind",
        )?;
        let asset_id = match m
            .asset_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            Some(id) => Some(self.sentinel_asset(id)?.id),
            None => None,
        };
        let source = if m.id.trim().is_empty() {
            "manual".to_owned()
        } else {
            let before: SentinelMemory =
                serde_json::from_value(self.sentinel_get_value(Kind::Memory, &uuid_text(&m.id)?)?)
                    .map_err(|_| invalid("not_found"))?;
            before.source
        };
        self.sentinel_save(
            Kind::Memory,
            &m.id,
            json!({ "kind": kind, "asset_id": asset_id,
                    "text": required(&m.text, 2000, "blank_value")?, "source": source }),
        )
    }

    /// Forgets a memory (offline, queued).
    ///
    /// # Errors
    /// `InvalidSentinel("not_found")`.
    pub(crate) fn sentinel_delete_memory(&self, id: &str) -> Result<()> {
        self.sentinel_delete(Kind::Memory, id)
    }

    /// Deletes the member's own account (online, `sentinel-bot`'s
    /// `delete-account`), then wipes this device. Their memberships and
    /// conversations go with it; each organization's estate stays with the
    /// organization. Refused while they are an organization's last owner.
    ///
    /// # Errors
    /// `InvalidSentinel("last_owner")`; the remote's errors.
    pub(crate) fn sentinel_delete_account(&self) -> Result<()> {
        let operation = self.erasure_operation_id()?;
        self.sentinel_product()?;
        self.erasure_call(|t| {
            self.remote.call_function(
                t,
                "sentinel-bot",
                &json!({ "action": "delete-account", "operationId": operation }),
            )
        })
        .map_err(|e| match e {
            crate::error::CoreError::Rejected(code) => invalid(&code),
            other => other,
        })?;
        self.sign_out()
    }

    fn sentinel_conflict_kind(kind: &str) -> Result<Kind> {
        let Some(kind) = Kind::ALL.into_iter().find(|k| k.code() == kind) else {
            return Err(invalid("bad_kind"));
        };
        if !matches!(
            kind,
            Kind::Asset
                | Kind::Check
                | Kind::Watch
                | Kind::ControlState
                | Kind::Attestation
                | Kind::Finding
                | Kind::Suggestion
                | Kind::Memory
        ) {
            return Err(invalid("bad_kind"));
        }
        Ok(kind)
    }

    /// Accepts the authoritative row last read for one conflicted estate row,
    /// discarding this device's conflicting change. The server copy is read
    /// during the sync that reports the conflict; this method itself does
    /// not guess or overwrite server state.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn sentinel_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        self.sentinel_product()?;
        let kind = Self::sentinel_conflict_kind(kind)?;
        let org = self.sentinel_active()?.organization_id;
        if self.db().sentinel_use_server_row(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Reapplies this device's conflicted change as a new deliberate mutation
    /// on top of the authoritative revision last read. It mints a new
    /// operation id because the base revision is part of the exact mutation.
    /// A conflicted delete is reapplied as a delete.
    ///
    /// # Errors
    /// `InvalidSentinel` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn sentinel_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        self.sentinel_product()?;
        let kind = Self::sentinel_conflict_kind(kind)?;
        let org = self.sentinel_active()?.organization_id;
        if self.db().sentinel_keep_local_row(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// The organization's estate as this device holds it, as JSON (offline):
    /// assets, checks, findings and their history, risk-accepts, watch
    /// items, assessments, attestations, posture marks and the probe log.
    /// For export.
    ///
    /// # Errors
    /// `InvalidSentinel("no_organization")`; a store failure.
    pub(crate) fn sentinel_export_json(&self) -> Result<String> {
        let m = self.sentinel_active()?;
        let mut out = serde_json::Map::new();
        out.insert(
            "organization".into(),
            json!({ "id": m.organization_id, "name": m.name }),
        );
        out.insert("exported_at".into(), json!(now_rfc3339()));
        for kind in [
            Kind::Asset,
            Kind::Check,
            Kind::Finding,
            Kind::FindingEvent,
            Kind::RiskAccept,
            Kind::Watch,
            Kind::ControlState,
            Kind::Attestation,
            Kind::PostureMark,
            Kind::ProbeRun,
        ] {
            let rows: Vec<Value> = self
                .sentinel_values(kind)?
                .into_iter()
                .map(|(mut v, _)| {
                    if let Some(obj) = v.as_object_mut() {
                        obj.retain(|key, _| !key.starts_with('_'));
                    }
                    v
                })
                .collect();
            out.insert(kind.code().to_owned(), Value::Array(rows));
        }
        Ok(serde_json::to_string_pretty(&Value::Object(out))?)
    }
}

/// A check's thresholds, only its kind's, checked; camelCase as stored.
fn check_params(kind: &str, p: &SentinelCheckParams) -> Result<Value> {
    let bad = || invalid("bad_params");
    let days = |d: Option<u32>, max: u32| -> Result<Option<u32>> {
        match d {
            Some(0) => Err(bad()),
            Some(n) if n > max => Err(bad()),
            other => Ok(other),
        }
    };
    let hosts = |v: &[String]| -> Result<Vec<String>> {
        if v.len() > 20 {
            return Err(bad());
        }
        v.iter()
            .map(|h| sentinel_canonical_identifier("domain", h).map_err(|_| bad()))
            .collect()
    };
    Ok(match kind {
        "dns_record" => {
            let assert = one_of(p.assert.trim(), &DNS_ASSERTS, "bad_params")?;
            let expected = if matches!(assert.as_str(), "expected_mx" | "expected_ns") {
                let e = hosts(&p.expected)?;
                if e.is_empty() {
                    return Err(bad());
                }
                e
            } else {
                Vec::new()
            };
            json!({ "assert": assert, "expected": expected })
        }
        "tls_cert" => json!({
            "daysToExpiry": days(p.days_to_expiry, 365)?.unwrap_or(30),
            "issuerChanged": p.issuer_changed,
        }),
        "http_surface" => http_params(p)?,
        "port_surface" => {
            let mut ports = p.allowed_ports.clone();
            ports.sort_unstable();
            ports.dedup();
            if ports.len() > SENTINEL_MAX_PORTS || ports.iter().any(|x| *x == 0 || *x > 65535) {
                return Err(bad());
            }
            json!({ "allowedPorts": ports })
        }
        "vuln_match" => {
            let min = one_of(
                or_default(&p.min_severity, "medium"),
                &SENTINEL_SEVERITIES,
                "bad_params",
            )?;
            let mut eco = Vec::new();
            for e in &p.ecosystems {
                let e = one_of(e.trim(), &ECOSYSTEMS, "bad_params")?;
                if !eco.contains(&e) {
                    eco.push(e);
                }
            }
            json!({ "minSeverity": min, "kevOnly": p.kev_only, "ecosystems": eco })
        }
        "hygiene" => {
            let assert = one_of(p.assert.trim(), &HYGIENE_ASSERTS, "bad_params")?;
            let max = if assert == "patch_window" {
                Some(days(p.max_patch_age_days, 365)?.unwrap_or(30))
            } else {
                None
            };
            json!({ "assert": assert, "maxPatchAgeDays": max })
        }
        "attestation_due" => {
            let mut claims = Vec::new();
            for c in &p.claims {
                let c = one_of(c.trim(), &SENTINEL_CLAIMS, "bad_params")?;
                if !claims.contains(&c) {
                    claims.push(c);
                }
            }
            if claims.is_empty() {
                return Err(bad());
            }
            json!({ "claims": claims, "warnDays": days(p.warn_days, 90)?.unwrap_or(14) })
        }
        _ => return Err(invalid("bad_kind")),
    })
}

/// `http_surface`: the headers it requires and the paths that must not answer.
fn http_params(p: &SentinelCheckParams) -> Result<Value> {
    let bad = || invalid("bad_params");
    let mut headers = Vec::new();
    for h in &p.require_headers {
        let h = one_of(h.trim().to_lowercase().as_str(), &HEADERS, "bad_params")?;
        if !headers.contains(&h) {
            headers.push(h);
        }
    }
    if p.forbidden_paths.len() > 20 {
        return Err(bad());
    }
    let mut paths = Vec::new();
    for path in &p.forbidden_paths {
        let path = path.trim();
        if !path.starts_with('/')
            || path.len() > 200
            || path.contains("..")
            || path.contains(['?', '#', ' '])
        {
            return Err(bad());
        }
        paths.push(path.to_owned());
    }
    Ok(
        json!({ "requireHeaders": headers, "httpsRedirect": p.https_redirect,
            "noServerLeak": p.no_server_leak, "forbiddenPaths": paths }),
    )
}

// ------------------------------------------------- Vigil's suggestions

/// Sentinel: accept an expiring risk again, for [`SENTINEL_AGENT_RENEW_DAYS`].
pub const SENTINEL_RENEW_RISK: &str = "sentinel.renew_risk";
/// Sentinel: attest an expiring attestation again (its 90 days).
pub const SENTINEL_RENEW_ATTESTATION: &str = "sentinel.renew_attestation";
/// Sentinel: acknowledge a finding no one has looked at.
pub const SENTINEL_ACKNOWLEDGE: &str = "sentinel.acknowledge";
/// Sentinel: one of the server's review queue, accepted or dismissed here.
pub const SENTINEL_SERVER_SUGGESTION: &str = "sentinel.server_suggestion";
/// How many days ahead a lapse makes Vigil propose its renewal.
pub const SENTINEL_AGENT_LAPSE_DAYS: i64 = 14;
/// How long a renewed risk-accept holds.
pub const SENTINEL_AGENT_RENEW_DAYS: i64 = 90;
/// How long a new or reopened finding waits untriaged before Vigil asks.
pub const SENTINEL_AGENT_UNTRIAGED_DAYS: i64 = 7;

/// The ADR-0034 kind of a server suggestion: what accepting it changes.
#[cfg(feature = "agent")]
fn suggestion_kind(kind: &str) -> &'static str {
    match kind {
        // Accepting a risk is a verdict on a finding.
        "risk_accept" => "verdict",
        // A check, a watch item, a control, an attestation, Vigil's own
        // action and memory retention: records the organization sees, never
        // ordinary autonomous tidying.
        _ => "record",
    }
}

#[cfg(feature = "agent")]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl SentinelCoreRef<'_> {
    /// Vigil's proposals (ADR-0034), from the estate on the device at `now`:
    ///
    /// - **A risk-accept lapsing** within [`SENTINEL_AGENT_LAPSE_DAYS`] (not
    ///   revoked, its finding not resolved): accept it again for
    ///   [`SENTINEL_AGENT_RENEW_DAYS`], the same reason (`verdict`, so only
    ///   when asked, and only for an owner or admin).
    /// - **An attestation lapsing** within the same days, with no later one
    ///   for the same claim and subject: attest it again (`record`).
    /// - **A finding untriaged** (`new` or `reopened`, never triaged) for
    ///   [`SENTINEL_AGENT_UNTRIAGED_DAYS`]: acknowledge it (`verdict`).
    /// - **The server's review queue**: each pending suggestion, by what
    ///   accepting it changes; approving accepts it on the server,
    ///   declining dismisses it.
    #[allow(clippy::too_many_lines)]
    pub(crate) fn sentinel_agent_candidates(
        &self,
        now: OffsetDateTime,
    ) -> Result<Vec<crate::agent::Candidate>> {
        use crate::agent::Candidate;
        if self.sentinel_active_membership()?.is_none() {
            return Ok(Vec::new());
        }
        let admin = self.sentinel_admin().is_ok();
        let soon = now + Duration::days(SENTINEL_AGENT_LAPSE_DAYS);
        let findings = self.sentinel_findings()?;
        let finding = |id: &str| findings.iter().find(|f| f.id == id);
        let day = |t: OffsetDateTime| rfc3339(t).get(..10).unwrap_or_default().to_owned();
        let mut out = Vec::new();

        if admin {
            for r in self.sentinel_risk_accepts()? {
                let Some(ends) = parse_time(r.expires_at.as_deref()) else {
                    continue;
                };
                let Some(f) = finding(&r.finding_id) else {
                    continue;
                };
                if r.revoked_at.is_some() || f.status == "resolved" || ends > soon || ends <= now {
                    continue;
                }
                out.push(Candidate {
                    kind: "verdict",
                    action: SENTINEL_RENEW_RISK,
                    dedupe: format!("sentinel.risk:{}", r.id),
                    subject: vec![f.id.clone()],
                    args: vec![f.title_en.clone(), f.title_fr.clone(), day(ends)],
                    payload: json!({ "finding": f.id, "reason": r.reason, "accept": r.id }),
                    sources: vec![r.id.clone(), f.id.clone()],
                });
            }
        }

        let attestations = self.sentinel_attestations()?;
        let until = |a: &SentinelAttestation| parse_time(a.attested_until.as_deref());
        for a in &attestations {
            let Some(ends) = until(a) else { continue };
            if ends > soon || ends <= now {
                continue;
            }
            let newer = attestations.iter().any(|b| {
                b.id != a.id
                    && b.claim == a.claim
                    && b.asset_id == a.asset_id
                    && b.subject == a.subject
                    && until(b).is_some_and(|t| t > ends)
            });
            if newer {
                continue;
            }
            let what = match a.asset_id.as_deref() {
                Some(id) => self
                    .sentinel_asset(id)
                    .map_or_else(|_| String::new(), |x| x.identifier),
                None => a.subject.clone(),
            };
            out.push(Candidate {
                kind: "record",
                action: SENTINEL_RENEW_ATTESTATION,
                dedupe: format!("sentinel.attest:{}", a.id),
                subject: vec![a.id.clone()],
                args: vec![a.claim.clone(), what, day(ends)],
                payload: json!({
                    "asset": a.asset_id, "subject": a.subject,
                    "claim": a.claim, "note": a.note,
                }),
                sources: vec![a.id.clone()],
            });
        }

        let waited = now - Duration::days(SENTINEL_AGENT_UNTRIAGED_DAYS);
        for f in &findings {
            let first = parse_time(f.first_seen_at.as_deref());
            if !matches!(f.status.as_str(), "new" | "reopened")
                || f.triaged_at.is_some()
                || first.is_none_or(|t| t > waited)
            {
                continue;
            }
            let days = first.map_or(0, |t| (now - t).whole_days());
            out.push(Candidate {
                kind: "verdict",
                action: SENTINEL_ACKNOWLEDGE,
                dedupe: format!("sentinel.ack:{}:{}", f.id, f.status),
                subject: vec![f.id.clone()],
                args: vec![
                    f.title_en.clone(),
                    f.title_fr.clone(),
                    f.severity.clone(),
                    days.to_string(),
                ],
                payload: json!({ "finding": f.id }),
                sources: vec![f.id.clone()],
            });
        }

        for s in self.sentinel_suggestions()? {
            out.push(Candidate {
                kind: suggestion_kind(&s.kind),
                action: SENTINEL_SERVER_SUGGESTION,
                dedupe: format!("sentinel.suggestion:{}", s.id),
                subject: vec![s.id.clone()],
                args: vec![s.title_en.clone(), s.title_fr.clone(), s.kind.clone()],
                payload: json!({ "suggestion": s.id }),
                sources: vec![s.id.clone()],
            });
        }
        Ok(out)
    }

    pub(crate) fn sentinel_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            SENTINEL_RENEW_RISK => {
                let until = OffsetDateTime::now_utc() + Duration::days(SENTINEL_AGENT_RENEW_DAYS);
                let id = self.sentinel_accept_risk(&s("finding"), &s("reason"), &rfc3339(until))?;
                Ok(json!({ "accept": id }))
            }
            SENTINEL_RENEW_ATTESTATION => {
                let id = self.sentinel_save_attestation(&SentinelAttestation {
                    asset_id: payload["asset"].as_str().map(str::to_owned),
                    subject: s("subject"),
                    claim: s("claim"),
                    note: s("note"),
                    ..SentinelAttestation::default()
                })?;
                Ok(json!({ "attestation": id }))
            }
            SENTINEL_ACKNOWLEDGE => {
                self.sentinel_triage(&s("finding"), "acknowledged", "")?;
                Ok(Value::Null)
            }
            SENTINEL_SERVER_SUGGESTION => {
                let id = s("suggestion");
                if !self.sentinel_suggestions()?.iter().any(|x| x.id == id) {
                    return Err(invalid("not_found"));
                }
                let made = self.sentinel_accept_suggestion(&id)?;
                Ok(json!({ "made": made }))
            }
            _ => Err(crate::error::CoreError::Rejected("unknown_action".into())),
        }
    }

    pub(crate) fn sentinel_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        Ok(match action {
            // A renewed accept can be revoked (online, an admin's).
            SENTINEL_RENEW_RISK => {
                self.sentinel_admin().is_ok()
                    && self
                        .sentinel_risk_accepts()?
                        .iter()
                        .any(|r| r.id == s("accept") && r.revoked_at.is_none())
            }
            SENTINEL_RENEW_ATTESTATION => self
                .sentinel_attestations()?
                .iter()
                .any(|a| a.id == s("attestation")),
            // A triage can't go back to `new`; the server's writes are its.
            _ => false,
        })
    }

    pub(crate) fn sentinel_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        match action {
            SENTINEL_RENEW_RISK => self.sentinel_revoke_risk_accept(&s("accept")),
            SENTINEL_RENEW_ATTESTATION => self.sentinel_delete_attestation(&s("attestation")),
            _ => Err(crate::error::CoreError::Rejected("cannot_undo".into())),
        }
    }

    pub(crate) fn sentinel_agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        if action == SENTINEL_SERVER_SUGGESTION {
            let id = payload["suggestion"].as_str().unwrap_or_default();
            if self.sentinel_suggestions()?.iter().any(|x| x.id == id) {
                self.sentinel_dismiss_suggestion(id)?;
            }
        }
        Ok(())
    }
}
