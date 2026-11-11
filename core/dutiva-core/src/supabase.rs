//! [`Remote`] over Supabase: `GoTrue` for auth, `PostgREST` for reads (RLS
//! scopes every row to the caller), and the `invest-bot` edge function for
//! writes, exactly as the web app does. Wellness's check-ins are a
//! `PostgREST` upsert on `portal_checkins`, as the web's Save is.
//!
//! Numerics are read as text (`::text` casts) so no amount ever passes
//! through a floating-point JSON number. No member data goes in a URL.

use std::time::Duration;

use serde::Deserialize;
use serde_json::{Value, json};
use time::OffsetDateTime;

use crate::error::{CoreError, Result};
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
use crate::remote::{Remote, Session};

const ACCOUNTS_SELECT: &str =
    "select=id,name,kind,base_currency,cash_balance::text,status&order=created_at.asc";
const EVENTS_SELECT: &str = "select=id,account_id,kind,amount::text,currency,balance_after::text,note,created_at&order=created_at.desc";

/// Server error codes that mean "try again later", not "this entry is wrong".
const RETRYABLE: &[&str] = &["ledger_write_failed", "rate_limited"];

/// A Supabase project: Invest's, or Wellness's (one account per product,
/// ADR-0002).
pub struct Supabase {
    base: String,
    anon_key: String,
    agent: ureq::Agent,
    domain: &'static str,
}

impl Supabase {
    /// Invest's project. `base_url` is the project URL
    /// (`https://<ref>.supabase.co`); `anon_key` is the public anon key the
    /// web app also ships.
    #[must_use]
    pub fn new(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "invest")
    }

    /// Wellness's project: auth and memories, no cash ledger.
    #[must_use]
    pub fn wellness(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "wellness")
    }

    fn for_domain(base_url: &str, anon_key: &str, domain: &'static str) -> Self {
        let agent = ureq::Agent::config_builder()
            .timeout_global(Some(Duration::from_secs(20)))
            .http_status_as_error(false)
            .user_agent(concat!("dutiva-core/", env!("CARGO_PKG_VERSION")))
            .build()
            .into();
        Self {
            base: base_url.trim_end_matches('/').to_owned(),
            anon_key: anon_key.to_owned(),
            agent,
            domain,
        }
    }

    fn post(&self, path: &str, token: Option<&str>, body: &Value) -> Result<(u16, Value)> {
        let bearer = format!("Bearer {}", token.unwrap_or(&self.anon_key));
        let mut resp = self
            .agent
            .post(format!("{}{path}", self.base))
            .header("apikey", &self.anon_key)
            .header("Authorization", &bearer)
            .send_json(body)
            .map_err(|_| CoreError::Offline)?;
        let status = resp.status().as_u16();
        let value = resp.body_mut().read_json::<Value>().unwrap_or(Value::Null);
        Ok((status, value))
    }

    fn get<T: for<'de> Deserialize<'de>>(&self, path: &str, token: &str) -> Result<T> {
        let mut resp = self
            .agent
            .get(format!("{}{path}", self.base))
            .header("apikey", &self.anon_key)
            .header("Authorization", &format!("Bearer {token}"))
            .header("Accept", "application/json")
            .call()
            .map_err(|_| CoreError::Offline)?;
        match resp.status().as_u16() {
            200..=299 => resp
                .body_mut()
                .read_json::<T>()
                .map_err(|_| CoreError::Server("bad_response".into())),
            401 | 403 => Err(CoreError::SignedOut),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    /// A member-authenticated write: POST or PATCH, with an optional
    /// `Prefer` header. Returns the status and the parsed body.
    #[cfg(any(feature = "memory", feature = "checkin"))]
    fn write(
        &self,
        is_patch: bool,
        path: &str,
        token: &str,
        body: &Value,
        prefer: Option<&str>,
    ) -> Result<(u16, Value)> {
        let url = format!("{}{path}", self.base);
        let mut req = if is_patch {
            self.agent.patch(&url)
        } else {
            self.agent.post(&url)
        }
        .header("apikey", &self.anon_key)
        .header("Authorization", &format!("Bearer {token}"));
        if let Some(p) = prefer {
            req = req.header("Prefer", p);
        }
        let mut response = req.send_json(body).map_err(|_| CoreError::Offline)?;
        let status = response.status().as_u16();
        let value = response
            .body_mut()
            .read_json::<Value>()
            .unwrap_or(Value::Null);
        Ok((status, value))
    }

    fn session_from(value: &Value) -> Result<Session> {
        #[derive(Deserialize)]
        struct User {
            id: String,
            email: Option<String>,
        }
        #[derive(Deserialize)]
        struct Raw {
            access_token: String,
            refresh_token: String,
            expires_at: Option<i64>,
            expires_in: Option<i64>,
            user: User,
        }
        let raw: Raw = serde_json::from_value(value.clone())
            .map_err(|_| CoreError::Server("bad_session".into()))?;
        let now = OffsetDateTime::now_utc().unix_timestamp();
        Ok(Session {
            access_token: raw.access_token,
            refresh_token: raw.refresh_token,
            expires_at: raw
                .expires_at
                .unwrap_or(now + raw.expires_in.unwrap_or(3600)),
            user_id: raw.user.id,
            email: raw.user.email.unwrap_or_default(),
        })
    }
}

/// The stable code inside an error body (`{ "error": "overdraft" }` from
/// edge functions, `error_code` from `GoTrue`, and a `raise exception` from
/// a database rule, which `PostgREST` sends as code `P0001` with the code in
/// `message`).
fn error_code(value: &Value) -> String {
    if value.get("code").and_then(Value::as_str) == Some("P0001")
        && let Some(message) = value.get("message").and_then(Value::as_str)
    {
        return message.to_owned();
    }
    ["error_code", "error", "code"]
        .iter()
        .find_map(|k| value.get(*k).and_then(Value::as_str))
        .unwrap_or("unknown")
        .to_owned()
}

/// The table and function prefix of a product's memory vault, following
/// each repository's naming (memory spec, answered question 6):
/// `invest_memory_items` in Invest, `portal_memory_items` in Wellness.
#[cfg(feature = "memory")]
fn memory_prefix(domain: &str) -> &'static str {
    match domain {
        "wellness" => "portal",
        _ => "invest",
    }
}

impl Remote for Supabase {
    fn domain(&self) -> &'static str {
        self.domain
    }

    fn request_code(&self, email: &str) -> Result<()> {
        let (status, body) = self.post(
            "/auth/v1/otp",
            None,
            &json!({ "email": email, "create_user": false }),
        )?;
        match status {
            200..=299 => Ok(()),
            429 => Err(CoreError::Rejected("rate_limited".into())),
            400..=499 => Err(CoreError::Rejected(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn verify_code(&self, email: &str, code: &str) -> Result<Session> {
        let (status, body) = self.post(
            "/auth/v1/verify",
            None,
            &json!({ "type": "email", "email": email, "token": code.trim() }),
        )?;
        match status {
            200..=299 => Self::session_from(&body),
            400..=499 => Err(CoreError::Rejected(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn refresh(&self, refresh_token: &str) -> Result<Session> {
        let (status, body) = self.post(
            "/auth/v1/token?grant_type=refresh_token",
            None,
            &json!({ "refresh_token": refresh_token }),
        )?;
        match status {
            200..=299 => Self::session_from(&body),
            400..=499 => Err(CoreError::SignedOut),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn record_cash(&self, access_token: &str, op: &PendingCash) -> Result<()> {
        let (status, body) = self.post(
            "/functions/v1/invest-bot",
            Some(access_token),
            &json!({
                "action": "record-cash",
                "opId": op.op_id,
                "accountId": op.account_id,
                "kind": op.kind.as_str(),
                "amount": op.amount,
                "note": op.note,
            }),
        )?;
        match status {
            200..=299 => Ok(()),
            401 | 403 => Err(CoreError::SignedOut),
            400..=499 => {
                let code = error_code(&body);
                if RETRYABLE.contains(&code.as_str()) {
                    Err(CoreError::Server(code))
                } else {
                    Err(CoreError::Rejected(code))
                }
            }
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn fetch_accounts(&self, access_token: &str) -> Result<Vec<ServerAccount>> {
        self.get(
            &format!("/rest/v1/invest_accounts?{ACCOUNTS_SELECT}"),
            access_token,
        )
    }

    fn fetch_cash_events(&self, access_token: &str, limit: u32) -> Result<Vec<ServerCashEvent>> {
        self.get(
            &format!("/rest/v1/invest_cash_events?{EVENTS_SELECT}&limit={limit}"),
            access_token,
        )
    }

    // Memories: the table and functions of docs/specs/memory/invest.sql
    // (or wellness.sql, by the backend's domain).

    #[cfg(feature = "memory")]
    fn push_memory(&self, access_token: &str, op: &crate::memory::MemoryOp) -> Result<()> {
        use crate::memory::MemoryOp;
        let prefix = memory_prefix(self.domain());
        let table = format!("/rest/v1/{prefix}_memory_items");
        let table = table.as_str();
        let (status, body) = match op {
            // The id is the device's: a resend after a lost response is a
            // duplicate the server ignores.
            MemoryOp::Create { fields, .. } => self.write(
                false,
                table,
                access_token,
                fields,
                Some("resolution=ignore-duplicates,return=minimal"),
            )?,
            MemoryOp::Patch { id, fields } => self.write(
                true,
                &format!("{table}?id=eq.{id}"),
                access_token,
                fields,
                Some("return=minimal"),
            )?,
            MemoryOp::Delete { id } => self.write(
                true,
                &format!("{table}?id=eq.{id}"),
                access_token,
                &json!({ "deleted_at": OffsetDateTime::now_utc()
                    .format(&time::format_description::well_known::Rfc3339)
                    .unwrap_or_default() }),
                Some("return=minimal"),
            )?,
            MemoryOp::Confirm { id } => self.write(
                false,
                &format!("/rest/v1/rpc/{prefix}_memory_confirm"),
                access_token,
                &json!({ "memory_id": id }),
                None,
            )?,
            MemoryOp::Consent { id, allow } => self.write(
                false,
                &format!("/rest/v1/rpc/{prefix}_memory_set_consent"),
                access_token,
                &json!({ "memory_id": id, "allow": allow }),
                None,
            )?,
        };
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            400..=499 => {
                let code = error_code(&body);
                if RETRYABLE.contains(&code.as_str()) {
                    Err(CoreError::Server(code))
                } else {
                    Err(CoreError::Rejected(code))
                }
            }
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        access_token: &str,
        since_at: Option<&str>,
        since_id: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::memory::ServerMemory>> {
        let mut args = json!({ "page": limit });
        if let (Some(at), Some(id)) = (since_at, since_id) {
            args["since_at"] = json!(at);
            args["since_id"] = json!(id);
        }
        let prefix = memory_prefix(self.domain());
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/rpc/{prefix}_memory_changes"),
            access_token,
            &args,
            None,
        )?;
        match status {
            200..=299 => {
                serde_json::from_value(body).map_err(|_| CoreError::Server("bad_response".into()))
            }
            401 | 403 => Err(CoreError::SignedOut),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    // Check-ins: Wellness's `portal_checkins`, unique on (user_id, day);
    // `user_id` defaults to the caller. A merge upsert writes only the
    // columns sent, so the day's mode stays as the member picked it.

    #[cfg(feature = "checkin")]
    fn push_checkin(
        &self,
        access_token: &str,
        checkin: &crate::checkin::CheckinPush,
    ) -> Result<()> {
        let (status, body) = self.write(
            false,
            "/rest/v1/portal_checkins?on_conflict=user_id,day&select=id",
            access_token,
            &json!({
                "day": checkin.day,
                "mood": checkin.mood,
                "energy": checkin.energy,
                "note": checkin.note,
            }),
            Some("resolution=merge-duplicates,return=representation"),
        )?;
        match status {
            200..=299 => {
                // As the web does after a save: index the note so Mira can
                // find it (an empty note withdraws it). Best effort: the
                // check-in is saved either way.
                if let Some(id) = body.get(0).and_then(|r| r["id"].as_str()) {
                    let _ = self.write(
                        false,
                        "/functions/v1/portal-embed",
                        access_token,
                        &json!({ "action": "index", "source_table": "portal_checkins", "source_id": id }),
                        None,
                    );
                }
                Ok(())
            }
            401 => Err(CoreError::SignedOut),
            400..=499 => {
                let code = error_code(&body);
                if RETRYABLE.contains(&code.as_str()) {
                    Err(CoreError::Server(code))
                } else {
                    Err(CoreError::Rejected(code))
                }
            }
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        access_token: &str,
        limit: u32,
    ) -> Result<Vec<crate::checkin::ServerCheckin>> {
        self.get(
            &format!(
                "/rest/v1/portal_checkins?select=day,mood,energy,note,day_mode,updated_at&order=day.desc&limit={limit}"
            ),
            access_token,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn error_codes_come_from_either_shape() {
        assert_eq!(error_code(&json!({ "error": "overdraft" })), "overdraft");
        assert_eq!(
            error_code(&json!({ "error_code": "otp_expired", "msg": "x" })),
            "otp_expired"
        );
        assert_eq!(error_code(&Value::Null), "unknown");
        // A database rule's raise exception carries its code in the message.
        assert_eq!(
            error_code(&json!({ "code": "P0001", "message": "memory_deleted" })),
            "memory_deleted"
        );
        assert_eq!(
            error_code(&json!({ "code": "23505", "message": "dup" })),
            "23505"
        );
    }

    #[cfg(feature = "memory")]
    #[test]
    fn each_product_has_its_own_memory_tables() {
        assert_eq!(memory_prefix("invest"), "invest");
        assert_eq!(memory_prefix("wellness"), "portal");
        assert_eq!(Supabase::new("https://x", "k").domain(), "invest");
        assert_eq!(Supabase::wellness("https://x", "k").domain(), "wellness");
    }

    #[test]
    fn sessions_parse_with_either_expiry_field() {
        let s = Supabase::session_from(&json!({
            "access_token": "a", "refresh_token": "r", "expires_at": 2_000_000_000,
            "user": { "id": "u1", "email": "m@example.ca" }
        }))
        .unwrap();
        assert_eq!((s.expires_at, s.user_id.as_str()), (2_000_000_000, "u1"));
        let s = Supabase::session_from(&json!({
            "access_token": "a", "refresh_token": "r", "expires_in": 60, "user": { "id": "u1" }
        }))
        .unwrap();
        assert!(s.expires_at > OffsetDateTime::now_utc().unix_timestamp());
    }
}
