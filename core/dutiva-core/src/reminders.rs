//! Reminders (Wellness): the member's rhythm for one quiet daily push, as
//! the web has it (the Wellness repo, `src/lib/notifications.ts`). The
//! server (`portal-notify`) sends at the member's time only when something
//! is still open that day, and the push carries no words: nothing about
//! the record rides the wire.
//!
//! The rules live here:
//! - a time is `HH:MM`, member-local;
//! - days are a weekday bitmask, Monday 1 to Sunday 64 (127 is every
//!   day), and at least one day while a reminder is on;
//! - a quiet week pauses through an ISO date without losing the rest;
//! - a push endpoint is an `https` address with its two keys, the one
//!   thing the server stores to reach this browser, and is removed when
//!   the member turns reminders off here;
//! - a device token is the same for a native app: the OS's APNs/FCM
//!   address (`portal_device_tokens`), re-saved on rotation, dropped on
//!   sign-out.
//!
//! Online only. A malformed value is refused as
//! [`CoreError::Rejected`]`("invalid_reminder")` before anything is sent.

use serde_json::{Value, json};

use crate::error::{CoreError, Result};
use crate::wellness_work::WellnessCoreRef;

/// The member's reminder settings.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReminderPrefs {
    /// A ping when today's check-in isn't done.
    pub checkin: bool,
    /// The same ping when a habit is still open.
    pub habits: bool,
    /// `HH:MM`, member-local.
    pub time_local: String,
    /// Weekday bitmask: Monday 1 … Sunday 64; 127 is every day.
    pub days: u8,
    /// Paused through this member-local date (`YYYY-MM-DD`), or not.
    pub quiet_until: Option<String>,
}

impl Default for ReminderPrefs {
    /// The web's defaults: off, 19:30, every day.
    fn default() -> Self {
        Self {
            checkin: false,
            habits: false,
            time_local: "19:30".into(),
            days: 127,
            quiet_until: None,
        }
    }
}

fn invalid() -> CoreError {
    CoreError::Rejected("invalid_reminder".into())
}

fn check(p: &ReminderPrefs) -> Result<()> {
    let ok_time = matches!(
        p.time_local.as_bytes(),
        [h1 @ b'0'..=b'2', h2 @ b'0'..=b'9', b':', b'0'..=b'5', b'0'..=b'9']
            if (*h1 - b'0') * 10 + (*h2 - b'0') < 24
    );
    let ok_days = p.days <= 127 && (p.days > 0 || !(p.checkin || p.habits));
    let ok_quiet = p.quiet_until.as_deref().is_none_or(|d| {
        time::Date::parse(d, time::macros::format_description!("[year]-[month]-[day]")).is_ok()
    });
    if ok_time && ok_days && ok_quiet {
        Ok(())
    } else {
        Err(invalid())
    }
}

/// A key as the browser gives it: unpadded base64url, short.
fn base64url(v: &str) -> bool {
    !v.is_empty()
        && v.len() <= 256
        && v.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// A value inside a `PostgREST` filter: percent-encoded.
fn encoded(v: &str) -> String {
    v.bytes()
        .map(|b| {
            if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) {
                (b as char).to_string()
            } else {
                format!("%{b:02X}")
            }
        })
        .collect()
}

impl WellnessCoreRef<'_> {
    /// The member's reminder settings, or the defaults before any are saved.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub(crate) fn reminder_prefs(&self) -> Result<ReminderPrefs> {
        let session = self.fresh_session()?;
        let rows = self.remote.get_rows(
            &session.access_token,
            "/rest/v1/portal_notification_prefs?select=checkin_enabled,habits_enabled,time_local,days,quiet_until",
        )?;
        let Some(row) = rows.as_array().and_then(|r| r.first()) else {
            return Ok(ReminderPrefs::default());
        };
        let d = ReminderPrefs::default();
        Ok(ReminderPrefs {
            checkin: row["checkin_enabled"].as_bool().unwrap_or(d.checkin),
            habits: row["habits_enabled"].as_bool().unwrap_or(d.habits),
            // The server keeps seconds ("19:30:00"); the member sets minutes.
            time_local: row["time_local"]
                .as_str()
                .map_or(d.time_local, |t| t.chars().take(5).collect()),
            days: row["days"]
                .as_u64()
                .and_then(|v| u8::try_from(v).ok())
                .unwrap_or(d.days),
            quiet_until: row["quiet_until"].as_str().map(str::to_owned),
        })
    }

    /// Saves the member's reminder settings.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for a malformed time, days or date;
    /// `SignedOut`, `Offline`, `Server`.
    pub(crate) fn save_reminder_prefs(&self, prefs: &ReminderPrefs) -> Result<()> {
        check(prefs)?;
        let session = self.fresh_session()?;
        self.remote.upsert_member_row(
            &session.access_token,
            "portal_notification_prefs",
            "user_id",
            &json!({
                "user_id": session.user_id,
                "checkin_enabled": prefs.checkin,
                "habits_enabled": prefs.habits,
                "time_local": prefs.time_local,
                "days": prefs.days,
                "quiet_until": prefs.quiet_until.as_ref().map_or(Value::Null, |d| json!(d)),
            }),
        )
    }

    /// Keeps where to reach this browser (its push subscription): the
    /// endpoint and its two keys, as the browser gave them.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for an endpoint that isn't `https` or
    /// keys that aren't base64url; `SignedOut`, `Offline`, `Server`.
    pub(crate) fn save_push_endpoint(
        &self,
        endpoint: &str,
        p256dh: &str,
        auth: &str,
    ) -> Result<()> {
        if !endpoint.starts_with("https://")
            || endpoint.len() > 2048
            || !base64url(p256dh)
            || !base64url(auth)
        {
            return Err(invalid());
        }
        let session = self.fresh_session()?;
        self.remote.upsert_member_row(
            &session.access_token,
            "portal_push_subscriptions",
            "endpoint",
            &json!({
                "user_id": session.user_id,
                "endpoint": endpoint,
                "p256dh": p256dh,
                "auth": auth,
            }),
        )
    }

    /// Forgets this browser's push address on the server.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub(crate) fn drop_push_endpoint(&self, endpoint: &str) -> Result<()> {
        let session = self.fresh_session()?;
        self.remote.delete_rows(
            &session.access_token,
            &format!(
                "/rest/v1/portal_push_subscriptions?endpoint=eq.{}",
                encoded(endpoint)
            ),
        )
    }

    /// Keeps a native device's push address: the token the OS issues
    /// (`apns` on iOS, `fcm` on Android), saved again whenever the OS
    /// rotates it. The server fans the same fixed-text wake to it as to
    /// the web endpoints — nothing member-shaped rides this either.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for a platform other than `apns`/
    /// `fcm` or a token outside the server's 8–4096 bound; `SignedOut`,
    /// `Offline`, `Server`.
    pub(crate) fn save_device_token(&self, platform: &str, token: &str) -> Result<()> {
        let t = token.trim();
        if !matches!(platform, "apns" | "fcm") || !(8..=4096).contains(&t.len()) {
            return Err(invalid());
        }
        let session = self.fresh_session()?;
        self.remote.upsert_member_row(
            &session.access_token,
            "portal_device_tokens",
            "user_id,token",
            &json!({
                "user_id": session.user_id,
                "platform": platform,
                "token": t,
            }),
        )
    }

    /// Forgets a native device's push address — sign-out, a rotated-away
    /// token, reminders off. RLS scopes the delete to the member's rows.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub(crate) fn drop_device_token(&self, token: &str) -> Result<()> {
        let session = self.fresh_session()?;
        self.remote.delete_rows(
            &session.access_token,
            &format!("/rest/v1/portal_device_tokens?token=eq.{}", encoded(token)),
        )
    }
}

#[cfg(test)]
mod tests {
    use std::sync::{Arc, Mutex};

    use time::OffsetDateTime;

    use super::*;
    use crate::store::Store;

    type Calls = Arc<Mutex<Vec<(String, String, Value)>>>;

    struct Remote {
        rows: Value,
        calls: Calls,
    }

    impl crate::remote::Remote for Remote {
        fn domain(&self) -> &'static str {
            "wellness"
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn verify_code(&self, _: &str, _: &str) -> Result<crate::remote::Session> {
            Ok(crate::remote::Session {
                access_token: "t".into(),
                refresh_token: "r".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: "u1".into(),
                email: "m@example.ca".into(),
            })
        }
        fn get_user(&self, _: &str) -> Result<crate::remote::AuthUser> {
            Err(CoreError::Offline)
        }
        fn refresh(&self, _: &str) -> Result<crate::remote::Session> {
            Err(CoreError::Offline)
        }
        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            Err(CoreError::Offline)
        }
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            Err(CoreError::Offline)
        }
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            Err(CoreError::Offline)
        }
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
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            self.calls
                .lock()
                .unwrap()
                .push(("get".into(), path.into(), Value::Null));
            Ok(self.rows.clone())
        }
        fn upsert_member_row(
            &self,
            _: &str,
            table: &str,
            on_conflict: &str,
            row: &Value,
        ) -> Result<()> {
            self.calls.lock().unwrap().push((
                format!("upsert {table}"),
                on_conflict.into(),
                row.clone(),
            ));
            Ok(())
        }
        fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
            self.calls
                .lock()
                .unwrap()
                .push(("delete".into(), path.into(), Value::Null));
            Ok(())
        }
    }

    use crate::Core;
    fn core(rows: Value) -> (Core, Calls) {
        let calls = Calls::default();
        let core = Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(Remote {
                rows,
                calls: calls.clone(),
            }),
        );
        core.verify_code("m@example.ca", "000000").unwrap();
        (core, calls)
    }

    #[test]
    fn before_any_are_saved_the_web_defaults() {
        let (core, _) = core(json!([]));
        assert_eq!(
            core.wellness().reminder_prefs().unwrap(),
            ReminderPrefs::default()
        );
    }

    #[test]
    fn saved_settings_read_back_in_minutes() {
        let (core, _) = core(json!([{
            "checkin_enabled": true, "habits_enabled": false,
            "time_local": "08:15:00", "days": 31, "quiet_until": "2026-11-25"
        }]));
        let p = core.wellness().reminder_prefs().unwrap();
        assert!(p.checkin && !p.habits);
        assert_eq!((p.time_local.as_str(), p.days), ("08:15", 31));
        assert_eq!(p.quiet_until.as_deref(), Some("2026-11-25"));
    }

    #[test]
    fn a_save_is_the_members_own_row_and_malformed_values_never_leave() {
        let (core, calls) = core(json!([]));
        let mut p = ReminderPrefs {
            checkin: true,
            time_local: "21:05".into(),
            ..ReminderPrefs::default()
        };
        core.wellness().save_reminder_prefs(&p).unwrap();
        {
            let calls = calls.lock().unwrap();
            let (what, conflict, row) = &calls[0];
            assert_eq!(
                (what.as_str(), conflict.as_str()),
                ("upsert portal_notification_prefs", "user_id")
            );
            assert_eq!(row["user_id"], "u1");
            assert_eq!(row["time_local"], "21:05");
            assert_eq!(row["quiet_until"], Value::Null);
        }
        for bad in ["24:00", "9:30", "12:60", "noon"] {
            p.time_local = bad.into();
            assert!(
                matches!(core.wellness().save_reminder_prefs(&p), Err(CoreError::Rejected(c)) if c == "invalid_reminder"),
                "{bad}"
            );
        }
        p.time_local = "07:00".into();
        p.days = 0;
        assert!(core.wellness().save_reminder_prefs(&p).is_err());
        p.days = 128;
        assert!(core.wellness().save_reminder_prefs(&p).is_err());
        p.days = 127;
        p.quiet_until = Some("next week".into());
        assert!(core.wellness().save_reminder_prefs(&p).is_err());
        // Off, no day is fine: nothing will be sent.
        let off = ReminderPrefs {
            days: 0,
            ..ReminderPrefs::default()
        };
        core.wellness().save_reminder_prefs(&off).unwrap();
        assert_eq!(calls.lock().unwrap().len(), 2);
    }

    #[test]
    fn a_push_address_is_kept_and_dropped_and_only_a_real_one_is_sent() {
        let (core, calls) = core(json!([]));
        let endpoint = "https://push.example/abc?x=1&y=2";
        core.wellness()
            .save_push_endpoint(endpoint, "BPk-_x", "a1b2")
            .unwrap();
        core.wellness().drop_push_endpoint(endpoint).unwrap();
        assert!(
            core.wellness()
                .save_push_endpoint("http://push.example/a", "k", "a")
                .is_err()
        );
        assert!(
            core.wellness()
                .save_push_endpoint(endpoint, "k+/=", "a")
                .is_err()
        );
        let calls = calls.lock().unwrap();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0].0, "upsert portal_push_subscriptions");
        assert_eq!(calls[0].1, "endpoint");
        assert_eq!(calls[0].2["endpoint"], endpoint);
        // The address is encoded inside the filter, never splitting it.
        assert_eq!(
            calls[1].1,
            "/rest/v1/portal_push_subscriptions?endpoint=eq.https%3A%2F%2Fpush.example%2Fabc%3Fx%3D1%26y%3D2"
        );
    }

    #[test]
    fn a_device_token_is_saved_and_dropped_and_only_a_real_one_is_sent() {
        let (core, calls) = core(json!([]));
        let token = "fcm-token_ABC:123&x=1";
        core.wellness().save_device_token("fcm", token).unwrap();
        core.wellness().drop_device_token(token).unwrap();
        assert!(
            core.wellness()
                .save_device_token("apns", &"a".repeat(64))
                .is_ok()
        );
        assert!(core.wellness().save_device_token("gcm", token).is_err());
        assert!(core.wellness().save_device_token("fcm", "short").is_err());
        assert!(core.wellness().save_device_token("fcm", "   ").is_err());
        let calls = calls.lock().unwrap();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[0].0, "upsert portal_device_tokens");
        assert_eq!(calls[0].1, "user_id,token");
        assert_eq!(calls[0].2["platform"], "fcm");
        assert_eq!(calls[0].2["token"], token);
        assert_eq!(
            calls[1].1,
            "/rest/v1/portal_device_tokens?token=eq.fcm-token_ABC%3A123%26x%3D1"
        );
    }
}
