//! Your data (Wellness), as the web's You page has it: what Mira may read
//! and a way to stop all of it at once, whether Mira may use services
//! outside Canada, a copy of everything, and erasing the account.
//!
//! The rules live here, not in the apps:
//! - the count is what this device knows Mira may read: journal pages,
//!   record items and check-ins the member shared, with a part whose
//!   journey switch is off counting nothing;
//! - stopping all sharing lands on the device at once, as any change does,
//!   and goes out with the next sync; each page is withdrawn from Mira's
//!   index as it goes. A page shared on another device since the last
//!   sync comes back shared with that sync and is counted again;
//! - the journey switches ([`JOURNEY_PARTS`]) are the master switches
//!   over what Mira may read, one per part of the journey. A part that is
//!   off withdraws its items from Mira's index (or, for record events,
//!   from the column Mira reads) with the next sync, while the member's
//!   per-entry choice stays as they set it — turning the part back on
//!   shares those items again. Pattern memories are the exception: their
//!   consent is a timestamp, so turning patterns off records which ones
//!   were withdrawn and turning it back on restores those, and only those;
//! - consent to services outside Canada (`cloud_ai_consent_at`) is off by
//!   default, read and written online only, never guessed;
//! - consent to services outside Canada (`cloud_ai_consent_at`) is off by
//!   default, read and written online only, never guessed;
//! - the copy holds only the member's own rows, filtered by owner (read
//!   policies also return other members' published posts), table by table
//!   as the web's export plan, plus what lives only on this device;
//! - erasing is the server's (`portal-account`: media, every row, then
//!   the account); this device forgets everything only after it succeeded.

#[cfg(feature = "journal")]
use rusqlite::{OptionalExtension, params};

use serde_json::{Map, Value, json};
use time::OffsetDateTime;

use crate::api::Core;
use crate::error::{CoreError, Result};
#[cfg(feature = "journal")]
use crate::remote::Session;
#[cfg(feature = "journal")]
use crate::store::SQLITE_NEW_UUID;
use crate::store::Store;
#[cfg(feature = "journal")]
use uuid::Uuid;

/// What "everything the member owns" means, table by table: the owner
/// column(s) and the columns to take (the web's `EXPORT_PLAN`).
/// Invest's copy (phase 6 of the native plan): every table the web
/// app's export reads, plus the rows it misses (check-up answers, a
/// check-up's history, chat attachments' records, calls and their scores,
/// research themes, profile preferences, access and AI usage records;
/// attachment bytes stay out, as photos do here). Each is the holder's
/// own rows, by `user_id`.
const INVEST_EXPORT_PLAN: &[&str] = &[
    "invest_access",
    "invest_accounts",
    "invest_positions",
    "invest_watchlist",
    "invest_strategies",
    "invest_signals",
    "invest_orders",
    "invest_order_fills",
    "invest_bot_runs",
    "invest_theses",
    "invest_check_answers",
    "invest_thesis_events",
    "invest_goals",
    "invest_charters",
    "invest_decisions",
    "invest_scan_items",
    "invest_memories",
    "invest_memory_items",
    "invest_book_snapshots",
    "invest_cash_events",
    "invest_recurring_contributions",
    "invest_stress_scenarios",
    "invest_sync_tombstones",
    "agent_suggestions",
    "ai_usage_claims",
    "ai_telemetry_events",
    "invest_chat_threads",
    "invest_chat_messages",
    "invest_chat_attachments",
    "invest_news_source_mutes",
    "invest_user_profile",
    "invest_market_snapshots",
    "invest_calls",
    "invest_call_scores",
    "invest_idea_themes",
    "profiles",
];

/// Tables without an `id` still page in a deterministic order; an unordered
/// offset scan can overlap or skip rows between requests. Empty means the
/// table is one row per holder by construction.
fn invest_export_order(table: &str) -> &'static str {
    match table {
        "invest_access" | "invest_user_profile" | "profiles" => "",
        "invest_sync_tombstones" => "&order=coll.asc,row_id.asc",
        "invest_news_source_mutes" => "&order=source.asc",
        "invest_market_snapshots" => "&order=asset_class.asc,symbol.asc,source.asc",
        _ => "&order=id.asc",
    }
}

/// Wellness tables without an `id` still need a deterministic paging
/// order. Empty means one row per member by construction.
fn wellness_export_order(table: &str) -> &'static str {
    match table {
        "portal_members"
        | "portal_entitlements"
        | "portal_notification_prefs"
        | "member_standing" => "",
        "portal_habit_logs" => "&order=habit_id.asc,day.asc",
        "portal_sync_tombstones" => "&order=coll.asc,row_id.asc",
        "community_space_members" => "&order=space_id.asc",
        "community_holds" | "community_saves" => "&order=post_id.asc",
        "community_note_blocks" => "&order=blocked_id.asc",
        _ => "&order=id.asc",
    }
}

const EXPORT_PLAN: &[(&str, &[&str], &str)] = &[
    ("portal_members", &["user_id"], "*"),
    ("portal_checkins", &["user_id"], "*"),
    ("portal_habits", &["user_id"], "*"),
    ("portal_habit_logs", &["user_id"], "*"),
    ("portal_journal_entries", &["user_id"], "*"),
    ("portal_chat_threads", &["user_id"], "*"),
    ("portal_chat_messages", &["user_id"], "*"),
    ("portal_mira_memories", &["user_id"], "*"),
    ("portal_memory_items", &["user_id"], "*"),
    ("portal_mira_letters", &["user_id"], "*"),
    ("portal_entitlements", &["user_id"], "*"),
    ("portal_mira_turns", &["user_id"], "*"),
    ("portal_screenings", &["user_id"], "*"),
    ("portal_exercise_runs", &["user_id"], "*"),
    ("portal_health_items", &["user_id"], "*"),
    ("portal_path_enrollments", &["user_id"], "*"),
    ("portal_guide_sections", &["user_id"], "*"),
    ("portal_guide_lines", &["user_id"], "*"),
    ("portal_guide_markers", &["user_id"], "*"),
    ("portal_guide_versions", &["user_id"], "*"),
    ("portal_mira_feedback", &["user_id"], "*"),
    ("portal_notification_prefs", &["user_id"], "*"),
    ("portal_push_subscriptions", &["user_id"], "*"),
    // portal_device_tokens stays out on purpose: a native push address
    // is re-registerable infrastructure, not part of the member's record.
    ("portal_sync_tombstones", &["user_id"], "*"),
    // The text Mira indexed for the member; the vectors are noise in a file.
    (
        "portal_embeddings",
        &["user_id"],
        "id,scope,source_table,source_id,chunk_index,content,embedding_model,created_at",
    ),
    ("community_handles", &["user_id"], "*"),
    ("community_space_members", &["member_id"], "*"),
    ("community_posts", &["author_id"], "*"),
    ("community_reports", &["reporter_id"], "*"),
    ("community_checkins", &["user_id"], "*"),
    ("community_checkin_holds", &["user_id"], "*"),
    ("community_follows", &["follower_id"], "*"),
    ("community_holds", &["member_id"], "*"),
    ("community_saves", &["member_id"], "*"),
    ("member_standing", &["user_id"], "*"),
    ("community_note_threads", &["member_a", "member_b"], "*"),
    ("community_note_requests", &["sender_id"], "*"),
    ("community_note_messages", &["author_id"], "*"),
    ("community_note_blocks", &["blocker_id"], "*"),
    ("community_note_reports", &["reporter_id"], "*"),
];

/// The four parts of the journey the member can open or close to Mira
/// (S7): the mood chart (check-ins), the milestones (record events), the
/// journal, and Mira's patterns (pattern memories).
pub const JOURNEY_PARTS: [&str; 4] = ["mood_chart", "milestones", "journal", "patterns"];

/// Which parts of the journey Mira may read: one switch per part, all
/// open until the member closes one.
#[derive(Debug, Clone, PartialEq, Eq)]
#[allow(clippy::struct_excessive_bools)] // Four independent switches:
// one per part, each flipped on its own; enums would be ceremony.
pub struct JourneyPrivacy {
    /// The twelve-week mood chart: the member's check-ins.
    pub mood_chart: bool,
    /// The milestone timeline: the moments from Your record.
    pub milestones: bool,
    /// The journal pages.
    pub journal: bool,
    /// The patterns Mira noticed: her pattern memories.
    pub patterns: bool,
}

/// Authoritative server revisions for the four independent journey switches.
#[cfg(feature = "journal")]
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct JourneyPrivacyRevisions {
    /// Mood-chart synchronization revision.
    pub mood_chart: Option<i64>,
    /// Milestones synchronization revision.
    pub milestones: Option<i64>,
    /// Journal synchronization revision.
    pub journal: Option<i64>,
    /// Patterns synchronization revision.
    pub patterns: Option<i64>,
}

#[cfg(feature = "journal")]
impl JourneyPrivacyRevisions {
    fn for_part(&self, part: &str) -> Option<i64> {
        match part {
            "mood_chart" => self.mood_chart,
            "milestones" => self.milestones,
            "journal" => self.journal,
            "patterns" => self.patterns,
            _ => None,
        }
    }
}

/// The server's journey-consent state plus its per-part synchronization authority.
#[cfg(feature = "journal")]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServerJourneyPrivacy {
    /// The four member-visible switch states.
    pub privacy: JourneyPrivacy,
    /// The independent server revision for each switch.
    pub revisions: JourneyPrivacyRevisions,
}

#[cfg(feature = "journal")]
impl ServerJourneyPrivacy {
    pub(crate) fn allowed(&self, part: &str) -> bool {
        match part {
            "mood_chart" => self.privacy.mood_chart,
            "milestones" => self.privacy.milestones,
            "journal" => self.privacy.journal,
            "patterns" => self.privacy.patterns,
            _ => true,
        }
    }

    pub(crate) fn revision(&self, part: &str) -> Option<i64> {
        self.revisions.for_part(part)
    }
}

#[cfg(feature = "journal")]
type JourneyCopyRow = (Option<String>, i64, Option<i64>, Option<i64>);
#[cfg(feature = "journal")]
type JourneyCopyStateRow = (Option<String>, i64, Option<i64>, Option<i64>, i64);

/// One queued journey-consent admission.
#[cfg(feature = "journal")]
pub(crate) struct QueuedJourneyPrivacy {
    /// The switch (`mood_chart`, `milestones`, `journal`, or `patterns`).
    pub part: String,
    /// Whether Mira may read that part.
    pub allowed: bool,
    /// This device's revision of the switch.
    pub revision: i64,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this mutation compares against.
    pub base_revision: Option<i64>,
}

impl JourneyPrivacy {
    /// Everything open, as before these switches existed.
    #[must_use]
    pub fn all_allowed() -> Self {
        Self {
            mood_chart: true,
            milestones: true,
            journal: true,
            patterns: true,
        }
    }
}

#[cfg(feature = "journal")]
impl Store {
    /// Whether Mira may read one part of the journey: the switch for it,
    /// or shared when the member never touched it (today's behaviour).
    pub(crate) fn journey_allowed(&self, part: &str) -> Result<bool> {
        let allowed: Option<i64> = self
            .conn
            .query_row(
                "SELECT allowed FROM journey_privacy WHERE part = ?1",
                [part],
                |r| r.get(0),
            )
            .optional()?;
        Ok(allowed.unwrap_or(1) == 1)
    }

    /// All four switches.
    pub(crate) fn journey_privacy(&self) -> Result<JourneyPrivacy> {
        Ok(JourneyPrivacy {
            mood_chart: self.journey_allowed("mood_chart")?,
            milestones: self.journey_allowed("milestones")?,
            journal: self.journey_allowed("journal")?,
            patterns: self.journey_allowed("patterns")?,
        })
    }

    /// Writes one switch, dirty until the server admits this exact revision.
    pub(crate) fn set_journey_gate(&self, part: &str, allowed: bool) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO journey_privacy (part, allowed, synced, revision, sync_op_id)
             VALUES (?1, ?2, 0, 1, ?3)
             ON CONFLICT (part) DO UPDATE SET allowed = excluded.allowed, synced = 0,
               revision = revision + 1,
               error = CASE WHEN journey_privacy.error IN ('sync_conflict', 'key_conflict')
                            THEN journey_privacy.error ELSE NULL END,
               sync_op_id = CASE WHEN journey_privacy.error IN ('sync_conflict', 'key_conflict')
                                 THEN journey_privacy.sync_op_id ELSE excluded.sync_op_id END",
            params![part, i64::from(allowed), operation_id],
        )?;
        Ok(())
    }

    /// One queued switch revision and its durable operation identity.
    pub(crate) fn queued_journey_privacy(&self) -> Result<Vec<QueuedJourneyPrivacy>> {
        self.conn.execute(
            &format!(
                "UPDATE journey_privacy SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE synced = 0 AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT part, allowed, revision, sync_op_id, server_revision FROM journey_privacy
                 WHERE synced = 0 AND error IS NULL ORDER BY part",
            )?
            .query_map([], |r| {
                Ok(QueuedJourneyPrivacy {
                    part: r.get(0)?,
                    allowed: r.get::<_, i64>(1)? == 1,
                    revision: r.get(2)?,
                    operation_id: r.get(3)?,
                    base_revision: r.get(4)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    /// Whether this part has no held local mutation or refusal.
    pub(crate) fn journey_part_clean(&self, part: &str) -> Result<bool> {
        let state: Option<(i64, Option<String>)> = self
            .conn
            .query_row(
                "SELECT synced, error FROM journey_privacy WHERE part = ?1",
                [part],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        Ok(state.is_none_or(|(synced, error)| synced == 1 && error.is_none()))
    }

    /// The server refusal currently held for one journey-consent part.
    /// This is transport state, never member-facing copy.
    pub(crate) fn journey_sync_error(&self, part: &str) -> Result<Option<String>> {
        Ok(self
            .conn
            .query_row(
                "SELECT error FROM journey_privacy WHERE part = ?1",
                [part],
                |r| r.get(0),
            )
            .optional()?
            .flatten())
    }

    /// Marks one revision admitted, or keeps its server refusal without
    /// presenting it as success. A later member choice stays held instead.
    pub(crate) fn journey_part_result(
        &self,
        part: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE journey_privacy SET
               synced = CASE WHEN ?3 IS NULL AND revision = ?2 THEN 1 ELSE synced END,
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               server_copy_read = CASE WHEN ?3 IS NULL AND revision = ?2 THEN 0 ELSE server_copy_read END,
               server_copy_allowed = CASE WHEN ?3 IS NULL AND revision = ?2 THEN NULL ELSE server_copy_allowed END,
               server_copy_revision = CASE WHEN ?3 IS NULL AND revision = ?2 THEN NULL ELSE server_copy_revision END
             WHERE part = ?1",
            params![part, revision, error],
        )?;
        if let Some(server_revision) = server_revision {
            // Even when the member changed the part again while this network
            // call was in flight, the admitted earlier revision is in that
            // newer mutation's causal history. Never move the base backward
            // if a pull already knows something newer.
            self.conn.execute(
                "UPDATE journey_privacy SET server_revision = max(coalesce(server_revision, 0), ?2)
                 WHERE part = ?1",
                params![part, server_revision],
            )?;
        }
        Ok(())
    }

    /// Keeps the authoritative server choice beside a conflicted local one.
    pub(crate) fn capture_journey_server_copies(
        &self,
        server: &ServerJourneyPrivacy,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        for part in JOURNEY_PARTS {
            tx.execute(
                "UPDATE journey_privacy SET server_copy_read = 1,
                   server_copy_allowed = ?2, server_copy_revision = ?3
                 WHERE part = ?1 AND error IN ('sync_conflict', 'key_conflict')",
                params![part, i64::from(server.allowed(part)), server.revision(part)],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Accepts the authoritative choice last read after a compare-write conflict.
    /// Returns whether a conflicted part was reconciled.
    pub(crate) fn journey_use_server_part(&self, part: &str) -> Result<Option<bool>> {
        let current: Option<JourneyCopyRow> = self
            .conn
            .query_row(
                "SELECT error, server_copy_read, server_copy_allowed, server_copy_revision
                 FROM journey_privacy WHERE part = ?1",
                [part],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .optional()?;
        let Some((error, copy_read, copy_allowed, copy_revision)) = current else {
            return Ok(None);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict"))
            || copy_read != 1
            || copy_allowed.is_none()
        {
            return Ok(None);
        }
        self.conn.execute(
            "UPDATE journey_privacy SET allowed = ?2, synced = 1, revision = 0,
               error = NULL, sync_op_id = NULL, server_revision = ?3,
               server_copy_read = 0, server_copy_allowed = NULL, server_copy_revision = NULL
             WHERE part = ?1",
            params![part, copy_allowed, copy_revision],
        )?;
        Ok(copy_allowed.map(|allowed| allowed == 1))
    }

    /// Reapplies the conflicted local choice over the authoritative revision last read.
    /// Returns whether a conflicted part was rebased.
    pub(crate) fn journey_keep_local_part(&self, part: &str) -> Result<bool> {
        let current: Option<JourneyCopyStateRow> = self
            .conn
            .query_row(
                "SELECT error, server_copy_read, server_copy_allowed, server_copy_revision, revision
                 FROM journey_privacy WHERE part = ?1",
                [part],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
            )
            .optional()?;
        let Some((error, copy_read, copy_allowed, copy_revision, revision)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict"))
            || copy_read != 1
            || copy_allowed.is_none()
        {
            return Ok(false);
        }
        self.conn.execute(
            "UPDATE journey_privacy SET revision = ?2, error = NULL,
               server_revision = ?3, sync_op_id = ?4,
               server_copy_read = 0, server_copy_allowed = NULL, server_copy_revision = NULL
             WHERE part = ?1",
            params![
                part,
                revision + 1,
                copy_revision,
                Uuid::new_v4().to_string()
            ],
        )?;
        Ok(true)
    }

    /// Applies authoritative server state to a clean part without turning the
    /// pull into a new outgoing mutation.
    pub(crate) fn journey_part_applied(
        &self,
        part: &str,
        allowed: bool,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "INSERT INTO journey_privacy (part, allowed, synced, revision, server_revision)
             VALUES (?1, ?2, 1, 0, ?3)
             ON CONFLICT (part) DO UPDATE SET allowed = excluded.allowed,
               synced = 1, error = NULL, server_revision = excluded.server_revision,
               server_copy_read = 0, server_copy_allowed = NULL, server_copy_revision = NULL",
            params![part, i64::from(allowed), server_revision],
        )?;
        Ok(())
    }
}

fn wellness(core: &Core) -> Result<()> {
    if core.remote.domain() == "wellness" {
        Ok(())
    } else {
        Err(CoreError::InvalidCheckin)
    }
}

/// The `PostgREST` path for one table of the copy: the member's rows only.
/// The member's own records as this device keeps them, for the export.
const DEVICE_TABLES: &[&str] = &[
    "checkins",
    "journal_entries",
    "record_items",
    "habits",
    "habit_logs",
    "guide_sections",
    "guide_lines",
    "letters",
    "journey_privacy",
    "assistant_threads",
    "assistant_messages",
];

/// Rows requested in one export response. The server may still answer fewer
/// rows through its own ceiling, so only an empty keyset page proves completion.
const EXPORT_PAGE: usize = 1000;

fn export_query_value(value: &str) -> String {
    value
        .bytes()
        .map(|byte| match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                (byte as char).to_string()
            }
            _ => format!("%{byte:02X}"),
        })
        .collect()
}

fn export_logic_query_value(value: &str) -> String {
    format!("%22{}%22", export_query_value(value))
}

fn export_order_columns(page_order: &str) -> Vec<&str> {
    page_order.strip_prefix("&order=").map_or_default(|order| {
        order
            .split(',')
            .map(|part| part.strip_suffix(".asc").unwrap_or(part))
            .collect()
    })
}

fn export_key(row: &Value, columns: &[&str]) -> Result<Vec<String>> {
    columns
        .iter()
        .map(|column| {
            row.get(*column)
                .and_then(|value| match value {
                    Value::String(text) => Some(text.clone()),
                    Value::Number(number) => Some(number.to_string()),
                    Value::Bool(boolean) => Some(boolean.to_string()),
                    Value::Null | Value::Array(_) | Value::Object(_) => None,
                })
                .ok_or_else(|| CoreError::Server("bad_response".into()))
        })
        .collect()
}

fn export_cursor(columns: &[&str], key: &[String]) -> String {
    if columns.len() == 1 {
        return format!("&{}=gt.{}", columns[0], export_query_value(&key[0]));
    }
    let mut alternatives = vec![format!(
        "{}.gt.{}",
        columns[0],
        export_logic_query_value(&key[0])
    )];
    for last in 1..columns.len() {
        let mut parts = columns[..last]
            .iter()
            .zip(&key[..last])
            .map(|(column, value)| format!("{column}.eq.{}", export_logic_query_value(value)))
            .collect::<Vec<_>>();
        parts.push(format!(
            "{}.gt.{}",
            columns[last],
            export_logic_query_value(&key[last])
        ));
        alternatives.push(format!("and({})", parts.join(",")));
    }
    format!("&or=({})", alternatives.join(","))
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// Every row of one table the member owns. Ordered keyset pages keep the
    /// scan complete when the server caps a response below the requested page
    /// size and stable when rows already read leave the table concurrently;
    /// only an empty page ends the export. Malformed or duplicated key evidence
    /// fails the copy rather than silently making it partial.
    fn export_table(
        &self,
        token: &str,
        table: &str,
        owners: &[&str],
        columns: &str,
        me: &str,
        page_order: &str,
    ) -> Result<Value> {
        let base = export_path(table, owners, columns, me);
        let order_columns = export_order_columns(page_order);
        let mut all = Vec::new();
        if order_columns.is_empty() {
            let page = match self.remote.get_rows(token, &base) {
                // Not in the server's schema yet: an empty slice, as the web.
                Err(CoreError::Server(code)) if code == "http_404" => return Ok(json!([])),
                other => other?,
            };
            let rows = page
                .as_array()
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            all.extend(rows.iter().cloned());
            return Ok(Value::Array(all));
        }
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<Vec<String>> = None;
        loop {
            let mut path = format!("{base}{page_order}&limit={EXPORT_PAGE}");
            if let Some(key) = after.as_deref() {
                path.push_str(&export_cursor(&order_columns, key));
            }
            let page = match self.remote.get_rows(token, &path) {
                // Not in the server's schema yet: an empty slice, as the web.
                Err(CoreError::Server(code)) if code == "http_404" => return Ok(json!([])),
                other => other?,
            };
            let rows = page
                .as_array()
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            if rows.is_empty() {
                return Ok(Value::Array(all));
            }
            for row in rows {
                let key = export_key(row, &order_columns)?;
                if !seen.insert(key.clone()) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                all.push(row.clone());
                after = Some(key);
            }
        }
    }
}

impl Store {
    /// Every row of a vault table as JSON objects (a blob as its size:
    /// photos and keys stay out of the copy).
    fn dump_table(&self, table: &str) -> Result<Vec<Value>> {
        let mut stmt = self.conn.prepare(&format!("SELECT * FROM {table}"))?;
        let names: Vec<String> = stmt.column_names().map(str::to_owned).collect();
        let rows = stmt.query_map([], |r| {
            let mut row = Map::new();
            for (i, name) in names.iter().enumerate() {
                let v = match r.get_ref(i)? {
                    rusqlite::types::ValueRef::Null => Value::Null,
                    rusqlite::types::ValueRef::Integer(n) => json!(n),
                    rusqlite::types::ValueRef::Real(f) => json!(f),
                    rusqlite::types::ValueRef::Text(t) => json!(String::from_utf8_lossy(t)),
                    rusqlite::types::ValueRef::Blob(b) => json!({ "bytes": b.len() }),
                };
                row.insert(name.clone(), v);
            }
            Ok(Value::Object(row))
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }
}

fn export_path(table: &str, owners: &[&str], columns: &str, me: &str) -> String {
    // The user id is the server's UUID: nothing to escape.
    let filter = match owners {
        [one] => format!("{one}=eq.{me}"),
        many => format!(
            "or=({})",
            many.iter()
                .map(|c| format!("{c}.eq.{me}"))
                .collect::<Vec<_>>()
                .join(",")
        ),
    };
    format!("/rest/v1/{table}?select={columns}&{filter}")
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// Carries the journey switches between this device and the server.
    /// Each switch compares independently against the server revision its
    /// mutation was based on. A refused or still-held local choice is never
    /// overwritten or silently rebased; clean parts apply the server's state
    /// through the same withdrawal path as a local tap, so closing a part on
    /// another device revokes embeddings here too.
    #[cfg(feature = "journal")]
    pub(crate) fn sync_journey_privacy(&self, session: &mut Session) -> Result<()> {
        wellness(self)?;
        // Bound first: a guard in the `for` header would hold the store's
        // lock through the loop and deadlock on the first writeback.
        let queued = self.db().queued_journey_privacy()?;
        for queued_part in queued {
            let pushed = match self.remote.push_journey_privacy(
                &session.access_token,
                &queued_part.part,
                queued_part.allowed,
                &queued_part.operation_id,
                queued_part.base_revision,
            ) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_journey_privacy(
                        &session.access_token,
                        &queued_part.part,
                        queued_part.allowed,
                        &queued_part.operation_id,
                        queued_part.base_revision,
                    )
                }
                other => other,
            };
            match pushed {
                Ok(server_revision) => self.db().journey_part_result(
                    &queued_part.part,
                    queued_part.revision,
                    None,
                    Some(server_revision),
                )?,
                Err(CoreError::Rejected(code)) => self.db().journey_part_result(
                    &queued_part.part,
                    queued_part.revision,
                    Some(&code),
                    None,
                )?,
                Err(e) => return Err(e),
            }
        }

        let fetched = self.remote.fetch_journey_privacy(&session.access_token);
        let server = match fetched {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.fetch_journey_privacy(&session.access_token)?
            }
            other => other?,
        };
        if let Some(server) = server {
            self.db().capture_journey_server_copies(&server)?;
            for part in JOURNEY_PARTS {
                let (clean, current, server_allowed, server_revision) = {
                    let db = self.db();
                    (
                        db.journey_part_clean(part)?,
                        db.journey_allowed(part)?,
                        server.allowed(part),
                        server.revision(part),
                    )
                };
                if !clean {
                    continue;
                }
                if current != server_allowed {
                    self.set_journey_privacy(part, server_allowed)?;
                }
                self.db()
                    .journey_part_applied(part, server_allowed, server_revision)?;
            }
        }
        Ok(())
    }

    fn account_call<T>(&self, call: impl Fn(&str, &str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let next = self.renew(&session)?;
                call(&next.access_token, &next.user_id)
            }
            other => other,
        }
    }

    /// How many journal pages, record items and check-ins Mira may read,
    /// as this device knows them. A part whose journey switch is off
    /// counts nothing: a check-in counts only while the mood chart is
    /// open, a record event only while milestones are open, a page only
    /// while the journal is open. (S7: check-ins belong in the count —
    /// a member who shares check-ins with Mira would otherwise read
    /// "Nothing is shared with Mira" while their notes sit in her
    /// index. Memories are not counted: each has its own consent switch
    /// in "What Mira knows".)
    ///
    /// # Errors
    /// Any store failure.
    #[cfg(feature = "journal")]
    pub(crate) fn shared_with_mira_count(&self) -> Result<u32> {
        let n: i64 = self.db().conn.query_row(
            "SELECT (SELECT count(*) FROM journal_entries
                       WHERE deleted = 0 AND shared_at IS NOT NULL
                         AND COALESCE((SELECT allowed FROM journey_privacy
                                        WHERE part = 'journal'), 1) = 1)
                  + (SELECT count(*) FROM record_items
                       WHERE deleted = 0 AND mira_shared = 1
                         AND (kind != 'event'
                              OR COALESCE((SELECT allowed FROM journey_privacy
                                            WHERE part = 'milestones'), 1) = 1))
                  + (SELECT count(*) FROM checkins WHERE mira_reads = 1
                       AND COALESCE((SELECT allowed FROM journey_privacy
                                      WHERE part = 'mood_chart'), 1) = 1)",
            [],
            |r| r.get(0),
        )?;
        Ok(u32::try_from(n).unwrap_or(u32::MAX))
    }

    /// Which parts of the journey Mira may read (S7): one switch per
    /// part, all open until the member closes one.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a product without them; any store
    /// failure.
    #[cfg(feature = "journal")]
    pub(crate) fn journey_privacy(&self) -> Result<JourneyPrivacy> {
        wellness(self)?;
        self.db().journey_privacy()
    }

    /// The server refusal currently held for one journey-consent part.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an unknown part or a product
    /// without the journey; any store failure.
    #[cfg(feature = "journal")]
    pub(crate) fn journey_sync_error(&self, part: &str) -> Result<Option<String>> {
        wellness(self)?;
        if !JOURNEY_PARTS.contains(&part) {
            return Err(CoreError::InvalidCheckin);
        }
        self.db().journey_sync_error(part)
    }

    #[cfg(feature = "journal")]
    fn journey_privacy_side_effects(db: &Store, part: &str, allowed: bool) -> Result<()> {
        match part {
            "mood_chart" => {
                // Every check-in Mira may read goes out again: the next
                // sync carries the gate, and portal-embed indexes or
                // withdraws it. The per-entry choice stays as set.
                db.conn.execute(
                    &format!(
                        "UPDATE checkins SET revision = revision + 1,
                           sync_op_id = {SQLITE_NEW_UUID}
                         WHERE mira_reads = 1"
                    ),
                    [],
                )?;
            }
            "journal" => {
                db.conn.execute(
                    &format!(
                        "UPDATE journal_entries SET embed = 1, revision = revision + 1,
                           sync_op_id = {SQLITE_NEW_UUID}
                         WHERE deleted = 0 AND shared_at IS NOT NULL"
                    ),
                    [],
                )?;
            }
            "milestones" => {
                db.conn.execute(
                    &format!(
                        "UPDATE record_items SET revision = revision + 1,
                           sync_op_id = {SQLITE_NEW_UUID}
                         WHERE deleted = 0 AND kind = 'event' AND mira_shared = 1"
                    ),
                    [],
                )?;
            }
            "patterns" => {
                if allowed {
                    let ids: Vec<String> = db
                        .conn
                        .prepare(
                            "SELECT item_id FROM journey_privacy_withdrawn
                             WHERE part = 'patterns'",
                        )?
                        .query_map([], |r| r.get(0))?
                        .collect::<std::result::Result<_, _>>()?;
                    for id in ids {
                        // A memory forgotten since, or no longer a
                        // pattern, stays withdrawn: consent is the
                        // member's, not the gate's, and the gate never
                        // grants it by itself.
                        let still: bool = db
                            .conn
                            .query_row(
                                "SELECT 1 FROM memories WHERE id = ?1 AND deleted_at IS NULL
                                 AND kind = 'pattern' AND confirmed_at IS NOT NULL
                                 AND scope = 'synced'",
                                [&id],
                                |_| Ok(()),
                            )
                            .optional()?
                            .is_some();
                        if still {
                            let _ = db.set_memory_consent(&id, true);
                        }
                        db.conn.execute(
                            "DELETE FROM journey_privacy_withdrawn
                             WHERE part = 'patterns' AND item_id = ?1",
                            [&id],
                        )?;
                    }
                } else {
                    for id in db.patterns_mira_may_read()? {
                        db.set_memory_consent(&id, false)?;
                        db.conn.execute(
                            "INSERT OR IGNORE INTO journey_privacy_withdrawn
                               (part, item_id) VALUES ('patterns', ?1)",
                            [&id],
                        )?;
                    }
                }
            }
            _ => unreachable!("JOURNEY_PARTS holds only these four"),
        }
        Ok(())
    }

    /// Opens or closes one part of the journey to Mira. Closing a part
    /// withdraws its items with the next sync — check-ins and journal
    /// pages from Mira's index, record events from the column she reads,
    /// pattern memories by withdrawing their consent — while the
    /// member's per-entry choice stays as they set it, so opening the
    /// part again shares those items again. The one exception is
    /// patterns: consent is a timestamp, so what closing withdrew is
    /// remembered and opening restores those memories, and only those;
    /// a pattern confirmed while patterns are closed never gains
    /// consent, and a memory forgotten or no longer a pattern stays
    /// withdrawn. Closing an already-closed part (or opening an
    /// already-open one) does nothing.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an unknown part, or a product
    /// without them; any store failure.
    #[cfg(feature = "journal")]
    pub(crate) fn set_journey_privacy(&self, part: &str, allowed: bool) -> Result<()> {
        wellness(self)?;
        if !JOURNEY_PARTS.contains(&part) {
            return Err(CoreError::InvalidCheckin);
        }
        let db = self.db();
        if db.journey_allowed(part)? == allowed {
            return Ok(());
        }
        db.set_journey_gate(part, allowed)?;
        Self::journey_privacy_side_effects(&db, part, allowed)?;
        Ok(())
    }

    /// Accepts the authoritative journey-consent choice last read after a
    /// compare-write conflict. This reconciliation is device-local; the
    /// privacy consequences of that choice are applied by the same rules as
    /// an explicit local switch.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the part is unknown, missing, not
    /// conflicted, or no post-refusal pull has read the server state.
    #[cfg(feature = "journal")]
    pub(crate) fn journey_use_server_part(&self, part: &str) -> Result<()> {
        wellness(self)?;
        if !JOURNEY_PARTS.contains(&part) {
            return Err(CoreError::InvalidCheckin);
        }
        let db = self.db();
        let before = db.journey_allowed(part)?;
        let Some(server_allowed) = db.journey_use_server_part(part)? else {
            return Err(CoreError::InvalidCheckin);
        };
        if before != server_allowed {
            Self::journey_privacy_side_effects(&db, part, server_allowed)?;
        }
        Ok(())
    }

    /// Deliberately reapplies the conflicted local journey-consent choice over
    /// the authoritative revision last read, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] under the same conditions as
    /// [`Core::journey_use_server_part`].
    #[cfg(feature = "journal")]
    pub(crate) fn journey_keep_local_part(&self, part: &str) -> Result<()> {
        wellness(self)?;
        if !JOURNEY_PARTS.contains(&part) {
            return Err(CoreError::InvalidCheckin);
        }
        if self.db().journey_keep_local_part(part)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Stops Mira reading every page, record item and check-in at once;
    /// how many there were. Lands here at once; each page is withdrawn
    /// from Mira's index with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a product without them; any store
    /// failure.
    #[cfg(feature = "journal")]
    pub(crate) fn stop_sharing_everything(&self) -> Result<u32> {
        wellness(self)?;
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let pages = tx.execute(
            &format!(
                "UPDATE journal_entries SET shared_at = NULL, embed = 1,
                   revision = revision + 1, error = NULL,
                   sync_op_id = {SQLITE_NEW_UUID}
                 WHERE deleted = 0 AND shared_at IS NOT NULL"
            ),
            [],
        )?;
        let items = tx.execute(
            &format!(
                "UPDATE record_items SET mira_shared = 0, revision = revision + 1, error = NULL,
                   sync_op_id = {SQLITE_NEW_UUID}
                 WHERE deleted = 0 AND mira_shared = 1"
            ),
            [],
        )?;
        let checkins = tx.execute(
            "UPDATE checkins SET mira_reads = 0, revision = revision + 1, error = NULL
             WHERE mira_reads = 1",
            [],
        )?;
        tx.commit()?;
        Ok(u32::try_from(pages + items + checkins).unwrap_or(u32::MAX))
    }

    /// Whether the member lets Mira use services outside Canada (web search
    /// and, when the product enables one, a cloud model in the United
    /// States). Off by default.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online errors.
    #[cfg(feature = "journal")]
    pub(crate) fn cloud_ai_consent(&self) -> Result<bool> {
        wellness(self)?;
        let v = self.account_call(|t, me| {
            self.remote.get_rows(
                t,
                &format!("/rest/v1/portal_members?select=cloud_ai_consent_at&user_id=eq.{me}"),
            )
        })?;
        Ok(v[0]["cloud_ai_consent_at"].is_string())
    }

    /// Gives or takes back that consent (a time, or none).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online errors.
    #[cfg(feature = "journal")]
    pub(crate) fn set_cloud_ai_consent(&self, on: bool) -> Result<()> {
        wellness(self)?;
        let at = on.then(|| {
            OffsetDateTime::now_utc()
                .format(&time::format_description::well_known::Rfc3339)
                .unwrap_or_default()
        });
        self.account_call(|t, me| {
            self.remote.patch_rows(
                t,
                &format!("/rest/v1/portal_members?user_id=eq.{me}"),
                &json!({ "cloud_ai_consent_at": at }),
            )
        })
    }

    /// A copy of everything the member owns, as one JSON document: each
    /// table's own rows (a table the server does not have yet is empty),
    /// and what lives only on this device. Syncs first, so what was saved
    /// here is in it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online errors.
    pub(crate) fn export_data(&self) -> Result<String> {
        if self.remote.domain() == "invest" {
            return self.export_invest();
        }
        wellness(self)?;
        // Best effort: a sync that fails is said in the copy itself, so a
        // member keeping it as a backup knows it may lack recent changes.
        let synced = self.sync();
        let mut out = Map::new();
        out.insert(
            "sync".into(),
            match &synced {
                Ok(_) => json!("complete"),
                Err(e) => json!(format!("incomplete: {e}")),
            },
        );
        out.insert(
            "exported_at".into(),
            json!(
                OffsetDateTime::now_utc()
                    .format(&time::format_description::well_known::Rfc3339)
                    .unwrap_or_default()
            ),
        );
        for (table, owners, columns) in EXPORT_PLAN {
            let rows = self.account_call(|t, me| {
                self.export_table(t, table, owners, columns, me, wellness_export_order(table))
            })?;
            out.insert((*table).to_owned(), rows);
        }
        // What this device keeps: the member's own copy of their records
        // (the only copy when they keep their words on this device, ADR-0012)
        // and their conversations with a model of their own.
        let mut device = Map::new();
        {
            let db = self.db();
            for table in DEVICE_TABLES {
                device.insert((*table).to_owned(), Value::Array(db.dump_table(table)?));
            }
        }
        out.insert("on_this_device".into(), Value::Object(device));
        #[cfg(feature = "memory")]
        {
            let device: Vec<Value> = self
                .memories()?
                .into_iter()
                .filter(|m| m.device_only)
                .map(|m| {
                    json!({
                        "id": m.id, "kind": m.kind, "text": m.text, "source": m.source,
                        "subject_kind": m.subject_kind, "subject_ref": m.subject_ref,
                        "confirmed": m.confirmed, "review_at": m.review_at,
                        "expires_at": m.expires_at, "created_at": m.created_at,
                    })
                })
                .collect();
            out.insert("device_memories".into(), Value::Array(device));
        }
        serde_json::to_string_pretty(&Value::Object(out))
            .map_err(|_| CoreError::Store("export".into()))
    }

    /// A post-commit `delete_incomplete` means the auth account is already
    /// gone and the server owns recovery. Keeping this device signed in
    /// would leave a copy the member cannot use or retry, so wipe it before
    /// returning the honest error. If the wipe itself fails, that failure is
    /// what the caller sees instead.
    pub(crate) fn finish_server_erasure<T>(&self, result: Result<T>) -> Result<T> {
        match result {
            Err(CoreError::Rejected(code)) if code == "delete_incomplete" => {
                self.sign_out()?;
                Err(CoreError::Rejected(code))
            }
            other => other,
        }
    }

    /// Erases the account: the server removes the member's media, every
    /// row and the account itself (`portal-account`); then this device
    /// forgets everything, as signing out does. Cannot be undone.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online
    /// errors; except for `Rejected("delete_incomplete")`, nothing here is
    /// forgotten. That code is post-commit: the account is already gone,
    /// server recovery owns the remaining storage, and this device is
    /// wiped before the error is returned.
    pub(crate) fn delete_account(&self) -> Result<()> {
        #[cfg(feature = "trades")]
        if self.remote.domain() == "invest" {
            // invest-bot deletes the stored attachments first, then every
            // row and the account; only then does this device forget.
            let operation = self.erasure_operation_id()?;
            let body = json!({ "action": "delete-account", "operationId": operation });
            let (status, answer) = self.erasure_call(|t| self.remote.invest_bot(t, &body))?;
            if !(200..300).contains(&status) {
                let code = answer["error"].as_str().unwrap_or("unknown").to_owned();
                if code == "delete_incomplete" {
                    self.sign_out()?;
                }
                return Err(CoreError::Rejected(code));
            }
            return self.sign_out();
        }
        wellness(self)?;
        let operation = self.erasure_operation_id()?;
        let body = json!({ "operationId": operation });
        let erased = self.erasure_call(|t| self.remote.call_function(t, "portal-account", &body));
        self.finish_server_erasure(erased)?;
        self.sign_out()
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// Invest's copy: each table's own rows, the device's own settings for
    /// steadying (its money check-ins live only here), and when it was
    /// made. Syncs first, as Wellness's does.
    fn export_invest(&self) -> Result<String> {
        let synced = self.sync();
        let mut out = Map::new();
        out.insert(
            "sync".into(),
            match &synced {
                Ok(_) => json!("complete"),
                Err(e) => json!(format!("incomplete: {e}")),
            },
        );
        out.insert(
            "exported_at".into(),
            json!(
                OffsetDateTime::now_utc()
                    .format(&time::format_description::well_known::Rfc3339)
                    .unwrap_or_default()
            ),
        );
        for table in INVEST_EXPORT_PLAN {
            let rows = self.account_call(|t, me| {
                self.export_table(t, table, &["user_id"], "*", me, invest_export_order(table))
            })?;
            out.insert((*table).to_owned(), rows);
        }
        let mut device = Map::new();
        {
            let db = self.db();
            // How the holder felt about money: kept only on this device.
            if let Ok(rows) = db.dump_table("money_feelings") {
                device.insert("money_feelings".to_owned(), Value::Array(rows));
            }
            // Conversations with a device model or the holder's own
            // (ADR-0015): kept nowhere else.
            #[cfg(feature = "tally")]
            if let Ok(threads) = db.assistant_export() {
                device.insert("tally_conversations".to_owned(), threads);
            }
        }
        out.insert("on_this_device".into(), Value::Object(device));
        serde_json::to_string_pretty(&Value::Object(out))
            .map_err(|_| CoreError::Store("export".into()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_copy_takes_only_the_members_own_rows() {
        assert_eq!(
            export_path("portal_habits", &["user_id"], "*", "u1"),
            "/rest/v1/portal_habits?select=*&user_id=eq.u1"
        );
        assert_eq!(
            export_path(
                "community_note_threads",
                &["member_a", "member_b"],
                "*",
                "u1"
            ),
            "/rest/v1/community_note_threads?select=*&or=(member_a.eq.u1,member_b.eq.u1)"
        );
        // Every table names its owner.
        assert!(EXPORT_PLAN.iter().all(|(_, owners, _)| !owners.is_empty()));
        for required in [
            "portal_memory_items",
            "portal_entitlements",
            "portal_mira_turns",
            "community_checkins",
            "community_checkin_holds",
            "community_follows",
            "community_holds",
            "community_saves",
        ] {
            assert!(
                EXPORT_PLAN.iter().any(|(table, _, _)| *table == required),
                "the member's copy is missing {required}"
            );
        }
    }

    #[test]
    fn export_keyset_cursors_use_strict_lexicographic_progression() {
        assert_eq!(export_order_columns(""), Vec::<&str>::new());
        assert_eq!(export_order_columns("&order=id.asc"), vec!["id"]);
        assert_eq!(
            export_order_columns("&order=asset_class.asc,symbol.asc,source.asc"),
            vec!["asset_class", "symbol", "source"]
        );
        assert_eq!(
            export_cursor(&["id"], &["eeeeeeee-0000-4000-8000-000000000500".into()]),
            "&id=gt.eeeeeeee-0000-4000-8000-000000000500"
        );
        assert_eq!(
            export_cursor(
                &["asset_class", "symbol", "source"],
                &["etf".into(), "EXP0500.TO".into(), "manual+,/".into()]
            ),
            concat!(
                "&or=(asset_class.gt.%22etf%22,and(asset_class.eq.%22etf%22,symbol.gt.%22EXP0500.TO%22),",
                "and(asset_class.eq.%22etf%22,symbol.eq.%22EXP0500.TO%22,source.gt.%22manual%2B%2C%2F%22))"
            )
        );
    }

    #[test]
    fn export_keyset_rows_must_carry_scalar_order_keys() {
        let row = json!({"id": "row-1", "source": "export-source-0000"});
        assert_eq!(
            export_key(&row, &["id", "source"]).unwrap(),
            vec!["row-1", "export-source-0000"]
        );
        for bad in [
            json!({"source": "missing id"}),
            json!({"id": null}),
            json!({"id": ["not scalar"]}),
        ] {
            assert!(export_key(&bad, &["id"]).is_err(), "{bad}");
        }
    }

    #[test]
    fn wellness_pages_without_an_id_still_have_a_deterministic_order() {
        assert_eq!(
            wellness_export_order("portal_habit_logs"),
            "&order=habit_id.asc,day.asc"
        );
        assert_eq!(
            wellness_export_order("portal_sync_tombstones"),
            "&order=coll.asc,row_id.asc"
        );
        assert_eq!(
            wellness_export_order("community_holds"),
            "&order=post_id.asc"
        );
        assert_eq!(
            wellness_export_order("community_saves"),
            "&order=post_id.asc"
        );
        assert_eq!(
            wellness_export_order("community_note_blocks"),
            "&order=blocked_id.asc"
        );
        assert_eq!(wellness_export_order("portal_members"), "");
        assert_eq!(wellness_export_order("portal_checkins"), "&order=id.asc");
    }

    #[test]
    fn invest_pages_without_an_id_still_have_a_deterministic_order() {
        assert_eq!(
            invest_export_order("invest_sync_tombstones"),
            "&order=coll.asc,row_id.asc"
        );
        assert_eq!(
            invest_export_order("invest_market_snapshots"),
            "&order=asset_class.asc,symbol.asc,source.asc"
        );
        assert_eq!(invest_export_order("invest_access"), "");
        assert_eq!(invest_export_order("invest_accounts"), "&order=id.asc");
    }
}
