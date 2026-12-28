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
use crate::http::{Client, Method, Request};
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
use crate::remote::{Remote, Session};

const ACCOUNTS_SELECT: &str =
    "select=id,name,kind,base_currency,cash_balance::text,status,created_at";
const EVENTS_SELECT: &str = "select=id,account_id,kind,amount::text,currency,balance_after::text,note,created_at&order=created_at.desc";
#[cfg(feature = "trades")]
const ORDERS_SELECT: &str = "select=id,account_id,asset_class,symbol,side,quantity::text,mode,order_type,limit_price::text,status,signal_id,strategy_id,requested_price::text,executed_price::text,executed_at,note,error,cooling_until,override_reason,created_at";
#[cfg(feature = "trades")]
const FILLS_SELECT: &str = "select=id,order_id,account_id,asset_class,symbol,side,quantity::text,price::text,currency,avg_cost_at_fill::text,filled_at";
#[cfg(feature = "trades")]
const WATCHLIST_SELECT: &str = "select=id,asset_class,symbol,created_at";
#[cfg(feature = "trades")]
const RECURRING_SELECT: &str =
    "select=id,account_id,amount::text,cadence,next_run_on,enabled,created_at";
#[cfg(feature = "portfolio")]
const MARKET_PRICE_SELECT: &str = "select=asset_class,symbol,source,price::text,currency:fundamentals-%3E%3Ecurrency,quote_name,as_of";
/// One symbol can have a manual and a feed mark in each asset class. Small
/// chunks keep the filtered answer below a server response cap and the URL
/// bounded.
#[cfg(feature = "portfolio")]
const PRICE_SYMBOLS_PER_REQUEST: usize = 32;
/// Server error codes that mean "try again later", not "this entry is wrong".
const RETRYABLE: &[&str] = &["ledger_write_failed", "rate_limited"];

#[cfg(feature = "shelf")]
#[derive(Deserialize)]
struct LibraryAccountAllowanceRow {
    allowance_bytes: u64,
}

#[cfg(feature = "shelf")]
#[derive(Deserialize)]
struct LibraryUsageGaugeRow {
    stored_bytes: u64,
    metadata_bytes: u64,
    updated_at: String,
}

#[cfg(feature = "shelf")]
fn exactly_one<T>(rows: Vec<T>) -> Result<T> {
    if rows.len() == 1 {
        Ok(rows.into_iter().next().expect("one row"))
    } else {
        Err(CoreError::Server("bad_response".into()))
    }
}

fn uuid_cursor(value: &str) -> bool {
    value.len() == 36
        && value.bytes().enumerate().all(|(index, byte)| {
            if matches!(index, 8 | 13 | 18 | 23) {
                byte == b'-'
            } else {
                byte.is_ascii_hexdigit()
            }
        })
}

pub(crate) fn rfc3339_cursor(value: &str) -> bool {
    time::OffsetDateTime::parse(value, &time::format_description::well_known::Rfc3339).is_ok()
}

/// `PostgREST`'s and Postgres's codes for schema the project lacks: no such
/// function (`PGRST202`), column (`PGRST204`, `42703`) or table
/// (`PGRST205`, `42P01`). The server is behind the client, so the member's
/// change is never refused for it: it stays queued for the next sync
/// (Sync, A project behind the client).
pub(crate) const SCHEMA_ABSENT: &[&str] = &["PGRST202", "PGRST204", "PGRST205", "42703", "42P01"];

/// The device calendar zone Mira's server context should interpret dates
/// against. Fixed-offset platforms do not invent an IANA rule.
#[cfg(feature = "mira")]
fn mira_time_zone() -> Option<String> {
    crate::member_zone::system_zone_name()
}

/// A member write's 4xx code, as the core reads it: a retryable code or a
/// schema the project lacks waits in the queue; anything else is the
/// server's refusal.
fn refusal(code: String) -> CoreError {
    if RETRYABLE.contains(&code.as_str()) || SCHEMA_ABSENT.contains(&code.as_str()) {
        CoreError::Server(code)
    } else {
        CoreError::Rejected(code)
    }
}

/// The largest streamed product response the core accepts. Voice parts are
/// uncompressed WAV in base64, so this is wider than an ordinary JSON reply
/// while still bounded.
#[cfg(any(feature = "mira", feature = "tally", feature = "voice"))]
const STREAMING_RESPONSE_BYTES: u32 = 20 * 1024 * 1024;

/// A Supabase project: Invest's, or Wellness's (one account per product,
/// ADR-0002).
pub struct Supabase {
    base: String,
    anon_key: String,
    agent: Client,
    /// For Mira's streamed replies and Tally's turns: the server allows
    /// a turn 100 s. These calls carry private member text and a bearer
    /// token, and browser streaming must expose chunks as they arrive, so
    /// they use the redirect-refusing streaming transport too.
    #[cfg(any(feature = "mira", feature = "tally"))]
    stream_agent: Client,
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

    /// Dutiva HR's project (ADR-0020): auth, organizations and their
    /// records; no cash ledger, no memory vault of the person's own.
    #[must_use]
    pub fn hr(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "hr")
    }

    /// Dutiva Press's project (ADR-0022): auth, organizations and their
    /// desks; no cash ledger, no memory vault of the person's own.
    #[must_use]
    pub fn press(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "press")
    }

    /// Dutiva Ops's project (ADR-0023): auth, organizations and their
    /// records; no cash ledger, no memory vault of the person's own.
    #[must_use]
    pub fn ops(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "ops")
    }

    /// Dutiva Sentinel's project (ADR-0024): auth, organizations and their
    /// estates; no cash ledger, no memory vault of the person's own.
    #[must_use]
    pub fn sentinel(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "sentinel")
    }

    /// Dutiva Careers (ADR-0026): HR's project and HR's accounts, the
    /// candidate's own side. Its own domain, so the app keeps its own vault
    /// and its own sign-in, apart from the HR app's.
    #[must_use]
    pub fn careers(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "careers")
    }

    /// Dutiva Library's project (ADR-0028): its own account and ciphertext
    /// sync, never another product's tables or key material.
    #[must_use]
    pub fn library(base_url: &str, anon_key: &str) -> Self {
        Self::for_domain(base_url, anon_key, "library")
    }

    /// Whether a new email may make an account by asking for a code.
    /// Wellness is open (ADR-0011: anyone signs up; its cloud AI stays
    /// invite-only, decided by its server), HR and the organizational
    /// products are self-serve, and Library's free encrypted tier is
    /// self-serve; Invest stays invite-only.
    fn open_signup(&self) -> bool {
        matches!(
            self.domain,
            "wellness" | "hr" | "press" | "ops" | "sentinel" | "careers" | "library"
        )
    }

    fn for_domain(base_url: &str, anon_key: &str, domain: &'static str) -> Self {
        let agent = Client::new(Duration::from_secs(20));
        Self {
            base: base_url.trim_end_matches('/').to_owned(),
            anon_key: anon_key.to_owned(),
            agent,
            #[cfg(any(feature = "mira", feature = "tally"))]
            stream_agent: Client::new_own(Duration::from_secs(130))
                .with_own_limits(16 * 1024 * 1024, STREAMING_RESPONSE_BYTES),
            domain,
        }
    }

    fn post(&self, path: &str, token: Option<&str>, body: &Value) -> Result<(u16, Value)> {
        let bearer = format!("Bearer {}", token.unwrap_or(&self.anon_key));
        let resp = self
            .agent
            .send(
                Request::new(Method::Post, format!("{}{path}", self.base))
                    .header("apikey", &self.anon_key)
                    .header("Authorization", bearer)
                    .json(body),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        Ok((status, resp.json_value()))
    }

    fn get<T: for<'de> Deserialize<'de>>(&self, path: &str, token: &str) -> Result<T> {
        let resp = self
            .agent
            .send(
                Request::new(Method::Get, format!("{}{path}", self.base))
                    .header("apikey", &self.anon_key)
                    .header("Authorization", format!("Bearer {token}"))
                    .header("Accept", "application/json"),
            )
            .map_err(|()| CoreError::Offline)?;
        match resp.status {
            200..=299 => resp
                .read_json::<T>()
                .map_err(|()| CoreError::Server("bad_response".into())),
            401 => Err(CoreError::SignedOut),
            // Auth answers 403 for a session it no longer has (`bad_jwt`,
            // `session_not_found`); a table answers 403 for a refusal.
            403 if path.starts_with("/auth/") => Err(CoreError::SignedOut),
            403 => Err(forbidden(&resp.json_value())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    /// Reads held price marks in bounded symbol chunks. A chunk stays below a
    /// `PostgREST` response cap even when a symbol has manual and feed marks
    /// across asset classes, so no held mark is silently absent from the
    /// replacement cache.
    #[cfg(feature = "portfolio")]
    fn get_market_price_chunks(
        &self,
        symbols: &[&str],
        token: &str,
    ) -> Result<Vec<crate::portfolio::ServerPriceMark>> {
        let mut prices = Vec::new();
        for chunk in symbols.chunks(PRICE_SYMBOLS_PER_REQUEST) {
            let list = chunk
                .iter()
                .map(|s| format!("%22{}%22", query_value(s)))
                .collect::<Vec<_>>()
                .join(",");
            let mut page: Vec<crate::portfolio::ServerPriceMark> = self.get(
                &format!(
                    "/rest/v1/invest_market_snapshots?{MARKET_PRICE_SELECT}&symbol=in.({list})"
                ),
                token,
            )?;
            prices.append(&mut page);
        }
        Ok(prices)
    }

    /// Reads every page of a UUID-keyed `PostgREST` collection. `PostgREST` can
    /// cap one response independently of the client's requested limit, so the
    /// end of the collection is only an empty keyset page. A duplicated or
    /// malformed row fails closed rather than replacing the device's cache
    /// with a partial answer.
    #[cfg(any(
        feature = "guide",
        feature = "habits",
        feature = "journal",
        feature = "practice"
    ))]
    fn get_uuid_pages<T>(&self, base_path: &str, token: &str) -> Result<Vec<T>>
    where
        T: for<'de> Deserialize<'de>,
    {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<String> = None;
        loop {
            let mut path = format!("{base_path}&order=id.asc");
            if let Some(cursor) = after.as_deref() {
                if !uuid_cursor(cursor) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                path.push_str("&id=gt.");
                path.push_str(&query_value(cursor));
            }
            let page: Vec<Value> = self.get(&path, token)?;
            if page.is_empty() {
                break;
            }
            let mut last = None;
            for value in page {
                let id = value
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if !uuid_cursor(id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                last = Some(id.to_owned());
                rows.push(
                    serde_json::from_value(value)
                        .map_err(|_| CoreError::Server("bad_response".into()))?,
                );
            }
            after = last;
        }
        Ok(rows)
    }

    /// Reads every page of a creation-ordered collection, with a deterministic
    /// tie-break key. `PostgREST` can cap one response, so completion is only
    /// an empty keyset page. A duplicated or malformed row fails closed rather
    /// than replacing the device's cache with a partial answer.
    fn get_created_key_pages<T>(
        &self,
        base_path: &str,
        token: &str,
        tie_key: &str,
        valid_tie: fn(&str) -> bool,
    ) -> Result<Vec<T>>
    where
        T: for<'de> Deserialize<'de>,
    {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<(String, String)> = None;
        loop {
            let mut path = format!("{base_path}&order=created_at.asc,{tie_key}.asc");
            if let Some((created_at, tie)) = after.as_ref() {
                if !rfc3339_cursor(created_at) || !valid_tie(tie) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                path.push_str("&or=(created_at.gt.");
                path.push_str(&logic_query_value(created_at));
                path.push_str(",and(created_at.eq.");
                path.push_str(&logic_query_value(created_at));
                path.push(',');
                path.push_str(tie_key);
                path.push_str(".gt.");
                path.push_str(&logic_query_value(tie));
                path.push_str("))");
            }
            let page: Vec<Value> = self.get(&path, token)?;
            if page.is_empty() {
                break;
            }
            let mut last = None;
            for value in page {
                let tie = value
                    .get(tie_key)
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let created_at = value
                    .get("created_at")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if !valid_tie(tie) || !rfc3339_cursor(created_at) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(tie.to_owned()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                last = Some((created_at.to_owned(), tie.to_owned()));
                rows.push(
                    serde_json::from_value(value)
                        .map_err(|_| CoreError::Server("bad_response".into()))?,
                );
            }
            after = last;
        }
        Ok(rows)
    }

    /// Reads every page of a UUID-keyed collection in ascending creation order.
    #[cfg(any(
        feature = "trades",
        feature = "portfolio",
        feature = "checkups",
        feature = "tally",
        feature = "charter"
    ))]
    fn get_created_uuid_pages<T>(&self, base_path: &str, token: &str) -> Result<Vec<T>>
    where
        T: for<'de> Deserialize<'de>,
    {
        self.get_created_key_pages(base_path, token, "id", uuid_cursor)
    }

    /// Reads every page of a member's path-enrolment history in the same
    /// order the API has always presented it: newest start first, with the
    /// enrolment id as the deterministic tie-break. `PostgREST` can cap one
    /// response, so completion is only an empty keyset page.
    #[cfg(feature = "practice")]
    fn get_path_enrollment_pages(
        &self,
        base_path: &str,
        token: &str,
    ) -> Result<Vec<crate::practice::PathEnrollment>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<(String, String)> = None;
        loop {
            let mut path = format!("{base_path}&order=started_at.desc,id.desc");
            if let Some((started_at, id)) = after.as_ref() {
                if !rfc3339_cursor(started_at) || !uuid_cursor(id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                path.push_str("&or=(started_at.lt.");
                path.push_str(&query_value(started_at));
                path.push_str(",and(started_at.eq.");
                path.push_str(&query_value(started_at));
                path.push_str(",id.lt.");
                path.push_str(&query_value(id));
                path.push_str("))");
            }
            let page: Vec<Value> = self.get(&path, token)?;
            if page.is_empty() {
                break;
            }
            let mut last = None;
            for value in page {
                let id = value
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let started_at = value
                    .get("started_at")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if !uuid_cursor(id) || !rfc3339_cursor(started_at) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                last = Some((started_at.to_owned(), id.to_owned()));
                rows.push(
                    serde_json::from_value(value)
                        .map_err(|_| CoreError::Server("bad_response".into()))?,
                );
            }
            after = last;
        }
        Ok(rows)
    }

    /// Reads every page of the recent habit-tick collection. Its primary key
    /// is the pair `(habit_id, day)`, so keyset paging has to advance both
    /// parts together rather than inventing a synthetic row id.
    #[cfg(feature = "habits")]
    fn get_habit_tick_pages(
        &self,
        base_path: &str,
        token: &str,
    ) -> Result<Vec<crate::habits::ServerHabitLog>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<(String, String)> = None;
        loop {
            let mut path = format!("{base_path}&order=habit_id.asc,day.asc");
            if let Some((habit_id, day)) = after.as_ref() {
                if !uuid_cursor(habit_id) || !crate::habits::valid_day(day) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                path.push_str("&or=(habit_id.gt.");
                path.push_str(&query_value(habit_id));
                path.push_str(",and(habit_id.eq.");
                path.push_str(&query_value(habit_id));
                path.push_str(",day.gt.");
                path.push_str(&query_value(day));
                path.push_str("))");
            }
            let page: Vec<Value> = self.get(&path, token)?;
            if page.is_empty() {
                break;
            }
            let mut last = None;
            for value in page {
                let habit_id = value
                    .get("habit_id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let day = value
                    .get("day")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if !uuid_cursor(habit_id) || !crate::habits::valid_day(day) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert((habit_id.to_owned(), day.to_owned())) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                last = Some((habit_id.to_owned(), day.to_owned()));
                rows.push(
                    serde_json::from_value(value)
                        .map_err(|_| CoreError::Server("bad_response".into()))?,
                );
            }
            after = last;
        }
        Ok(rows)
    }

    /// A member-authenticated write: POST or PATCH, with an optional
    /// `Prefer` header. Returns the status and the parsed body.
    #[cfg(any(
        feature = "memory",
        feature = "checkin",
        feature = "mira",
        feature = "guide",
        feature = "practice",
        feature = "community",
        feature = "portfolio",
        feature = "checkups",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "hr_workspace",
        feature = "careers_core",
        feature = "shelf"
    ))]
    fn write(
        &self,
        is_patch: bool,
        path: &str,
        token: &str,
        body: &Value,
        prefer: Option<&str>,
    ) -> Result<(u16, Value)> {
        let method = if is_patch {
            Method::Patch
        } else {
            Method::Post
        };
        let mut req = Request::new(method, format!("{}{path}", self.base))
            .header("apikey", &self.anon_key)
            .header("Authorization", format!("Bearer {token}"));
        if let Some(p) = prefer {
            req = req.header("Prefer", p);
        }
        let response = self
            .agent
            .send(req.json(body))
            .map_err(|()| CoreError::Offline)?;
        let status = response.status;
        Ok((status, response.json_value()))
    }

    /// A member-authenticated DELETE.
    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "habits",
        feature = "news",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "hr_workspace",
        feature = "careers_core"
    ))]
    fn delete_where(&self, access_token: &str, path: &str) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(Method::Delete, format!("{}{path}", self.base))
                    .header("apikey", &self.anon_key)
                    .header("Authorization", format!("Bearer {access_token}")),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        resp.discard();
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("forbidden".into())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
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

/// `portal-voice`'s answer: through, signed out, not a member, too many,
/// or not configured.
#[cfg(feature = "voice")]
fn voice_status(status: u16, body: &Value) -> Result<()> {
    match status {
        200..=299 => Ok(()),
        401 => Err(CoreError::SignedOut),
        403 if error_code(body) == "voice_permit_refused" => {
            Err(CoreError::Rejected("voice_permit_refused".into()))
        }
        403 => Err(CoreError::Rejected("not_a_member".into())),
        429 => Err(CoreError::Rejected("rate_limited".into())),
        503 => Err(CoreError::Server("voice_not_configured".into())),
        400..=499 => Err(CoreError::Rejected(error_code(body))),
        s => Err(CoreError::Server(format!("http_{s}"))),
    }
}

/// The codes a server gives when the session itself is gone, whatever the
/// status: Auth's, and `PostgREST`'s JWT errors.
const SESSION_DEAD: &[&str] = &[
    "bad_jwt",
    "no_authorization",
    "session_not_found",
    "session_expired",
    "refresh_token_not_found",
    "PGRST300",
    "PGRST301",
    "PGRST302",
    "PGRST303",
];

/// Whether a refusal's body says the session is gone (so the core renews
/// it and retries once) rather than that this one call is refused.
fn session_dead(body: &Value) -> bool {
    SESSION_DEAD.contains(&error_code(body).as_str())
}

/// What a 403 means. 401 is always the session; a 403 is the session only
/// when its body says so. Otherwise the server refused this call (a row
/// policy, a role the member lacks), which must neither sign the member
/// out nor hold every queued entry behind it: the body's code when it is
/// one (`snake_case`, starting with a letter; read as any 4xx code is, so
/// a retryable one still waits), else `Rejected("forbidden")`.
fn forbidden(body: &Value) -> CoreError {
    if session_dead(body) {
        return CoreError::SignedOut;
    }
    let code = error_code(body);
    let is_code = code.len() <= 64
        && code.starts_with(|c: char| c.is_ascii_lowercase())
        && code
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_');
    if is_code && code != "unknown" {
        refusal(code)
    } else {
        CoreError::Rejected("forbidden".into())
    }
}

/// The stable code inside an error body (`{ "error": "overdraft" }` from
/// edge functions, `error_code` from `GoTrue`, and a `raise exception` from
/// a database rule, which `PostgREST` sends as its SQLSTATE with the code in
/// `message`).
fn error_code(value: &Value) -> String {
    let sqlstate = value.get("code").and_then(Value::as_str).is_some_and(|c| {
        c.len() == 5
            && c.chars()
                .all(|x| x.is_ascii_uppercase() || x.is_ascii_digit())
    });
    if sqlstate
        && let Some(message) = value.get("message").and_then(Value::as_str)
        && message.len() <= 80
        && (message.contains('_') || message == "published")
        && message
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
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
/// `PostgREST`'s 404 for a table (`PGRST205`) or function (`PGRST202`) the
/// project doesn't have: the memory vault isn't deployed there. Not a
/// refusal of the member's change, so it must never mark one rejected.
#[cfg(feature = "memory")]
fn vault_absent(status: u16, body: &Value) -> bool {
    status == 404
        && matches!(
            body.get("code").and_then(Value::as_str),
            Some("PGRST205" | "PGRST202")
        )
}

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

    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn patch_rows(&self, access_token: &str, path: &str, fields: &Value) -> Result<()> {
        // Sentinel treats a zero-row patch as a refusal, not success: without
        // representation PostgREST answers 200 whether RLS hid the row or the
        // update landed, which would silently drop an estate change.
        let sentinel = self.domain == "sentinel";
        let prefer = if sentinel {
            "return=representation"
        } else {
            "return=minimal"
        };
        let (status, body) = self.write(true, path, access_token, fields, Some(prefer))?;
        write_status_any(status, &body)?;
        if sentinel && body.as_array().is_some_and(Vec::is_empty) {
            return Err(CoreError::Rejected("not_found".into()));
        }
        Ok(())
    }

    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn delete_rows(&self, access_token: &str, path: &str) -> Result<()> {
        self.delete_where(access_token, path)
    }

    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn upsert_member_row(
        &self,
        access_token: &str,
        table: &str,
        on_conflict: &str,
        row: &Value,
    ) -> Result<()> {
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/{table}?on_conflict={on_conflict}"),
            access_token,
            row,
            Some("resolution=merge-duplicates,return=minimal"),
        )?;
        write_status_any(status, &body)
    }

    #[cfg(feature = "live")]
    fn realtime_url(&self) -> Option<String> {
        let ws = if let Some(rest) = self.base.strip_prefix("https://") {
            format!("wss://{rest}")
        } else {
            format!("ws://{}", self.base.strip_prefix("http://")?)
        };
        Some(format!(
            "{}/realtime/v1/websocket?apikey={}&vsn=1.0.0",
            ws.trim_end_matches('/'),
            self.anon_key
        ))
    }

    fn request_code(&self, email: &str) -> Result<()> {
        /* Products whose email still carries a browser magic link land back
        in the app, not the marketing site: redirect_to beats the project's
        site_url. GoTrue reads it from the query string only (a JSON body
        field is ignored), and drops back to site_url when the URL is not on
        the project's allow list. Library names no destination because its
        email carries only the copied code verified below. */
        let path = match self.domain {
            "invest" => "/auth/v1/otp?redirect_to=https%3A%2F%2Finvest.dutiva.ca%2Fapp",
            "careers" => "/auth/v1/otp?redirect_to=https%3A%2F%2Fcareers.dutiva.ca%2Fapp",
            "sentinel" => "/auth/v1/otp?redirect_to=https%3A%2F%2Fsentinel.dutiva.ca%2Fapp",
            _ => "/auth/v1/otp",
        };
        let mut body = json!({ "email": email, "create_user": self.open_signup() });
        if self.domain == "wellness" {
            /* Wellness is for adults. The sign-in screen will not send a code
            until the member declares this; GoTrue keeps it in user_metadata
            when the address creates its account, and the database stamps its
            time server-side. Self-declaration is not age assurance, and no
            birth date is collected. */
            body["data"] = json!({
                "adult_declared": true,
                "adult_declaration_version": "2026-12-10",
            });
        }
        let (status, body) = self.post(path, None, &body)?;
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

    fn get_user(&self, access_token: &str) -> Result<crate::remote::AuthUser> {
        #[derive(Deserialize)]
        struct Raw {
            id: String,
            email: Option<String>,
        }
        let raw: Raw = self.get("/auth/v1/user", access_token)?;
        Ok(crate::remote::AuthUser {
            id: raw.id,
            email: raw.email.unwrap_or_default(),
        })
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

    fn sign_out(&self, access_token: &str) -> Result<()> {
        // GoTrue's documented logout endpoint is bodyless; `scope=local`
        // ends this session without signing out the person's other devices.
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/auth/v1/logout?scope=local", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}")),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        resp.discard();
        match status {
            204 => Ok(()),
            401 | 403 => Err(CoreError::SignedOut),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "shelf")]
    fn library_register_device(
        &self,
        access_token: &str,
        user_id: &str,
        device_id: &str,
        label_ciphertext_base64: &str,
    ) -> Result<()> {
        // The account row is self-serve and fixed at its default allowance.
        // `ignore-duplicates` makes an uncertain first provisioning retry
        // exact without letting the client rewrite entitlements.
        let (status, body) = self.write(
            false,
            "/rest/v1/shelf_accounts",
            access_token,
            &json!({ "user_id": user_id }),
            Some("resolution=ignore-duplicates,return=minimal"),
        )?;
        write_status_any(status, &body)?;

        let (status, answer) = self.post(
            "/functions/v1/library-sync",
            Some(access_token),
            &json!({
                "action": "register_device",
                "deviceId": device_id,
                "labelCiphertext": label_ciphertext_base64,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-sync",
            Some(access_token),
            &json!({
                "action": "rename_device",
                "deviceId": device_id,
                "opId": operation_id,
                "targetDeviceId": target_device_id,
                "labelCiphertext": label_ciphertext_base64,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-sync",
            Some(access_token),
            &json!({
                "action": "revoke_device",
                "deviceId": device_id,
                "opId": operation_id,
                "targetDeviceId": target_device_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
        let _ = device_id;
        let mut path = "/rest/v1/shelf_devices?select=device_id,label_ciphertext,registered_at,revoked_at&order=device_id.asc&limit=500".to_owned();
        if let Some(after) = after_device_id {
            path.push_str("&device_id=gt.");
            path.push_str(after);
        }
        self.get(&path, access_token)
    }

    #[cfg(feature = "shelf")]
    fn library_hosted_usage(
        &self,
        access_token: &str,
        device_id: Option<&str>,
    ) -> Result<dutiva_types::shelf::LibraryHostedUsage> {
        let _ = device_id;
        let allowance = exactly_one(self.get::<Vec<LibraryAccountAllowanceRow>>(
            "/rest/v1/shelf_accounts?select=allowance_bytes",
            access_token,
        )?)?;
        let usage = exactly_one(self.get::<Vec<LibraryUsageGaugeRow>>(
            "/rest/v1/shelf_usage?select=stored_bytes,metadata_bytes,updated_at",
            access_token,
        )?)?;
        Ok(dutiva_types::shelf::LibraryHostedUsage {
            allowance_bytes: allowance.allowance_bytes,
            stored_bytes: usage.stored_bytes,
            metadata_bytes: usage.metadata_bytes,
            updated_at: usage.updated_at,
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
            "/functions/v1/library-storage",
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
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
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
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "sign_upload",
                "deviceId": device_id,
                "manifestId": manifest_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "complete_chunk",
                "deviceId": device_id,
                "manifestId": manifest_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "sign_rewrite",
                "deviceId": device_id,
                "opId": operation_id,
                "chunkId": chunk_id,
                "sealedBytes": sealed_bytes,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "complete_rewrite",
                "deviceId": device_id,
                "opId": operation_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "commit_upload",
                "deviceId": device_id,
                "manifestId": manifest_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "cleanup_status",
                "deviceId": device_id,
                "itemIds": item_ids,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "delete_item_chunks",
                "deviceId": device_id,
                "itemId": item_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "sign_download",
                "deviceId": device_id,
                "chunkId": chunk_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-sync",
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
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-storage",
            Some(access_token),
            &json!({
                "action": "erase_account",
                "operationId": operation_id,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            "/functions/v1/library-sync",
            Some(access_token),
            &json!({
                "action": "feed",
                "deviceId": device_id,
                "cursor": cursor,
                "limit": limit,
            }),
        )?;
        let answer = function_status(status, answer)?;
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
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            400..=499 => Err(refusal(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    fn fetch_accounts(&self, access_token: &str) -> Result<Vec<ServerAccount>> {
        self.get_created_key_pages(
            &format!("/rest/v1/invest_accounts?{ACCOUNTS_SELECT}"),
            access_token,
            "id",
            uuid_cursor,
        )
    }

    fn fetch_cash_events(&self, access_token: &str, limit: u32) -> Result<Vec<ServerCashEvent>> {
        self.get(
            &format!("/rest/v1/invest_cash_events?{EVENTS_SELECT}&limit={limit}"),
            access_token,
        )
    }

    // The portfolio: the tables of the Invest repo's
    // supabase/migrations/0002_invest.sql, read as its web app reads them
    // (src/data/provider.ts), numerics as text so no digit is lost.
    #[cfg(feature = "portfolio")]
    fn fetch_portfolio(
        &self,
        access_token: &str,
        marks: u32,
    ) -> Result<crate::portfolio::ServerPortfolio> {
        use crate::portfolio::{INDEX_SYMBOL, OVERNIGHT_KEPT, ServerPortfolio};
        let positions: Vec<crate::portfolio::ServerPosition> = self.get_created_uuid_pages(
            "/rest/v1/invest_positions?select=id,account_id,asset_class,symbol,\
             quantity::text,avg_cost::text,currency,target_weight_pct::text,last_price::text,created_at",
            access_token,
        )?;
        // Prices only for what is held: the feed's table covers far more.
        let mut symbols: Vec<&str> = positions.iter().map(|p| p.symbol.as_str()).collect();
        symbols.sort_unstable();
        symbols.dedup();
        let prices = self.get_market_price_chunks(&symbols, access_token)?;
        let fx = self.get(
            "/rest/v1/fx_rates?select=from_ccy,to_ccy,rate::text,as_of",
            access_token,
        )?;
        let mut book: Vec<crate::portfolio::ServerBookMark> = self.get(
            &format!(
                "/rest/v1/invest_book_snapshots?select=mark_date,value::text,currency\
                 &account_id=is.null&order=mark_date.desc&limit={marks}"
            ),
            access_token,
        )?;
        book.reverse();
        let mut index: Vec<crate::portfolio::ServerIndexMark> = self.get(
            &format!(
                "/rest/v1/invest_benchmark_marks?select=mark_date,close::text\
                 &symbol=eq.{}&order=mark_date.desc&limit={marks}",
                query_value(INDEX_SYMBOL)
            ),
            access_token,
        )?;
        index.reverse();
        let overnight = self.get(
            &format!(
                "/rest/v1/invest_signals?select=id,title,body,title_fr,body_fr,created_at\
                 &kind=eq.insight&status=eq.new&in_feed=eq.true\
                 &order=created_at.desc&limit={OVERNIGHT_KEPT}"
            ),
            access_token,
        )?;
        Ok(ServerPortfolio {
            positions,
            prices,
            fx,
            book,
            index,
            overnight,
        })
    }

    // Check-ups: the tables of the Invest repo's migrations 0002, 0019 and
    // 0020, read as its web app reads them (src/data/provider.ts).
    #[cfg(feature = "checkups")]
    fn fetch_checkups(&self, access_token: &str) -> Result<crate::checkups::ServerCheckups> {
        use crate::checkups::{
            ALERTS_KEPT, ANSWERS_KEPT, CHECKUP_SELECT, EVENT_SELECT, EVENTS_KEPT, RULE_SELECT,
            RUNS_KEPT, ServerCheckups, TOPIC_SELECT,
        };
        Ok(ServerCheckups {
            checkups: self.get_created_uuid_pages(
                &format!("/rest/v1/invest_theses?{CHECKUP_SELECT},created_at"),
                access_token,
            )?,
            answers: self.get(
                &format!(
                    "/rest/v1/invest_check_answers?select=id,thesis_id,check_id,answer,created_at\
                     &order=created_at.desc&limit={ANSWERS_KEPT}"
                ),
                access_token,
            )?,
            goals: self.get_created_uuid_pages(
                &format!(
                    "/rest/v1/invest_goals?{},created_at",
                    crate::checkups::GOAL_SELECT
                ),
                access_token,
            )?,
            topics: self.get_created_uuid_pages(
                &format!("/rest/v1/invest_scan_items?{TOPIC_SELECT},created_at"),
                access_token,
            )?,
            alerts: self.get(
                &format!(
                    "/rest/v1/invest_signals?select=id,symbol,title,body,title_fr,body_fr,status,\
                     created_at&kind=eq.alert&status=in.(new,acknowledged)\
                     &order=created_at.desc&limit={ALERTS_KEPT}"
                ),
                access_token,
            )?,
            rules: self.get_created_uuid_pages(
                &format!("/rest/v1/invest_strategies?{RULE_SELECT},created_at"),
                access_token,
            )?,
            runs: self.get(
                &format!(
                    "/rest/v1/invest_bot_runs?select=id,strategy_id,status,created_at\
                     &order=created_at.desc&limit={RUNS_KEPT}"
                ),
                access_token,
            )?,
            events: self.get(
                &format!(
                    "/rest/v1/invest_thesis_events?{EVENT_SELECT}\
                     &order=created_at.desc&limit={EVENTS_KEPT}"
                ),
                access_token,
            )?,
        })
    }

    #[cfg(feature = "checkups")]
    fn answer_check(
        &self,
        access_token: &str,
        thesis_id: &str,
        check_id: &str,
        answer: &str,
    ) -> Result<String> {
        let (status, body) = self.post(
            "/functions/v1/invest-bot",
            Some(access_token),
            &json!({
                "action": "answer-check",
                "thesisId": thesis_id,
                "checkId": check_id,
                "answer": answer,
            }),
        )?;
        match status {
            200..=299 => body
                .get("status")
                .and_then(Value::as_str)
                .map(str::to_owned)
                .ok_or_else(|| CoreError::Server("bad_answer".into())),
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            400..=499 => Err(refusal(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "checkups")]
    fn save_checks(
        &self,
        access_token: &str,
        thesis_id: &str,
        checks: &Value,
        reason: Option<&str>,
    ) -> Result<(Value, String)> {
        let mut req = json!({
            "action": "save-checks",
            "thesisId": thesis_id,
            "checks": checks,
        });
        if let Some(r) = reason {
            req["reason"] = json!(r);
        }
        let (status, body) = self.post("/functions/v1/invest-bot", Some(access_token), &req)?;
        match status {
            200..=299 => {
                let saved = body.get("checks").cloned().filter(Value::is_array);
                let st = body
                    .get("status")
                    .and_then(Value::as_str)
                    .map(str::to_owned);
                saved
                    .zip(st)
                    .ok_or_else(|| CoreError::Server("bad_answer".into()))
            }
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            400..=499 => Err(refusal(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "checkups")]
    fn set_signal_status(&self, access_token: &str, id: &str, status: &str) -> Result<()> {
        // Un-dismissing clears the day, so the alert can fire again.
        let dismissed_at = (status == "dismissed").then(|| {
            time::OffsetDateTime::now_utc()
                .format(&time::format_description::well_known::Rfc3339)
                .unwrap_or_default()
        });
        let (code, body) = self.write(
            true,
            &format!("/rest/v1/invest_signals?id=eq.{}", query_value(id)),
            access_token,
            &json!({ "status": status, "dismissed_at": dismissed_at }),
            Some("return=minimal"),
        )?;
        write_status_any(code, &body)
    }

    // The holder's own accounts, check-ups and alert rules, written as the
    // web app writes them: straight to the table, under its row rules.
    #[cfg(feature = "portfolio")]
    fn put_invest_row(
        &self,
        access_token: &str,
        table: &str,
        select: &str,
        row: &Value,
    ) -> Result<Value> {
        let id = row.get("id").and_then(Value::as_str);
        let path = id.map_or_else(
            || format!("/rest/v1/{table}?{select}"),
            |id| format!("/rest/v1/{table}?id=eq.{}&{select}", query_value(id)),
        );
        let mut body = row.clone();
        if let Some(o) = body.as_object_mut() {
            o.remove("id");
        }
        let (status, answer) = self.write(
            id.is_some(),
            &path,
            access_token,
            &body,
            Some("return=representation"),
        )?;
        write_status_any(status, &answer)?;
        answer
            .as_array()
            .and_then(|a| a.first())
            .cloned()
            .ok_or_else(|| CoreError::Rejected("not_found".into()))
    }

    #[cfg(feature = "portfolio")]
    fn delete_invest_row(&self, access_token: &str, table: &str, id: &str) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Delete,
                    format!("{}/rest/v1/{table}?id=eq.{}", self.base, query_value(id)),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}")),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        let body = resp.json_value();
        write_status_any(status, &body)
    }

    // Trades: the tables of the Invest repo's supabase/migrations
    // (0002_invest.sql, 0015, 0024), read as its web app reads them,
    // numerics as text so no digit is lost.
    #[cfg(feature = "trades")]
    fn fetch_realized_fills(
        &self,
        access_token: &str,
        start: &str,
        end: &str,
    ) -> Result<Vec<crate::trades::ServerFill>> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/invest_realized_fills_export",
            access_token,
            &json!({ "p_start": start, "p_end": end }),
            None,
        )?;
        write_status_any(status, &body)?;
        let fills: Vec<crate::trades::ServerFill> = serde_json::from_value(body)
            .map_err(|_| CoreError::Server("bad_realized_fill".into()))?;
        for fill in &fills {
            uuid::Uuid::parse_str(&fill.id)
                .map_err(|_| CoreError::Server("bad_realized_fill".into()))?;
        }
        // Fail rather than produce a silently incomplete unbounded export.
        if fills.len() > 100_000 {
            return Err(CoreError::Server("realized_export_too_large".into()));
        }
        Ok(fills)
    }

    #[cfg(feature = "trades")]
    fn fetch_trades(&self, access_token: &str) -> Result<crate::trades::ServerTrades> {
        use crate::trades::{FILLS_KEPT, ORDERS_KEPT, ServerTrades};
        Ok(ServerTrades {
            orders: self.get(
                &format!(
                    "/rest/v1/invest_orders?{ORDERS_SELECT}&order=created_at.desc&limit={ORDERS_KEPT}"
                ),
                access_token,
            )?,
            fills: self.get(
                &format!(
                    "/rest/v1/invest_order_fills?{FILLS_SELECT}&order=filled_at.desc,id.desc&limit={FILLS_KEPT}"
                ),
                access_token,
            )?,
            watchlist: self.get_created_uuid_pages(
                &format!("/rest/v1/invest_watchlist?{WATCHLIST_SELECT}"),
                access_token,
            )?,
            recurring: self.get_created_uuid_pages(
                &format!("/rest/v1/invest_recurring_contributions?{RECURRING_SELECT}"),
                access_token,
            )?,
            scenarios: self.get_created_uuid_pages(
                "/rest/v1/invest_stress_scenarios?select=id,name,shocks,created_at",
                access_token,
            )?,
        })
    }

    #[cfg(feature = "trades")]
    fn put_trade_row(&self, access_token: &str, table: &str, row: &Value) -> Result<Value> {
        let id = row.get("id").and_then(Value::as_str);
        let path = id.map_or_else(
            || format!("/rest/v1/{table}"),
            |id| format!("/rest/v1/{table}?id=eq.{}", query_value(id)),
        );
        let (status, body) = self.write(
            id.is_some(),
            &path,
            access_token,
            row,
            Some("return=representation"),
        )?;
        write_status_any(status, &body)?;
        body.as_array()
            .and_then(|a| a.first())
            .cloned()
            .ok_or_else(|| CoreError::Rejected("not_found".into()))
    }

    #[cfg(feature = "trades")]
    fn delete_trade_row(&self, access_token: &str, table: &str, id: &str) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Delete,
                    format!("{}/rest/v1/{table}?id=eq.{}", self.base, query_value(id)),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}")),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        let body = resp.json_value();
        write_status_any(status, &body)
    }

    #[cfg(feature = "trades")]
    fn write_sync_row(
        &self,
        access_token: &str,
        operation_id: &str,
        table: &str,
        row_id: &str,
        op: &str,
        body: &Value,
    ) -> Result<()> {
        let (status, response) = self.write(
            false,
            "/rest/v1/rpc/invest_row_sync_write",
            access_token,
            &json!({
                "p_operation_id": operation_id,
                "p_table": table,
                "p_row_id": row_id,
                "p_op": op,
                "p_body": body,
            }),
            None,
        )?;
        write_status_any(status, &response)
    }

    #[cfg(feature = "trades")]
    fn set_order_status(&self, access_token: &str, id: &str, status: &str) -> Result<bool> {
        // Only an open order moves (the server's guard says the same).
        let (code, body) = self.write(
            true,
            &format!(
                "/rest/v1/invest_orders?id=eq.{}&status=in.(draft,queued)",
                query_value(id)
            ),
            access_token,
            &json!({ "status": status }),
            Some("return=representation"),
        )?;
        if (400..500).contains(&code)
            && body.get("message").and_then(Value::as_str) == Some("order_not_open")
        {
            return Ok(false);
        }
        write_status_any(code, &body)?;
        Ok(body.as_array().is_some_and(|a| !a.is_empty()))
    }

    #[cfg(feature = "trades")]
    fn invest_bot(&self, access_token: &str, body: &Value) -> Result<(u16, Value)> {
        let (status, answer) = self.post("/functions/v1/invest-bot", Some(access_token), body)?;
        match status {
            401 => Err(CoreError::SignedOut),
            403 if session_dead(&answer) => Err(CoreError::SignedOut),
            200..=499 => Ok((status, answer)),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    // Tally: invest_chat_threads, invest_chat_messages and
    // agent_suggestions (the Invest repo's 0002_invest.sql, 0005).
    #[cfg(feature = "tally")]
    fn fetch_tally(&self, access_token: &str) -> Result<crate::tally::ServerTally> {
        use crate::tally::{MESSAGES_KEPT, SUGGESTIONS_KEPT, ServerTally, THREADS_KEPT};
        let threads: Vec<crate::tally::ServerThread> = self.get(
            &format!(
                "/rest/v1/invest_chat_threads?select=id,title,closed_at,updated_at\
                 &order=updated_at.desc&limit={THREADS_KEPT}"
            ),
            access_token,
        )?;
        let messages = if threads.is_empty() {
            Vec::new()
        } else {
            let ids: Vec<String> = threads.iter().map(|t| query_value(&t.id)).collect();
            self.get(
                &format!(
                    "/rest/v1/invest_chat_messages?select=id,thread_id,role,content,action,\
                     action_undone,sources,feedback,created_at&thread_id=in.({})\
                     &order=created_at.desc&limit={MESSAGES_KEPT}",
                    ids.join(",")
                ),
                access_token,
            )?
        };
        Ok(ServerTally {
            threads,
            messages,
            suggestions: self.get(
                &format!(
                    "/rest/v1/agent_suggestions?select=id,kind,title,title_fr,payload,created_at\
                     &status=eq.pending&order=created_at.desc&limit={SUGGESTIONS_KEPT}"
                ),
                access_token,
            )?,
        })
    }

    #[cfg(feature = "tally")]
    fn fetch_thread(
        &self,
        access_token: &str,
        thread_id: &str,
    ) -> Result<(
        Option<crate::tally::ServerThread>,
        Vec<crate::tally::ServerMessage>,
    )> {
        let id = query_value(thread_id);
        let mut threads: Vec<crate::tally::ServerThread> = self.get(
            &format!(
                "/rest/v1/invest_chat_threads?select=id,title,closed_at,updated_at&id=eq.{id}"
            ),
            access_token,
        )?;
        let messages = self.get_created_uuid_pages(
            &format!(
                "/rest/v1/invest_chat_messages?select=id,thread_id,role,content,action,\
                 action_undone,sources,feedback,created_at&thread_id=eq.{id}"
            ),
            access_token,
        )?;
        Ok((threads.pop(), messages))
    }

    #[cfg(feature = "tally")]
    fn invest_ai(&self, access_token: &str, body: &Value) -> Result<(u16, Value)> {
        let resp = self
            .stream_agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/functions/v1/invest-ai", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("Accept", "application/json")
                .json(body),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        let answer = resp.json_value();
        match status {
            401 => Err(CoreError::SignedOut),
            403 if session_dead(&answer) => Err(CoreError::SignedOut),
            200..=499 => Ok((status, answer)),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    // The Charter: invest_charters and invest_decisions (the Invest
    // repo's 0023_charter.sql, 0024).
    #[cfg(feature = "charter")]
    fn fetch_charters(&self, access_token: &str) -> Result<crate::charter::ServerCharters> {
        use crate::charter::{DECISIONS_KEPT, ServerCharters};
        Ok(ServerCharters {
            charters: {
                let mut rows: Vec<crate::charter::ServerCharter> = self.get_created_uuid_pages(
                    "/rest/v1/invest_charters?select=id,version,status,body,change_reason,signed_at,\
                     signed_name,stress_edit,effective_at,confirmed_at,eval_state,eval_detail,\
                     last_evaluated_at,sync_revision,created_at",
                    access_token,
                )?;
                rows.sort_by(|a, b| b.version.cmp(&a.version).then_with(|| b.id.cmp(&a.id)));
                rows
            },
            decisions: self.get(
                &format!(
                    "/rest/v1/invest_decisions?select=id,kind,what,why,expected,check_at,outcome,\
                     outcome_note,created_at&order=created_at.desc&limit={DECISIONS_KEPT}"
                ),
                access_token,
            )?,
        })
    }

    #[cfg(feature = "news")]
    fn fetch_news(
        &self,
        access_token: &str,
        symbols: &[String],
    ) -> Result<crate::news::ServerNews> {
        use crate::news::{HEADLINES_KEPT, ServerNews};
        // A watched/held scope can be thousands of symbols. Post it to the
        // server-side read instead of encoding it in a URL; the server then
        // returns the one global newest-first slice the replacement cache
        // keeps. RLS on the underlying table still applies inside the RPC.
        let answer = self.rpc(
            access_token,
            "invest_market_news_latest",
            &json!({
                "p_symbols": symbols,
                "p_limit": HEADLINES_KEPT,
            }),
        )?;
        let headlines =
            serde_json::from_value(answer).map_err(|_| CoreError::Server("bad_response".into()))?;
        Ok(ServerNews {
            headlines,
            mutes: self.get_created_key_pages(
                "/rest/v1/invest_news_source_mutes?select=source,created_at",
                access_token,
                "source",
                |_| true,
            )?,
        })
    }

    #[cfg(feature = "news")]
    fn put_news_mute(&self, access_token: &str, user_id: &str, source: &str) -> Result<()> {
        let (status, body) = self.write(
            false,
            "/rest/v1/invest_news_source_mutes?on_conflict=user_id,source",
            access_token,
            &json!({ "user_id": user_id, "source": source }),
            Some("resolution=ignore-duplicates,return=minimal"),
        )?;
        write_status_any(status, &body)
    }

    #[cfg(feature = "news")]
    fn delete_news_mute(&self, access_token: &str, user_id: &str, source: &str) -> Result<()> {
        self.delete_where(
            access_token,
            &format!(
                "/rest/v1/invest_news_source_mutes?user_id=eq.{}&source=eq.{}",
                query_value(user_id),
                query_value(source)
            ),
        )
    }

    #[cfg(feature = "tally")]
    fn dismiss_suggestion(&self, access_token: &str, id: &str) -> Result<()> {
        let resolved = time::OffsetDateTime::now_utc()
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap_or_default();
        let (code, body) = self.write(
            true,
            &format!(
                "/rest/v1/agent_suggestions?id=eq.{}&status=eq.pending",
                query_value(id)
            ),
            access_token,
            &json!({ "status": "dismissed", "resolved_at": resolved }),
            Some("return=minimal"),
        )?;
        write_status_any(code, &body)
    }

    // Memories: the table and functions of docs/specs/memory/invest.sql
    // (or wellness.sql, by the backend's domain).

    #[cfg(feature = "memory")]
    #[allow(clippy::too_many_lines)] // one match keeps each operation's wire shape beside its path
    fn push_memory(
        &self,
        access_token: &str,
        op: &crate::memory::MemoryOp,
    ) -> Result<Option<crate::memory::MemoryReceipt>> {
        use crate::memory::MemoryOp;
        let prefix = memory_prefix(self.domain());
        let apply = format!("/rest/v1/rpc/{prefix}_memory_v2_apply");
        let ((status, body), versioned) = match op {
            MemoryOp::Create {
                id,
                fields,
                operation_id,
                expected_epoch,
                allow,
            } => (
                self.write(
                    false,
                    &format!("/rest/v1/rpc/{prefix}_memory_v2_create"),
                    access_token,
                    &json!({
                        "p_operation_id": operation_id,
                        "p_memory_id": id,
                        "p_expected_epoch": expected_epoch,
                        "p_allow": allow,
                        "p_fields": fields,
                    }),
                    None,
                )?,
                true,
            ),
            MemoryOp::Patch {
                id,
                fields,
                operation_id: _,
            } => (
                self.write(
                    true,
                    &format!("/rest/v1/{prefix}_memory_items?id=eq.{id}"),
                    access_token,
                    fields,
                    Some("return=minimal"),
                )?,
                false,
            ),
            MemoryOp::Confirm {
                id,
                operation_id,
                expected_epoch,
                expected_revision,
                allow,
            } => (
                self.write(
                    false,
                    &apply,
                    access_token,
                    &json!({
                        "p_operation_id": operation_id,
                        "p_action": "confirm",
                        "p_memory_id": id,
                        "p_expected_epoch": expected_epoch,
                        "p_expected_revision": expected_revision,
                        "p_allow": allow,
                    }),
                    None,
                )?,
                true,
            ),
            MemoryOp::Consent {
                id,
                operation_id,
                expected_epoch,
                expected_revision,
                allow,
            } => (
                self.write(
                    false,
                    &apply,
                    access_token,
                    &json!({
                        "p_operation_id": operation_id,
                        "p_action": if *allow { "grant" } else { "withdraw" },
                        "p_memory_id": id,
                        "p_expected_epoch": if *allow { json!(expected_epoch) } else { Value::Null },
                        "p_expected_revision": if *allow {
                            expected_revision.map_or(Value::Null, |v| json!(v))
                        } else {
                            Value::Null
                        },
                        "p_allow": Value::Null,
                    }),
                    None,
                )?,
                true,
            ),
            MemoryOp::Delete { id, operation_id } => (
                self.write(
                    false,
                    &apply,
                    access_token,
                    &json!({
                        "p_operation_id": operation_id,
                        "p_action": "delete",
                        "p_memory_id": id,
                        "p_expected_epoch": Value::Null,
                        "p_expected_revision": Value::Null,
                        "p_allow": Value::Null,
                    }),
                    None,
                )?,
                true,
            ),
            MemoryOp::RevokeAll { operation_id, .. } => (
                self.write(
                    false,
                    &apply,
                    access_token,
                    &json!({
                        "p_operation_id": operation_id,
                        "p_action": "revoke_all",
                        "p_memory_id": Value::Null,
                        "p_expected_epoch": Value::Null,
                        "p_expected_revision": Value::Null,
                        "p_allow": Value::Null,
                    }),
                    None,
                )?,
                true,
            ),
        };
        if vault_absent(status, &body) {
            return Err(CoreError::Server(crate::remote::VAULT_ABSENT.into()));
        }
        match status {
            200..=299 => {
                if versioned {
                    serde_json::from_value(body)
                        .map(Some)
                        .map_err(|_| CoreError::Server("bad_response".into()))
                } else {
                    Ok(None)
                }
            }
            401 => Err(CoreError::SignedOut),
            400..=499 => Err(refusal(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        access_token: &str,
        since_seq: i64,
        limit: u32,
    ) -> Result<crate::memory::MemoryPull> {
        let prefix = memory_prefix(self.domain());
        let (status, state) = self.write(
            false,
            &format!("/rest/v1/rpc/{prefix}_memory_v2_state"),
            access_token,
            &json!({ "p_memory_id": Value::Null }),
            None,
        )?;
        if vault_absent(status, &state) {
            return Err(CoreError::Server(crate::remote::VAULT_ABSENT.into()));
        }
        let epoch = match status {
            200..=299 => {
                wire_i64(&state["epoch"]).ok_or_else(|| CoreError::Server("bad_response".into()))?
            }
            401 => return Err(CoreError::SignedOut),
            403 => return Err(forbidden(&state)),
            s => return Err(CoreError::Server(format!("http_{s}"))),
        };
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/rpc/{prefix}_memory_v2_changes"),
            access_token,
            &json!({ "since_seq": since_seq, "page": limit }),
            None,
        )?;
        if vault_absent(status, &body) {
            return Err(CoreError::Server(crate::remote::VAULT_ABSENT.into()));
        }
        match status {
            200..=299 => Ok(crate::memory::MemoryPull {
                epoch,
                rows: serde_json::from_value(body)
                    .map_err(|_| CoreError::Server("bad_response".into()))?,
            }),
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    // The journey switches: consent state on the member row. They are read
    // together, but each switch is written under its own server revision so
    // an unrelated consent decision cannot overwrite a newer one.

    #[cfg(feature = "journal")]
    fn fetch_journey_privacy(
        &self,
        access_token: &str,
    ) -> Result<Option<crate::account::ServerJourneyPrivacy>> {
        #[derive(Deserialize)]
        #[allow(clippy::struct_excessive_bools)] // four independent consent switches
        struct Row {
            journey_mood_chart: bool,
            journey_milestones: bool,
            journey_journal: bool,
            journey_patterns: bool,
        }
        #[derive(Deserialize)]
        struct StateRow {
            part: String,
            sync_revision: i64,
        }
        let rows: Vec<Row> = self.get(
            "/rest/v1/portal_members?select=journey_mood_chart,journey_milestones,journey_journal,journey_patterns&limit=1",
            access_token,
        )?;
        let states: Vec<StateRow> = self.get(
            "/rest/v1/portal_journey_privacy_states?select=part,sync_revision",
            access_token,
        )?;
        let mut revisions = crate::account::JourneyPrivacyRevisions::default();
        for state in states {
            match state.part.as_str() {
                "mood_chart" => revisions.mood_chart = Some(state.sync_revision),
                "milestones" => revisions.milestones = Some(state.sync_revision),
                "journal" => revisions.journal = Some(state.sync_revision),
                "patterns" => revisions.patterns = Some(state.sync_revision),
                _ => {}
            }
        }
        Ok(rows
            .into_iter()
            .next()
            .map(|r| crate::account::ServerJourneyPrivacy {
                privacy: crate::account::JourneyPrivacy {
                    mood_chart: r.journey_mood_chart,
                    milestones: r.journey_milestones,
                    journal: r.journey_journal,
                    patterns: r.journey_patterns,
                },
                revisions,
            }))
    }

    #[cfg(feature = "journal")]
    fn push_journey_privacy(
        &self,
        access_token: &str,
        part: &str,
        allowed: bool,
        operation_id: &str,
        base_revision: Option<i64>,
    ) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_journey_privacy_write",
            access_token,
            &json!({
                "p_operation_id": operation_id,
                "p_part": part,
                "p_allowed": allowed,
                "p_base_revision": base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    // Check-ins: Wellness's `portal_checkins`, unique on (user_id, day);
    // `user_id` defaults to the caller. A merge upsert writes only the
    // columns sent, so the day's mode stays as the member picked it.

    #[cfg(feature = "checkin")]
    fn push_checkin(
        &self,
        access_token: &str,
        checkin: &crate::checkin::CheckinPush,
    ) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_checkin_sync_write",
            access_token,
            &json!({
                "p_operation_id": checkin.operation_id,
                "p_day": checkin.day,
                "p_mood": checkin.mood,
                "p_energy": checkin.energy,
                "p_sensory_load": checkin.sensory_load,
                "p_mira_reads": checkin.mira_reads,
                "p_note": checkin.note,
                "p_base_revision": checkin.base_revision,
            }),
            None,
        )?;
        match status {
            200..=299 => {
                // As the web does after a save: index the note so Mira can
                // find it (an empty note withdraws it). Best effort: the
                // check-in is saved either way. A "Just me" check-in is
                // withdrawn instead, as an unshared journal page is: the
                // note stays on the server, Mira's access is what stops.
                // The column keeps the member's choice (`mira_reads`);
                // the action follows what Mira may read now
                // (`mira_may_read`: the choice, and the mood chart's
                // journey switch), so closing the chart withdraws the
                // check-in without rewriting the choice.
                if let Some(id) = body["checkin_id"].as_str() {
                    let _ = self.write(
                        false,
                        "/functions/v1/portal-embed",
                        access_token,
                        &json!({ "action": if checkin.mira_may_read { "index" } else { "revoke" }, "source_table": "portal_checkins", "source_id": id }),
                        None,
                    );
                }
                body["revision"]
                    .as_i64()
                    .ok_or_else(|| CoreError::Server("bad_response".into()))
            }
            401 => Err(CoreError::SignedOut),
            400..=499 => Err(refusal(error_code(&body))),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    // The field guide: `portal_guide_lines` (upsert by id) and
    // `portal_guide_sections` (upsert on user_id, section); the day's mode
    // on `portal_checkins`, alone.

    #[cfg(feature = "guide")]
    fn push_day_mode(
        &self,
        access_token: &str,
        day: &str,
        mode: Option<&str>,
        operation_id: &str,
        base_revision: Option<i64>,
    ) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_checkin_mode_write",
            access_token,
            &json!({
                "p_operation_id": operation_id,
                "p_day": day,
                "p_mode": mode,
                "p_base_revision": base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "guide")]
    fn push_guide_line(&self, access_token: &str, l: &crate::guide::GuideLinePush) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_guide_line_write",
            access_token,
            &json!({
                "p_operation_id": l.operation_id,
                "p_line_id": l.id,
                "p_section": l.section,
                "p_kind": l.kind,
                "p_body": l.body,
                "p_mode": l.mode,
                "p_sort_order": l.sort_order,
                "p_source": l.source,
                "p_affirmed_at": l.affirmed_at,
                "p_created_at": l.created_at,
                "p_archived_at": l.archived_at,
                "p_link_type": l.link_type,
                "p_link_ref": l.link_ref,
                "p_pair_id": l.pair_id,
                "p_provider_include": l.provider_include,
                "p_base_revision": l.base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "habits")]
    fn push_habit(&self, access_token: &str, h: &crate::habits::HabitPush) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_habit_sync_write",
            access_token,
            &json!({
                "p_operation_id": h.operation_id,
                "p_habit_id": h.id,
                "p_name": h.name,
                "p_small_version": h.small_version,
                "p_sort_order": h.sort_order,
                "p_created_at": h.created_at,
                "p_archived_at": h.archived_at,
                "p_base_revision": h.base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "habits")]
    fn push_habit_tick(
        &self,
        access_token: &str,
        tick: &crate::habits::HabitTickPush,
    ) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_habit_tick_write",
            access_token,
            &json!({
                "p_operation_id": tick.operation_id,
                "p_habit_id": tick.habit_id,
                "p_day": tick.day,
                "p_done": tick.done,
                "p_base_revision": tick.base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "habits")]
    fn fetch_habits(
        &self,
        access_token: &str,
        since: &str,
        conflicted_habits: &[String],
        conflicted_ticks: &[(String, String)],
    ) -> Result<(
        Vec<crate::habits::ServerHabit>,
        Vec<crate::habits::ServerHabitLog>,
    )> {
        let mut habits: Vec<crate::habits::ServerHabit> = self.get_uuid_pages(
            "/rest/v1/portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision",
            access_token,
        )?;
        for id in conflicted_habits {
            if habits.iter().any(|row| row.id == *id) {
                continue;
            }
            let mut targeted: Vec<crate::habits::ServerHabit> = self.get(
                &format!(
                    "/rest/v1/portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision&id=eq.{}",
                    query_value(id)
                ),
                access_token,
            )?;
            habits.append(&mut targeted);
        }
        let mut ticks: Vec<crate::habits::ServerHabitLog> = self.get_habit_tick_pages(
            &format!(
                "/rest/v1/portal_habit_log_states?select=habit_id,day,present,sync_revision&day=gte.{}",
                query_value(since)
            ),
            access_token,
        )?;
        for (habit_id, day) in conflicted_ticks {
            if !crate::habits::valid_day(day)
                || ticks
                    .iter()
                    .any(|row| row.habit_id == *habit_id && row.day == *day)
            {
                continue;
            }
            let mut targeted: Vec<crate::habits::ServerHabitLog> = self.get(
                &format!(
                    "/rest/v1/portal_habit_log_states?select=habit_id,day,present,sync_revision&habit_id=eq.{}&day=eq.{}",
                    query_value(habit_id),
                    query_value(day)
                ),
                access_token,
            )?;
            ticks.append(&mut targeted);
        }
        Ok((habits, ticks))
    }

    // Mira's voice: `portal-voice`, which takes its action in the query
    // and relays to the product's own speech service. Nothing is stored.

    #[cfg(feature = "voice")]
    fn voice_caps(&self, access_token: &str) -> Result<(bool, bool)> {
        let (status, body) = self.write(
            false,
            "/functions/v1/portal-voice?action=status",
            access_token,
            &json!({}),
            None,
        )?;
        voice_status(status, &body)?;
        Ok((
            body["stt"].as_bool().unwrap_or(false),
            body["tts"].as_bool().unwrap_or(false),
        ))
    }

    #[cfg(feature = "voice")]
    fn voice_status(&self, access_token: &str) -> Result<(bool, bool, String, String)> {
        let (status, body) = self.write(
            false,
            "/functions/v1/portal-voice?action=status",
            access_token,
            &json!({}),
            None,
        )?;
        voice_status(status, &body)?;
        let voice = |lang: &str| body["voices"][lang].as_str().unwrap_or_default().to_owned();
        Ok((
            body["stt"].as_bool().unwrap_or(false),
            body["tts"].as_bool().unwrap_or(false),
            voice("en"),
            voice("fr"),
        ))
    }

    #[cfg(feature = "voice")]
    fn transcribe(&self, access_token: &str, wav: &[u8], lang: &str) -> Result<String> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Post,
                    format!(
                        "{}/functions/v1/portal-voice?action=transcribe&lang={lang}",
                        self.base
                    ),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("Content-Type", "audio/wav")
                .bytes(wav),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        let body = resp.json_value();
        voice_status(status, &body)?;
        Ok(body["text"].as_str().unwrap_or_default().to_owned())
    }

    #[cfg(feature = "voice")]
    fn synthesize(&self, access_token: &str, text: &str, lang: &str) -> Result<Vec<u8>> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/functions/v1/portal-voice?action=speak", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .json(&json!({ "text": text, "lang": lang })),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        if (200..=299).contains(&status) {
            return resp
                .bytes(20 * 1024 * 1024)
                .map_err(|()| CoreError::Offline);
        }
        let body = resp.json_value();
        voice_status(status, &body)?;
        Err(CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "voice")]
    fn synthesize_with_permit_stream(
        &self,
        access_token: &str,
        text: &str,
        lang: &str,
        permit: &crate::voice::VoicePermit,
        on_chunk: &mut dyn FnMut(&[u8]) -> bool,
    ) -> Result<bool> {
        let mut request = json!({
            "text": text,
            "lang": lang,
            "voice": permit.voice,
            "permitId": permit.permit_id,
        });
        if permit.route == "parts" {
            request["format"] = json!("parts");
        }
        let resp = self
            .stream_agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/functions/v1/portal-voice?action=speak", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .json(&request),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        if !(200..=299).contains(&status) {
            let body = resp.json_value();
            voice_status(status, &body)?;
            return Err(CoreError::Server("bad_response".into()));
        }
        let mut read = resp.into_reader();
        let mut total = 0_usize;
        let mut chunk = [0_u8; 16 * 1024];
        loop {
            let n = read.read(&mut chunk).map_err(|_| CoreError::Offline)?;
            if n == 0 {
                return Ok(true);
            }
            total += n;
            if total > STREAMING_RESPONSE_BYTES as usize {
                return Err(CoreError::Offline);
            }
            if !on_chunk(&chunk[..n]) {
                return Ok(false);
            }
        }
    }

    #[cfg(any(
        feature = "practice",
        feature = "journal",
        feature = "mira",
        feature = "invest",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn call_function(&self, access_token: &str, name: &str, body: &Value) -> Result<Value> {
        let (status, answer) = self.write(
            false,
            &format!("/functions/v1/{name}"),
            access_token,
            body,
            None,
        )?;
        function_status(status, answer)
    }

    // The journal (`portal_journal_entries`), Your record
    // (`portal_health_items`) and the Sunday letter (`portal_mira_letters`).
    // `user_id` defaults to the caller on each.

    #[cfg(feature = "journal")]
    fn push_journal_entry(
        &self,
        access_token: &str,
        e: &crate::journal::JournalPush,
    ) -> Result<i64> {
        let embed = |action: &str| {
            // Best effort, as the web: the entry is saved either way, and
            // `portal-embed` checks the consent again before it indexes.
            let _ = self.write(
                false,
                "/functions/v1/portal-embed",
                access_token,
                &json!({ "action": action, "source_table": "portal_journal_entries",
                         "source_id": e.id }),
                None,
            );
        };
        if e.deleted {
            embed("revoke");
        }
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_journal_sync_write",
            access_token,
            &json!({
                "p_operation_id": e.operation_id,
                "p_entry_id": e.id,
                "p_body": e.body,
                "p_shared_at": e.shared_at,
                "p_created_at": e.created_at,
                "p_local_day": e.local_day,
                "p_deleted": e.deleted,
                "p_base_revision": e.base_revision,
            }),
            None,
        )?;
        write_status_any(status, &body)?;
        let server_revision = body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))?;
        if !e.deleted && e.embed {
            // The page keeps when it was shared (`shared_at`); the action
            // follows what Mira may read now (the choice, and the
            // journal's journey switch), so closing the journal withdraws
            // the page without rewriting when it was shared.
            embed(if e.mira_may_read { "index" } else { "revoke" });
        }
        Ok(server_revision)
    }

    #[cfg(feature = "journal")]
    fn fetch_journal(&self, access_token: &str) -> Result<Vec<crate::journal::ServerJournalEntry>> {
        self.get_uuid_pages(
            "/rest/v1/portal_journal_entries?select=id,body,shared_with_mira_at,created_at,\
             local_day,updated_at,sync_revision",
            access_token,
        )
    }

    #[cfg(feature = "journal")]
    fn push_record_item(&self, access_token: &str, i: &crate::record::RecordPush) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_record_sync_write",
            access_token,
            &json!({
                "p_operation_id": i.operation_id,
                "p_item_id": i.id,
                "p_kind": i.kind,
                "p_title": i.title,
                "p_note": i.note,
                "p_occurred_on": i.occurred_on,
                "p_mira_shared": i.mira_shared,
                "p_created_at": i.created_at,
                "p_deleted": i.deleted,
                "p_base_revision": i.base_revision,
            }),
            None,
        )?;
        write_status_any(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "journal")]
    fn fetch_record(&self, access_token: &str) -> Result<Vec<crate::record::ServerRecordItem>> {
        self.get_uuid_pages(
            "/rest/v1/portal_health_items?select=id,kind,title,detail,occurred_on,mira_shared,\
             created_at,sync_revision",
            access_token,
        )
    }

    #[cfg(feature = "journal")]
    fn fetch_letter(
        &self,
        access_token: &str,
        week_key: &str,
    ) -> Result<Option<crate::journal::ServerLetter>> {
        let rows: Vec<crate::journal::ServerLetter> = self.get(
            &format!(
                "/rest/v1/portal_mira_letters?select=week_key,lang,body,created_at&week_key=eq.{}",
                query_value(week_key)
            ),
            access_token,
        )?;
        Ok(rows.into_iter().next())
    }

    #[cfg(feature = "journal")]
    fn write_letter(&self, access_token: &str, lang: &str) -> Result<String> {
        let mut payload = json!({ "kind": "letter", "lang": lang });
        if let Some(zone) = mira_time_zone() {
            payload["timeZone"] = json!(zone);
        }
        let (status, body) = self.write(
            false,
            "/functions/v1/mira-chat",
            access_token,
            &payload,
            None,
        )?;
        match status {
            200..=299 => Ok(body["text"].as_str().unwrap_or_default().trim().to_owned()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("not_a_member".into())),
            429 => Err(CoreError::Rejected("rate_limited".into())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "journal")]
    fn save_letter(&self, access_token: &str, l: &crate::journal::ServerLetter) -> Result<()> {
        let (status, body) = self.write(
            false,
            "/rest/v1/portal_mira_letters?on_conflict=user_id,week_key",
            access_token,
            &json!({ "week_key": l.week_key, "lang": l.lang, "body": l.body }),
            Some("resolution=merge-duplicates,return=minimal"),
        )?;
        write_status_any(status, &body)
    }

    #[cfg(feature = "guide")]
    fn push_guide_section(
        &self,
        access_token: &str,
        section: &crate::guide::GuideSectionPush,
    ) -> Result<i64> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_guide_section_write",
            access_token,
            &json!({
                "p_operation_id": section.operation_id,
                "p_section": section.section,
                "p_mira_shared_at": section.mira_shared_at,
                "p_base_revision": section.base_revision,
            }),
            None,
        )?;
        write_status(status, &body)?;
        body["revision"]
            .as_i64()
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "guide")]
    fn fetch_guide(
        &self,
        access_token: &str,
        archived_ids: &[String],
    ) -> Result<(
        Vec<crate::guide::ServerGuideLine>,
        Vec<crate::guide::ServerGuideSection>,
    )> {
        let ids = archived_ids
            .iter()
            .filter(|id| {
                id.len() == 36
                    && id
                        .bytes()
                        .all(|byte| byte.is_ascii_hexdigit() || byte == b'-')
            })
            .map(String::as_str)
            .collect::<Vec<_>>();
        let visibility = if ids.is_empty() {
            "archived_at=is.null".to_owned()
        } else {
            format!("or=(archived_at.is.null,id.in.({}))", ids.join(","))
        };
        let path = format!(
            "/rest/v1/portal_guide_lines?select=id,section,kind,body,mode,sort_order,source,\
             affirmed_at,created_at,updated_at,archived_at,link_type,link_ref,pair_id,provider_include,sync_revision\
             &{visibility}"
        );
        let lines = self.get_uuid_pages(&path, access_token)?;
        let sections = self.get(
            "/rest/v1/portal_guide_sections?select=section,mira_shared_at,sync_revision",
            access_token,
        )?;
        Ok((lines, sections))
    }

    // Mira: Wellness's `portal_chat_threads` and `portal_chat_messages`
    // (owner RLS), and the `mira-chat` edge function, as the web calls them.

    // Exercises and paths: the catalogues (member reads) and the member's
    // own runs and enrolments (owner RLS).

    #[cfg(feature = "practice")]
    fn fetch_exercises(&self, access_token: &str) -> Result<Vec<crate::practice::Exercise>> {
        let mut exercises: Vec<crate::practice::Exercise> = self.get_uuid_pages(
            "/rest/v1/portal_exercises?select=id,slug,title,summary,steps,category",
            access_token,
        )?;
        exercises.sort_by(|a, b| a.category.cmp(&b.category).then_with(|| a.id.cmp(&b.id)));
        Ok(exercises)
    }

    #[cfg(feature = "practice")]
    fn fetch_paths(
        &self,
        access_token: &str,
    ) -> Result<(
        Vec<crate::practice::GrowthPath>,
        Vec<crate::practice::PathEnrollment>,
    )> {
        #[derive(Deserialize)]
        struct PathStepRow {
            path_id: String,
            position: u32,
            title: crate::practice::Bilingual,
            body: crate::practice::Bilingual,
            #[serde(default)]
            exercise_slug: Option<String>,
        }

        let path_values: Vec<Value> = self.get_uuid_pages(
            "/rest/v1/portal_paths?select=id,slug,title,summary,theme,created_at",
            access_token,
        )?;
        let mut keyed_paths = Vec::new();
        for value in path_values {
            let id = value
                .get("id")
                .and_then(Value::as_str)
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            let created_at = value
                .get("created_at")
                .and_then(Value::as_str)
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            if !rfc3339_cursor(created_at) {
                return Err(CoreError::Server("bad_response".into()));
            }
            keyed_paths.push((created_at.to_owned(), id.to_owned(), value));
        }
        keyed_paths.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
        let mut paths = Vec::new();
        for (_, _, value) in keyed_paths {
            paths.push(
                serde_json::from_value::<crate::practice::GrowthPath>(value)
                    .map_err(|_| CoreError::Server("bad_response".into()))?,
            );
        }

        let step_rows: Vec<PathStepRow> = self.get_uuid_pages(
            "/rest/v1/portal_path_steps?select=id,path_id,position,title,body,exercise_slug",
            access_token,
        )?;
        let mut steps_by_path: std::collections::HashMap<String, Vec<crate::practice::PathStep>> =
            std::collections::HashMap::new();
        for row in step_rows {
            if !uuid_cursor(&row.path_id) {
                return Err(CoreError::Server("bad_response".into()));
            }
            steps_by_path
                .entry(row.path_id)
                .or_default()
                .push(crate::practice::PathStep {
                    position: row.position,
                    title: row.title,
                    body: row.body,
                    exercise_slug: row.exercise_slug,
                });
        }
        for path in &mut paths {
            if let Some(steps) = steps_by_path.remove(&path.id) {
                path.steps = steps;
            }
        }

        let enrollments = self.get_path_enrollment_pages(
            "/rest/v1/portal_path_enrollments?select=id,path_id,status,done_positions,started_at,finished_at",
            access_token,
        )?;
        Ok((paths, enrollments))
    }

    #[cfg(any(feature = "practice", feature = "community"))]
    fn insert_row(&self, access_token: &str, table: &str, row: &Value) -> Result<String> {
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/{table}?select=id"),
            access_token,
            row,
            Some("return=representation"),
        )?;
        write_status_any(status, &body)?;
        body.get(0)
            .and_then(|r| r["id"].as_str())
            .map(str::to_owned)
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "practice")]
    fn write_path_step(
        &self,
        access_token: &str,
        enrollment_id: &str,
        position: u32,
        done: bool,
    ) -> Result<()> {
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/portal_path_step_write",
            access_token,
            &json!({
                "p_enrollment_id": enrollment_id,
                "p_position": position,
                "p_done": done,
            }),
            None,
        )?;
        write_status_any(status, &body)
    }

    #[cfg(feature = "practice")]
    fn update_row(&self, access_token: &str, table: &str, id: &str, fields: &Value) -> Result<()> {
        let (status, body) = self.write(
            true,
            &format!("/rest/v1/{table}?id=eq.{}", query_value(id)),
            access_token,
            fields,
            Some("return=minimal"),
        )?;
        write_status_any(status, &body)
    }

    // The community: reads under RLS, writes through `community-submit`
    // (and the few the web makes directly: joining, reporting, deleting).

    #[cfg(feature = "community")]
    fn fetch_community_me(
        &self,
        access_token: &str,
        member_id: &str,
    ) -> Result<crate::community::CommunityMe> {
        let id = query_value(member_id);
        let handles: Vec<Value> = self.get(
            &format!(
                "/rest/v1/community_handles?select=handle,status,accepted_adult_declaration&user_id=eq.{id}"
            ),
            access_token,
        )?;
        let standing: Vec<Value> = self.get(
            &format!("/rest/v1/member_standing?select=tier,muted_until,suspended&user_id=eq.{id}"),
            access_token,
        )?;
        let joined: Vec<Value> = self.get(
            &format!("/rest/v1/community_space_members?select=space_id&member_id=eq.{id}"),
            access_token,
        )?;
        let h = handles.first();
        let s = standing.first();
        let text = |v: Option<&Value>, k: &str| v.and_then(|v| v[k].as_str()).map(str::to_owned);
        let handle_status = text(h, "status").map(|status| {
            if status == "active"
                && h.and_then(|v| v["accepted_adult_declaration"].as_bool()) != Some(true)
            {
                // Beta handles made before the declaration must be affirmed
                // again; the joining screen shows the existing name for that.
                "adult_required".to_owned()
            } else {
                status
            }
        });
        Ok(crate::community::CommunityMe {
            handle: text(h, "handle"),
            handle_status,
            tier: text(s, "tier").unwrap_or_else(|| "new".into()),
            muted_until: text(s, "muted_until"),
            suspended: s.and_then(|s| s["suspended"].as_bool()).unwrap_or(false),
            joined: joined
                .iter()
                .filter_map(|j| j["space_id"].as_str().map(str::to_owned))
                .collect(),
        })
    }

    #[cfg(feature = "community")]
    fn fetch_spaces(&self, access_token: &str) -> Result<Vec<crate::community::Space>> {
        self.get(
            "/rest/v1/community_spaces?select=*&order=position",
            access_token,
        )
    }

    #[cfg(feature = "community")]
    fn set_space_joined(&self, access_token: &str, space_id: &str, joined: bool) -> Result<()> {
        if joined {
            let (status, body) = self.write(
                false,
                "/rest/v1/community_space_members",
                access_token,
                &json!({ "space_id": space_id }),
                Some("return=minimal"),
            )?;
            return write_status_any(status, &body);
        }
        self.delete_where(
            access_token,
            &format!(
                "/rest/v1/community_space_members?space_id=eq.{}",
                query_value(space_id)
            ),
        )
    }

    #[cfg(feature = "community")]
    fn fetch_topic_list(
        &self,
        access_token: &str,
    ) -> Result<Vec<crate::community::CommunityTopic>> {
        self.get(
            "/rest/v1/community_topics?select=key,name_en,name_fr,position&active=is.true&order=position",
            access_token,
        )
    }

    #[cfg(feature = "community")]
    fn fetch_for_you_pool(
        &self,
        access_token: &str,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        let mut args = pool_cursor_args(before)?;
        args["lim"] = json!(limit);
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/for_you_pool",
            access_token,
            &args,
            None,
        )?;
        if status != 200 {
            return Err(CoreError::Server(format!("pool_http_{status}")));
        }
        serde_json::from_value(body).map_err(|_| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "community")]
    fn fetch_following_pool(
        &self,
        access_token: &str,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        let mut args = pool_cursor_args(before)?;
        args["lim"] = json!(limit);
        let (status, body) = self.write(
            false,
            "/rest/v1/rpc/following_pool",
            access_token,
            &args,
            None,
        )?;
        if status != 200 {
            return Err(CoreError::Server(format!("pool_http_{status}")));
        }
        serde_json::from_value(body).map_err(|_| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "community")]
    fn fetch_posts(
        &self,
        access_token: &str,
        space_id: &str,
        parent: Option<&str>,
        before: Option<&str>,
        limit: u32,
    ) -> Result<Vec<crate::community::Post>> {
        const COLS: &str = "id,space_id,parent_id,handle_text,body,status,status_reason,is_bot,\
             is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on";
        let mut path = match parent {
            None => format!(
                "/rest/v1/community_posts?select={COLS}&space_id=eq.{}&parent_id=is.null\
                 &order=pinned.desc,published_at.desc.nullslast,id.desc&limit={limit}",
                query_value(space_id)
            ),
            Some(p) => format!(
                "/rest/v1/community_posts?select={COLS}&parent_id=eq.{}\
                 &order=created_at.desc&limit={limit}",
                query_value(p)
            ),
        };
        if let Some(b) = before {
            match parse_room_before(b) {
                Ok(RoomBefore::Timestamp(timestamp)) => {
                    path.push_str("&pinned=is.false");
                    path.push_str("&published_at=lt.");
                    path.push_str(&query_value(timestamp));
                }
                Ok(RoomBefore::Key {
                    published_at,
                    id,
                    pinned,
                }) => {
                    push_room_key_filter(&mut path, published_at, id, pinned);
                }
                Err(()) => return Err(CoreError::InvalidPost),
            }
        }
        self.get(&path, access_token)
    }

    #[cfg(feature = "community")]
    fn fetch_post(
        &self,
        access_token: &str,
        post_id: &str,
    ) -> Result<Option<crate::community::Post>> {
        let rows: Vec<crate::community::Post> = self.get(
            &format!(
                "/rest/v1/community_posts?select=id,space_id,parent_id,handle_text,body,status,\
                 status_reason,is_bot,is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on\
                 &id=eq.{}",
                query_value(post_id)
            ),
            access_token,
        )?;
        Ok(rows.into_iter().next())
    }

    #[cfg(any(
        feature = "practice",
        feature = "community",
        feature = "trades",
        feature = "news",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn rpc(&self, access_token: &str, name: &str, args: &Value) -> Result<Value> {
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/rpc/{name}"),
            access_token,
            args,
            None,
        )?;
        write_status_any(status, &body)?;
        Ok(body)
    }

    #[cfg(feature = "hr_workspace")]
    fn public_rpc(&self, name: &str, args: &Value) -> Result<Value> {
        let (status, body) = self.post(&format!("/rest/v1/rpc/{name}"), None, args)?;
        write_status_any(status, &body)?;
        Ok(body)
    }

    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "guide",
        feature = "journal",
        feature = "invest",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn get_rows(&self, access_token: &str, path: &str) -> Result<Value> {
        self.get(path, access_token)
    }

    #[cfg(any(
        feature = "community",
        feature = "mira",
        feature = "guide",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace",
        feature = "careers_core"
    ))]
    fn insert_member_row(&self, access_token: &str, table: &str, row: &Value) -> Result<()> {
        let (status, body) = self.write(
            false,
            &format!("/rest/v1/{table}"),
            access_token,
            row,
            Some("return=minimal"),
        )?;
        // Already there (blocked or reported twice) is done.
        if status == 409 {
            return Ok(());
        }
        write_status_any(status, &body)
    }

    #[cfg(feature = "community")]
    fn unblock(&self, access_token: &str, blocked_id: &str) -> Result<()> {
        self.delete_where(
            access_token,
            &format!(
                "/rest/v1/community_note_blocks?blocked_id=eq.{}",
                query_value(blocked_id)
            ),
        )
    }

    #[cfg(feature = "photo")]
    fn upload_photo(&self, access_token: &str, path: &str, jpeg: &[u8]) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/storage/v1/object/community-media/{path}", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("Content-Type", "image/jpeg")
                .bytes(jpeg),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        resp.discard();
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("forbidden".into())),
            413 => Err(CoreError::InvalidPhoto("size".into())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "hr_workspace")]
    fn upload_object(
        &self,
        access_token: &str,
        bucket: &str,
        path: &str,
        content_type: &str,
        bytes: &[u8],
    ) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/storage/v1/object/{bucket}/{path}", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("Content-Type", content_type)
                .header("x-upsert", "true")
                .bytes(bytes),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        resp.discard();
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("forbidden".into())),
            413 => Err(CoreError::Rejected("too_large".into())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "hr_workspace")]
    fn sign_object(
        &self,
        access_token: &str,
        bucket: &str,
        path: &str,
        seconds: u32,
    ) -> Result<String> {
        let (status, body) = self.write(
            false,
            &format!("/storage/v1/object/sign/{bucket}/{path}"),
            access_token,
            &json!({ "expiresIn": seconds }),
            None,
        )?;
        write_status_any(status, &body)?;
        body["signedURL"]
            .as_str()
            .map(|u| format!("{}/storage/v1{u}", self.base))
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "photo")]
    fn sign_photo(&self, access_token: &str, path: &str, seconds: u32) -> Result<String> {
        let (status, body) = self.write(
            false,
            &format!("/storage/v1/object/sign/community-media/{path}"),
            access_token,
            &json!({ "expiresIn": seconds }),
            None,
        )?;
        write_status_any(status, &body)?;
        body["signedURL"]
            .as_str()
            .map(|u| format!("{}/storage/v1{u}", self.base))
            .ok_or_else(|| CoreError::Server("bad_response".into()))
    }

    #[cfg(feature = "community")]
    fn search_posts(
        &self,
        access_token: &str,
        space_id: &str,
        pattern: &str,
    ) -> Result<Vec<crate::community::Post>> {
        // The web's searchRoom: the term in the query string (the one place
        // member words go in a URL; the server has no search function).
        self.get(
            &format!(
                "/rest/v1/community_posts?select=id,space_id,parent_id,handle_text,body,status,\
                 status_reason,is_bot,is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on\
                 &space_id=eq.{}&status=eq.published&body=ilike.%25{}%25&order=created_at.desc&limit=30",
                query_value(space_id),
                query_value(pattern)
            ),
            access_token,
        )
    }

    #[cfg(feature = "community")]
    fn community_submit(&self, access_token: &str, body: &Value) -> Result<Value> {
        let (status, v) = self.write(
            false,
            "/functions/v1/community-submit",
            access_token,
            body,
            None,
        )?;
        match status {
            200..=299 => Ok(v),
            401 => Err(CoreError::SignedOut),
            400..=499 => {
                let code = v["error"].as_str().unwrap_or("unknown");
                Err(CoreError::Rejected(match v["reason"].as_str() {
                    Some(r) if code == "handle_invalid" => format!("handle_invalid:{r}"),
                    _ => code.to_owned(),
                }))
            }
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "community")]
    fn delete_post(&self, access_token: &str, post_id: &str) -> Result<()> {
        self.delete_where(
            access_token,
            &format!("/rest/v1/community_posts?id=eq.{}", query_value(post_id)),
        )
    }

    #[cfg(feature = "community")]
    fn report_post(
        &self,
        access_token: &str,
        post_id: &str,
        reason: &str,
        note: Option<&str>,
    ) -> Result<()> {
        let (status, body) = self.write(
            false,
            "/rest/v1/community_reports",
            access_token,
            &json!({ "post_id": post_id, "reason": reason, "note": note }),
            Some("return=minimal"),
        )?;
        // Reported twice is still reported (unique per reporter and post).
        if status == 409 {
            return Ok(());
        }
        write_status_any(status, &body)
    }

    #[cfg(feature = "mira")]
    fn mira_greeting(&self, access_token: &str, lang: &str) -> Result<String> {
        let mut payload = json!({ "kind": "greeting", "lang": lang });
        if let Some(zone) = mira_time_zone() {
            payload["timeZone"] = json!(zone);
        }
        let (status, body) = self.write(
            false,
            "/functions/v1/mira-chat",
            access_token,
            &payload,
            None,
        )?;
        match status {
            200..=299 => Ok(body["text"].as_str().unwrap_or_default().trim().to_owned()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("not_a_member".into())),
            429 => Err(CoreError::Rejected("rate_limited".into())),
            s => Err(CoreError::Server(
                body["error"]
                    .as_str()
                    .map_or_else(|| format!("http_{s}"), str::to_owned),
            )),
        }
    }

    #[cfg(feature = "mira")]
    fn mira_checkin_reflection(
        &self,
        access_token: &str,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: &str,
        lang: &str,
    ) -> Result<String> {
        let mut payload = json!({
            "kind": "checkin_reflection",
            "lang": lang,
            "mood": mood,
            "energy": energy,
            "sensoryLoad": sensory_load,
            "note": note,
        });
        if let Some(zone) = mira_time_zone() {
            payload["timeZone"] = json!(zone);
        }
        let (status, body) = self.write(
            false,
            "/functions/v1/mira-chat",
            access_token,
            &payload,
            None,
        )?;
        match status {
            200..=299 => Ok(body["text"].as_str().unwrap_or_default().trim().to_owned()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("not_a_member".into())),
            429 => Err(CoreError::Rejected("rate_limited".into())),
            s => Err(CoreError::Server(
                body["error"]
                    .as_str()
                    .map_or_else(|| format!("http_{s}"), str::to_owned),
            )),
        }
    }

    #[cfg(feature = "mira")]
    fn mira_thread(&self, access_token: &str) -> Result<String> {
        #[derive(Deserialize)]
        struct Id {
            id: String,
        }
        let newest: Vec<Id> = self.get(
            "/rest/v1/portal_chat_threads?select=id&order=updated_at.desc&limit=1",
            access_token,
        )?;
        if let Some(t) = newest.into_iter().next() {
            return Ok(t.id);
        }
        let (status, body) = self.write(
            false,
            "/rest/v1/portal_chat_threads?select=id",
            access_token,
            &json!({ "title": "conversation" }),
            Some("return=representation"),
        )?;
        match status {
            200..=299 => body
                .get(0)
                .and_then(|r| r["id"].as_str())
                .map(str::to_owned)
                .ok_or_else(|| CoreError::Server("bad_response".into())),
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "mira")]
    fn mira_messages(
        &self,
        access_token: &str,
        thread_id: &str,
        limit: u32,
        before: Option<&str>,
    ) -> Result<Vec<crate::mira::ServerMiraMessage>> {
        let first_before = before
            .map(parse_backward_before)
            .transpose()
            .map_err(|()| CoreError::InvalidMessage)?;
        let wanted = limit as usize;
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        while rows.len() < wanted {
            let remaining = wanted - rows.len();
            let mut path = format!(
                "/rest/v1/portal_chat_messages?select=id,role,content,meta,created_at\
                 &thread_id=eq.{}&order=created_at.desc,id.desc&limit={remaining}",
                query_value(thread_id)
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                push_backward_key_filter(&mut path, created_at, id);
            } else {
                match first_before.as_ref() {
                    Some(BackwardBefore::Key { created_at, id }) => {
                        push_backward_key_filter(&mut path, created_at, id);
                    }
                    Some(BackwardBefore::Timestamp(b)) => {
                        path.push_str("&created_at=lt.");
                        path.push_str(&query_value(b));
                    }
                    None => {}
                }
            }
            let page: Vec<crate::mira::ServerMiraMessage> = self.get(&path, access_token)?;
            if page.is_empty() {
                break;
            }
            for row in page {
                if !valid_backward_key(&row.created_at, &row.id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(row.id.clone())
                    || !backward_key_is_before(cursor.as_ref(), &row.created_at, &row.id)
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((row.created_at.clone(), row.id.clone()));
                rows.push(row);
                if rows.len() == wanted {
                    break;
                }
            }
        }
        Ok(rows)
    }

    #[cfg(feature = "mira")]
    #[allow(clippy::too_many_arguments)] // the turn's parts, sent as one request
    fn mira_send(
        &self,
        access_token: &str,
        thread_id: &str,
        message: &str,
        images: &[String],
        lang: &str,
        report: &mut crate::mira::SendReport,
        on_event: &mut dyn FnMut(crate::mira::MiraEvent) -> bool,
    ) -> Result<crate::mira::SendEnd> {
        let mut body = json!({
            "kind": "chat",
            "lang": lang,
            "threadId": thread_id,
            "message": message,
        });
        if let Some(zone) = mira_time_zone() {
            body["timeZone"] = json!(zone);
        }
        if !images.is_empty() {
            body["images"] = json!(images);
        }
        let resp = self
            .stream_agent
            .send(
                Request::new(
                    Method::Post,
                    format!("{}/functions/v1/mira-chat", self.base),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}"))
                .header("Accept", "text/event-stream")
                .json(&body),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        if let Some(id) = resp.header("x-mira-member-id").filter(|v| !v.is_empty()) {
            report.member_id = Some(id.to_owned());
        }
        if !(200..=299).contains(&status) {
            let body = resp.json_value();
            let code = body["error"].as_str().unwrap_or_default().to_owned();
            return Err(match status {
                401 => CoreError::SignedOut,
                403 => CoreError::Rejected("not_a_member".into()),
                404 => CoreError::Rejected("thread_not_found".into()),
                429 => CoreError::Rejected("rate_limited".into()),
                _ if !code.is_empty() => CoreError::Server(code),
                s => CoreError::Server(format!("http_{s}")),
            });
        }
        let mut read = resp.into_reader();
        crate::mira::run_stream(&mut read, report, on_event)
    }

    #[cfg(feature = "mira")]
    fn mira_delete_message(&self, access_token: &str, message_id: &str) -> Result<()> {
        let resp = self
            .agent
            .send(
                Request::new(
                    Method::Delete,
                    format!(
                        "{}/rest/v1/portal_chat_messages?id=eq.{}",
                        self.base,
                        query_value(message_id)
                    ),
                )
                .header("apikey", &self.anon_key)
                .header("Authorization", format!("Bearer {access_token}")),
            )
            .map_err(|()| CoreError::Offline)?;
        let status = resp.status;
        resp.discard();
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            403 => Err(CoreError::Rejected("forbidden".into())),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "mira")]
    fn mira_message_meta(&self, access_token: &str, message_id: &str) -> Result<Value> {
        let rows: Vec<Value> = self.get(
            &format!(
                "/rest/v1/portal_chat_messages?select=meta&id=eq.{}",
                query_value(message_id)
            ),
            access_token,
        )?;
        rows.into_iter()
            .next()
            .map(|r| r["meta"].clone())
            .ok_or(CoreError::InvalidMessage)
    }

    #[cfg(feature = "mira")]
    fn mira_set_meta(&self, access_token: &str, message_id: &str, meta: &Value) -> Result<()> {
        let (status, body) = self.write(
            true,
            &format!(
                "/rest/v1/portal_chat_messages?id=eq.{}",
                query_value(message_id)
            ),
            access_token,
            &json!({ "meta": meta }),
            Some("return=minimal"),
        )?;
        match status {
            200..=299 => Ok(()),
            401 => Err(CoreError::SignedOut),
            403 => Err(forbidden(&body)),
            s => Err(CoreError::Server(format!("http_{s}"))),
        }
    }

    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        access_token: &str,
        limit: u32,
        conflicted_days: &[String],
    ) -> Result<(
        Vec<crate::checkin::ServerCheckin>,
        Vec<crate::checkin::ServerCheckinState>,
    )> {
        let mut rows: Vec<crate::checkin::ServerCheckin> = self.get(
            &format!(
                "/rest/v1/portal_checkins?select=day,mood,energy,sensory_load,mira_reads,note,day_mode,updated_at&order=day.desc&limit={limit}"
            ),
            access_token,
        )?;
        let mut states: Vec<crate::checkin::ServerCheckinState> = self.get(
            &format!(
                "/rest/v1/portal_checkin_sync_states?select=day,content_revision,mode_revision&order=day.desc&limit={limit}"
            ),
            access_token,
        )?;
        let conflicted_days = conflicted_days
            .iter()
            .filter(|day| crate::checkin::valid_day(day))
            .map(String::as_str)
            .collect::<Vec<_>>();
        let missing_rows = conflicted_days
            .iter()
            .filter(|day| !rows.iter().any(|row| row.day == **day))
            .map(|day| (*day).to_owned())
            .collect::<Vec<_>>();
        if !missing_rows.is_empty() {
            let mut extra_rows: Vec<crate::checkin::ServerCheckin> = self.get(
                &format!(
                    "/rest/v1/portal_checkins?select=day,mood,energy,sensory_load,mira_reads,note,day_mode,updated_at&day=in.({})",
                    missing_rows.join(",")
                ),
                access_token,
            )?;
            rows.append(&mut extra_rows);
        }
        let missing_states = conflicted_days
            .iter()
            .filter(|day| !states.iter().any(|state| state.day == **day))
            .map(|day| (*day).to_owned())
            .collect::<Vec<_>>();
        if !missing_states.is_empty() {
            let mut extra_states: Vec<crate::checkin::ServerCheckinState> = self.get(
                &format!(
                    "/rest/v1/portal_checkin_sync_states?select=day,content_revision,mode_revision&day=in.({})",
                    missing_states.join(",")
                ),
                access_token,
            )?;
            states.append(&mut extra_states);
        }
        Ok((rows, states))
    }
}

/// An edge function's answer: through, signed out, refused, or a server
/// failure. A 4xx is refused with the function's own code when its body
/// names one (`not_in_tier`, `not_a_member`, `ai_usage_limit`, …): the
/// first of `error_code`, `error` and `code` that is a code, not a
/// sentence, since some functions put English for a log in `error` and the
/// code beside it. With no code, a 403 is `forbidden`, a 429
/// `rate_limited`, any other 4xx what the body holds.
#[cfg(any(
    feature = "practice",
    feature = "journal",
    feature = "mira",
    feature = "invest",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "shelf"
))]
pub(crate) fn function_status(status: u16, answer: Value) -> Result<Value> {
    match status {
        200..=299 => Ok(answer),
        401 => Err(CoreError::SignedOut),
        400..=499 => Err(CoreError::Rejected(function_code(&answer).unwrap_or_else(
            || match status {
                403 => "forbidden".into(),
                429 => "rate_limited".into(),
                _ => error_code(&answer),
            },
        ))),
        s => match function_code(&answer) {
            // Account erasure uses 502 for a post-commit storage failure:
            // exceptional, but a stable domain state the client must
            // recognize rather than treating as an opaque server fault.
            Some(code) if code == "delete_incomplete" => Err(CoreError::Rejected(code)),
            _ => Err(CoreError::Server(
                answer["error"]
                    .as_str()
                    .map_or_else(|| format!("http_{s}"), str::to_owned),
            )),
        },
    }
}

/// A function body's stable code, if it names one: `snake_case` ASCII, at
/// most 64 characters.
#[cfg(any(
    feature = "practice",
    feature = "journal",
    feature = "mira",
    feature = "invest",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "shelf"
))]
fn function_code(value: &Value) -> Option<String> {
    let is_code = |c: &&str| {
        (1..=64).contains(&c.len())
            && c.starts_with(|ch: char| ch.is_ascii_lowercase())
            && c.bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    };
    ["error_code", "error", "code"]
        .iter()
        .filter_map(|k| value.get(*k).and_then(Value::as_str))
        .find(is_code)
        .map(str::to_owned)
}

/// A member write's answer: through, signed out, refused with a stable
/// code, or a server failure worth retrying.
#[cfg(feature = "memory")]
fn wire_i64(v: &Value) -> Option<i64> {
    match v {
        Value::Number(n) => n.as_i64(),
        Value::String(s) => s.parse().ok(),
        _ => None,
    }
}

#[cfg(feature = "guide")]
fn write_status(status: u16, body: &Value) -> Result<()> {
    match status {
        200..=299 => Ok(()),
        401 => Err(CoreError::SignedOut),
        400..=499 => Err(refusal(error_code(body))),
        s => Err(CoreError::Server(format!("http_{s}"))),
    }
}

/// A member write's answer, for any feature.
#[cfg(any(
    feature = "journal",
    feature = "practice",
    feature = "community",
    feature = "mira",
    feature = "portfolio",
    feature = "checkups",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "shelf"
))]
fn write_status_any(status: u16, body: &Value) -> Result<()> {
    match status {
        200..=299 => Ok(()),
        401 => Err(CoreError::SignedOut),
        400..=499 => Err(refusal(error_code(body))),
        s => Err(CoreError::Server(format!("http_{s}"))),
    }
}

/// A value placed in a `PostgREST` query string. Percent-encodes everything
/// but unreserved characters, so a `+` in a time zone offset or punctuation
/// in a pagination tie-break survives.
fn query_value(v: &str) -> String {
    v.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                (b as char).to_string()
            }
            _ => format!("%{b:02X}"),
        })
        .collect()
}

/// Encodes one value inside `PostgREST`'s `or`/`and` logic tree. The tree is
/// parsed after one URL decode, so every value is quoted; its contents keep
/// ordinary single encoding and are then decoded as data.
pub(crate) fn logic_query_value(v: &str) -> String {
    format!("%22{}%22", query_value(v))
}

#[cfg(any(feature = "community", feature = "mira", feature = "press_workspace"))]
pub(crate) fn valid_backward_key(created_at: &str, id: &str) -> bool {
    rfc3339_cursor(created_at)
        && uuid::Uuid::parse_str(id).is_ok()
        && id.bytes().all(|byte| !byte.is_ascii_uppercase())
}

#[cfg(any(feature = "community", feature = "mira", feature = "press_workspace"))]
pub(crate) fn backward_key_is_before(
    previous: Option<&(String, String)>,
    created_at: &str,
    id: &str,
) -> bool {
    previous.is_none_or(|(created, key)| (created_at, id) < (created.as_str(), key.as_str()))
}

#[cfg(any(feature = "community", feature = "mira"))]
pub(crate) enum BackwardBefore<'a> {
    Timestamp(&'a str),
    Key { created_at: &'a str, id: &'a str },
}

#[cfg(any(feature = "community", feature = "mira"))]
pub(crate) fn parse_backward_before(before: &str) -> std::result::Result<BackwardBefore<'_>, ()> {
    if let Some((created_at, id)) = before.split_once('|') {
        if valid_backward_key(created_at, id) {
            Ok(BackwardBefore::Key { created_at, id })
        } else {
            Err(())
        }
    } else {
        Ok(BackwardBefore::Timestamp(before))
    }
}

#[cfg(feature = "community")]
pub(crate) enum RoomBefore<'a> {
    Timestamp(&'a str),
    Key {
        published_at: Option<&'a str>,
        id: &'a str,
        pinned: bool,
    },
}

#[cfg(feature = "community")]
fn valid_uuid_cursor(id: &str) -> bool {
    uuid::Uuid::parse_str(id).is_ok() && id.bytes().all(|byte| !byte.is_ascii_uppercase())
}

#[cfg(feature = "community")]
pub(crate) fn parse_room_before(before: &str) -> std::result::Result<RoomBefore<'_>, ()> {
    let parts: Vec<&str> = before.split('|').collect();
    match parts.as_slice() {
        [timestamp] => Ok(RoomBefore::Timestamp(timestamp)),
        [published_at, id] => {
            if valid_backward_key(published_at, id) {
                Ok(RoomBefore::Key {
                    published_at: Some(published_at),
                    id,
                    pinned: false,
                })
            } else {
                Err(())
            }
        }
        [published_at, id, pinned] => {
            let pinned = match *pinned {
                "true" => true,
                "false" => false,
                _ => return Err(()),
            };
            let valid = if published_at.is_empty() {
                valid_uuid_cursor(id)
            } else {
                valid_backward_key(published_at, id)
            };
            if valid {
                Ok(RoomBefore::Key {
                    published_at: (!published_at.is_empty()).then_some(*published_at),
                    id,
                    pinned,
                })
            } else {
                Err(())
            }
        }
        _ => Err(()),
    }
}

#[cfg(feature = "community")]
fn push_room_key_filter(path: &mut String, published_at: Option<&str>, id: &str, pinned: bool) {
    let pinned_text = if pinned { "true" } else { "false" };
    path.push_str("&or=(pinned.lt.");
    path.push_str(pinned_text);
    if let Some(published_at) = published_at {
        let timestamp = logic_query_value(published_at);
        let key = logic_query_value(id);
        path.push_str(",and(pinned.eq.");
        path.push_str(pinned_text);
        path.push_str(",published_at.lt.");
        path.push_str(&timestamp);
        path.push_str("),and(pinned.eq.");
        path.push_str(pinned_text);
        path.push_str(",published_at.is.null),and(pinned.eq.");
        path.push_str(pinned_text);
        path.push_str(",published_at.eq.");
        path.push_str(&timestamp);
        path.push_str(",id.lt.");
        path.push_str(&key);
        path.push_str("))");
    } else {
        path.push_str(",and(pinned.eq.");
        path.push_str(pinned_text);
        path.push_str(",published_at.is.null,id.lt.");
        path.push_str(&logic_query_value(id));
        path.push_str("))");
    }
}

#[cfg(feature = "community")]
fn pool_cursor_args(before: Option<&str>) -> Result<Value> {
    let mut args = json!({});
    if let Some(before) = before {
        match parse_backward_before(before) {
            Ok(BackwardBefore::Timestamp(timestamp)) => {
                args["p_before"] = json!(timestamp);
            }
            Ok(BackwardBefore::Key { created_at, id }) => {
                args["p_before"] = json!(created_at);
                args["p_before_id"] = json!(id);
            }
            Err(()) => return Err(CoreError::InvalidPost),
        }
    }
    Ok(args)
}

#[cfg(any(feature = "community", feature = "mira"))]
pub(crate) fn push_backward_key_filter(path: &mut String, created_at: &str, id: &str) {
    push_backward_key_filter_on(path, "created_at", created_at, id);
}

#[cfg(any(feature = "community", feature = "mira", feature = "press_workspace"))]
pub(crate) fn push_backward_key_filter_on(
    path: &mut String,
    time_column: &str,
    created_at: &str,
    id: &str,
) {
    path.push_str("&or=(");
    path.push_str(time_column);
    path.push_str(".lt.");
    path.push_str(&logic_query_value(created_at));
    path.push_str(",and(");
    path.push_str(time_column);
    path.push_str(".eq.");
    path.push_str(&logic_query_value(created_at));
    path.push_str(",id.lt.");
    path.push_str(&logic_query_value(id));
    path.push_str("))");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(any(
        feature = "community",
        feature = "memory",
        feature = "sentinel_workspace",
        feature = "trades",
        feature = "voice",
        feature = "shelf",
        feature = "journal",
        feature = "practice",
        feature = "mira"
    ))]
    fn serve_raw_once(
        status: u16,
        response: String,
        content_type: &'static str,
    ) -> (String, std::sync::mpsc::Receiver<(String, Value)>) {
        use std::io::Write as _;

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut bytes = Vec::new();
            let mut buf = [0; 4096];
            let (headers_end, content_length) = loop {
                let n = std::io::Read::read(&mut stream, &mut buf).unwrap();
                bytes.extend_from_slice(&buf[..n]);
                if let Some(end) = bytes.windows(4).position(|w| w == b"\r\n\r\n") {
                    let headers = String::from_utf8_lossy(&bytes[..end]).into_owned();
                    let len = headers
                        .lines()
                        .find_map(|line| {
                            line.to_ascii_lowercase()
                                .strip_prefix("content-length:")
                                .and_then(|v| v.trim().parse::<usize>().ok())
                        })
                        .unwrap_or(0);
                    if bytes.len() >= end + 4 + len {
                        break (end + 4, len);
                    }
                }
            };
            let request = String::from_utf8_lossy(&bytes[..headers_end]).into_owned();
            let body = serde_json::from_slice(&bytes[headers_end..headers_end + content_length])
                .unwrap_or(Value::Null);
            let reason = if status == 200 { "OK" } else { "Error" };
            write!(
                stream,
                "HTTP/1.1 {status} {reason}\r\ncontent-type: {content_type}\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{}",
                response.len(),
                response
            )
            .unwrap();
            tx.send((request, body)).unwrap();
        });
        (url, rx)
    }

    #[cfg(any(
        feature = "community",
        feature = "memory",
        feature = "sentinel_workspace",
        feature = "trades",
        feature = "voice",
        feature = "shelf",
        feature = "journal",
        feature = "practice",
        feature = "mira"
    ))]
    fn serve_once(
        status: u16,
        response: &Value,
    ) -> (String, std::sync::mpsc::Receiver<(String, Value)>) {
        serve_raw_once(status, response.to_string(), "application/json")
    }

    #[cfg(feature = "community")]
    #[test]
    fn room_thread_pages_use_a_full_pinned_published_id_keyset() {
        let (url, rx) = serve_once(200, &json!([]));
        let remote = Supabase::wellness(&url, "anon");
        let created = "2026-12-19T00:00:00Z";
        let id = "00000000-0000-4000-8000-00000000001f";
        let before = format!("{created}|{id}|true");

        let posts = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some(&before),
            30,
        )
        .unwrap();

        assert_eq!(posts.len(), 0);
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.contains("order=pinned.desc,published_at.desc.nullslast,id.desc"),
            "{request}"
        );
        assert!(!request.contains("pinned=is.false"), "{request}");
        assert!(request.contains("pinned.lt.true"), "{request}");
        assert!(
            request.contains("pinned.eq.true,published_at.lt.%222026-12-19T00%3A00%3A00Z%22"),
            "{request}"
        );
        assert!(
            request.contains("pinned.eq.true,published_at.is.null"),
            "{request}"
        );
        assert!(request.contains("pinned.eq.true,published_at.eq.%222026-12-19T00%3A00%3A00Z%22,id.lt.%2200000000-0000-4000-8000-00000000001f%22"), "{request}");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_legacy_composite_room_cursor_defaults_to_an_unpinned_boundary() {
        let (url, rx) = serve_once(200, &json!([]));
        let remote = Supabase::wellness(&url, "anon");
        let created = "2026-12-19T00:00:00Z";
        let id = "00000000-0000-4000-8000-00000000001f";
        let before = format!("{created}|{id}");

        let posts = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some(&before),
            30,
        )
        .unwrap();

        assert_eq!(posts.len(), 0);
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(request.contains("pinned.lt.false"), "{request}");
        assert!(
            request.contains("pinned.eq.false,published_at.lt."),
            "{request}"
        );
        assert!(!request.contains("pinned=is.false"), "{request}");
    }

    #[cfg(feature = "community")]
    #[test]
    fn an_unpublished_room_thread_cursor_keeps_null_timestamp_ordering() {
        let (url, rx) = serve_once(200, &json!([]));
        let remote = Supabase::wellness(&url, "anon");
        let id = "00000000-0000-4000-8000-00000000001f";
        let before = format!("|{id}|false");

        let posts = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some(&before),
            30,
        )
        .unwrap();

        assert_eq!(posts.len(), 0);
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(request.contains("pinned.eq.false,published_at.is.null,id.lt.%2200000000-0000-4000-8000-00000000001f%22"), "{request}");
        assert!(!request.contains("published_at.lt."), "{request}");
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_malformed_room_thread_cursor_is_refused_before_the_network() {
        let remote = Supabase::wellness("http://127.0.0.1:9", "anon");

        let error = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some("2026-12-19T00:00:00Z|not-a-uuid"),
            30,
        )
        .unwrap_err();

        assert!(matches!(error, CoreError::InvalidPost));

        let error = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some("2026-12-19T00:00:00Z|00000000-0000-4000-8000-00000000001f|sometimes"),
            30,
        )
        .unwrap_err();

        assert!(matches!(error, CoreError::InvalidPost));
    }

    #[cfg(feature = "community")]
    #[test]
    fn a_legacy_room_thread_timestamp_keeps_timestamp_only_semantics() {
        let (url, rx) = serve_once(200, &json!([]));
        let remote = Supabase::wellness(&url, "anon");

        let posts = crate::remote::Remote::fetch_posts(
            &remote,
            "token",
            "space-1",
            None,
            Some("2026-12-19T00:00:00Z"),
            30,
        )
        .unwrap();

        assert_eq!(posts.len(), 0);
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.contains("published_at=lt.2026-12-19T00%3A00%3A00Z"),
            "{request}"
        );
        assert!(!request.contains("or=(published_at.lt."), "{request}");
    }

    #[cfg(feature = "community")]
    #[test]
    fn feed_pools_send_a_composite_published_id_cursor() {
        for following in [true, false] {
            let (url, rx) = serve_once(200, &json!([]));
            let remote = Supabase::wellness(&url, "anon");
            let created = "2026-12-19T00:00:00Z";
            let id = "00000000-0000-4000-8000-00000000001f";
            let before = format!("{created}|{id}");

            let posts = if following {
                crate::remote::Remote::fetch_following_pool(&remote, "token", Some(&before), 30)
            } else {
                crate::remote::Remote::fetch_for_you_pool(&remote, "token", Some(&before), 30)
            }
            .unwrap();

            assert_eq!(posts.len(), 0);
            let (_, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
            assert_eq!(body["lim"], json!(30));
            assert_eq!(body["p_before"], json!(created));
            assert_eq!(body["p_before_id"], json!(id));
        }
    }

    #[cfg(feature = "community")]
    #[test]
    fn malformed_feed_pool_cursors_are_refused_before_the_network() {
        let remote = Supabase::wellness("http://127.0.0.1:9", "anon");
        let before = "2026-12-19T00:00:00Z|not-a-uuid";

        for following in [true, false] {
            let error = if following {
                crate::remote::Remote::fetch_following_pool(&remote, "token", Some(before), 30)
            } else {
                crate::remote::Remote::fetch_for_you_pool(&remote, "token", Some(before), 30)
            }
            .unwrap_err();

            assert!(matches!(error, CoreError::InvalidPost));
        }
    }

    #[cfg(feature = "community")]
    #[test]
    fn legacy_feed_pool_timestamps_keep_timestamp_only_semantics() {
        let (url, rx) = serve_once(200, &json!([]));
        let remote = Supabase::wellness(&url, "anon");
        let created = "2026-12-19T00:00:00Z";

        let posts =
            crate::remote::Remote::fetch_following_pool(&remote, "token", Some(created), 30)
                .unwrap();

        assert_eq!(posts.len(), 0);
        let (_, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(body["p_before"], json!(created));
        assert!(body.get("p_before_id").is_none());
    }

    #[cfg(any(
        feature = "habits",
        feature = "journal",
        feature = "practice",
        feature = "trades",
        feature = "checkups",
        feature = "mira"
    ))]
    fn serve_pages(pages: Vec<Value>) -> (String, std::sync::mpsc::Receiver<(String, Value)>) {
        use std::io::Write as _;

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            for response in pages {
                let (mut stream, _) = listener.accept().unwrap();
                let mut bytes = Vec::new();
                let mut buf = [0; 4096];
                let headers_end = loop {
                    let n = std::io::Read::read(&mut stream, &mut buf).unwrap();
                    bytes.extend_from_slice(&buf[..n]);
                    if let Some(end) = bytes.windows(4).position(|w| w == b"\r\n\r\n") {
                        break end + 4;
                    }
                };
                let request = String::from_utf8_lossy(&bytes[..headers_end]).into_owned();
                let content_length = request
                    .lines()
                    .find_map(|line| {
                        let (name, value) = line.split_once(':')?;
                        name.eq_ignore_ascii_case("content-length")
                            .then(|| value.trim().parse::<usize>().ok())
                            .flatten()
                    })
                    .unwrap_or(0);
                while bytes.len() < headers_end + content_length {
                    let n = std::io::Read::read(&mut stream, &mut buf).unwrap();
                    if n == 0 {
                        break;
                    }
                    bytes.extend_from_slice(&buf[..n]);
                }
                let body = serde_json::from_slice(&bytes[headers_end..]).unwrap_or(Value::Null);
                let raw = response.to_string();
                write!(
                    stream,
                    "HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{}",
                    raw.len(),
                    raw
                )
                .unwrap();
                tx.send((request, body)).unwrap();
            }
        });
        (url, rx)
    }

    #[cfg(feature = "journal")]
    fn journal_page_row(id: &str, body: &str) -> Value {
        json!({
            "id": id,
            "body": body,
            "shared_with_mira_at": null,
            "created_at": "2026-01-01T00:00:00Z",
            "local_day": "2026-01-01",
            "updated_at": "2026-01-01T00:00:00Z",
            "sync_revision": 1,
        })
    }

    #[cfg(feature = "mira")]
    #[test]
    fn mira_message_pages_read_past_a_lower_transport_cap() {
        let row = |index: usize| {
            json!({
                "id": format!("00000000-0000-4000-8000-{index:012x}"),
                "role": if index.is_multiple_of(2) { "member" } else { "mira" },
                "content": format!("message {index}"),
                "meta": {},
                "created_at": format!(
                    "2026-12-20T{:02}:{:02}:00Z",
                    (index / 2) / 60,
                    (index / 2) % 60
                ),
            })
        };
        let first: Vec<_> = (11..51).rev().map(row).collect();
        let second: Vec<_> = (0..11).rev().map(row).collect();
        let (url, rx) = serve_pages(vec![json!(first), json!(second), json!([])]);
        let remote = Supabase::wellness(&url, "anon");

        let rows = remote.mira_messages("token", "t1", 51, None).unwrap();

        assert_eq!(rows.len(), 51);
        let (first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (second_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(first_request.contains("&limit=51"), "{first_request}");
        assert!(
            second_request.contains("&or=(created_at.lt."),
            "{second_request}"
        );
        assert!(second_request.contains("id.lt."), "{second_request}");
        assert!(
            first_request.contains("order=created_at.desc,id.desc"),
            "{first_request}"
        );
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_composite_mira_before_cursor_includes_an_equal_timestamp_older_row() {
        let boundary = "2026-12-20T00:00:00Z|00000000-0000-4000-8000-000000000002";
        let older = json!({
            "id": "00000000-0000-4000-8000-000000000001",
            "role": "member",
            "content": "same-minute older row",
            "meta": {},
            "created_at": "2026-12-20T00:00:00Z",
        });
        let (url, rx) = serve_pages(vec![json!([older]), json!([])]);
        let remote = Supabase::wellness(&url, "anon");

        let rows = remote
            .mira_messages("token", "t1", 51, Some(boundary))
            .unwrap();

        assert_eq!(rows.len(), 1);
        let (first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(
            first_request.contains("&or=(created_at.lt."),
            "{first_request}"
        );
        assert!(first_request.contains("id.lt."), "{first_request}");
        assert!(
            !first_request.contains("&created_at=lt."),
            "{first_request}"
        );
    }

    #[cfg(feature = "mira")]
    #[test]
    fn a_malformed_composite_mira_before_cursor_is_rejected() {
        let remote = Supabase::wellness("http://127.0.0.1:1", "anon");

        let Err(CoreError::InvalidMessage) =
            remote.mira_messages("token", "t1", 51, Some("2026-12-20T00:00:00Z|not-a-uuid"))
        else {
            panic!("malformed composite Mira cursor was not rejected")
        };
    }

    #[cfg(feature = "mira")]
    #[test]
    fn malformed_mira_pagination_evidence_fails_closed() {
        let (url, _rx) = serve_pages(vec![json!([{
            "id": "not-a-uuid",
            "role": "member",
            "content": "malformed",
            "meta": {},
            "created_at": "2026-12-20T00:00:00Z",
        }])]);
        let remote = Supabase::wellness(&url, "anon");

        let Err(CoreError::Server(failure)) = remote.mira_messages("token", "t1", 51, None) else {
            panic!("malformed Mira pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "mira")]
    #[test]
    fn noncanonical_mira_pagination_key_evidence_fails_closed() {
        let (url, _rx) = serve_pages(vec![json!([{
            "id": "00000000-0000-4000-8000-00000000000A",
            "role": "member",
            "content": "uppercase key evidence",
            "meta": {},
            "created_at": "2026-12-20T00:00:00Z",
        }])]);
        let remote = Supabase::wellness(&url, "anon");

        let Err(CoreError::Server(failure)) = remote.mira_messages("token", "t1", 51, None) else {
            panic!("noncanonical Mira pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[cfg(feature = "mira")]
    #[test]
    fn duplicated_mira_pagination_evidence_fails_closed() {
        let row = |created_at: &str| {
            json!({
                "id": "00000000-0000-4000-8000-000000000001",
                "role": "member",
                "content": "duplicated",
                "meta": {},
                "created_at": created_at,
            })
        };
        // Distinct tuples keep the descending-order guard from masking the
        // duplicate-id regression this test owns.
        let (url, _rx) = serve_pages(vec![
            json!([row("2026-12-20T00:01:00Z")]),
            json!([row("2026-12-20T00:00:00Z")]),
        ]);
        let remote = Supabase::wellness(&url, "anon");

        let Err(CoreError::Server(failure)) = remote.mira_messages("token", "t1", 51, None) else {
            panic!("duplicated Mira pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "mira")]
    #[test]
    fn out_of_order_mira_pagination_evidence_fails_closed() {
        let row = |id: &str, created_at: &str| {
            json!({
                "id": id,
                "role": "member",
                "content": "out of order",
                "meta": {},
                "created_at": created_at,
            })
        };
        let older = row(
            "00000000-0000-4000-8000-000000000001",
            "2026-12-20T00:00:00Z",
        );
        let newer = row(
            "00000000-0000-4000-8000-000000000002",
            "2026-12-20T00:01:00Z",
        );
        let (url, _rx) = serve_pages(vec![json!([older, newer])]);
        let remote = Supabase::wellness(&url, "anon");

        let Err(CoreError::Server(failure)) = remote.mira_messages("token", "t1", 51, None) else {
            panic!("out-of-order Mira pagination evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_uuid_member_collection_keyset_reads_until_an_empty_page() {
        let first = "00000000-0000-4000-8000-000000000001";
        let second = "00000000-0000-4000-8000-000000000002";
        let (url, rx) = serve_pages(vec![
            json!([journal_page_row(first, "first")]),
            json!([journal_page_row(second, "second")]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let rows = crate::remote::Remote::fetch_journal(&remote, "token").unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].id, first);
        assert_eq!(rows[1].id, second);
        let (first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (second_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (third_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(first_request.contains("&order=id.asc"), "{first_request}");
        assert!(!first_request.contains("&id=gt."), "{first_request}");
        let second_cursor = format!("&id=gt.{first}");
        let third_cursor = format!("&id=gt.{second}");
        assert!(second_request.contains(&second_cursor), "{second_request}");
        assert!(third_request.contains(&third_cursor), "{third_request}");
    }

    #[cfg(feature = "journal")]
    #[test]
    fn a_uuid_member_collection_fails_closed_on_a_duplicate_page_row() {
        let first = "00000000-0000-4000-8000-000000000001";
        let (url, _rx) = serve_pages(vec![
            json!([journal_page_row(first, "first")]),
            json!([journal_page_row(first, "duplicate")]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let error = crate::remote::Remote::fetch_journal(&remote, "token").unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_pagination"));
    }

    #[cfg(feature = "habits")]
    #[test]
    fn habit_tick_keyset_pages_advance_the_composite_key() {
        let habit = "00000000-0000-4000-8000-000000000001";
        let tick = |day: &str| {
            json!({
                "habit_id": habit,
                "day": day,
                "present": true,
                "sync_revision": 1,
            })
        };
        let (url, rx) = serve_pages(vec![
            json!([tick("2026-01-01")]),
            json!([tick("2026-01-02")]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let rows = remote
            .get_habit_tick_pages(
                "/rest/v1/portal_habit_log_states?select=habit_id,day,present,sync_revision",
                "token",
            )
            .unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[1].day, "2026-01-02");
        let (_first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (second_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (third_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let expected =
            format!("&or=(habit_id.gt.{habit},and(habit_id.eq.{habit},day.gt.2026-01-01))");
        assert!(second_request.contains(&expected), "{second_request}");
        assert!(
            third_request.contains("day.gt.2026-01-02"),
            "{third_request}"
        );
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_enrollment_keyset_pages_advance_the_composite_key() {
        let first = "00000000-0000-4000-8000-0000000000f1";
        let second = "00000000-0000-4000-8000-0000000000f2";
        let row = |id: &str, started_at: &str| {
            json!({
                "id": id,
                "path_id": "00000000-0000-4000-8000-0000000000a1",
                "status": "finished",
                "done_positions": [],
                "started_at": started_at,
                "finished_at": "2026-01-02T00:00:00+00:00",
            })
        };
        let first_started = "2026-01-02T00:00:00+00:00";
        let second_started = "2026-01-01T00:00:00+00:00";
        let (url, rx) = serve_pages(vec![
            json!([row(first, first_started)]),
            json!([row(second, second_started)]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let rows = remote
            .get_path_enrollment_pages(
                "/rest/v1/portal_path_enrollments?select=id,path_id,status,done_positions,started_at,finished_at",
                "token",
            )
            .unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].id, first);
        assert_eq!(rows[1].id, second);
        let (first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (second_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (third_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(
            first_request.contains("&order=started_at.desc,id.desc"),
            "{first_request}"
        );
        assert!(!first_request.contains("started_at.lt."), "{first_request}");
        let cursor = query_value(first_started);
        let expected =
            format!("&or=(started_at.lt.{cursor},and(started_at.eq.{cursor},id.lt.{first}))");
        assert!(second_request.contains(&expected), "{second_request}");
        assert!(
            third_request.contains(&format!("id.lt.{second}")),
            "{third_request}"
        );
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_enrollment_keyset_pages_fail_closed_on_a_duplicate_row() {
        let id = "00000000-0000-4000-8000-0000000000f1";
        let row = json!({
            "id": id,
            "path_id": "00000000-0000-4000-8000-0000000000a1",
            "status": "finished",
            "done_positions": [],
            "started_at": "2026-01-01T00:00:00+00:00",
            "finished_at": "2026-01-02T00:00:00+00:00",
        });
        let (url, _rx) = serve_pages(vec![json!([row.clone()]), json!([row])]);
        let remote = Supabase::wellness(&url, "anon");
        let error = remote
            .get_path_enrollment_pages(
                "/rest/v1/portal_path_enrollments?select=id,path_id,status,done_positions,started_at,finished_at",
                "token",
            )
            .unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_pagination"));
    }

    #[cfg(feature = "portfolio")]
    fn position_page_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "account_id": "00000000-0000-4000-8000-0000000000a1",
            "asset_class": "etf",
            "symbol": "CAP",
            "quantity": "1",
            "avg_cost": "1",
            "currency": "CAD",
            "target_weight_pct": null,
            "last_price": null,
            "created_at": created_at,
        })
    }

    #[cfg(feature = "tally")]
    fn tally_message_row(id: &str, thread_id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "thread_id": thread_id,
            "role": "user",
            "content": "message",
            "action": null,
            "action_undone": false,
            "sources": null,
            "feedback": null,
            "created_at": created_at,
        })
    }

    #[cfg(feature = "tally")]
    #[test]
    fn a_tally_thread_keyset_reads_every_message_in_creation_order() {
        let thread = "00000000-0000-4000-8000-0000000000a1";
        let first = "00000000-0000-4000-8000-0000000000c1";
        let second = "00000000-0000-4000-8000-0000000000c2";
        let created_at = "2026-01-01T00:00:00+00:00";
        let (url, rx) = serve_pages(vec![
            json!([{
                "id": thread,
                "title": "thread",
                "closed_at": null,
                "updated_at": created_at,
            }]),
            json!([tally_message_row(first, thread, created_at)]),
            json!([tally_message_row(second, thread, created_at)]),
            json!([]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let (thread_row, messages) =
            crate::remote::Remote::fetch_thread(&remote, "token", thread).unwrap();
        assert_eq!(thread_row.map(|row| row.id).as_deref(), Some(thread));
        assert_eq!(
            messages
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        let requests: Vec<String> = (0..4)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        assert!(
            requests[1].contains("&order=created_at.asc,id.asc"),
            "{}",
            requests[1]
        );
        assert!(
            !requests[1].contains("&or=(created_at.gt."),
            "{}",
            requests[1]
        );
        let cursor = logic_query_value(created_at);
        let first_cursor =
            format!("&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},id.gt.%22{first}%22))");
        let second_cursor = format!(
            "&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},id.gt.%22{second}%22))"
        );
        assert!(requests[2].contains(&first_cursor), "{}", requests[2]);
        assert!(requests[3].contains(&second_cursor), "{}", requests[3]);
    }

    #[cfg(feature = "news")]
    #[test]
    fn created_key_pages_read_every_text_keyed_row_in_creation_order() {
        let created_at = "2026-01-01T00:00:00+00:00";
        let first = json!({"source": "A source", "created_at": created_at});
        let second = json!({"source": "B/source+,/", "created_at": created_at});
        let (url, rx) = serve_pages(vec![
            json!([first.clone()]),
            json!([second.clone()]),
            json!([]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let rows: Vec<Value> = remote
            .get_created_key_pages(
                "/rest/v1/invest_news_source_mutes?select=source,created_at",
                "token",
                "source",
                |_| true,
            )
            .unwrap();
        assert_eq!(rows, vec![first, second]);
        let requests: Vec<String> = (0..3)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        assert!(
            requests[0].contains("&order=created_at.asc,source.asc"),
            "{}",
            requests[0]
        );
        let cursor = logic_query_value(created_at);
        let first_cursor = format!(
            "&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},source.gt.%22A%20source%22))"
        );
        let second_cursor = format!(
            "&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},source.gt.%22B%2Fsource%2B%2C%2F%22))"
        );
        assert!(requests[1].contains(&first_cursor), "{}", requests[1]);
        assert!(requests[2].contains(&second_cursor), "{}", requests[2]);
    }

    #[cfg(feature = "news")]
    #[test]
    fn news_symbols_are_posted_to_the_server_side_latest_read() {
        let symbols: Vec<String> = (0..6000)
            .map(|index| format!("N{index:05}"))
            .chain(std::iter::once("ZZZTARGET".to_owned()))
            .collect();
        let headline = json!({
            "id": "ffffffff-0000-4000-8000-000000000121",
            "symbol": "ZZZTARGET",
            "title": "Target company announces a contract",
            "url": "https://example.test/news/target",
            "source": "Fixture",
            "published_at": "2026-12-23T10:21:00+00:00",
            "via_theme": null,
            "kind": "event",
        });
        let (url, rx) = serve_pages(vec![json!([headline]), json!([])]);
        let remote = Supabase::new(&url, "anon");
        let news = crate::remote::Remote::fetch_news(&remote, "token", &symbols).unwrap();
        assert_eq!(news.headlines.len(), 1);
        assert_eq!(news.headlines[0].symbol, "ZZZTARGET");
        let (request, body) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /rest/v1/rpc/invest_market_news_latest"),
            "{request}"
        );
        assert!(!request.contains("invest_market_news?"), "{request}");
        assert_eq!(body["p_limit"], json!(100));
        assert_eq!(body["p_symbols"].as_array().unwrap().len(), 6001);
        assert_eq!(body["p_symbols"][6000], json!("ZZZTARGET"));
        let (mutes_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(
            mutes_request.starts_with("GET /rest/v1/invest_news_source_mutes"),
            "{mutes_request}"
        );
    }

    #[cfg(feature = "portfolio")]
    fn price_mark_row(symbol: &str) -> Value {
        json!({
            "asset_class": "equity",
            "symbol": symbol,
            "source": "feed",
            "price": "20",
            "currency": "CAD",
            "quote_name": null,
            "as_of": "2026-01-01T00:00:00+00:00",
        })
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn market_price_marks_read_in_bounded_symbol_chunks() {
        let symbols: Vec<String> = (0..=(PRICE_SYMBOLS_PER_REQUEST * 2))
            .map(|index| format!("P{index:04}"))
            .collect();
        let refs: Vec<&str> = symbols.iter().map(String::as_str).collect();
        let (url, rx) = serve_pages(vec![
            json!([price_mark_row(&symbols[0])]),
            json!([price_mark_row(&symbols[PRICE_SYMBOLS_PER_REQUEST])]),
            json!([price_mark_row(&symbols[PRICE_SYMBOLS_PER_REQUEST * 2])]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let rows = remote.get_market_price_chunks(&refs, "token").unwrap();
        assert_eq!(rows.len(), 3);
        let requests: Vec<String> = (0..3)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        for (index, request) in requests.iter().enumerate() {
            let chunk = &symbols[index * PRICE_SYMBOLS_PER_REQUEST
                ..((index + 1) * PRICE_SYMBOLS_PER_REQUEST).min(symbols.len())];
            assert!(request.contains("symbol=in.("), "{request}");
            assert!(
                request.contains(&format!("%22{}%22", chunk[0])),
                "{request}"
            );
            assert!(
                request.contains(&format!("%22{}%22", chunk[chunk.len() - 1])),
                "{request}"
            );
            assert_eq!(request.matches("%22").count(), chunk.len() * 2, "{request}");
        }
    }

    #[cfg(feature = "portfolio")]
    #[test]
    fn positions_keyset_read_complete_in_creation_order() {
        let first = "00000000-0000-4000-8000-0000000000c1";
        let second = "00000000-0000-4000-8000-0000000000c2";
        let first_at = "2026-01-01T00:00:00+00:00";
        let (url, rx) = serve_pages(vec![
            json!([position_page_row(first, first_at)]),
            json!([position_page_row(second, "2026-01-02T00:00:00+00:00")]),
            json!([]),
            json!([]),
            json!([]),
            json!([]),
            json!([]),
            json!([]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let portfolio = crate::remote::Remote::fetch_portfolio(&remote, "token", 10).unwrap();
        assert_eq!(
            portfolio
                .positions
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        let requests: Vec<String> = (0..8)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        assert!(
            requests[0].contains("&order=created_at.asc,id.asc"),
            "{}",
            requests[0]
        );
        let cursor = logic_query_value(first_at);
        let expected =
            format!("&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},id.gt.%22{first}%22))");
        assert!(requests[1].contains(&expected), "{}", requests[1]);
    }

    #[cfg(feature = "checkups")]
    fn checkup_page_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "asset_class": "etf",
            "symbol": "CAP",
            "thesis": "cap thesis",
            "intent": "core",
            "status": "healthy",
            "created_at": created_at,
        })
    }

    #[cfg(feature = "checkups")]
    fn goal_page_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "title": "cap goal",
            "metric": "position_count",
            "op": "gte",
            "target": "1",
            "status": "on_track",
            "created_at": created_at,
        })
    }

    #[cfg(feature = "checkups")]
    fn topic_page_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "theme": "economy",
            "direction": "monitor",
            "symbols": [],
            "created_at": created_at,
        })
    }

    #[cfg(feature = "checkups")]
    fn rule_page_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "name": "cap rule",
            "enabled": false,
            "cadence": "manual",
            "rules": [],
            "scope": {"watchlist": true, "symbols": []},
            "created_at": created_at,
        })
    }

    #[cfg(feature = "checkups")]
    #[test]
    fn checkup_collections_keyset_read_complete_in_creation_order() {
        let first = "00000000-0000-4000-8000-0000000000e1";
        let second = "00000000-0000-4000-8000-0000000000e2";
        let first_at = "2026-01-01T00:00:00+00:00";
        let second_at = "2026-01-02T00:00:00+00:00";
        let (url, rx) = serve_pages(vec![
            json!([checkup_page_row(first, first_at)]),
            json!([checkup_page_row(second, second_at)]),
            json!([]),
            json!([]),
            json!([goal_page_row(first, first_at)]),
            json!([goal_page_row(second, second_at)]),
            json!([]),
            json!([topic_page_row(first, first_at)]),
            json!([topic_page_row(second, second_at)]),
            json!([]),
            json!([]),
            json!([rule_page_row(first, first_at)]),
            json!([rule_page_row(second, second_at)]),
            json!([]),
            json!([]),
            json!([]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let rows = crate::remote::Remote::fetch_checkups(&remote, "token").unwrap();
        assert_eq!(
            rows.checkups
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        assert_eq!(
            rows.goals
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        assert_eq!(
            rows.topics
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        assert_eq!(
            rows.rules
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        let requests: Vec<String> = (0..16)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        let cursor = logic_query_value(first_at);
        let expected =
            format!("&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},id.gt.%22{first}%22))");
        for first_request in [0, 4, 7, 11] {
            assert!(
                requests[first_request].contains("&order=created_at.asc,id.asc"),
                "{}",
                requests[first_request]
            );
        }
        for cursor_request in [1, 5, 8, 12] {
            assert!(
                requests[cursor_request].contains(&expected),
                "{}",
                requests[cursor_request]
            );
        }
    }

    #[cfg(feature = "trades")]
    fn trade_watch_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "asset_class": "etf",
            "symbol": "CAP",
            "created_at": created_at,
        })
    }

    #[cfg(feature = "trades")]
    fn trade_recurring_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "account_id": "00000000-0000-4000-8000-0000000000a1",
            "amount": "10",
            "cadence": "monthly",
            "next_run_on": "2027-01-01",
            "enabled": true,
            "created_at": created_at,
        })
    }

    #[cfg(feature = "trades")]
    fn trade_scenario_row(id: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "name": "Scenario",
            "shocks": [],
            "created_at": created_at,
        })
    }

    #[cfg(feature = "trades")]
    #[test]
    fn trade_collections_keyset_read_complete_in_creation_order() {
        let first = "00000000-0000-4000-8000-0000000000d1";
        let second = "00000000-0000-4000-8000-0000000000d2";
        let first_at = "2026-01-01T00:00:00+00:00";
        let second_at = "2026-01-02T00:00:00+00:00";
        let (url, rx) = serve_pages(vec![
            json!([]),
            json!([]),
            json!([trade_watch_row(first, first_at)]),
            json!([trade_watch_row(second, second_at)]),
            json!([]),
            json!([trade_recurring_row(first, first_at)]),
            json!([trade_recurring_row(second, second_at)]),
            json!([]),
            json!([trade_scenario_row(first, first_at)]),
            json!([trade_scenario_row(second, second_at)]),
            json!([]),
        ]);
        let remote = Supabase::new(&url, "anon");
        let rows = crate::remote::Remote::fetch_trades(&remote, "token").unwrap();
        assert_eq!(
            rows.watchlist
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        assert_eq!(
            rows.recurring
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        assert_eq!(
            rows.scenarios
                .iter()
                .map(|row| row.id.as_str())
                .collect::<Vec<_>>(),
            [first, second]
        );
        let requests: Vec<String> = (0..11)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        assert!(
            requests[2].contains("&order=created_at.asc,id.asc"),
            "{}",
            requests[2]
        );
        let cursor = logic_query_value(first_at);
        let expected =
            format!("&or=(created_at.gt.{cursor},and(created_at.eq.{cursor},id.gt.%22{first}%22))");
        assert!(requests[3].contains(&expected), "{}", requests[3]);
        assert!(requests[6].contains(&expected), "{}", requests[6]);
        assert!(requests[9].contains(&expected), "{}", requests[9]);
    }

    #[cfg(feature = "trades")]
    #[test]
    fn trade_collection_keyset_pages_fail_closed_on_a_duplicate_row() {
        let id = "00000000-0000-4000-8000-0000000000d1";
        let row = trade_watch_row(id, "2026-01-01T00:00:00+00:00");
        let (url, _rx) = serve_pages(vec![json!([row.clone()]), json!([row])]);
        let remote = Supabase::new(&url, "anon");
        let error = remote
            .get_created_uuid_pages::<Value>(
                "/rest/v1/invest_watchlist?select=id,created_at",
                "token",
            )
            .unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_pagination"));
    }

    #[cfg(feature = "trades")]
    #[test]
    fn trade_collection_keyset_pages_fail_closed_on_a_bad_created_at() {
        let id = "00000000-0000-4000-8000-0000000000d1";
        let (url, _rx) = serve_pages(vec![json!([trade_watch_row(id, "not a time")]), json!([])]);
        let remote = Supabase::new(&url, "anon");
        let error = remote
            .get_created_uuid_pages::<Value>(
                "/rest/v1/invest_watchlist?select=id,created_at",
                "token",
            )
            .unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_response"));
    }

    #[cfg(feature = "practice")]
    fn practice_exercise_row(id: &str, slug: &str, category: &str) -> Value {
        json!({
            "id": id,
            "slug": slug,
            "title": {"en": "Exercise", "fr": "Exercice"},
            "summary": {"en": "Summary", "fr": "Résumé"},
            "steps": {"en": ["Step"], "fr": ["Pas"]},
            "category": category,
        })
    }

    #[cfg(feature = "practice")]
    fn practice_path_row(id: &str, slug: &str, created_at: &str) -> Value {
        json!({
            "id": id,
            "slug": slug,
            "title": {"en": "Path", "fr": "Parcours"},
            "summary": {"en": "Summary", "fr": "Résumé"},
            "theme": "sleep",
            "created_at": created_at,
        })
    }

    #[cfg(feature = "practice")]
    fn practice_step_row(id: &str, path_id: &str, position: u32) -> Value {
        json!({
            "id": id,
            "path_id": path_id,
            "position": position,
            "title": {"en": "Step", "fr": "Pas"},
            "body": {"en": "Body", "fr": "Corps"},
            "exercise_slug": null,
        })
    }

    #[cfg(feature = "practice")]
    #[test]
    fn exercise_catalogue_pages_complete_then_sort_by_category() {
        let first = "00000000-0000-4000-8000-0000000000e1";
        let second = "00000000-0000-4000-8000-0000000000e2";
        let (url, rx) = serve_pages(vec![
            json!([practice_exercise_row(first, "z-first", "z-last")]),
            json!([practice_exercise_row(second, "a-second", "a-first")]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let rows = crate::remote::Remote::fetch_exercises(&remote, "token").unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].id, second);
        assert_eq!(rows[1].id, first);
        let (first_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (second_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        let (third_request, _) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(first_request.contains("&order=id.asc"), "{first_request}");
        assert!(
            second_request.contains(&format!("&id=gt.{first}")),
            "{second_request}"
        );
        assert!(
            third_request.contains(&format!("&id=gt.{second}")),
            "{third_request}"
        );
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_catalogue_pages_complete_and_steps_are_not_embedded() {
        let early_path = "00000000-0000-4000-8000-0000000000e3";
        let late_path = "00000000-0000-4000-8000-0000000000e4";
        let first_step = "00000000-0000-4000-8000-0000000000e5";
        let second_step = "00000000-0000-4000-8000-0000000000e6";
        let (url, rx) = serve_pages(vec![
            json!([practice_path_row(
                late_path,
                "late",
                "2026-01-02T00:00:00+00:00"
            )]),
            json!([practice_path_row(
                early_path,
                "early",
                "2026-01-01T00:00:00+00:00"
            )]),
            json!([]),
            json!([practice_step_row(first_step, late_path, 1)]),
            json!([practice_step_row(second_step, early_path, 1)]),
            json!([]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let (paths, enrollments) = crate::remote::Remote::fetch_paths(&remote, "token").unwrap();
        assert_eq!(enrollments, Vec::<crate::practice::PathEnrollment>::new());
        assert_eq!(paths.len(), 2);
        assert_eq!(paths[0].id, early_path);
        assert_eq!(paths[1].id, late_path);
        assert_eq!(paths[0].steps.len(), 1);
        assert_eq!(paths[0].steps[0].position, 1);
        assert_eq!(paths[1].steps.len(), 1);
        let requests: Vec<String> = (0..7)
            .map(|_| rx.recv_timeout(Duration::from_secs(2)).unwrap().0)
            .collect();
        assert!(requests[0].contains("portal_paths"), "{}", requests[0]);
        assert!(requests[0].contains("created_at"), "{}", requests[0]);
        assert!(
            !requests[0].contains("portal_path_steps"),
            "{}",
            requests[0]
        );
        assert!(requests[3].contains("portal_path_steps"), "{}", requests[3]);
        assert!(requests[3].contains("&order=id.asc"), "{}", requests[3]);
        assert!(
            requests[6].contains("portal_path_enrollments"),
            "{}",
            requests[6]
        );
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_step_write_uses_the_atomic_server_transition() {
        let enrollment = "00000000-0000-4000-8000-0000000000d1";
        let (url, rx) = serve_once(200, &json!({"id": enrollment}));
        let remote = Supabase::wellness(&url, "anon");
        remote
            .write_path_step("token", enrollment, 2, true)
            .unwrap();
        let (request, body) = rx.recv_timeout(Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /rest/v1/rpc/portal_path_step_write"),
            "{request}"
        );
        assert!(
            !request.contains("/portal_path_enrollments?id=eq."),
            "{request}"
        );
        assert_eq!(
            body,
            json!({
                "p_enrollment_id": enrollment,
                "p_position": 2,
                "p_done": true,
            })
        );
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_step_catalogue_fails_closed_on_a_duplicate_row() {
        let path = "00000000-0000-4000-8000-0000000000e3";
        let step = "00000000-0000-4000-8000-0000000000e5";
        let row = practice_step_row(step, path, 1);
        let (url, _rx) = serve_pages(vec![
            json!([practice_path_row(path, "path", "2026-01-01T00:00:00+00:00")]),
            json!([]),
            json!([row.clone()]),
            json!([row]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let error = crate::remote::Remote::fetch_paths(&remote, "token").unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_pagination"));
    }

    #[cfg(feature = "practice")]
    #[test]
    fn path_catalogue_fails_closed_on_a_bad_created_at() {
        let path = "00000000-0000-4000-8000-0000000000e3";
        let (url, _rx) = serve_pages(vec![
            json!([practice_path_row(path, "path", "not-a-time")]),
            json!([]),
        ]);
        let remote = Supabase::wellness(&url, "anon");
        let error = crate::remote::Remote::fetch_paths(&remote, "token").unwrap_err();
        assert!(matches!(error, CoreError::Server(code) if code == "bad_response"));
    }

    #[cfg(feature = "shelf")]
    #[test]
    fn a_library_sign_in_code_requests_open_signup_without_a_browser_redirect() {
        let (url, rx) = serve_once(200, &json!({}));
        let remote = Supabase::library(&url, "anon");
        assert!(remote.open_signup());
        assert_eq!(remote.domain(), "library");
        crate::remote::Remote::request_code(&remote, "ada@maple.ca").unwrap();
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /auth/v1/otp HTTP/1.1"),
            "{request}"
        );
        assert_eq!(body["create_user"], Value::Bool(true));
    }

    #[cfg(feature = "sentinel_workspace")]
    #[test]
    fn a_sentinel_sign_in_email_lands_in_the_sentinel_app() {
        let (url, rx) = serve_once(200, &json!({}));
        let remote = Supabase::sentinel(&url, "anon");
        crate::remote::Remote::request_code(&remote, "ada@maple.ca").unwrap();
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with(
                "POST /auth/v1/otp?redirect_to=https%3A%2F%2Fsentinel.dutiva.ca%2Fapp HTTP/1.1"
            ),
            "{request}"
        );
    }

    #[cfg(feature = "voice")]
    #[test]
    fn permitted_speech_sends_the_exact_trusted_text_and_permit_binding() {
        let (url, rx) = serve_once(200, &json!({}));
        let remote = Supabase::wellness(&url, "anon");
        let permit = crate::voice::VoicePermit {
            permit_id: "11111111-2222-4333-8444-555555555555".into(),
            route: "parts".into(),
            voice: "june@1".into(),
            lang: "en".into(),
            expires_in_seconds: 60,
        };
        crate::remote::Remote::synthesize_with_permit(
            &remote,
            "token",
            "**Rest** now",
            "en",
            &permit,
        )
        .unwrap();
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /functions/v1/portal-voice?action=speak HTTP/1.1"),
            "{request}"
        );
        assert_eq!(
            body,
            json!({
                "text": "**Rest** now",
                "lang": "en",
                "voice": "june@1",
                "permitId": "11111111-2222-4333-8444-555555555555",
                "format": "parts",
            })
        );
    }

    #[cfg(feature = "voice")]
    #[test]
    fn permitted_speech_streams_and_the_listener_can_stop_it() {
        let (url, rx) = serve_once(200, &json!({}));
        let remote = Supabase::wellness(&url, "anon");
        let permit = crate::voice::VoicePermit {
            permit_id: "11111111-2222-4333-8444-555555555555".into(),
            route: "parts".into(),
            voice: "june@1".into(),
            lang: "en".into(),
            expires_in_seconds: 60,
        };
        let mut chunks = 0_u32;
        let done = crate::remote::Remote::synthesize_with_permit_stream(
            &remote,
            "token",
            "**Rest** now",
            "en",
            &permit,
            &mut |_| {
                chunks += 1;
                false
            },
        )
        .unwrap();
        assert!(!done);
        assert_eq!(chunks, 1);
        let _ = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
    }

    #[cfg(feature = "voice")]
    #[test]
    fn permitted_speech_stream_feeds_a_speech_stream_as_it_arrives() {
        let (url, rx) = serve_raw_once(
            200,
            include_str!("fixtures/speech_stream.ndjson").to_owned(),
            "application/x-ndjson",
        );
        let remote = Supabase::wellness(&url, "anon");
        let permit = crate::voice::VoicePermit {
            permit_id: "11111111-2222-4333-8444-555555555555".into(),
            route: "parts".into(),
            voice: "june@1".into(),
            lang: "en".into(),
            expires_in_seconds: 60,
        };
        let mut speech = crate::speech::SpeechStream::new("june@1");
        let done = crate::remote::Remote::synthesize_with_permit_stream(
            &remote,
            "token",
            "**Rest** now",
            "en",
            &permit,
            &mut |chunk| {
                speech.push_bytes(chunk);
                true
            },
        )
        .unwrap();
        assert!(done);
        speech.finish();
        assert_eq!(speech.next_part().unwrap().unwrap().index, 0);
        assert_eq!(speech.next_part().unwrap().unwrap().index, 1);
        assert!(speech.next_part().unwrap().is_none());
        assert!(speech.is_over());
        let _ = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
    }

    #[cfg(feature = "voice")]
    #[test]
    fn speech_status_reads_the_configured_voice_per_language() {
        let (url, rx) = serve_once(
            200,
            &json!({"stt": true, "tts": true, "voices": {"en": "june@1", "fr": "june@1"}}),
        );
        let remote = Supabase::wellness(&url, "anon");
        assert_eq!(
            crate::remote::Remote::voice_status(&remote, "token").unwrap(),
            (true, true, "june@1".into(), "june@1".into())
        );
        let (request, _) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /functions/v1/portal-voice?action=status HTTP/1.1"),
            "{request}"
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn letter_requests_carry_the_device_iana_zone() {
        let (url, rx) = serve_once(200, &json!({ "text": "A letter." }));
        let remote = Supabase::wellness(&url, "anon");
        assert_eq!(
            crate::remote::Remote::write_letter(&remote, "token", "en").unwrap(),
            "A letter."
        );
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /functions/v1/mira-chat HTTP/1.1"),
            "{request}"
        );
        assert_eq!(body["kind"], "letter");
        let zone = mira_time_zone().expect("test host must expose an IANA zone");
        assert_eq!(body["timeZone"], zone);
    }

    #[cfg(feature = "mira")]
    #[test]
    fn greeting_and_reflection_requests_carry_the_device_iana_zone() {
        let zone = mira_time_zone().expect("test host must expose an IANA zone");

        let (url, rx) = serve_once(200, &json!({ "text": "Hello." }));
        let remote = Supabase::wellness(&url, "anon");
        assert_eq!(
            crate::remote::Remote::mira_greeting(&remote, "token", "en").unwrap(),
            "Hello."
        );
        let (_, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(body["kind"], "greeting");
        assert_eq!(body["timeZone"], zone);

        let (url, rx) = serve_once(200, &json!({ "text": "Noted." }));
        let remote = Supabase::wellness(&url, "anon");
        assert_eq!(
            crate::remote::Remote::mira_checkin_reflection(
                &remote,
                "token",
                Some(4),
                None,
                None,
                "A note",
                "en",
            )
            .unwrap(),
            "Noted."
        );
        let (_, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(body["kind"], "checkin_reflection");
        assert_eq!(body["timeZone"], zone);
    }

    #[cfg(feature = "mira")]
    #[test]
    fn chat_requests_carry_the_device_iana_zone() {
        let (url, rx) = serve_raw_once(
            200,
            "data: {\"type\":\"done\",\"messageId\":\"m1\"}\n\n".to_owned(),
            "text/event-stream",
        );
        let remote = Supabase::wellness(&url, "anon");
        let mut report = crate::mira::SendReport::default();
        let end = crate::remote::Remote::mira_send(
            &remote,
            "token",
            "thread-1",
            "hello",
            &[],
            "en",
            &mut report,
            &mut |_| true,
        )
        .unwrap();
        assert_eq!(end, crate::mira::SendEnd::Done);
        let (_, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(body["kind"], "chat");
        let zone = mira_time_zone().expect("test host must expose an IANA zone");
        assert_eq!(body["timeZone"], zone);
    }

    #[cfg(feature = "trades")]
    #[test]
    fn realized_export_uses_one_snapshot_rpc_and_exact_decimal_text() {
        let response = json!([{
            "id": "10000000-0000-4000-8000-000000000001",
            "order_id": "10000000-0000-4000-8000-000000000002",
            "account_id": "10000000-0000-4000-8000-000000000003",
            "asset_class": "etf",
            "symbol": "XEQT.TO",
            "side": "sell",
            "quantity": "2.50000000",
            "price": "40.125",
            "currency": "USD",
            "avg_cost_at_fill": "30.00",
            "filled_at": "2026-03-01T10:00:00.000000Z"
        }]);
        let (url, rx) = serve_once(200, &response);
        let remote = Supabase::new(&url, "anon");
        let fills = crate::remote::Remote::fetch_realized_fills(
            &remote,
            "token",
            "2026-01-01T00:00:00Z",
            "2027-01-01T00:00:00Z",
        )
        .unwrap();
        assert_eq!(fills[0].quantity, "2.50000000");
        assert_eq!(fills[0].price, "40.125");
        assert_eq!(fills[0].currency.as_deref(), Some("USD"));
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(
            request.starts_with("POST /rest/v1/rpc/invest_realized_fills_export HTTP/1.1"),
            "{request}"
        );
        assert_eq!(
            body,
            json!({
                "p_start": "2026-01-01T00:00:00Z",
                "p_end": "2027-01-01T00:00:00Z"
            })
        );
    }

    #[cfg(feature = "trades")]
    #[test]
    fn realized_export_parse_carries_every_fill_across_the_count_matrix() {
        // The single-JSON snapshot RPC has no page boundary, so the transport
        // risk is scale: 0, 1, 500, 1000 and 2001 fills must each parse
        // completely with exact decimal text on the first and last rows.
        for count in [0usize, 1, 500, 1000, 2001] {
            let response = json!(
                (0..count)
                    .map(|i| json!({
                        "id": format!("10000000-0000-4000-8000-{i:012}"),
                        "order_id": format!("20000000-0000-4000-8000-{i:012}"),
                        "account_id": "10000000-0000-4000-8000-000000000003",
                        "asset_class": "etf",
                        "symbol": "XEQT.TO",
                        "side": "sell",
                        "quantity": format!("1.{:08}", 50_000_000 + i),
                        "price": "40.125",
                        "currency": "USD",
                        "avg_cost_at_fill": "30.00",
                        "filled_at": "2026-03-01T10:00:00.000000Z"
                    }))
                    .collect::<Vec<_>>()
            );
            let (url, _rx) = serve_once(200, &response);
            let remote = Supabase::new(&url, "anon");
            let fills = crate::remote::Remote::fetch_realized_fills(
                &remote,
                "token",
                "2026-01-01T00:00:00Z",
                "2027-01-01T00:00:00Z",
            )
            .unwrap();
            assert_eq!(fills.len(), count, "count {count}");
            if count == 0 {
                continue;
            }
            assert_eq!(fills[0].quantity, "1.50000000", "count {count}");
            assert_eq!(fills[0].price, "40.125");
            assert_eq!(fills[0].avg_cost_at_fill.as_deref(), Some("30.00"));
            let last = count - 1;
            assert_eq!(
                fills[last].quantity,
                format!("1.{:08}", 50_000_000 + last),
                "count {count} last quantity"
            );
            assert_eq!(fills[last].currency.as_deref(), Some("USD"));
        }
    }

    #[cfg(feature = "trades")]
    #[test]
    fn realized_export_server_cap_is_a_stable_refusal() {
        let (url, _rx) = serve_once(
            400,
            &json!({ "code": "P0001", "message": "realized_export_too_large" }),
        );
        let remote = Supabase::new(&url, "anon");
        assert!(matches!(
            crate::remote::Remote::fetch_realized_fills(
                &remote,
                "token",
                "2026-01-01T00:00:00Z",
                "2027-01-01T00:00:00Z",
            ),
            Err(CoreError::Rejected(ref code)) if code == "realized_export_too_large"
        ));
    }

    #[cfg(feature = "memory")]
    #[test]
    fn versioned_create_uses_the_rpc_and_sends_exact_versions_and_intent() {
        let operation_id = "00000000-0000-0000-0000-000000000010";
        let memory_id = "00000000-0000-0000-0000-000000000011";
        let receipt = json!({
            "operation_id": operation_id,
            "memory_id": memory_id,
            "result": "ok",
            "epoch": "0",
            "state": {
                "epoch": "0", "revision": "0", "confirmed": true,
                "consent": true, "deleted": false, "change_seq": "1"
            }
        });
        let (url, rx) = serve_once(200, &receipt);
        let remote = Supabase::new(&url, "anon");
        let op = crate::memory::MemoryOp::Create {
            id: memory_id.into(),
            fields: json!({
                "kind": "fact", "text": "Synthetic fixture", "source": "member_entered",
                "subject_kind": Value::Null, "subject_ref": Value::Null,
                "review_at": Value::Null, "expires_at": Value::Null, "provenance": []
            }),
            operation_id: operation_id.into(),
            expected_epoch: 0,
            allow: true,
        };
        let got = remote.push_memory("token", &op).unwrap().unwrap();
        assert_eq!(got.result, "ok");
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(request.starts_with("POST /rest/v1/rpc/invest_memory_v2_create HTTP/1.1"));
        assert_eq!(
            body,
            json!({
                "p_operation_id": operation_id,
                "p_memory_id": memory_id,
                "p_expected_epoch": 0,
                "p_allow": true,
                "p_fields": {
                    "kind": "fact", "text": "Synthetic fixture", "source": "member_entered",
                    "subject_kind": null, "subject_ref": null,
                    "review_at": null, "expires_at": null, "provenance": []
                }
            })
        );
    }

    #[cfg(feature = "memory")]
    #[test]
    fn versioned_withdrawal_sends_no_positive_versions() {
        let operation_id = "00000000-0000-0000-0000-000000000012";
        let memory_id = "00000000-0000-0000-0000-000000000013";
        let receipt = json!({
            "operation_id": operation_id,
            "memory_id": memory_id,
            "result": "ok",
            "epoch": "0",
            "state": {
                "epoch": "0", "revision": "2", "confirmed": true,
                "consent": false, "deleted": false, "change_seq": "4"
            }
        });
        let (url, rx) = serve_once(200, &receipt);
        let remote = Supabase::new(&url, "anon");
        let op = crate::memory::MemoryOp::Consent {
            id: memory_id.into(),
            operation_id: operation_id.into(),
            expected_epoch: 0,
            expected_revision: None,
            allow: false,
        };
        remote.push_memory("token", &op).unwrap();
        let (request, body) = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert!(request.starts_with("POST /rest/v1/rpc/invest_memory_v2_apply HTTP/1.1"));
        assert_eq!(
            body,
            json!({
                "p_operation_id": operation_id,
                "p_action": "withdraw",
                "p_memory_id": memory_id,
                "p_expected_epoch": null,
                "p_expected_revision": null,
                "p_allow": null
            })
        );
    }

    #[cfg(all(feature = "portfolio", feature = "checkups"))]
    #[test]
    fn rest_select_lists_are_uri_safe() {
        for select in [
            ACCOUNTS_SELECT,
            EVENTS_SELECT,
            ORDERS_SELECT,
            FILLS_SELECT,
            WATCHLIST_SELECT,
            RECURRING_SELECT,
            MARKET_PRICE_SELECT,
            crate::checkups::CHECKUP_SELECT,
            crate::checkups::RULE_SELECT,
            crate::checkups::GOAL_SELECT,
            crate::checkups::TOPIC_SELECT,
            crate::checkups::EVENT_SELECT,
            crate::ledger::ACCOUNT_ROW_SELECT,
        ] {
            assert!(
                !select
                    .chars()
                    .any(|c| c.is_whitespace() || matches!(c, '<' | '>' | '"' | '{' | '}')),
                "select list is not one URI-safe query part: {select}"
            );
        }
    }

    #[cfg(feature = "sentinel_workspace")]
    #[test]
    fn a_sentinel_patch_that_touches_no_row_is_refused() {
        let (url, _rx) = serve_once(200, &json!([]));
        let remote = Supabase::sentinel(&url, "anon");
        let err = remote
            .patch_rows(
                "token",
                "/rest/v1/sentinel_assets?id=eq.gone",
                &json!({ "note": "x" }),
            )
            .unwrap_err();
        assert!(matches!(err, CoreError::Rejected(code) if code == "not_found"));
    }

    #[test]
    fn a_missing_schema_never_refuses_a_change() {
        for code in SCHEMA_ABSENT {
            assert!(matches!(refusal((*code).to_owned()), CoreError::Server(_)));
        }
        assert!(matches!(
            refusal("rate_limited".into()),
            CoreError::Server(_)
        ));
        assert!(matches!(
            refusal("check_violation".into()),
            CoreError::Rejected(_)
        ));
    }

    #[cfg(feature = "mira")]
    #[test]
    fn query_values_are_encoded() {
        assert_eq!(
            query_value("2026-11-11T09:00:00+00:00"),
            "2026-11-11T09%3A00%3A00%2B00%3A00"
        );
        assert_eq!(query_value("a1b2-c3"), "a1b2-c3");
        assert_eq!(
            logic_query_value("2026-11-11T09:00:00+00:00"),
            "%222026-11-11T09%3A00%3A00%2B00%3A00%22"
        );
        assert_eq!(
            logic_query_value("B/source+,/"),
            "%22B%2Fsource%2B%2C%2F%22"
        );
    }

    #[cfg(any(
        feature = "practice",
        feature = "journal",
        feature = "invest",
        feature = "hr_workspace",
        feature = "press_workspace",
        feature = "ops_workspace",
        feature = "sentinel_workspace"
    ))]
    #[test]
    fn a_functions_own_code_survives_any_4xx() {
        let code = |status, body: Value| match function_status(status, body) {
            Err(CoreError::Rejected(c)) => c,
            other => panic!("{other:?}"),
        };
        // ops-ai's refusals reach the core as they are.
        assert_eq!(code(403, json!({ "error": "not_in_tier" })), "not_in_tier");
        assert_eq!(code(403, json!({ "error": "not_allowed" })), "not_allowed");
        assert_eq!(
            code(403, json!({ "error": "not_a_member" })),
            "not_a_member"
        );
        assert_eq!(
            code(409, json!({ "error": "last_owner", "org_ids": ["o"] })),
            "last_owner"
        );
        assert_eq!(
            code(429, json!({ "error": "ai_usage_limit" })),
            "ai_usage_limit"
        );
        assert_eq!(code(429, json!({ "error": "too_soon" })), "too_soon");
        // English for a log in `error`, the code beside it (HR's limits).
        assert_eq!(
            code(
                429,
                json!({ "error": "Export limit reached.", "code": "export_limit" })
            ),
            "export_limit"
        );
        // No code: today's mapping.
        assert_eq!(code(403, json!({ "error": "Forbidden." })), "forbidden");
        assert_eq!(code(403, Value::Null), "forbidden");
        assert_eq!(
            code(
                429,
                json!({ "error": "Too many requests in a short time." })
            ),
            "rate_limited"
        );
        assert_eq!(code(400, Value::Null), "unknown");
        assert!(matches!(
            function_status(401, json!({ "error": "x" })),
            Err(CoreError::SignedOut)
        ));
        assert!(
            matches!(function_status(503, json!({ "error": "no_route" })), Err(CoreError::Server(c)) if c == "no_route")
        );
        assert!(matches!(
            function_status(502, json!({ "error": "delete_incomplete", "accountDeleted": true })),
            Err(CoreError::Rejected(c)) if c == "delete_incomplete"
        ));
        assert_eq!(
            function_status(200, json!({ "ok": true })).unwrap(),
            json!({ "ok": true })
        );
    }

    #[test]
    fn a_403_signs_out_only_when_the_session_is_gone() {
        // Auth's dead-session answers, and PostgREST's JWT errors.
        for body in [
            json!({ "code": 403, "error_code": "bad_jwt", "msg": "invalid JWT" }),
            json!({ "code": 403, "error_code": "session_not_found", "msg": "x" }),
            json!({ "code": "PGRST301", "message": "JWT expired" }),
        ] {
            assert!(matches!(forbidden(&body), CoreError::SignedOut), "{body}");
        }
        // A row policy or a missing grant: this call is refused, the
        // session is fine (Postgres's 42501 is not a code the app words).
        let rls =
            json!({ "code": "42501", "message": "new row violates row-level security policy" });
        assert!(matches!(forbidden(&rls), CoreError::Rejected(c) if c == "forbidden"));
        assert!(matches!(forbidden(&Value::Null), CoreError::Rejected(c) if c == "forbidden"));
        assert!(matches!(
            forbidden(&json!({ "error": "Forbidden." })),
            CoreError::Rejected(c) if c == "forbidden"
        ));
        // A function's own code is kept, and a retryable one still waits.
        assert!(matches!(
            forbidden(&json!({ "error": "not_a_member" })),
            CoreError::Rejected(c) if c == "not_a_member"
        ));
        assert!(matches!(
            forbidden(&json!({ "error": "rate_limited" })),
            CoreError::Server(_)
        ));
        assert!(session_dead(&json!({ "error_code": "session_expired" })));
        assert!(!session_dead(&rls));
    }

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
        // A trigger that deliberately uses the check-violation SQLSTATE
        // still carries its stable snake-case code in the message.
        assert_eq!(
            error_code(&json!({ "code": "23514", "message": "immutable_record_identity" })),
            "immutable_record_identity"
        );
        assert_eq!(
            error_code(&json!({ "code": "23514", "message": "published" })),
            "published"
        );
    }

    #[cfg(feature = "memory")]
    #[test]
    fn each_product_has_its_own_memory_tables() {
        assert_eq!(memory_prefix("invest"), "invest");
        assert_eq!(memory_prefix("wellness"), "portal");
        assert_eq!(Supabase::new("https://x", "k").domain(), "invest");
        // Sign-up: Wellness is open, Invest is by invitation (ADR-0011).
        assert!(Supabase::wellness("https://x", "k").open_signup());
        assert!(!Supabase::new("https://x", "k").open_signup());
        assert_eq!(Supabase::wellness("https://x", "k").domain(), "wellness");
    }

    #[cfg(feature = "sentinel")]
    fn sentinel_live_core() -> crate::sentinel_facade::SentinelCore {
        let api = std::env::var("SENTINEL_LIVE_API_URL").expect("SENTINEL_LIVE_API_URL");
        let anon = std::env::var("SENTINEL_LIVE_ANON_KEY").expect("SENTINEL_LIVE_ANON_KEY");
        let access =
            std::env::var("SENTINEL_LIVE_ACCESS_TOKEN").expect("SENTINEL_LIVE_ACCESS_TOKEN");
        let user = std::env::var("SENTINEL_LIVE_USER_ID").expect("SENTINEL_LIVE_USER_ID");
        let db = std::env::var("SENTINEL_LIVE_DB").expect("SENTINEL_LIVE_DB");
        let core = crate::sentinel_facade::SentinelCore::open(
            std::path::Path::new(&db),
            &[6; 32],
            &api,
            &anon,
        )
        .unwrap();
        crate::api::save_test_session(
            &core.borrow().db(),
            &Session {
                access_token: access,
                refresh_token: "sentinel-live-refresh".into(),
                expires_at: 1_899_000_000,
                user_id: user,
                email: "sentinel-live@example.test".into(),
            },
        )
        .unwrap();
        core
    }

    #[cfg(feature = "sentinel")]
    fn sentinel_live_invalid<T>(answer: Result<T>, want: &str) {
        assert!(
            matches!(answer, Err(CoreError::InvalidSentinel(code)) if code == want),
            "wanted {want}"
        );
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_managed_invitation_round_trip() {
        let core = sentinel_live_core();
        core.sentinel_create_organization("Live managed").unwrap();
        let org = core
            .sentinel_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        let asset = crate::sentinel::SentinelAsset {
            kind: "host".into(),
            identifier: "203.0.113.7".into(),
            criticality: "standard".into(),
            ..Default::default()
        };
        let asset_id = core.sentinel_save_asset(&asset).unwrap();
        let sync = core.sync().unwrap();
        assert_eq!(sync.rejected, 0);
        assert!(sync.pushed >= 1, "{sync:?}");

        let empty = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert!(empty.enrollable);
        assert_eq!(empty.enrollment_state, "none");
        assert_eq!(empty.invitation_state, "none");
        assert_eq!(empty.enrollment_id, None);
        assert_eq!(empty.invitation_id, None);

        let invitation = core.sentinel_managed_invite(&asset_id).unwrap();
        assert_eq!(invitation.token.len(), 64);
        assert!(
            invitation
                .token
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        );
        let outstanding = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert_eq!(outstanding.invitation_state, "outstanding");
        assert_eq!(
            outstanding.invitation_id.as_deref(),
            Some(invitation.id.as_str())
        );
        assert!(outstanding.invitation_expires_at.is_some());
        core.sentinel_managed_withdraw_invitation(&asset_id, &invitation.id)
            .unwrap();
        // Withdrawal is exact: the server treats an already withdrawn row as
        // the same terminal outcome rather than a conflict.
        core.sentinel_managed_withdraw_invitation(&asset_id, &invitation.id)
            .unwrap();
        let withdrawn = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert_eq!(withdrawn.invitation_state, "withdrawn");
        assert_eq!(withdrawn.invitation_id, None);
        sentinel_live_invalid(
            core.sentinel_managed_withdraw_invitation(
                &asset_id,
                "00000000-0000-4000-8000-000000000bad",
            ),
            "managed_state_changed",
        );
        // Leave one real outstanding invitation for the revocation phase: its
        // withdrawal must be part of enrollment revocation's terminal
        // authority reduction.
        let second = core.sentinel_managed_invite(&asset_id).unwrap();
        let waiting = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert_eq!(waiting.invitation_state, "outstanding");
        assert_eq!(waiting.invitation_id.as_deref(), Some(second.id.as_str()));
        if let Ok(foreign) = std::env::var("SENTINEL_LIVE_FOREIGN_ASSET") {
            sentinel_live_invalid(
                core.sentinel_managed_enrollment_status(&foreign),
                "not_found",
            );
            sentinel_live_invalid(core.sentinel_managed_invite(&foreign), "not_found");
        }
        println!("SENTINEL_LIVE_ORG={org}");
        println!("SENTINEL_LIVE_ASSET={asset_id}");
        println!("SENTINEL_LIVE_INVITATION_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_open_invitation_paging() {
        let core = sentinel_live_core();
        core.sentinel_create_organization("Live invitation paging")
            .unwrap();
        for index in 0usize..=500 {
            let role = if index.is_multiple_of(5) {
                "admin"
            } else {
                "member"
            };
            core.sentinel_invite(&format!("invite-{index:03}@example.test"), role)
                .unwrap();
        }
        let invitations = core.sentinel_invites().unwrap();
        println!("SENTINEL_LIVE_INVITATION_ROWS={}", invitations.len());
        println!(
            "SENTINEL_LIVE_INVITATION_TARGET_PRESENT={}",
            invitations
                .iter()
                .any(|row| row.email == "invite-500@example.test")
        );
        assert_eq!(invitations.len(), 501);
        assert!(
            invitations
                .iter()
                .any(|row| row.email == "invite-500@example.test")
        );
        assert_eq!(
            invitations.first().map(|row| row.email.as_str()),
            Some("invite-000@example.test")
        );
        println!("SENTINEL_LIVE_OPEN_INVITATION_PAGING_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_membership_ceiling() {
        let core = sentinel_live_core();
        core.sentinel_door().unwrap();
        let memberships = core.sentinel_memberships().unwrap();
        let mut missing = 0usize;
        for membership in &memberships {
            core.set_sentinel_active_organization(&membership.organization_id)
                .unwrap();
            let caps = core.sentinel_agent_ceiling().unwrap();
            if caps.len() == crate::agent::KINDS.len() && caps.iter().all(|cap| cap.level == "off")
            {
                missing += 1;
            }
        }
        println!("SENTINEL_LIVE_MEMBERSHIP_ROWS={}", memberships.len());
        println!("SENTINEL_LIVE_MEMBERSHIP_MISSING_CEILINGS={missing}");
        assert_eq!(memberships.len(), 1001);
        assert_eq!(missing, 0);
        println!("SENTINEL_LIVE_MEMBERSHIP_CEILING_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_estate_paging() {
        let core = sentinel_live_core();
        let sync = core.sync().unwrap();
        assert_eq!(sync.rejected, 0);
        let findings = core.sentinel_findings().unwrap();
        let oldest = "00000000-0000-4000-8000-000000000001";
        let newest = "ffffffff-ffff-4fff-bfff-ffffffffffff";
        println!("SENTINEL_LIVE_ESTATE_ROWS={}", findings.len());
        println!(
            "SENTINEL_LIVE_ESTATE_OLDEST_PRESENT={}",
            findings.iter().any(|row| row.id == oldest)
        );
        println!(
            "SENTINEL_LIVE_ESTATE_NEWEST_FIRST={}",
            findings.first().is_some_and(|row| row.id == newest)
        );
        assert_eq!(findings.len(), 501);
        assert!(findings.iter().any(|row| row.id == oldest));
        assert!(findings.first().is_some_and(|row| row.id == newest));
        println!("SENTINEL_LIVE_ESTATE_PAGING_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_managed_execution_pause() {
        let core = sentinel_live_core();
        let initial = core.sentinel_managed_execution_status().unwrap();
        assert!(!initial.paused);
        assert_eq!(initial.paused_at_epoch_microseconds, None);

        core.sentinel_managed_set_execution_paused(true).unwrap();
        let paused = core.sentinel_managed_execution_status().unwrap();
        assert!(paused.paused);
        let first_at = paused.paused_at_epoch_microseconds.unwrap();
        assert!(first_at > 0);
        // Repeating the same desired state is exact and preserves the first
        // pause evidence rather than rewriting it.
        core.sentinel_managed_set_execution_paused(true).unwrap();
        let repeated = core.sentinel_managed_execution_status().unwrap();
        assert!(repeated.paused);
        assert_eq!(repeated.paused_at_epoch_microseconds, Some(first_at));

        core.sentinel_managed_set_execution_paused(false).unwrap();
        let resumed = core.sentinel_managed_execution_status().unwrap();
        assert!(!resumed.paused);
        assert_eq!(resumed.paused_at_epoch_microseconds, None);
        core.sentinel_managed_set_execution_paused(false).unwrap();
        println!("SENTINEL_LIVE_EXECUTION_PAUSE_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_managed_plan_page() {
        let core = sentinel_live_core();
        let asset_id = std::env::var("SENTINEL_LIVE_ASSET").expect("SENTINEL_LIVE_ASSET");
        let first = core
            .sentinel_managed_plan_page(&asset_id, None, None, 1)
            .unwrap();
        assert!(first.has_more);
        assert_eq!(first.rows.len(), 1);
        let pending = &first.rows[0];
        assert_eq!(pending.plan_id, "00000000-0000-0000-0000-0000000000c2");
        assert_eq!(pending.operation, "loopback_service_drop");
        assert_eq!(
            (pending.service_port, pending.management_port),
            (43111, 43112)
        );
        assert_eq!(pending.capability, "host_firewall");
        assert_eq!(pending.policy_version, 1);
        assert!(pending.approval_id.is_none());
        assert!(pending.review_reserved_at_epoch_microseconds.is_none());
        let cursor_epoch = first.next_before_created_at_epoch_microseconds.unwrap();
        let cursor_id = first.next_before_id.clone().unwrap();
        let second = core
            .sentinel_managed_plan_page(&asset_id, Some(cursor_epoch), Some(&cursor_id), 1)
            .unwrap();
        assert!(!second.has_more);
        assert_eq!(second.rows.len(), 1);
        let approved = &second.rows[0];
        assert_eq!(approved.plan_id, "00000000-0000-0000-0000-0000000000c1");
        assert_eq!(approved.operation, "loopback_service_drop");
        assert_eq!(
            (approved.service_port, approved.management_port),
            (43101, 43102)
        );
        assert_eq!(
            approved.approval_id.as_deref(),
            Some("00000000-0000-0000-0000-0000000000d1")
        );
        assert!(approved.approval_withdrawn_at_epoch_microseconds.is_none());
        assert!(approved.review_reserved_at_epoch_microseconds.is_some());

        let approval_id = core
            .sentinel_managed_approve_plan(
                &pending.plan_id,
                &pending.parameters_digest,
                pending.expires_at_epoch_microseconds,
            )
            .unwrap();
        uuid::Uuid::parse_str(&approval_id).unwrap();
        let approved_page = core
            .sentinel_managed_plan_page(&asset_id, None, None, 1)
            .unwrap();
        assert_eq!(
            approved_page.rows[0].approval_id.as_deref(),
            Some(approval_id.as_str())
        );
        assert!(
            approved_page.rows[0]
                .approval_withdrawn_at_epoch_microseconds
                .is_none()
        );
        core.sentinel_managed_reserve_review(&pending.plan_id, &pending.parameters_digest)
            .unwrap();
        // An exact retry while authority remains admissible reconciles the
        // same review evidence; it is not a second reservation or execution authority.
        core.sentinel_managed_reserve_review(&pending.plan_id, &pending.parameters_digest)
            .unwrap();
        let reserved_page = core
            .sentinel_managed_plan_page(&asset_id, None, None, 1)
            .unwrap();
        assert!(
            reserved_page.rows[0]
                .review_reserved_at_epoch_microseconds
                .is_some()
        );
        core.sentinel_managed_withdraw_approval(&pending.plan_id)
            .unwrap();
        let withdrawn_page = core
            .sentinel_managed_plan_page(&asset_id, None, None, 1)
            .unwrap();
        assert!(
            withdrawn_page.rows[0]
                .approval_withdrawn_at_epoch_microseconds
                .is_some()
        );
        println!("SENTINEL_LIVE_PLAN_PAGE_CORE_PASSED");
    }

    #[cfg(feature = "sentinel")]
    #[test]
    #[ignore = "needs Sentinel's disposable PostgreSQL/PostgREST harness"]
    fn sentinel_live_managed_enrollment_revocation() {
        let core = sentinel_live_core();
        let asset_id = std::env::var("SENTINEL_LIVE_ASSET").expect("SENTINEL_LIVE_ASSET");
        let enrollment_id =
            std::env::var("SENTINEL_LIVE_ENROLLMENT").expect("SENTINEL_LIVE_ENROLLMENT");
        let active = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert!(!active.offboarded);
        assert_eq!(active.enrollment_state, "active");
        assert_eq!(
            active.enrollment_id.as_deref(),
            Some(enrollment_id.as_str())
        );
        assert!(active.enrollment_expires_at.is_some());
        core.sentinel_managed_revoke_enrollment(&asset_id, &enrollment_id)
            .unwrap();
        // Revocation is exact under retry: an already revoked enrollment is
        // the same terminal authority reduction, while outstanding invitations
        // are withdrawn with it.
        core.sentinel_managed_revoke_enrollment(&asset_id, &enrollment_id)
            .unwrap();
        let revoked = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert!(!revoked.offboarded);
        assert_eq!(revoked.enrollment_state, "revoked");
        assert_eq!(revoked.enrollment_id, None);
        assert_eq!(revoked.invitation_state, "withdrawn");
        assert_eq!(revoked.invitation_id, None);
        sentinel_live_invalid(
            core.sentinel_managed_revoke_enrollment(
                &asset_id,
                "00000000-0000-4000-8000-000000000bad",
            ),
            "managed_state_changed",
        );
        core.sentinel_managed_offboard_asset(&asset_id).unwrap();
        // Offboarding is exact under retry. The second call reaches the same
        // terminal database-authority outcome and reconciliation stays local.
        core.sentinel_managed_offboard_asset(&asset_id).unwrap();
        let terminal = core.sentinel_managed_enrollment_status(&asset_id).unwrap();
        assert!(terminal.offboarded);
        assert!(!terminal.enrollable);
        assert_eq!(terminal.enrollment_state, "revoked");
        assert_eq!(terminal.invitation_state, "withdrawn");
        assert!(
            core.sentinel_asset(&asset_id)
                .unwrap()
                .archived_at
                .is_some(),
            "the reconciled local estate carries the server's archive marker"
        );
        let audit_export = core.sentinel_managed_audit_export_json().unwrap();
        let audit_pages: Value = serde_json::from_str(&audit_export).unwrap();
        let audit_rows: Vec<&Value> = audit_pages
            .as_array()
            .unwrap()
            .iter()
            .flat_map(|page| page["rows"].as_array().unwrap().iter())
            .collect();
        assert!(
            audit_rows
                .iter()
                .any(|row| row["action"] == json!("offboard_asset")),
            "the verified export carries the offboarding evidence rows"
        );
        if let Ok(path) = std::env::var("SENTINEL_LIVE_AUDIT_EXPORT") {
            std::fs::write(path, &audit_export).unwrap();
        }
        println!("SENTINEL_LIVE_REVOCATION_PASSED");
        println!("SENTINEL_LIVE_OFFBOARDING_PASSED");
        println!("SENTINEL_LIVE_AUDIT_EXPORT_PASSED");
    }

    #[cfg(feature = "shelf")]
    fn library_accept_next_sign_in_code(
        core: &crate::shelf::LibraryCore,
        api: &str,
        anon: &str,
        mailpit: &str,
        email: &str,
    ) {
        fn get(url: &str) -> crate::http::Response {
            crate::http::Client::new(Duration::from_secs(5))
                .send(crate::http::Request::new(crate::http::Method::Get, url))
                .unwrap()
        }

        crate::remote::Remote::request_code(&Supabase::library(api, anon), email).unwrap();
        let mut sign_in_code = None;
        for _ in 0..30 {
            let list: Value = get(&format!("{mailpit}/api/v1/messages"))
                .read_json()
                .unwrap();
            if let Some(row) = list["messages"].as_array().and_then(|messages| {
                messages.iter().find(|row| {
                    row["To"].as_array().is_some_and(|to| {
                        to.iter().any(|one| one["Address"].as_str() == Some(email))
                    })
                })
            }) {
                let id = row["ID"].as_str().unwrap();
                let detail: Value = get(&format!("{mailpit}/api/v1/message/{id}"))
                    .read_json()
                    .unwrap();
                let text = detail["Text"].as_str().unwrap_or_default();
                sign_in_code = text
                    .split(|c: char| !c.is_ascii_digit())
                    .find(|part| part.len() == 6)
                    .map(str::to_owned);
                if sign_in_code.is_some() {
                    break;
                }
            }
            std::thread::sleep(Duration::from_millis(200));
        }
        let sign_in_code = sign_in_code.expect("six-digit sign-in code did not reach Mailpit");
        core.verify_code(email, &sign_in_code).unwrap();
        let cleanup = crate::http::Client::new(Duration::from_secs(5))
            .send(crate::http::Request::new(
                crate::http::Method::Delete,
                format!("{mailpit}/api/v1/messages"),
            ))
            .unwrap();
        assert!((200..300).contains(&cleanup.status));
    }

    #[cfg(feature = "shelf")]
    fn library_wrong_key_registration_is_refused(
        first: &crate::shelf::LibraryCore,
        session: &crate::remote::Session,
        api: &str,
        anon: &str,
    ) {
        let wrong_db = std::env::temp_dir().join(format!(
            "dutiva-library-auth-wrong-key-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let wrong_path = wrong_db.to_string_lossy().into_owned();
        let wrong = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&wrong_path),
            &[3; 32],
            &[8; 32],
            api,
            anon,
        )
        .unwrap();
        crate::api::save_test_session(&wrong.borrow().db(), session).unwrap();
        let wrong_answer = wrong
            .library_register_device("Wrongly keyed browser")
            .unwrap_err();
        assert!(
            matches!(wrong_answer, crate::CoreError::InvalidShelf(ref refusal) if refusal == "incompatible_devices"),
            "{wrong_answer:?}"
        );
        assert_eq!(first.library_devices().unwrap().len(), 1);
    }

    #[cfg(feature = "shelf")]
    fn library_live_sign_out_preserves_data(
        core: &crate::shelf::LibraryCore,
        session: &crate::remote::Session,
        device: &str,
        api: &str,
        anon: &str,
    ) {
        core.library_sign_out().unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert!(
            core.library_device_registration()
                .unwrap()
                .is_some_and(|registration| registration.id == device)
        );
        let remote = Supabase::library(api, anon);
        assert!(matches!(
            remote.refresh(&session.refresh_token),
            Err(CoreError::SignedOut)
        ));
    }

    #[cfg(feature = "shelf")]
    fn library_live_transfer_key_to_second(
        first: &crate::shelf::LibraryCore,
        second: &crate::shelf::LibraryCore,
    ) {
        let invitation = second.shelf_transfer_begin().unwrap();
        let offer = first.shelf_transfer_offer(&invitation).unwrap();
        second.shelf_transfer_accept(&offer).unwrap();
        assert_eq!(
            second.shelf_recovery_code().unwrap(),
            first.shelf_recovery_code().unwrap()
        );
    }

    #[cfg(feature = "shelf")]
    fn library_live_rename_second_device(
        first: &crate::shelf::LibraryCore,
        second: &crate::shelf::LibraryCore,
        second_device: &str,
    ) {
        // One key-holding device can rename another; the target vault adopts
        // that authenticated server ciphertext when it next reads inventory,
        // then can rename itself without replaying the stale first ciphertext.
        first
            .library_rename_device(second_device, "Live validation tablet renamed")
            .unwrap();
        assert!(
            first
                .library_devices()
                .unwrap()
                .iter()
                .any(|row| row.id == second_device && row.label == "Live validation tablet renamed")
        );
        assert!(
            second
                .library_devices()
                .unwrap()
                .iter()
                .any(|row| row.id == second_device && row.label == "Live validation tablet renamed")
        );
        assert_eq!(
            second.library_device_registration().unwrap().unwrap().label,
            "Live validation tablet renamed"
        );
        second
            .library_rename_device(second_device, "Live validation tablet final")
            .unwrap();
        assert_eq!(
            second.library_device_registration().unwrap().unwrap().label,
            "Live validation tablet final"
        );
        assert!(
            first
                .library_devices()
                .unwrap()
                .iter()
                .any(|row| row.id == second_device && row.label == "Live validation tablet final")
        );
    }

    #[cfg(feature = "shelf")]
    #[test]
    #[ignore = "needs Library's disposable local Supabase stack; run tool evidence script"]
    fn library_live_device_inventory_paging() {
        let api = std::env::var("LIBRARY_AUTH_API_URL").expect("LIBRARY_AUTH_API_URL");
        let anon = std::env::var("LIBRARY_AUTH_ANON_KEY").expect("LIBRARY_AUTH_ANON_KEY");
        let mailpit = std::env::var("LIBRARY_AUTH_MAILPIT_URL").expect("LIBRARY_AUTH_MAILPIT_URL");
        let db_url = std::env::var("LIBRARY_AUTH_DB_URL").expect("LIBRARY_AUTH_DB_URL");
        let email = format!(
            "library-paging-{}@example.ca",
            uuid::Uuid::new_v4().simple()
        );
        let db = std::env::temp_dir().join(format!(
            "dutiva-library-paging-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let core = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&db.to_string_lossy().into_owned()),
            &[1; 32],
            &[9; 32],
            &api,
            &anon,
        )
        .unwrap();
        library_accept_next_sign_in_code(&core, &api, &anon, &mailpit, &email);
        core.library_register_device("Live paging laptop").unwrap();
        let session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        let key = core.borrow().library_key().unwrap();
        let target = "ffffffff-ffff-4fff-bfff-ffffffffffff";
        let mut values = Vec::new();
        for index in 0usize..=999 {
            let device_id = if index == 999 {
                target.to_owned()
            } else {
                format!("00000000-0000-4000-8000-{index:012x}")
            };
            let ad = format!("dutiva library hosted device v1:{device_id}");
            let plain = serde_json::to_vec(&serde_json::json!({
                "v": 1,
                "label": format!("Synthetic device {index}"),
            }))
            .unwrap();
            let sealed = crate::shelf_seal::seal(&key, &ad, &plain).unwrap();
            let ciphertext = crate::store::hex(&sealed);
            let minute = index / 60;
            let second = index % 60;
            let registered = format!(
                "2027-01-01T{:02}:{:02}:{:02}Z",
                minute / 60,
                minute % 60,
                second
            );
            values.push(format!(
                "('{}','{}',decode('{}','hex'),'{}',null)",
                session.user_id, device_id, ciphertext, registered
            ));
        }
        let sql = format!(
            "insert into public.shelf_devices
  (user_id,device_id,label_ciphertext,registered_at,revoked_at)
values
  {};
",
            values.join(
                ",
  "
            )
        );
        let sql_path = std::env::temp_dir().join(format!(
            "dutiva-library-devices-{}.sql",
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::write(&sql_path, sql).unwrap();
        let output = std::process::Command::new("psql")
            .arg("-X")
            .arg("-v")
            .arg("ON_ERROR_STOP=1")
            .arg("-f")
            .arg(&sql_path)
            .arg(&db_url)
            .output()
            .unwrap();
        let _ = std::fs::remove_file(&sql_path);
        assert!(
            output.status.success(),
            "synthetic device fixture failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );

        let devices = core.library_devices().unwrap();
        println!("LIBRARY_LIVE_DEVICE_ROWS={}", devices.len());
        println!(
            "LIBRARY_LIVE_DEVICE_TARGET_PRESENT={}",
            devices.iter().any(|row| row.id == target)
        );
        assert_eq!(devices.len(), 1001);
        assert!(devices.iter().any(|row| row.id == target));
        assert_eq!(devices.last().map(|row| row.id.as_str()), Some(target));
        println!("LIBRARY_LIVE_DEVICE_PAGING_PASSED");
    }

    #[cfg(feature = "shelf")]
    #[test]
    #[ignore = "needs Library's disposable local Supabase stack; run tool evidence script"]
    fn library_hosted_sign_in_code_against_local_supabase() {
        let api = std::env::var("LIBRARY_AUTH_API_URL").expect("LIBRARY_AUTH_API_URL");
        let anon = std::env::var("LIBRARY_AUTH_ANON_KEY").expect("LIBRARY_AUTH_ANON_KEY");
        let mailpit = std::env::var("LIBRARY_AUTH_MAILPIT_URL").expect("LIBRARY_AUTH_MAILPIT_URL");
        let email = format!("library-auth-{}@example.ca", uuid::Uuid::new_v4().simple());
        let db = std::env::temp_dir().join(format!(
            "dutiva-library-auth-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let db_path = db.to_string_lossy().into_owned();
        let core = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&db_path),
            &[1; 32],
            &[9; 32],
            &api,
            &anon,
        )
        .unwrap();
        library_accept_next_sign_in_code(&core, &api, &anon, &mailpit, &email);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some(email.as_str())
        );
        let device = core
            .library_register_device("Live validation laptop")
            .unwrap();
        let registration = core.library_device_registration().unwrap().unwrap();
        assert_eq!(registration.id, device);
        assert_eq!(registration.label, "Live validation laptop");
        assert!(registration.registered);
        assert_eq!(
            core.library_register_device("Live validation laptop")
                .unwrap(),
            device
        );
        let devices = core.library_devices().unwrap();
        assert_eq!(devices.len(), 1);
        assert_eq!(devices[0].id, device);
        assert_eq!(devices[0].label, "Live validation laptop");
        assert_ne!(devices[0].registered_at, "");
        assert!(!devices[0].revoked);

        // A fresh independently keyed vault signing into the same account is
        // not a second Library device: it cannot open the registered labels,
        // so registration must fail closed before it writes another hosted
        // device. The same account session is copied only to avoid GoTrue's
        // correct repeated-email rate limit; the key mismatch is the real
        // boundary under test.
        let session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        library_wrong_key_registration_is_refused(&core, &session, &api, &anon);

        let collection = core.shelf_save_collection(None, "Live sync shelf").unwrap();
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (0, 1, 0));

        // A second encrypted vault starts with a different library key, then
        // receives the real key through Library's serverless transfer codes.
        // This is a distinct device and vault, not a database copy. The
        // founder-decision recovery-envelope format is still not involved.
        let second_db = std::env::temp_dir().join(format!(
            "dutiva-library-auth-second-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let second_path = second_db.to_string_lossy().into_owned();
        let second = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&second_path),
            &[2; 32],
            &[7; 32],
            &api,
            &anon,
        )
        .unwrap();
        // GoTrue correctly rate-limits repeated email links for one account.
        // The first device already proved the interactive link flow; for this
        // sync validation the second vault carries the same account session,
        // then registers as its own device. The hosted recovery-envelope flow
        // remains the missing production way to arrive here on a new device.
        crate::api::save_test_session(&second.borrow().db(), &session).unwrap();
        assert_eq!(
            second.signed_in_email().unwrap().as_deref(),
            Some(email.as_str())
        );
        // Signing in does not block key adoption: the encrypted vault is
        // still empty and has no hosted registration. The invitation/offer
        // are the real DLT1/DLT2 transfer codes; no plaintext key crosses.
        library_live_transfer_key_to_second(&core, &second);
        let second_device = second
            .library_register_device("Live validation tablet")
            .unwrap();
        assert_ne!(device, second_device);

        library_live_rename_second_device(&core, &second, &second_device);

        let sync = second.library_sync_metadata().unwrap();
        assert_eq!(sync.pulled, 1);
        let pulled = second.shelf_collections().unwrap();
        assert_eq!(pulled.len(), 1);
        assert_eq!(pulled[0].id, collection.id);
        assert_eq!(pulled[0].name, "Live sync shelf");

        second
            .shelf_save_collection(Some(&collection.id), "Live sync shelf renamed")
            .unwrap();
        assert_eq!(second.library_sync_metadata().unwrap().pushed, 1);
        assert_eq!(core.library_sync_metadata().unwrap().pulled, 1);
        assert_eq!(
            core.shelf_collections().unwrap()[0].name,
            "Live sync shelf renamed"
        );

        core.shelf_delete_collection(&collection.id).unwrap();
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        assert_eq!(second.shelf_collections().unwrap().len(), 0);

        // Safe sign-out ends only the auth session. The encrypted vault and
        // durable device registration remain local, while GoTrue must refuse
        // the copied refresh token afterward.
        library_live_sign_out_preserves_data(&second, &session, &second_device, &api, &anon);

        drop(second);
        drop(core);
        for path in [db, second_db] {
            let text = path.to_string_lossy().into_owned();
            let _ = std::fs::remove_file(&path);
            let _ = std::fs::remove_file(format!("{text}-wal"));
            let _ = std::fs::remove_file(format!("{text}-shm"));
        }
    }

    #[cfg(feature = "shelf")]
    fn library_live_import_item(
        core: &crate::shelf::LibraryCore,
        bytes: &[u8],
    ) -> (
        crate::shelf::ShelfItem,
        std::collections::HashMap<String, Vec<u8>>,
    ) {
        let import = core
            .shelf_import_begin(
                "live-upload.bin",
                bytes.len() as u64,
                &bytes[..bytes.len().min(512)],
            )
            .unwrap();
        let mut files = std::collections::HashMap::new();
        for (index, slice) in bytes.chunks(import.slice_size as usize).enumerate() {
            for file in core
                .shelf_import_chunk(&import.id, u32::try_from(index).unwrap(), slice)
                .unwrap()
            {
                files.insert(file.name, file.bytes);
            }
        }
        for file in core.shelf_import_flush(&import.id).unwrap() {
            files.insert(file.name, file.bytes);
        }
        let item = core.shelf_import_finish(&import.id).unwrap();
        (item, files)
    }

    #[cfg(feature = "shelf")]
    fn library_live_remove_hosted_copy(
        core: &crate::shelf::LibraryCore,
        item: &crate::shelf::ShelfItem,
        first: &str,
        database: &str,
    ) {
        // Removing the hosted copy pushes the tombstone first, then uses the
        // same serialized pass to ask storage for exact item object cleanup.
        // Signed PUT evidence is still inside its drain window, so the first
        // answer must be pending rather than a false completion.
        core.shelf_set_place(&item.id, "device").unwrap();
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let done: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(done, 0);
        assert!(core.library_hosted_download(&item.id, first).is_err());

        // The drain window is a security control, so disposable validation
        // advances only the database clock evidence after proving it blocked
        // immediate deletion. The next serialized pass retries the same item
        // cleanup, deletes the due object, and stores exact completion.
        let session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        let sql = format!(
            "update public.shelf_manifest_chunks set last_signed_at = now() - interval '20 minutes' where user_id = '{}'; update public.shelf_chunk_rewrites set last_signed_at = now() - interval '20 minutes' where user_id = '{}'; update public.shelf_object_deletions set not_before = now() - interval '1 second' where user_id = '{}'",
            session.user_id, session.user_id, session.user_id
        );
        let output = std::process::Command::new("psql")
            .arg(database)
            .arg("-X")
            .arg("-q")
            .arg("-c")
            .arg(sql)
            .output()
            .unwrap();
        assert!(output.status.success());
        core.library_sync_metadata().unwrap();
        let done: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(done, 1);
        assert!(core.library_hosted_download(&item.id, first).is_err());
    }

    #[cfg(feature = "shelf")]
    fn library_live_recompact_hosted_chunk(
        core: &crate::shelf::LibraryCore,
        item: &crate::shelf::ShelfItem,
        files: &mut std::collections::HashMap<String, Vec<u8>>,
        first: &str,
    ) -> crate::shelf::ShelfFile {
        // Once item admission gives the server a live chunk reference,
        // recompaction uses the rewrite-specific object generation rather than
        // overwriting the canonical object. The real edge signs it, the real
        // object server receives it, and completion atomically moves the ledger.
        assert!(
            core.shelf_recompact_due(true, true, u32::MAX)
                .unwrap()
                .iter()
                .any(|name| name == first)
        );
        let rewritten = core
            .shelf_recompact_chunk(first, &files[first])
            .unwrap()
            .expect("the compressible live fixture must have a smaller generation");
        assert!(rewritten.bytes.len() < files[first].len());
        files.insert(first.to_owned(), rewritten.bytes.clone());
        core.shelf_recompact_kept(first).unwrap();
        let rewritten_download = core.library_hosted_download(&item.id, first).unwrap();
        assert_eq!(rewritten_download, rewritten.bytes);
        rewritten
    }

    #[cfg(feature = "shelf")]
    fn library_remove_test_dbs(paths: &[std::path::PathBuf]) {
        for path in paths {
            let text = path.to_string_lossy().into_owned();
            let _ = std::fs::remove_file(path);
            let _ = std::fs::remove_file(format!("{text}-wal"));
            let _ = std::fs::remove_file(format!("{text}-shm"));
        }
    }

    #[cfg(feature = "shelf")]
    fn library_live_prove_revocation(
        first_core: &crate::shelf::LibraryCore,
        second_core: &crate::shelf::LibraryCore,
        second_device: &str,
    ) {
        // Revocation is live access-control/inventory housekeeping for that
        // registration only. The first device applies it through the real edge;
        // the revoked identity then fails the active-device boundary. This is
        // deliberately not evidence of key replacement, session revocation or
        // remote erasure.
        first_core.library_revoke_device(second_device).unwrap();
        let inventory = first_core.library_devices().unwrap();
        assert!(
            inventory
                .iter()
                .any(|row| row.id == second_device && row.revoked)
        );
        assert!(matches!(
            second_core.library_sync_metadata(),
            Err(CoreError::Rejected(ref rejection)) if rejection == "device_not_registered"
        ));
        assert!(second_core.library_device_registration().unwrap().is_none());

        // The revoked vault cannot repair itself by keeping the revoked id.
        // Authoritative inventory retires that registration; a replacement is a
        // fresh client-generated device id under the same unchanged library key,
        // after which ordinary metadata sync is active again.
        assert!(
            second_core
                .library_devices()
                .unwrap()
                .iter()
                .any(|row| row.id == second_device && row.revoked)
        );
        assert!(second_core.library_device_registration().unwrap().is_none());
        assert!(matches!(
            second_core.library_sync_metadata(),
            Err(CoreError::InvalidShelf(ref rejection)) if rejection == "device_not_registered"
        ));
        let replacement = second_core
            .library_register_device("Live replacement tablet")
            .unwrap();
        assert_ne!(replacement, second_device);
        assert!(
            second_core
                .library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
        let replacement_inventory = first_core.library_devices().unwrap();
        assert!(
            replacement_inventory
                .iter()
                .any(|row| row.id == second_device && row.revoked)
        );
        assert!(
            replacement_inventory
                .iter()
                .any(|row| row.id == replacement && !row.revoked)
        );
        let sync = second_core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (0, 0, 0));
    }

    #[cfg(feature = "shelf")]
    fn library_live_prove_erasure_crypto_shredding(
        core: &crate::shelf::LibraryCore,
        item_id: &str,
        refresh_token: &str,
        db_path: &str,
        proxy: &str,
        anon: &str,
        api: &str,
    ) {
        let erasure_key_before = core.shelf_recovery_code().unwrap();
        core.library_erase_account().unwrap();
        assert_ne!(core.shelf_recovery_code().unwrap(), erasure_key_before);
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert!(core.library_device_registration().unwrap().is_none());
        assert!(core.shelf_item(item_id).unwrap().is_none());
        let remote = Supabase::library(api, anon);
        assert!(matches!(
            remote.refresh(refresh_token),
            Err(CoreError::SignedOut)
        ));
        let rotated_key = crate::shelf::LibraryCore::shelf_recovery_key_bytes(
            &core.shelf_recovery_code().unwrap(),
        )
        .unwrap();
        let reopened = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(db_path),
            &[1; 32],
            &rotated_key,
            proxy,
            anon,
        )
        .unwrap();
        assert_eq!(
            reopened
                .shelf_items(&crate::shelf::ShelfFilter::default())
                .unwrap(),
            Vec::new()
        );
    }

    #[cfg(feature = "shelf")]
    fn library_live_complete_missing_hosted_upload(
        core: &crate::shelf::LibraryCore,
        item_id: &str,
    ) {
        assert_eq!(core.library_hosted_uploads().unwrap(), Vec::new());
        core.shelf_update(
            item_id,
            dutiva_types::shelf::ShelfEdit {
                title: "Live receiving-device edit".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        assert_ne!(jobs[0].chunks.len(), 0);
        for name in &jobs[0].chunks {
            assert!(core.library_hosted_complete_present(item_id, name).unwrap());
        }
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_hosted_uploads().unwrap(), Vec::new());
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
    }

    #[cfg(feature = "shelf")]
    fn library_live_put_upload(
        core: &crate::shelf::LibraryCore,
        item_id: &str,
        files: &std::collections::HashMap<String, Vec<u8>>,
    ) -> Vec<String> {
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        assert_ne!(jobs[0].chunks.len(), 0);
        for name in &jobs[0].chunks {
            core.library_hosted_put(item_id, name, &files[name], true)
                .unwrap();
        }
        let ready = core.library_hosted_uploads().unwrap();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0].chunks, Vec::<String>::new());
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 0);
        assert_eq!(core.library_hosted_uploads().unwrap(), Vec::new());
        jobs[0].chunks.clone()
    }

    #[cfg(feature = "shelf")]
    fn library_live_hosted_usage(
        core: &crate::shelf::LibraryCore,
        expected_stored: u64,
        updated_floor: Option<&str>,
    ) -> dutiva_types::shelf::LibraryHostedUsage {
        let usage = core.library_hosted_usage().unwrap();
        assert_eq!(usage.allowance_bytes, 5_000_000_000);
        assert_eq!(usage.stored_bytes, expected_stored);
        assert_ne!(usage.updated_at, "");
        if let Some(floor) = updated_floor {
            assert!(usage.updated_at.as_str() >= floor);
        }
        usage
    }

    #[cfg(feature = "shelf")]
    fn library_live_metadata_evidence(database: &str, user_id: &str) -> (u64, u64) {
        let sql = format!(
            "select (select metadata_bytes from public.shelf_usage where user_id = '{user_id}')::text || ':' || (coalesce((select sum(octet_length(ciphertext)) from public.shelf_items where user_id = '{user_id}'), 0) + coalesce((select sum(octet_length(ciphertext)) from public.shelf_collections where user_id = '{user_id}'), 0))::text"
        );
        let output = std::process::Command::new("psql")
            .arg(database)
            .arg("-X")
            .arg("-qAt")
            .arg("-c")
            .arg(sql)
            .output()
            .unwrap();
        assert!(output.status.success());
        let text = String::from_utf8(output.stdout).unwrap();
        let pair = text.trim().split_once(':').unwrap();
        (pair.0.parse().unwrap(), pair.1.parse().unwrap())
    }

    #[cfg(feature = "shelf")]
    #[test]
    #[ignore = "needs Library's disposable local Supabase/object-store evidence script"]
    fn library_hosted_object_upload_against_local_supabase() {
        let proxy = std::env::var("LIBRARY_PROXY_API_URL").expect("LIBRARY_PROXY_API_URL");
        let api = std::env::var("LIBRARY_AUTH_API_URL").expect("LIBRARY_AUTH_API_URL");
        let anon = std::env::var("LIBRARY_AUTH_ANON_KEY").expect("LIBRARY_AUTH_ANON_KEY");
        let mailpit = std::env::var("LIBRARY_AUTH_MAILPIT_URL").expect("LIBRARY_AUTH_MAILPIT_URL");
        let database = std::env::var("LIBRARY_AUTH_DB_URL").expect("LIBRARY_AUTH_DB_URL");
        let email = format!(
            "library-upload-{}@example.ca",
            uuid::Uuid::new_v4().simple()
        );
        let db = std::env::temp_dir().join(format!(
            "dutiva-library-upload-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let db_path = db.to_string_lossy().into_owned();
        let core = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&db_path),
            &[1; 32],
            &[9; 32],
            &proxy,
            &anon,
        )
        .unwrap();
        library_accept_next_sign_in_code(&core, &api, &anon, &mailpit, &email);
        let session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        let first_device = core
            .library_register_device("Live object upload laptop")
            .unwrap();
        let empty_usage = library_live_hosted_usage(&core, 0, None);
        assert_eq!(empty_usage.metadata_bytes, 0);

        let phrase = b"Library hosted recompaction evidence keeps ciphertext authenticated. ";
        let mut bytes = phrase.repeat(3_000);
        bytes.truncate(150_000);
        let (item, mut files) = library_live_import_item(&core, &bytes);
        core.shelf_set_place(&item.id, "synced").unwrap();

        let uploaded_chunks = library_live_put_upload(&core, &item.id, &files);
        let expected_usage = files.values().map(|bytes| bytes.len() as u64).sum::<u64>();
        library_live_hosted_usage(&core, expected_usage, Some(&empty_usage.updated_at));

        let first = uploaded_chunks[0].clone();
        let downloaded = core.library_hosted_download(&item.id, &first).unwrap();
        assert_eq!(downloaded, files[&first]);
        core.library_hosted_downloaded(&item.id, &first, &downloaded)
            .unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (0, 1, 0));
        let usage = core.library_hosted_usage().unwrap();
        let (measured, independent) = library_live_metadata_evidence(&database, &session.user_id);
        assert_eq!(usage.metadata_bytes, measured);
        assert_eq!(measured, independent);
        assert!(measured > 0);

        let rewritten = library_live_recompact_hosted_chunk(&core, &item, &mut files, &first);

        // A second encrypted vault with the same library key is the truthful
        // pre-recovery-envelope shape for a distinct device. It receives the
        // item metadata through the real edge/PostgreSQL admission and feed,
        // then proves the hosted object ciphertext independent of the first
        // device's vault rows.
        let second_db = std::env::temp_dir().join(format!(
            "dutiva-library-upload-second-{}.db",
            uuid::Uuid::new_v4().simple()
        ));
        let second_path = second_db.to_string_lossy().into_owned();
        let second = crate::shelf::LibraryCore::open_hosted(
            std::path::Path::new(&second_path),
            &[2; 32],
            &[9; 32],
            &proxy,
            &anon,
        )
        .unwrap();
        crate::api::save_test_session(&second.borrow().db(), &session).unwrap();
        let second_device = second
            .library_register_device("Live object upload tablet")
            .unwrap();
        assert_ne!(second_device, first_device);
        let sync = second.library_sync_metadata().unwrap();
        assert_eq!(sync.pulled, 1);
        let pulled = second.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(pulled.place, "synced");
        assert_eq!(pulled.title, item.title);
        library_live_complete_missing_hosted_upload(&second, &item.id);
        let second_download = second.library_hosted_download(&item.id, &first).unwrap();
        assert_eq!(second_download, rewritten.bytes);
        second
            .library_hosted_downloaded(&item.id, &first, &second_download)
            .unwrap();

        library_live_prove_revocation(&core, &second, &second_device);

        library_live_remove_hosted_copy(&core, &item, &first, &database);
        library_live_hosted_usage(&core, 0, None);

        // Object cleanup is drained above, so erasure must finish Auth deletion
        // immediately while wiping and crypto-shredding this vault onto a fresh key.
        library_live_prove_erasure_crypto_shredding(
            &core,
            &item.id,
            &session.refresh_token,
            &db_path,
            &proxy,
            &anon,
            &api,
        );

        drop((second, core));
        library_remove_test_dbs(&[db, second_db]);
    }

    #[cfg(feature = "shelf")]
    #[test]
    fn hosted_usage_rows_fail_closed_unless_exactly_one() {
        assert!(exactly_one(Vec::<LibraryUsageGaugeRow>::new()).is_err());
        let row = || LibraryUsageGaugeRow {
            stored_bytes: 0,
            metadata_bytes: 0,
            updated_at: "2026-12-19T00:00:00Z".into(),
        };
        assert!(exactly_one(vec![row()]).is_ok());
        assert!(exactly_one(vec![row(), row()]).is_err());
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
