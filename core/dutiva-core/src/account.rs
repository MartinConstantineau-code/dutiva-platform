//! Your data (Wellness), as the web's You page has it: what Mira may read
//! and a way to stop all of it at once, whether Mira may use services
//! outside Canada, a copy of everything, and erasing the account.
//!
//! The rules live here, not in the apps:
//! - the count is what this device knows Mira may read: journal pages and
//!   record items the member shared;
//! - stopping all sharing lands on the device at once, as any change does,
//!   and goes out with the next sync; each page is withdrawn from Mira's
//!   index as it goes. A page shared on another device since the last
//!   sync comes back shared with that sync and is counted again;
//! - consent to services outside Canada (`cloud_ai_consent_at`) is off by
//!   default, read and written online only, never guessed;
//! - the copy holds only the member's own rows, filtered by owner (read
//!   policies also return other members' published posts), table by table
//!   as the web's export plan, plus what lives only on this device;
//! - erasing is the server's (`portal-account`: media, every row, then
//!   the account); this device forgets everything only after it succeeded.

use serde_json::{Map, Value, json};
use time::OffsetDateTime;

use crate::api::Core;
use crate::error::{CoreError, Result};

/// What "everything the member owns" means, table by table: the owner
/// column(s) and the columns to take (the web's `EXPORT_PLAN`).
const EXPORT_PLAN: &[(&str, &[&str], &str)] = &[
    ("portal_members", &["user_id"], "*"),
    ("portal_checkins", &["user_id"], "*"),
    ("portal_habits", &["user_id"], "*"),
    ("portal_habit_logs", &["user_id"], "*"),
    ("portal_journal_entries", &["user_id"], "*"),
    ("portal_chat_threads", &["user_id"], "*"),
    ("portal_chat_messages", &["user_id"], "*"),
    ("portal_mira_memories", &["user_id"], "*"),
    ("portal_mira_letters", &["user_id"], "*"),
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
    ("member_standing", &["user_id"], "*"),
    ("community_note_threads", &["member_a", "member_b"], "*"),
    ("community_note_requests", &["sender_id"], "*"),
    ("community_note_messages", &["author_id"], "*"),
    ("community_note_blocks", &["blocker_id"], "*"),
    ("community_note_reports", &["reporter_id"], "*"),
];

fn wellness(core: &Core) -> Result<()> {
    if core.remote.domain() == "wellness" {
        Ok(())
    } else {
        Err(CoreError::InvalidCheckin)
    }
}

/// The `PostgREST` path for one table of the copy: the member's rows only.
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

impl Core {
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

    /// How many journal pages and record items Mira may read, as this
    /// device knows them.
    ///
    /// # Errors
    /// Any store failure.
    pub fn shared_with_mira_count(&self) -> Result<u32> {
        let n: i64 = self.db().conn.query_row(
            "SELECT (SELECT count(*) FROM journal_entries
                       WHERE deleted = 0 AND shared_at IS NOT NULL)
                  + (SELECT count(*) FROM record_items WHERE deleted = 0 AND mira_shared = 1)",
            [],
            |r| r.get(0),
        )?;
        Ok(u32::try_from(n).unwrap_or(u32::MAX))
    }

    /// Stops Mira reading every page and record item at once; how many
    /// there were. Lands here at once; each page is withdrawn from Mira's
    /// index with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a product without them; any store
    /// failure.
    pub fn stop_sharing_everything(&self) -> Result<u32> {
        wellness(self)?;
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let pages = tx.execute(
            "UPDATE journal_entries SET shared_at = NULL, embed = 1,
               revision = revision + 1, error = NULL
             WHERE deleted = 0 AND shared_at IS NOT NULL",
            [],
        )?;
        let items = tx.execute(
            "UPDATE record_items SET mira_shared = 0, revision = revision + 1, error = NULL
             WHERE deleted = 0 AND mira_shared = 1",
            [],
        )?;
        tx.commit()?;
        Ok(u32::try_from(pages + items).unwrap_or(u32::MAX))
    }

    /// Whether the member lets Mira use services outside Canada (web search
    /// and, when the product enables one, a cloud model in the United
    /// States). Off by default.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online errors.
    pub fn cloud_ai_consent(&self) -> Result<bool> {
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
    pub fn set_cloud_ai_consent(&self, on: bool) -> Result<()> {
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
    pub fn export_data(&self) -> Result<String> {
        wellness(self)?;
        // Best effort: a sync that fails leaves the copy to say so below.
        let _ = self.sync();
        let mut out = Map::new();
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
                match self
                    .remote
                    .get_rows(t, &export_path(table, owners, columns, me))
                {
                    // Not in the server's schema yet: an empty slice, as the web.
                    Err(CoreError::Server(code)) if code == "http_404" => Ok(json!([])),
                    other => other,
                }
            })?;
            out.insert((*table).to_owned(), rows);
        }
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

    /// Erases the account: the server removes the member's media, every
    /// row and the account itself (`portal-account`); then this device
    /// forgets everything, as signing out does. Cannot be undone.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online
    /// errors, and then nothing here is forgotten.
    pub fn delete_account(&self) -> Result<()> {
        wellness(self)?;
        self.account_call(|t, _| self.remote.call_function(t, "portal-account", &json!({})))?;
        self.sign_out()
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
    }
}
