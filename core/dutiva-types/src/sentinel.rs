//! Sentinel facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Sentinel's rules stay in `dutiva-core`; the
//! adapters mirror these records with compile-checked remote-type support.

use serde::{Deserialize, Serialize};

/// An address proof (`sentinel_address_proofs`), read only.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelAddressProof {
    /// Its id.
    pub id: String,
    /// The asset whose challenge answered.
    pub asset_id: String,
    /// The address that answered (`203.0.113.7`).
    pub address: String,
    /// When.
    pub proven_at: Option<String>,
    /// When it lapses (30 days on).
    pub expires_at: Option<String>,
}
/// A file the member attaches to a message for Vigil.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}
/// A challenge to publish, as `sentinel_start_verification` minted it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelChallenge {
    /// The challenge's id.
    pub verification_id: String,
    /// The token.
    pub token: String,
    /// For `dns_txt`: the TXT record's name (`_sentinel-verify.maple.ca`).
    pub record_name: Option<String>,
    /// For `dns_txt`: its value (`sentinel-verification=<token>`).
    pub record_value: Option<String>,
    /// For `file_challenge`: where to serve the token
    /// (`/.well-known/sentinel-verify.txt`).
    pub file_path: Option<String>,
    /// When it lapses (48 hours on).
    pub expires_at: Option<String>,
}
/// One line of a turn for a model on this device or the member's own.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}
/// A check's thresholds; each kind reads its own (`ENGINE.md`, the check
/// model). Stored camelCase.
#[allow(clippy::struct_excessive_bools)] // each kind's own independent switches
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct SentinelCheckParams {
    /// `dns_record`: `spf_present`, `dmarc_present`, `dkim_present`,
    /// `dnssec`, `expected_mx`, `expected_ns`, `no_dangling_cname`.
    /// `hygiene`: `mfa`, `patch_window`, `disk_encrypted`, `screen_lock`,
    /// `firewall`.
    pub assert: String,
    /// `dns_record` with `expected_mx` or `expected_ns`: the expected hosts.
    pub expected: Vec<String>,
    /// `tls_cert`: warn this many days before expiry (default 30).
    pub days_to_expiry: Option<u32>,
    /// `tls_cert`: a change of issuer is a finding.
    pub issuer_changed: bool,
    /// `http_surface`: the headers that must be sent.
    pub require_headers: Vec<String>,
    /// `http_surface`: plain HTTP must redirect to HTTPS.
    pub https_redirect: bool,
    /// `http_surface`: the server must not name its software.
    pub no_server_leak: bool,
    /// `http_surface`: paths that must not answer (`/.env`, `/.git/HEAD`).
    pub forbidden_paths: Vec<String>,
    /// `port_surface`: the ports meant to answer.
    pub allowed_ports: Vec<u32>,
    /// `vuln_match`: the least severity that files (default `medium`).
    pub min_severity: String,
    /// `vuln_match`: only actively exploited vulnerabilities (KEV).
    pub kev_only: bool,
    /// `vuln_match`: these ecosystems only (empty: all).
    pub ecosystems: Vec<String>,
    /// `hygiene` with `patch_window`: the longest a device goes unpatched.
    pub max_patch_age_days: Option<u32>,
    /// `attestation_due`: the claims to keep current.
    pub claims: Vec<String>,
    /// `attestation_due`: warn this many days before a claim lapses.
    pub warn_days: Option<u32>,
}
/// A line of a finding's history (`sentinel_finding_events`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelFindingEvent {
    /// Its id.
    pub id: String,
    /// The finding.
    pub finding_id: String,
    /// When.
    pub at: Option<String>,
    /// From this status (none when it was filed).
    pub from_status: Option<String>,
    /// To this one.
    pub to_status: String,
    /// `sweep` or `user`.
    pub actor: String,
    /// The note, or `risk_accepted`.
    pub note: String,
}
/// The probe gate's answer for one check on one asset.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelGate {
    /// Whether the probe may run.
    pub allowed: bool,
    /// The tier the check needs.
    pub tier: u32,
    /// The tier the asset and the organization allow.
    pub allowed_tier: u32,
    /// Why not: `internal`, `not_verified`, `over_policy`, `no_ports`,
    /// `no_proof`.
    pub reason: Option<String>,
}
/// An imported scan report (`sentinel_imports`), the server's.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelImport {
    /// Its id.
    pub id: String,
    /// `nmap_xml`.
    pub format: String,
    /// The file's name.
    pub file_name: String,
    /// `ok` or `failed`.
    pub status: String,
    /// Hosts it held.
    pub hosts: u32,
    /// Open ports it held.
    pub ports: u32,
    /// Findings it filed or touched.
    pub findings: u32,
    /// Its parse errors, if it failed.
    pub errors: Vec<String>,
    /// When.
    pub created_at: Option<String>,
}
/// An item of the shared intel feed (`sentinel_intel`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelIntelItem {
    /// Its id.
    pub id: String,
    /// `nvd`, `kev`, `ghsa`, `advisory`.
    pub source: String,
    /// Its identifier there (`CVE-2026-0001`).
    pub external_id: String,
    /// `cve`, `kev`, `advisory`.
    pub kind: String,
    /// Its severity.
    pub severity: String,
    /// Its CVSS score as published (`9.8`), if any.
    pub cvss: Option<String>,
    /// Known to be exploited.
    pub exploited: bool,
    /// When it was published.
    pub published_at: Option<String>,
    /// Where it is described.
    pub url: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French (empty when the feed has none).
    pub title_fr: String,
    /// Its summary, as the feed wrote it.
    pub summary: String,
    /// The assets whose open findings cite it: the estate's relevance.
    pub matched_asset_ids: Vec<String>,
}
/// An invitation waiting to be claimed.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelInvite {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// `admin` or `member`.
    pub role: String,
    /// When it lapses.
    pub expires_at: Option<String>,
}
/// The member's own model, as kept (the key never leaves the vault through
/// this view).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}
/// A day's posture mark (`sentinel_posture_marks`), the server's.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelPostureMark {
    /// The day (`YYYY-MM-DD`).
    pub mark_date: String,
    /// The score, 0–100.
    pub score: u32,
    /// `strong`, `guarded`, `exposed`, `critical`.
    pub band: String,
    /// The exposure component, 0–100.
    pub exposure: u32,
    /// The vulnerabilities component.
    pub vulnerabilities: u32,
    /// The hygiene component.
    pub hygiene: u32,
    /// The compliance component.
    pub compliance: u32,
    /// Open critical findings it was computed from.
    pub critical: u32,
    /// Open high ones.
    pub high: u32,
    /// Open medium ones.
    pub medium: u32,
    /// Open low ones.
    pub low: u32,
    /// Open info ones.
    pub info: u32,
}
/// A line of the probe log (`sentinel_probe_runs`), the server's.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelProbeRun {
    /// Its id.
    pub id: String,
    /// The check it served, if any.
    pub check_id: Option<String>,
    /// The asset.
    pub asset_id: String,
    /// Its tier.
    pub tier: u32,
    /// The asset's identifier as stored.
    pub target: String,
    /// What was contacted (none on a refusal).
    pub addresses: Vec<String>,
    /// The ports tried.
    pub ports: Vec<u32>,
    /// `sweep` or `user`.
    pub actor: String,
    /// `ok`, `partial`, `failed`, `refused`.
    pub status: String,
    /// On a refusal, why (`not_verified`, `no_proof`, `private_address`…).
    pub reason: Option<String>,
    /// When.
    pub ran_at: Option<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
}
/// What a check looks at: assets by id, by kind or by tag. Empty: idle.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct SentinelScope {
    /// These assets.
    pub asset_ids: Vec<String>,
    /// Every asset of these kinds.
    pub kinds: Vec<String>,
    /// Every asset with one of these tags.
    pub tags: Vec<String>,
}
/// One item of an asset's declared stack, for vulnerability matching.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelStackItem {
    /// `npm`, `pypi`, `maven`, `nuget`, `go`, `crates`, `rubygems`,
    /// `packagist`, `deb`, `rpm` or `product`.
    pub ecosystem: String,
    /// The package or product name.
    pub name: String,
    /// Its version, if declared.
    pub version: Option<String>,
}
/// A sweep run (`sentinel_sweep_runs`), the server's.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelSweepRun {
    /// Its id.
    pub id: String,
    /// `schedule` or `manual`.
    pub trigger: String,
    /// When it started.
    pub started_at: Option<String>,
    /// How many checks it evaluated.
    pub checks_evaluated: u32,
    /// Findings it filed new.
    pub findings_new: u32,
    /// Findings a passing check resolved.
    pub findings_resolved: u32,
    /// Its warnings' codes (`feed_stalled`, `probe_refused`, `no_targets`…).
    pub warnings: Vec<String>,
    /// How long it took.
    pub duration_ms: Option<u32>,
    /// `ok`, `partial`, `failed`.
    pub status: String,
}
/// A member of the organization's team.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelTeamMember {
    /// Their account.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// `owner`, `admin`, `member`.
    pub role: String,
    /// When they joined.
    pub joined_at: Option<String>,
}
/// A verification challenge (`sentinel_verifications`), read only.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SentinelVerification {
    /// Its id.
    pub id: String,
    /// The asset it proves.
    pub asset_id: String,
    /// `dns_txt` or `file_challenge`.
    pub method: String,
    /// The token to publish.
    pub token: String,
    /// When it was minted.
    pub issued_at: Option<String>,
    /// When it lapses.
    pub expires_at: Option<String>,
    /// When the server found it, if it did.
    pub verified_at: Option<String>,
    /// The last check's outcome: `not_found`, `mismatch`, `unreachable`…
    pub last_result: Option<String>,
}
/// What a verification check found.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelVerifyOutcome {
    /// Whether the asset is now verified.
    pub verified: bool,
    /// Otherwise why: `not_found`, `mismatch`, `unreachable`, `expired`.
    pub result: Option<String>,
    /// The addresses proven by a file challenge.
    pub proven_addresses: Vec<String>,
}
/// One message in a conversation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVigilMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The review-queue item an assistant turn proposed, if any.
    pub suggestion_id: Option<String>,
}
/// What a send gave back.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SentinelVigilReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing
    /// was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Vigil's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// The action Vigil proposed, waiting in the review queue, if any.
    pub suggestion_id: Option<String>,
    /// What its answer stood on, as the server named it.
    pub sources: Vec<String>,
}
/// One conversation with Vigil.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVigilThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}
/// A turn to run on this device's model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SentinelVigilTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<SentinelChatLine>,
}
/// What Watch shows, from the stored rows only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SentinelWatchSummary {
    /// The latest posture mark, if the sweep has written one.
    pub mark: Option<SentinelPostureMark>,
    /// The mark before it, for the change.
    pub previous_score: Option<u32>,
    /// Open findings (new, acknowledged, reopened) by severity, worst first.
    pub open_by_severity: Vec<u32>,
    /// Findings first seen in the last 24 hours.
    pub new_today: u32,
    /// Findings reopened and still open.
    pub reopened: u32,
    /// Findings a passing check resolved in the last 24 hours.
    pub resolved_today: u32,
    /// Attestations within 14 days of their end.
    pub attestations_expiring: u32,
    /// Risk-accepts within 14 days of their end.
    pub risk_accepts_expiring: u32,
    /// Items waiting in the review queue.
    pub pending_suggestions: u32,
    /// Assets registered and not yet verified.
    pub unverified_assets: u32,
    /// When the last sweep ran.
    pub last_run_at: Option<String>,
    /// No sweep in 26 hours (or none yet): the heartbeat is late.
    pub heartbeat_late: bool,
}
