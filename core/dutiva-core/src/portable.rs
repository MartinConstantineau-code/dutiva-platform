//! Portable Library endpoint transport (`DLS1` over the member-controlled
//! PostgreSQL endpoint). The portable server intentionally exposes the same
//! action-shaped sync/storage contract as the reference edge functions, while
//! authentication is a device-bound `DLP1` bearer credential rather than a
//! Supabase session. This module owns no sync rule; it only speaks HTTP and
//! validates the transported shapes.
//!
//! Credential-bearing requests use the core's redirect-refusing member-endpoint
//! transport. Portable endpoint addresses are `https` anywhere, or `http` only
//! at loopback test/local locations; bearer credentials must never cross a
//! plaintext network link.

use std::sync::{Arc, Mutex, MutexGuard};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
use crate::remote::{Remote, Session};

fn bad() -> CoreError {
    CoreError::Server("bad_response".into())
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

fn valid_port(port: &str) -> bool {
    !port.is_empty()
        && port.bytes().all(|byte| byte.is_ascii_digit())
        && port
            .parse::<u32>()
            .is_ok_and(|port| (1..=65_535).contains(&port))
}

fn valid_authority(authority: &str) -> bool {
    if authority.is_empty()
        || authority.contains('@')
        || authority.contains(char::is_whitespace)
        || authority.contains('\\')
    {
        return false;
    }
    if let Some(v6) = authority.strip_prefix('[') {
        let Some((host, rest)) = v6.split_once(']') else {
            return false;
        };
        return !host.is_empty()
            && (rest.is_empty() || rest.strip_prefix(':').is_some_and(valid_port));
    }
    match authority.rsplit_once(':') {
        None => !authority.is_empty(),
        Some((host, port)) => !host.is_empty() && !host.contains(':') && valid_port(port),
    }
}

fn authority_host(authority: &str) -> &str {
    if let Some(v6) = authority.strip_prefix('[') {
        return v6.split(']').next().unwrap_or("");
    }
    authority
        .rsplit_once(':')
        .map_or(authority, |(host, _)| host)
}

fn loopback_host(host: &str) -> bool {
    if host == "localhost" || host.ends_with(".localhost") {
        return true;
    }
    if let Ok(ip) = host.parse::<std::net::Ipv4Addr>() {
        return ip.is_loopback();
    }
    if let Ok(ip) = host.parse::<std::net::Ipv6Addr>() {
        return ip.is_loopback() || ip.to_ipv4_mapped().is_some_and(|ip| ip.is_loopback());
    }
    false
}

fn endpoint_base_with(url: &str, allow_legacy_private_http: bool) -> Result<String> {
    let url = url.trim();
    let (scheme, rest) = url
        .split_once("://")
        .ok_or_else(|| CoreError::Rejected("bad_endpoint".into()))?;
    let scheme = scheme.to_ascii_lowercase();
    if !matches!(scheme.as_str(), "http" | "https") {
        return Err(CoreError::Rejected("bad_endpoint".into()));
    }
    if rest.contains(['?', '#']) {
        return Err(CoreError::Rejected("bad_endpoint".into()));
    }
    let authority = rest.split('/').next().unwrap_or_default();
    if !valid_authority(authority) {
        return Err(CoreError::Rejected("bad_endpoint".into()));
    }
    if scheme == "http" {
        let host = authority_host(authority).to_ascii_lowercase();
        let allowed =
            loopback_host(&host) || (allow_legacy_private_http && crate::host::private_host(&host));
        if !allowed {
            return Err(CoreError::Rejected("bad_endpoint".into()));
        }
    }
    let mut base = format!(
        "{scheme}://{}{}",
        authority.to_ascii_lowercase(),
        &rest[authority.len()..]
    );
    while base.ends_with('/') {
        base.pop();
    }
    Ok(base)
}

/// The canonical portable endpoint base: no query/fragment/userinfo, `https`
/// anywhere, or loopback `http` for local/test fixtures. A path prefix is
/// retained so a reverse proxy may mount the endpoint below one application root.
pub(crate) fn endpoint_base(url: &str) -> Result<String> {
    endpoint_base_with(url, false)
}

/// Canonicalizes a previously accepted endpoint well enough to open its local
/// vault for correction/recovery. Plaintext private-network addresses from the
/// pre-TLS-hardening profile may open locally, but every network send still
/// uses the strict transport rule above.
pub(crate) fn endpoint_base_for_open(url: &str) -> Result<String> {
    endpoint_base_with(url, true)
}

const ROTATE_AFTER_SECONDS: i64 = 150 * 24 * 60 * 60;
const GRANT_PREFIX: &str = "DLP1S.";

#[derive(Serialize, Deserialize)]
struct PortableGrant {
    v: u8,
    member_id: String,
    device_id: String,
    email: String,
    current: String,
    next: String,
    operation_id: String,
}

fn unix_now() -> Result<i64> {
    web_time::SystemTime::now()
        .duration_since(web_time::UNIX_EPOCH)
        .map_err(|_| CoreError::Store("clock".into()))
        .and_then(|duration| {
            i64::try_from(duration.as_secs()).map_err(|_| CoreError::Store("clock".into()))
        })
}

pub(crate) fn valid_lower_uuid(value: &str) -> bool {
    uuid::Uuid::parse_str(value).is_ok_and(|id| id.hyphenated().to_string() == value)
}

fn sha256_hex(bytes: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    crate::shelf::hex(&Sha256::digest(bytes))
}

fn base32_encode(bytes: &[u8]) -> String {
    const ALPHABET: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let mut out = String::with_capacity(bytes.len().div_ceil(5) * 8);
    let mut bits = 0_u32;
    let mut bit_count = 0_u32;
    for byte in bytes {
        bits = (bits << 8) | u32::from(*byte);
        bit_count += 8;
        while bit_count >= 5 {
            bit_count -= 5;
            out.push(ALPHABET[(bits >> bit_count) as usize & 31] as char);
        }
    }
    if bit_count > 0 {
        out.push(ALPHABET[(bits << (5 - bit_count)) as usize & 31] as char);
    }
    out
}

fn credential_encode(bytes: &[u8; 32]) -> String {
    crate::shelf::base64(bytes)
        .replace('+', "-")
        .replace('/', "_")
        .trim_end_matches('=')
        .to_owned()
}

fn credential_bytes(secret: &str) -> Option<Vec<u8>> {
    if secret.len() != 43
        || !secret
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_'))
    {
        return None;
    }
    let mut padded = secret.replace('-', "+").replace('_', "/");
    padded.push('=');
    let bytes = crate::shelf::unbase64(&padded)?;
    (bytes.len() == 32).then_some(bytes)
}

pub(crate) fn credential_hash(secret: &str) -> Result<String> {
    credential_bytes(secret)
        .map(|bytes| sha256_hex(&bytes))
        .ok_or_else(|| CoreError::Rejected("bad_device_credential".into()))
}

/// Generates one `DLP1` device credential and the endpoint hash to send for
/// it. The plaintext secret is a 43-character unpadded base64url encoding of
/// 256 random bits; only its SHA-256 hash is sent during pairing or rotation.
///
/// # Errors
/// `Store` when the operating system cannot provide randomness.
pub fn generate_device_credential() -> Result<(String, String)> {
    let mut bytes = [0_u8; 32];
    getrandom::fill(&mut bytes).map_err(|_| CoreError::Store("random".into()))?;
    let secret = credential_encode(&bytes);
    let hash = sha256_hex(&bytes);
    Ok((secret, hash))
}

/// Whether text is the canonical `DLP1` pairing-secret wire form.
pub(crate) fn valid_pairing_secret(secret: &str) -> bool {
    let Some(encoded) = secret.strip_prefix("DLP1-") else {
        return false;
    };
    let groups: Vec<&str> = encoded.split('-').collect();
    groups.len() == 8
        && groups.iter().all(|group| {
            group.len() == 4
                && group
                    .bytes()
                    .all(|byte| byte.is_ascii_uppercase() || matches!(byte, b'2'..=b'7'))
        })
}

/// Generates one canonical bootstrap/additional-device pairing secret and its
/// endpoint hash. The returned text is the only form a person should copy:
/// `DLP1-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`.
///
/// # Errors
/// `Store` when the operating system cannot provide randomness.
pub fn generate_pairing_secret() -> Result<(String, String)> {
    let mut bytes = [0_u8; 20];
    getrandom::fill(&mut bytes).map_err(|_| CoreError::Store("random".into()))?;
    let encoded = base32_encode(&bytes);
    let text = format!(
        "DLP1-{}",
        encoded
            .as_bytes()
            .chunks(4)
            .map(|chunk| std::str::from_utf8(chunk).unwrap_or_default())
            .collect::<Vec<_>>()
            .join("-")
    );
    Ok((text, sha256_hex(&bytes)))
}

fn encode_grant(grant: &PortableGrant) -> Result<String> {
    let json = serde_json::to_vec(grant)?;
    Ok(format!("{}{}", GRANT_PREFIX, crate::shelf::base64(&json)))
}

fn decode_grant(refresh_token: &str) -> Result<PortableGrant> {
    let encoded = refresh_token
        .strip_prefix(GRANT_PREFIX)
        .ok_or_else(|| CoreError::Rejected("bad_portable_grant".into()))?;
    let bytes = crate::shelf::unbase64(encoded)
        .ok_or_else(|| CoreError::Rejected("bad_portable_grant".into()))?;
    let grant: PortableGrant = serde_json::from_slice(&bytes)
        .map_err(|_| CoreError::Rejected("bad_portable_grant".into()))?;
    if grant.v != 1
        || !valid_lower_uuid(&grant.member_id)
        || !valid_lower_uuid(&grant.device_id)
        || !valid_lower_uuid(&grant.operation_id)
        || credential_bytes(&grant.current).is_none()
        || credential_bytes(&grant.next).is_none()
    {
        return Err(CoreError::Rejected("bad_portable_grant".into()));
    }
    Ok(grant)
}

/// Builds the initial opaque session state for one successfully claimed
/// portable credential. `email` is only the local account label carried by the
/// existing core session shape; portable pairing itself has no email identity.
///
/// The refresh token is deliberately opaque to callers. It carries the active
/// credential, its pre-generated successor and the rotation operation id in
/// the encrypted vault so an interrupted rotation can be proven exactly after
/// the old credential stops authenticating.
///
/// # Errors
/// `Rejected` for malformed identifiers or credential text, `Store` when
/// randomness or the system clock is unavailable.
pub fn initial_session(
    member_id: &str,
    device_id: &str,
    email: &str,
    credential: &str,
) -> Result<Session> {
    if !valid_lower_uuid(member_id) || !valid_lower_uuid(device_id) {
        return Err(CoreError::Rejected("bad_portable_identity".into()));
    }
    credential_hash(credential)?;
    let (next, _) = generate_device_credential()?;
    let grant = PortableGrant {
        v: 1,
        member_id: member_id.to_owned(),
        device_id: device_id.to_owned(),
        email: email.to_owned(),
        current: credential.to_owned(),
        next,
        operation_id: uuid::Uuid::new_v4().hyphenated().to_string(),
    };
    Ok(Session {
        access_token: credential.to_owned(),
        refresh_token: encode_grant(&grant)?,
        expires_at: unix_now()? + ROTATE_AFTER_SECONDS,
        user_id: member_id.to_owned(),
        email: email.to_owned(),
    })
}

/// A portable Library endpoint. Construction is fallible because the endpoint
/// is member-controlled text, unlike the fixed hosted project URL.
pub struct Portable {
    base: Arc<Mutex<String>>,
    agent: Client,
}

/// The pre-registration endpoint correction handle retained by
/// `LibraryCore`. It changes no pairing or sign-in state by itself.
#[derive(Clone)]
pub(crate) struct PortableEndpointControl {
    base: Arc<Mutex<String>>,
}

impl PortableEndpointControl {
    pub(crate) fn get(&self) -> String {
        lock(&self.base).clone()
    }

    pub(crate) fn set(&self, endpoint: String) {
        *lock(&self.base) = endpoint;
    }
}

impl Portable {
    /// Library's portable endpoint profile.
    ///
    /// # Errors
    /// `Rejected("bad_endpoint")` when the address is malformed or plaintext
    /// outside the legacy private-network recovery set. Network use remains
    /// stricter than construction.
    pub fn library(endpoint_url: &str) -> Result<Self> {
        Ok(Self {
            base: Arc::new(Mutex::new(endpoint_base_for_open(endpoint_url)?)),
            agent: Client::new_own(Duration::from_secs(20)),
        })
    }

    pub(crate) fn endpoint_control(&self) -> PortableEndpointControl {
        PortableEndpointControl {
            base: self.base.clone(),
        }
    }

    fn post(&self, path: &str, token: Option<&str>, body: &Value) -> Result<(u16, Value)> {
        // Opening may preserve a pre-hardening private plaintext endpoint so the
        // member can reach correction/recovery. Transport itself still enforces
        // the reviewed rule immediately before credentials or ciphertext leave.
        let base = endpoint_base(&lock(&self.base).clone())?;
        let mut request = Request::new(Method::Post, format!("{base}{path}")).json(body);
        if let Some(token) = token {
            request = request.header("Authorization", format!("Bearer {token}"));
        }
        let response = self.agent.send(request).map_err(|()| CoreError::Offline)?;
        let status = response.status;
        Ok((status, response.json_value()))
    }

    /// Claims one bootstrap/additional-device pairing. The plaintext device
    /// credential is never sent; only its hash leaves the device in this call.
    ///
    /// # Errors
    /// `Offline` for transport failure, `Rejected` for the endpoint's stable
    /// pairing refusal, or `Server` for malformed transport.
    #[cfg(feature = "shelf")]
    pub fn claim_pairing(
        &self,
        pairing_secret: &str,
        device_id: &str,
        credential_hash: &str,
        claim_id: &str,
    ) -> Result<String> {
        let (status, answer) = self.post(
            "/pairing",
            None,
            &json!({
                "action": "claim_pairing",
                "pairingSecret": pairing_secret,
                "deviceId": device_id,
                "credentialHash": credential_hash,
                "claimId": claim_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["claimed"] == true {
            let member_id = answer["memberId"].as_str().ok_or_else(bad)?;
            if valid_lower_uuid(member_id) {
                Ok(member_id.to_owned())
            } else {
                Err(bad())
            }
        } else {
            Err(bad())
        }
    }

    /// Creates one additional-device pairing behind the caller's active
    /// device credential. The plaintext pairing secret is generated and held
    /// client-side; this call sends only its hash.
    ///
    /// # Errors
    /// `Offline` for transport failure, `Rejected` for the endpoint's stable
    /// refusal, or `Server` for malformed transport.
    #[cfg(feature = "shelf")]
    pub fn create_pairing(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        pairing_hash: &str,
    ) -> Result<String> {
        let (status, answer) = self.post(
            "/pairing",
            Some(access_token),
            &json!({
                "action": "create_pairing",
                "deviceId": device_id,
                "opId": operation_id,
                "pairingHash": pairing_hash,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true {
            answer["expiresAt"]
                .as_str()
                .map(str::to_owned)
                .ok_or_else(bad)
        } else {
            Err(bad())
        }
    }

    /// Rotates the caller's device credential to its pre-generated successor.
    ///
    /// # Errors
    /// `Offline` for transport failure, `SignedOut` when the current
    /// credential no longer authenticates, `Rejected` for the endpoint's
    /// stable refusal, or `Server` for malformed transport.
    #[cfg(feature = "shelf")]
    pub fn rotate_credential(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        next_credential_hash: &str,
    ) -> Result<()> {
        let (status, answer) = self.post(
            "/pairing",
            Some(access_token),
            &json!({
                "action": "rotate_credential",
                "deviceId": device_id,
                "opId": operation_id,
                "nextCredentialHash": next_credential_hash,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["rotated"] == true {
            Ok(())
        } else {
            Err(bad())
        }
    }

    /// Reads usage metadata with the smallest valid ciphertext page. Export
    /// is the protocol-shaped usage surface; unlike the legacy reference
    /// client, portable members have no direct table reads.
    #[cfg(feature = "shelf")]
    fn export_metadata(&self, access_token: &str, device_id: &str) -> Result<Value> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "export",
                "deviceId": device_id,
                "cursor": 0,
                "limit": 1,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true {
            Ok(answer)
        } else {
            Err(bad())
        }
    }

    #[cfg(feature = "shelf")]
    fn inspect_devices(&self, access_token: &str, device_id: &str) -> Result<Vec<Value>> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "inspect_devices",
                "deviceId": device_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] != true {
            return Err(bad());
        }
        // Preflight must stay narrow. Do not tolerate a server that silently
        // upgrades it into a metadata/content export.
        let object = answer.as_object().ok_or_else(bad)?;
        if object.keys().any(|key| key != "ok" && key != "devices") {
            return Err(bad());
        }
        Ok(answer["devices"].as_array().ok_or_else(bad)?.clone())
    }

    fn renewed_session(grant: &PortableGrant) -> Result<Session> {
        let (next, _) = generate_device_credential()?;
        let renewed = PortableGrant {
            v: 1,
            member_id: grant.member_id.clone(),
            device_id: grant.device_id.clone(),
            email: grant.email.clone(),
            current: grant.next.clone(),
            next,
            operation_id: uuid::Uuid::new_v4().hyphenated().to_string(),
        };
        Ok(Session {
            access_token: renewed.current.clone(),
            refresh_token: encode_grant(&renewed)?,
            expires_at: unix_now()? + ROTATE_AFTER_SECONDS,
            user_id: renewed.member_id.clone(),
            email: renewed.email.clone(),
        })
    }
}

impl Remote for Portable {
    fn domain(&self) -> &'static str {
        "library"
    }

    fn request_code(&self, _: &str) -> Result<()> {
        Err(CoreError::Rejected("unsupported_auth".into()))
    }

    fn verify_code(&self, _: &str, _: &str) -> Result<Session> {
        Err(CoreError::Rejected("unsupported_auth".into()))
    }

    fn get_user(&self, _: &str) -> Result<crate::remote::AuthUser> {
        Err(CoreError::Rejected("unsupported_auth".into()))
    }

    fn refresh(&self, refresh_token: &str) -> Result<Session> {
        let grant = decode_grant(refresh_token)?;
        let next_hash = credential_hash(&grant.next)?;
        // `DLP1` exact recovery probes the successor first. If a prior
        // rotation committed but its response was lost, the endpoint's receipt
        // replays success; if the operation never arrived, the successor is not
        // yet a credential and the same operation falls back to the previous
        // one. Either way the semantic operation id and payload are unchanged.
        match self.rotate_credential(
            &grant.next,
            &grant.device_id,
            &grant.operation_id,
            &next_hash,
        ) {
            Ok(()) => return Self::renewed_session(&grant),
            Err(CoreError::SignedOut) => {}
            Err(error) => return Err(error),
        }
        match self.rotate_credential(
            &grant.current,
            &grant.device_id,
            &grant.operation_id,
            &next_hash,
        ) {
            Ok(()) => Self::renewed_session(&grant),
            Err(error) => Err(error),
        }
    }

    fn record_cash(&self, _: &str, _: &PendingCash) -> Result<()> {
        Err(CoreError::Offline)
    }

    fn fetch_accounts(&self, _: &str) -> Result<Vec<ServerAccount>> {
        Err(CoreError::Offline)
    }

    fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<ServerCashEvent>> {
        Err(CoreError::Offline)
    }

    #[cfg(feature = "portfolio")]
    fn fetch_portfolio(&self, _: &str, _: u32) -> Result<crate::portfolio::ServerPortfolio> {
        Err(CoreError::Offline)
    }

    #[cfg(feature = "memory")]
    fn push_memory(
        &self,
        _: &str,
        _: &crate::memory::MemoryOp,
    ) -> Result<Option<crate::memory::MemoryReceipt>> {
        Err(CoreError::Offline)
    }

    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        _: &str,
        _since_seq: i64,
        _: u32,
    ) -> Result<crate::memory::MemoryPull> {
        Err(CoreError::Offline)
    }

    #[cfg(feature = "checkin")]
    fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
        Err(CoreError::Offline)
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
        Err(CoreError::Offline)
    }

    #[cfg(feature = "shelf")]
    fn library_register_device(
        &self,
        access_token: &str,
        user_id: &str,
        device_id: &str,
        label_ciphertext_base64: &str,
    ) -> Result<()> {
        let _ = user_id;
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "register_device",
                "deviceId": device_id,
                "labelCiphertext": label_ciphertext_base64,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["registered"] == true {
            Ok(())
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_rename_device(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        target_device_id: &str,
        label_ciphertext_base64: &str,
    ) -> Result<()> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "rename_device",
                "deviceId": device_id,
                "opId": operation_id,
                "targetDeviceId": target_device_id,
                "labelCiphertext": label_ciphertext_base64,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let outcome = answer["outcome"].as_str();
        if answer["ok"] == true
            && answer["renamed"] == true
            && matches!(outcome, Some("renamed" | "replayed"))
        {
            Ok(())
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_revoke_device(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        target_device_id: &str,
    ) -> Result<()> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "revoke_device",
                "deviceId": device_id,
                "opId": operation_id,
                "targetDeviceId": target_device_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let outcome = answer["outcome"].as_str();
        if answer["ok"] == true
            && answer["revoked"] == true
            && matches!(outcome, Some("revoked" | "replayed"))
        {
            Ok(())
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_devices(
        &self,
        access_token: &str,
        device_id: Option<&str>,
        after_device_id: Option<&str>,
    ) -> Result<Vec<crate::remote::LibraryDeviceRow>> {
        let device_id = device_id.ok_or_else(|| CoreError::Rejected("device_required".into()))?;
        let devices = self.inspect_devices(access_token, device_id)?;
        let mut rows = Vec::with_capacity(devices.len());
        for device in &devices {
            let ciphertext = device["labelCiphertext"].as_str().ok_or_else(bad)?;
            let bytes = crate::shelf::unbase64(ciphertext).ok_or_else(bad)?;
            rows.push(crate::remote::LibraryDeviceRow {
                device_id: device["deviceId"].as_str().ok_or_else(bad)?.to_owned(),
                label_ciphertext: format!("\\x{}", crate::shelf::hex(&bytes)),
                registered_at: device["registeredAt"].as_str().ok_or_else(bad)?.to_owned(),
                revoked_at: match device.get("revokedAt") {
                    Some(serde_json::Value::Null) | None => None,
                    Some(value) => Some(value.as_str().ok_or_else(bad)?.to_owned()),
                },
            });
        }
        rows.sort_by(|a, b| a.device_id.cmp(&b.device_id));
        rows.retain(|row| after_device_id.is_none_or(|after| row.device_id.as_str() > after));
        Ok(rows)
    }

    #[cfg(feature = "shelf")]
    fn library_hosted_usage(
        &self,
        access_token: &str,
        device_id: Option<&str>,
    ) -> Result<dutiva_types::shelf::LibraryHostedUsage> {
        let device_id = device_id.ok_or_else(|| CoreError::Rejected("device_required".into()))?;
        let metadata = self.export_metadata(access_token, device_id)?;
        Ok(dutiva_types::shelf::LibraryHostedUsage {
            allowance_bytes: metadata["allowanceBytes"].as_u64().ok_or_else(bad)?,
            stored_bytes: metadata["storedBytes"].as_u64().ok_or_else(bad)?,
            metadata_bytes: metadata["metadataBytes"].as_u64().ok_or_else(bad)?,
            updated_at: metadata["usageUpdatedAt"]
                .as_str()
                .ok_or_else(bad)?
                .to_owned(),
        })
    }

    #[cfg(feature = "shelf")]
    fn library_open_upload(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        item_id: &str,
        expected_chunks: u32,
        total_sealed_bytes: u64,
    ) -> Result<crate::remote::LibraryHostedManifest> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "open_upload",
                "deviceId": device_id,
                "opId": operation_id,
                "itemId": item_id,
                "expectedChunks": expected_chunks,
                "totalSealedBytes": total_sealed_bytes,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let manifest_id = answer["manifestId"].as_str().ok_or_else(bad)?.to_owned();
        let state = answer["state"].as_str().ok_or_else(bad)?.to_owned();
        if uuid::Uuid::parse_str(&manifest_id).is_err()
            || !matches!(state.as_str(), "open" | "committed" | "aborted")
        {
            return Err(bad());
        }
        Ok(crate::remote::LibraryHostedManifest { manifest_id, state })
    }

    #[cfg(feature = "shelf")]
    fn library_add_manifest_chunks(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunks: &[crate::remote::LibraryHostedChunkDecl],
    ) -> Result<u32> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "add_chunks",
                "deviceId": device_id,
                "manifestId": manifest_id,
                "chunks": chunks.iter().map(|chunk| json!({
                    "chunkId": chunk.chunk_id,
                    "sealedBytes": chunk.sealed_bytes,
                })).collect::<Vec<_>>(),
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true {
            answer["inserted"]
                .as_u64()
                .and_then(|n| u32::try_from(n).ok())
                .ok_or_else(|| CoreError::Server("bad_response".into()))
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_sign_upload(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunk_id: &str,
    ) -> Result<crate::remote::LibraryHostedUploadSign> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "sign_upload",
                "deviceId": device_id,
                "manifestId": manifest_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let already_present = answer["alreadyPresent"].as_bool().ok_or_else(bad)?;
        let url = answer["url"].as_str().map(str::to_owned);
        let sealed_bytes = answer["sealedBytes"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok());
        if already_present {
            let sealed_bytes = sealed_bytes.ok_or_else(bad)?;
            return Ok(crate::remote::LibraryHostedUploadSign {
                already_present,
                url: None,
                sealed_bytes,
            });
        }
        Ok(crate::remote::LibraryHostedUploadSign {
            already_present,
            url: Some(url.ok_or_else(bad)?),
            sealed_bytes: 0,
        })
    }

    #[cfg(feature = "shelf")]
    fn library_complete_chunk(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
        chunk_id: &str,
    ) -> Result<u32> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "complete_chunk",
                "deviceId": device_id,
                "manifestId": manifest_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["completed"] == true {
            answer["sealedBytes"]
                .as_u64()
                .and_then(|n| u32::try_from(n).ok())
                .ok_or_else(|| CoreError::Server("bad_response".into()))
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_sign_rewrite(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        chunk_id: &str,
        sealed_bytes: u32,
    ) -> Result<crate::remote::LibraryHostedRewriteSign> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "sign_rewrite",
                "deviceId": device_id,
                "opId": operation_id,
                "chunkId": chunk_id,
                "sealedBytes": sealed_bytes,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let url = answer["url"].as_str().ok_or_else(bad)?.to_owned();
        let object_key = answer["objectKey"].as_str().ok_or_else(bad)?.to_owned();
        let declared = answer["declaredSealedBytes"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .ok_or_else(bad)?;
        let suffix = format!("/chunks/{chunk_id}/rewrite/{operation_id}");
        if url.is_empty()
            || !object_key.starts_with("owner/")
            || !object_key.ends_with(&suffix)
            || declared != sealed_bytes
        {
            return Err(bad());
        }
        Ok(crate::remote::LibraryHostedRewriteSign {
            url,
            object_key,
            declared_sealed_bytes: declared,
        })
    }

    #[cfg(feature = "shelf")]
    fn library_complete_rewrite(
        &self,
        access_token: &str,
        device_id: &str,
        operation_id: &str,
        chunk_id: &str,
    ) -> Result<u32> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "complete_rewrite",
                "deviceId": device_id,
                "opId": operation_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["completed"] == true {
            answer["sealedBytes"]
                .as_u64()
                .and_then(|n| u32::try_from(n).ok())
                .ok_or_else(|| CoreError::Server("bad_response".into()))
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_commit_upload(
        &self,
        access_token: &str,
        device_id: &str,
        manifest_id: &str,
    ) -> Result<()> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "commit_upload",
                "deviceId": device_id,
                "manifestId": manifest_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        if answer["ok"] == true && answer["committed"] == true {
            Ok(())
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_put_object(&self, url: &str, bytes: &[u8]) -> Result<()> {
        let response = self
            .agent
            .send(
                Request::new(Method::Put, url)
                    .header("Content-Type", "application/octet-stream")
                    .bytes(bytes),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = response.status;
        response.discard();
        if (200..300).contains(&status) {
            Ok(())
        } else {
            Err(CoreError::Server(format!("object_http_{status}")))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_item_cleanup_status(
        &self,
        access_token: &str,
        device_id: &str,
        item_ids: &[String],
    ) -> Result<Vec<crate::remote::LibraryHostedItemCleanupStatus>> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "cleanup_status",
                "deviceId": device_id,
                "itemIds": item_ids,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let rows = answer["items"].as_array().ok_or_else(bad)?;
        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            out.push(crate::remote::LibraryHostedItemCleanupStatus {
                item_id: row["itemId"].as_str().ok_or_else(bad)?.to_owned(),
                item_remaining: row["itemRemaining"].as_u64().ok_or_else(bad)?,
            });
        }
        Ok(out)
    }

    #[cfg(feature = "shelf")]
    fn library_delete_item_chunks(
        &self,
        access_token: &str,
        device_id: &str,
        item_id: &str,
    ) -> Result<crate::remote::LibraryHostedObjectCleanup> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "delete_item_chunks",
                "deviceId": device_id,
                "itemId": item_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let number = |name: &str| -> Result<u64> { answer[name].as_u64().ok_or_else(bad) };
        // Validate the whole transport envelope even though orchestration only
        // needs the exact per-item answer; the other counts are operational
        // evidence for edge callers and their absence is malformed transport.
        number("prepared")?;
        number("deleted")?;
        number("remaining")?;
        Ok(crate::remote::LibraryHostedObjectCleanup {
            item_remaining: number("itemRemaining")?,
        })
    }

    #[cfg(feature = "shelf")]
    fn library_sign_download(
        &self,
        access_token: &str,
        device_id: &str,
        chunk_id: &str,
    ) -> Result<crate::remote::LibraryHostedDownloadSign> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "sign_download",
                "deviceId": device_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let url = answer["url"].as_str().ok_or_else(bad)?.to_owned();
        let sealed_bytes = answer["sealedBytes"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .ok_or_else(bad)?;
        if !(43..=262_186).contains(&sealed_bytes) {
            return Err(bad());
        }
        Ok(crate::remote::LibraryHostedDownloadSign { url, sealed_bytes })
    }

    #[cfg(feature = "shelf")]
    fn library_get_object(&self, url: &str) -> Result<Vec<u8>> {
        let response = self
            .agent
            .send(Request::new(Method::Get, url))
            .map_err(|()| CoreError::Offline)?;
        let status = response.status;
        if !(200..300).contains(&status) {
            response.discard();
            return Err(CoreError::Server(format!("object_http_{status}")));
        }
        response
            .bytes(262_186)
            .map_err(|()| CoreError::Server("bad_object_response".into()))
    }

    #[cfg(feature = "shelf")]
    fn library_sync_write(
        &self,
        access_token: &str,
        device_id: &str,
        write: &crate::remote::LibraryHostedWrite,
    ) -> Result<crate::remote::LibraryHostedWriteOutcome> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "write",
                "deviceId": device_id,
                "opId": write.operation_id,
                "targetKind": write.target_kind,
                "targetId": write.target_id,
                "writeKind": write.write_kind,
                "baseRevision": write.base_revision,
                "ciphertext": write.ciphertext_base64,
                "manifestId": write.manifest_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let outcome = answer["outcome"].as_str().unwrap_or_default();
        if answer["ok"] == true && (outcome == "applied" || outcome == "conflict") {
            Ok(crate::remote::LibraryHostedWriteOutcome {
                outcome: outcome.to_owned(),
                server_revision: answer["serverRevision"].as_u64(),
            })
        } else {
            Err(CoreError::Server("bad_response".into()))
        }
    }

    #[cfg(feature = "shelf")]
    fn library_erase_account(&self, access_token: &str, operation_id: &str) -> Result<bool> {
        let (status, answer) = self.post(
            "/storage",
            Some(access_token),
            &json!({
                "action": "erase_account",
                "operationId": operation_id,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true || answer["erased"] != true {
            return Err(bad());
        }
        let stage = answer["stage"].as_str().ok_or_else(bad)?;
        if !matches!(stage, "objects_pending" | "finished") {
            return Err(bad());
        }
        answer["chunkCount"].as_u64().ok_or_else(bad)?;
        answer["sealedBytes"].as_u64().ok_or_else(bad)?;
        answer["deletedObjects"].as_u64().ok_or_else(bad)?;
        Ok(stage == "finished")
    }

    #[cfg(feature = "shelf")]
    fn library_sync_feed(
        &self,
        access_token: &str,
        device_id: &str,
        cursor: u64,
        limit: u32,
    ) -> Result<crate::remote::LibraryHostedFeedPage> {
        let (status, answer) = self.post(
            "/sync",
            Some(access_token),
            &json!({
                "action": "feed",
                "deviceId": device_id,
                "cursor": cursor,
                "limit": limit,
            }),
        )?;
        let answer = crate::supabase::function_status(status, answer)?;
        let bad = || CoreError::Server("bad_response".into());
        if answer["ok"] != true {
            return Err(bad());
        }
        let rows = answer["rows"].as_array().ok_or_else(bad)?;
        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            out.push(crate::remote::LibraryHostedFeedRow {
                target_kind: row["targetKind"].as_str().ok_or_else(bad)?.to_owned(),
                target_id: row["targetId"].as_str().ok_or_else(bad)?.to_owned(),
                record_version: u16::try_from(row["recordVersion"].as_u64().ok_or_else(bad)?)
                    .map_err(|_| bad())?,
                ciphertext_base64: row["ciphertext"].as_str().ok_or_else(bad)?.to_owned(),
                tombstoned: row["tombstoned"].as_bool().ok_or_else(bad)?,
                server_revision: row["serverRevision"].as_u64().ok_or_else(bad)?,
                server_updated_at: row["serverUpdatedAt"].as_str().ok_or_else(bad)?.to_owned(),
            });
        }
        Ok(crate::remote::LibraryHostedFeedPage {
            rows: out,
            cursor: answer["cursor"].as_u64().ok_or_else(bad)?,
            complete: answer["complete"].as_bool().ok_or_else(bad)?,
        })
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub(crate) type Captured = (String, String, String);

    fn read_request(stream: &mut std::net::TcpStream) -> Captured {
        use std::io::Read;
        stream
            .set_read_timeout(Some(std::time::Duration::from_secs(5)))
            .unwrap();
        let mut bytes = Vec::new();
        let mut header_end = None;
        while header_end.is_none() {
            let mut chunk = [0_u8; 4096];
            let count = stream.read(&mut chunk).unwrap();
            assert!(count > 0);
            bytes.extend_from_slice(&chunk[..count]);
            header_end = bytes
                .windows(4)
                .position(|part| part == b"\r\n\r\n")
                .map(|at| at + 4);
        }
        let header_end = header_end.unwrap();
        let headers = String::from_utf8(bytes[..header_end].to_vec()).unwrap();
        let length = headers
            .split("\r\n")
            .find_map(|line| {
                line.strip_prefix("content-length: ")
                    .or_else(|| line.strip_prefix("Content-Length: "))
            })
            .unwrap_or("0")
            .parse::<usize>()
            .unwrap();
        while bytes.len() < header_end + length {
            let mut chunk = [0_u8; 4096];
            let count = stream.read(&mut chunk).unwrap();
            assert!(count > 0);
            bytes.extend_from_slice(&chunk[..count]);
        }
        let first = headers.split("\r\n").next().unwrap().to_owned();
        let auth = headers
            .split("\r\n")
            .find_map(|line| {
                line.strip_prefix("authorization: ")
                    .or_else(|| line.strip_prefix("Authorization: "))
            })
            .unwrap_or_default()
            .to_owned();
        let body = String::from_utf8(bytes[header_end..header_end + length].to_vec()).unwrap();
        (first, auth, body)
    }

    pub(crate) fn serve(
        answers: Vec<(u16, serde_json::Value)>,
    ) -> (String, std::sync::mpsc::Receiver<Captured>) {
        use std::io::Write;
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://{}", listener.local_addr().unwrap());
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            for (status, answer) in answers {
                let (mut stream, _) = listener.accept().unwrap();
                tx.send(read_request(&mut stream)).unwrap();
                if status == 0 {
                    continue;
                }
                let response = serde_json::to_vec(&answer).unwrap();
                let text = match status {
                    200 => "OK",
                    401 => "Unauthorized",
                    _ => "Status",
                };
                write!(
                    stream,
                    "HTTP/1.1 {status} {text}\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n",
                    response.len()
                )
                .unwrap();
                stream.write_all(&response).unwrap();
            }
        });
        (address, rx)
    }

    fn one_answer(answer: serde_json::Value) -> (String, std::sync::mpsc::Receiver<Captured>) {
        serve(vec![(200, answer)])
    }

    fn export_answer() -> serde_json::Value {
        serde_json::json!({
            "ok": true,
            "allowanceBytes": 10,
            "storedBytes": 2,
            "metadataBytes": 3,
            "usageUpdatedAt": "2026-12-28T00:00:00Z",
            "devices": [],
            "rows": [],
            "cursor": 0,
            "complete": true,
        })
    }

    fn ids() -> (&'static str, &'static str) {
        (
            "33333333-3333-4333-8333-333333333333",
            "11111111-1111-4111-8111-111111111111",
        )
    }

    fn grant_session() -> (Session, PortableGrant) {
        let (member, device) = ids();
        let (current, _) = generate_device_credential().unwrap();
        let session = initial_session(member, device, "portable", &current).unwrap();
        let grant = decode_grant(&session.refresh_token).unwrap();
        (session, grant)
    }

    #[test]
    fn endpoint_base_accepts_https_and_loopback_http_only() {
        assert_eq!(
            endpoint_base(" https://sync.example/library/ ").unwrap(),
            "https://sync.example/library"
        );
        for good in [
            "http://localhost:8787",
            "http://fixture.localhost:8787",
            "http://127.0.0.1:8787",
            "http://[::1]:8787",
        ] {
            assert!(endpoint_base(good).is_ok(), "{good}");
        }
        assert_eq!(
            endpoint_base("http://localhost:8787").unwrap(),
            "http://localhost:8787"
        );
        for bad in [
            "https://user@sync.example",
            "https://sync.example/?x=1",
            "http://sync.example",
            "http://192.168.1.20:8787/base",
            "http://10.0.0.8:8787",
            "http://169.254.1.20:8787",
            "http://my-pc.local:8787",
            "http://[fe80::1]:8787",
            "ftp://localhost",
            "https://",
        ] {
            assert!(endpoint_base(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn legacy_private_http_opens_but_refuses_transport() {
        let portable = Portable::library("http://192.168.1.20:8787/base/").unwrap();
        assert!(matches!(
            portable.claim_pairing(
                "DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA",
                "11111111-1111-4111-8111-111111111111",
                &"ab".repeat(32),
                "22222222-2222-4222-8222-222222222222",
            ),
            Err(CoreError::Rejected(reason)) if reason == "bad_endpoint"
        ));
    }

    #[test]
    fn pairing_and_device_encodings_match_their_profile_vectors() {
        let twenty: Vec<u8> = (0..20).collect();
        assert_eq!(base32_encode(&twenty), "AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQT");
        let thirty_two: Vec<u8> = (0..32).collect();
        let mut array = [0_u8; 32];
        array.copy_from_slice(&thirty_two);
        assert_eq!(
            credential_encode(&array),
            "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
        );
        assert_eq!(
            credential_bytes("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"),
            Some(thirty_two)
        );
        assert_eq!(
            credential_bytes("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="),
            None
        );
    }

    #[test]
    fn generated_pairing_and_device_secrets_have_their_profile_shapes() {
        let (pairing, pairing_hash) = generate_pairing_secret().unwrap();
        assert_eq!(pairing.len(), 44);
        assert!(pairing.starts_with("DLP1-"));
        assert!(
            pairing[5..]
                .chars()
                .all(|char| char == '-' || char.is_ascii_uppercase() || matches!(char, '2'..='7'))
        );
        assert_eq!(pairing_hash.len(), 64);
        assert!(pairing_hash.bytes().all(|byte| byte.is_ascii_hexdigit()));

        let (credential, credential_hash) = generate_device_credential().unwrap();
        assert_eq!(credential.len(), 43);
        assert_eq!(credential_bytes(&credential).unwrap().len(), 32);
        assert_eq!(
            credential_hash,
            super::credential_hash(&credential).unwrap()
        );
    }

    #[test]
    fn pairing_claim_uses_exact_profile_request_shape_and_returns_member() {
        let member = "33333333-3333-4333-8333-333333333333";
        let (address, rx) = one_answer(serde_json::json!({
            "ok": true,
            "claimed": true,
            "memberId": member,
        }));
        let portable = Portable::library(&address).unwrap();
        let claimed = portable
            .claim_pairing(
                "DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA",
                "11111111-1111-4111-8111-111111111111",
                &"ab".repeat(32),
                "22222222-2222-4222-8222-222222222222",
            )
            .unwrap();
        assert_eq!(claimed, member);
        let (first, auth, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(first, "POST /pairing HTTP/1.1");
        assert_eq!(auth, "");
        let body: serde_json::Value = serde_json::from_str(&body).unwrap();
        assert_eq!(body["action"], "claim_pairing");
        assert_eq!(
            body["pairingSecret"],
            "DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA"
        );
        assert_eq!(body["deviceId"], "11111111-1111-4111-8111-111111111111");
        assert_eq!(body["credentialHash"], "ab".repeat(32));
        assert_eq!(body["claimId"], "22222222-2222-4222-8222-222222222222");
    }

    #[test]
    fn inventory_uses_narrow_preflight_and_usage_uses_export() {
        let ciphertext = crate::shelf::base64(b"sealed-label");
        let inspection = serde_json::json!({
            "ok": true,
            "devices": [{
                "deviceId": "11111111-1111-4111-8111-111111111111",
                "labelCiphertext": ciphertext,
                "registeredAt": "2026-12-28T00:00:00Z",
                "revokedAt": null,
            }],
        });
        let (address, rx) = serve(vec![(200, inspection), (200, export_answer())]);
        let portable = Portable::library(&address).unwrap();
        let rows = crate::remote::Remote::library_devices(
            &portable,
            "credential",
            Some("11111111-1111-4111-8111-111111111111"),
            None,
        )
        .unwrap();
        assert_eq!(rows.len(), 1);
        assert_eq!(
            rows[0].label_ciphertext,
            format!("\\x{}", crate::shelf::hex(b"sealed-label"))
        );
        let usage = crate::remote::Remote::library_hosted_usage(
            &portable,
            "credential",
            Some("11111111-1111-4111-8111-111111111111"),
        )
        .unwrap();
        assert_eq!(usage.allowance_bytes, 10);
        assert_eq!(usage.stored_bytes, 2);
        assert_eq!(usage.metadata_bytes, 3);

        let (first, first_auth, first_body) =
            rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        let (second, second_auth, second_body) =
            rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(first, "POST /sync HTTP/1.1");
        assert_eq!(first_auth, "Bearer credential");
        assert_eq!(second, "POST /sync HTTP/1.1");
        assert_eq!(second_auth, "Bearer credential");
        let first_body: serde_json::Value = serde_json::from_str(&first_body).unwrap();
        let second_body: serde_json::Value = serde_json::from_str(&second_body).unwrap();
        assert_eq!(first_body["action"], "inspect_devices");
        assert_eq!(
            first_body["deviceId"],
            "11111111-1111-4111-8111-111111111111"
        );
        assert_eq!(second_body["action"], "export");
        assert_eq!(
            second_body["deviceId"],
            "11111111-1111-4111-8111-111111111111"
        );
    }

    #[test]
    fn inventory_refuses_a_widened_preflight_answer() {
        let mut widened = export_answer();
        widened["devices"] = serde_json::json!([]);
        let (address, _rx) = serve(vec![(200, widened)]);
        let portable = Portable::library(&address).unwrap();
        assert!(
            crate::remote::Remote::library_devices(
                &portable,
                "credential",
                Some("11111111-1111-4111-8111-111111111111"),
                None,
            )
            .is_err()
        );
    }

    #[test]
    fn credential_rotation_uses_the_durable_operation_and_mints_a_new_grant() {
        let (session, grant) = grant_session();
        let (address, rx) = serve(vec![
            (
                401,
                serde_json::json!({"ok": false, "error": "not_signed_in"}),
            ),
            (200, serde_json::json!({"ok": true, "rotated": true})),
        ]);
        let portable = Portable::library(&address).unwrap();
        let renewed = crate::remote::Remote::refresh(&portable, &session.refresh_token).unwrap();
        assert_eq!(renewed.access_token, grant.next);
        assert_ne!(renewed.refresh_token, session.refresh_token);
        assert_eq!(renewed.user_id, grant.member_id);
        assert_eq!(renewed.email, grant.email);
        let renewed_grant = decode_grant(&renewed.refresh_token).unwrap();
        assert_eq!(renewed_grant.current, grant.next);
        assert_ne!(renewed_grant.next, grant.next);
        assert_ne!(renewed_grant.operation_id, grant.operation_id);

        let (first, first_auth, first_body) =
            rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        let (second, second_auth, second_body) =
            rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(first, "POST /pairing HTTP/1.1");
        assert_eq!(first_auth, format!("Bearer {}", grant.next));
        assert_eq!(second, "POST /pairing HTTP/1.1");
        assert_eq!(second_auth, format!("Bearer {}", grant.current));
        for body in [first_body, second_body] {
            let body: serde_json::Value = serde_json::from_str(&body).unwrap();
            assert_eq!(body["action"], "rotate_credential");
            assert_eq!(body["deviceId"], grant.device_id);
            assert_eq!(body["opId"], grant.operation_id);
            assert_eq!(
                body["nextCredentialHash"],
                super::credential_hash(&grant.next).unwrap()
            );
        }
    }

    #[test]
    fn a_lost_rotation_response_is_recovered_by_the_successors_exact_receipt() {
        let (session, grant) = grant_session();
        let (address, rx) = one_answer(serde_json::json!({"ok": true, "rotated": true}));
        let portable = Portable::library(&address).unwrap();
        let renewed = crate::remote::Remote::refresh(&portable, &session.refresh_token).unwrap();
        assert_eq!(renewed.access_token, grant.next);

        let (first, auth, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(first, "POST /pairing HTTP/1.1");
        assert_eq!(auth, format!("Bearer {}", grant.next));
        let body: serde_json::Value = serde_json::from_str(&body).unwrap();
        assert_eq!(body["action"], "rotate_credential");
        assert_eq!(body["opId"], grant.operation_id);
    }

    #[test]
    fn an_opaque_rotation_failure_keeps_the_rotation_state_uncertain() {
        let (session, _grant) = grant_session();
        let (address, _rx) = serve(vec![(
            500,
            serde_json::json!({"ok": false, "error": "upstream"}),
        )]);
        let portable = Portable::library(&address).unwrap();
        let error = crate::remote::Remote::refresh(&portable, &session.refresh_token).unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "upstream"));
    }

    #[test]
    fn rotation_stays_signed_out_when_neither_credential_authenticates() {
        let (session, _grant) = grant_session();
        let (address, _rx) = serve(vec![
            (
                401,
                serde_json::json!({"ok": false, "error": "not_signed_in"}),
            ),
            (
                401,
                serde_json::json!({"ok": false, "error": "not_signed_in"}),
            ),
        ]);
        let portable = Portable::library(&address).unwrap();
        let error = crate::remote::Remote::refresh(&portable, &session.refresh_token).unwrap_err();
        assert!(matches!(error, CoreError::SignedOut));
    }
}
