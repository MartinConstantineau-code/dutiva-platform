//! The journal and the Sunday letter (Wellness), as the web's "Your days"
//! has them (`portal_journal_entries`, `portal_mira_letters`).
//!
//! The rules live here, not in the apps:
//! - an entry is the member's own words, trimmed, never empty, at most
//!   [`MAX_BODY`] characters when written here (the web sets no limit, and
//!   what it wrote is kept whole);
//! - an entry is private until the member lets Mira read it; that
//!   consent is a time (`shared_with_mira_at`), taken back by clearing it.
//!   Sharing, unsharing, editing a shared entry and deleting ask the
//!   server to index the entry for Mira or withdraw it (`portal-embed`),
//!   with the next push;
//! - delete is final, as on the web: the entry leaves the server;
//! - everything lands on the device at once and syncs with the next
//!   `sync`; the server's entries then replace the device's, except what
//!   the device still holds;
//! - the Sunday letter is one per week (the ISO week of the most recent
//!   Sunday, [`letter_week_key`]). Mira writes it on the server, the first
//!   time the app opens on a Sunday with the letter turned on; a Sunday
//!   missed is not caught up. A failure is quiet: a letter is a gift, not
//!   an obligation.

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use time::{Date, Duration, OffsetDateTime, Weekday};
use uuid::Uuid;

use crate::days::JournalEntry;
use crate::error::{CoreError, Result};
use crate::store::{SQLITE_NEW_UUID, Store};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::Letter;

/// The longest entry written on this device.
pub const MAX_BODY: usize = 20_000;

/// What the server receives for one entry.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct JournalPush {
    /// The device's id, kept by the server.
    pub id: String,
    /// The words.
    pub body: String,
    /// When the member let Mira read it (RFC 3339), if they did.
    pub shared_at: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// The member-local calendar day captured when the entry was written.
    /// Null only for rows written before this contract existed.
    pub local_day: Option<String>,
    /// RFC 3339.
    pub updated_at: String,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this write is based on. `None`
    /// means no server base is known: either a genuinely new row or a row
    /// written before this metadata existed.
    pub base_revision: Option<i64>,
    /// Deleted: the server drops it.
    pub deleted: bool,
    /// Whether Mira may read it now: the member's choice, and the
    /// journal's journey switch. Only this is what portal-embed is asked
    /// — index or withdraw — so closing the journal withdraws the page
    /// without rewriting when it was shared.
    pub mira_may_read: bool,
    /// Index it for Mira (shared) or withdraw it (not shared) after saving.
    pub embed: bool,
}

/// One row of the server's `portal_journal_entries`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerJournalEntry {
    /// Its id.
    pub id: String,
    /// The words.
    pub body: String,
    /// The consent, if given.
    #[serde(default)]
    pub shared_with_mira_at: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// The member-local calendar day captured when the entry was written.
    #[serde(default)]
    pub local_day: Option<String>,
    /// RFC 3339.
    pub updated_at: String,
    /// The server-issued admission revision.
    pub sync_revision: i64,
}

/// One row of the server's `portal_mira_letters`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerLetter {
    /// `2026-W45`.
    pub week_key: String,
    /// `en` or `fr`.
    pub lang: String,
    /// The words.
    pub body: String,
    /// RFC 3339.
    pub created_at: String,
}

struct Queued<T> {
    revision: i64,
    item: T,
}

/// Held on the device: a change the server does not have, or refused.
const HELD: &str = "(revision > sent OR error IS NOT NULL)";

fn stamp(at: OffsetDateTime) -> String {
    at.format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_default()
}

fn clean_body(body: &str) -> Result<String> {
    let b = body.trim();
    if b.is_empty() || b.chars().count() > MAX_BODY {
        return Err(CoreError::InvalidCheckin);
    }
    Ok(b.to_owned())
}

/// The letter's week: the ISO week of the most recent Sunday (`day` itself
/// when it is a Sunday), as `2026-W45`. A letter written on a Sunday stays
/// through the week after it.
#[must_use]
pub fn letter_week_key(day: Date) -> String {
    let sunday = day - time::Duration::days(i64::from(day.weekday().number_days_from_sunday()));
    let (year, week, _) = sunday.to_iso_week_date();
    format!("{year}-W{week:02}")
}

impl Store {
    fn add_entry(&self, body: &str) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let operation_id = Uuid::new_v4().to_string();
        let now = stamp(OffsetDateTime::now_utc());
        let local_day = crate::member_zone::local_day_now();
        self.conn.execute(
            "INSERT INTO journal_entries
               (id, body, created_at, local_day, updated_at, revision, sync_op_id)
             VALUES (?1, ?2, ?3, ?4, ?3, 1, ?5)",
            params![id, body, now, local_day, operation_id],
        )?;
        Ok(id)
    }

    fn change_entry(&self, id: &str, set: &str, value: &dyn rusqlite::ToSql) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        let n = self.conn.execute(
            &format!(
                "UPDATE journal_entries SET {set}, revision = revision + 1,
                   error = CASE WHEN error IN ('sync_conflict', 'key_conflict') THEN error ELSE NULL END,
                   sync_op_id = CASE WHEN error IN ('sync_conflict', 'key_conflict') THEN sync_op_id ELSE ?3 END
                 WHERE id = ?1 AND deleted = 0"
            ),
            params![id, value, operation_id],
        )?;
        if n == 0 {
            return Err(CoreError::InvalidCheckin);
        }
        Ok(())
    }

    fn queued_entries(&self) -> Result<Vec<Queued<JournalPush>>> {
        // Rows pulled from the server have no operation identity until the
        // member changes them. Assign and persist one before the first send;
        // a lost response then retries the same admission rather than making
        // a new one.
        self.conn.execute(
            &format!(
                "UPDATE journal_entries SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        let may_read = self.journey_allowed("journal")?;
        self.conn
            .prepare(
                "SELECT revision, id, body, shared_at, created_at, local_day, updated_at,
                        sync_op_id, deleted, embed, server_revision
                 FROM journal_entries WHERE revision > sent AND error IS NULL
                 ORDER BY created_at, id",
            )?
            .query_map([], |r| {
                let shared_at: Option<String> = r.get(3)?;
                Ok(Queued {
                    revision: r.get(0)?,
                    item: JournalPush {
                        id: r.get(1)?,
                        body: r.get(2)?,
                        shared_at: shared_at.clone(),
                        created_at: r.get(4)?,
                        local_day: r.get(5)?,
                        updated_at: r.get(6)?,
                        operation_id: r.get(7)?,
                        base_revision: r.get(10)?,
                        deleted: r.get(8)?,
                        mira_may_read: shared_at.is_some() && may_read,
                        embed: r.get(9)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn entry_sent(
        &self,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE journal_entries SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END,
               embed = CASE WHEN revision = ?2 AND ?3 IS NULL THEN 0 ELSE embed END,
               server_copy_read = CASE WHEN revision = ?2 AND ?3 IS NULL THEN 0 ELSE server_copy_read END,
               server_copy_body = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_body END,
               server_copy_shared_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_shared_at END,
               server_copy_created_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_created_at END,
               server_copy_local_day = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_local_day END,
               server_copy_updated_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_updated_at END,
               server_copy_revision = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_revision END
             WHERE id = ?1",
            params![id, revision, error, server_revision],
        )?;
        // A delete the server has: nothing left to keep.
        self.conn.execute(
            "DELETE FROM journal_entries WHERE id = ?1 AND deleted = 1
               AND revision <= sent AND error IS NULL",
            [id],
        )?;
        Ok(())
    }

    /// The server's entries replace the device's, except what it holds.
    fn apply_entries(&self, entries: &[ServerJournalEntry]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(&format!("DELETE FROM journal_entries WHERE NOT {HELD}"), [])?;
        for e in entries {
            if e.body.trim().is_empty() {
                continue;
            }
            tx.execute(
                "INSERT INTO journal_entries
                   (id, body, shared_at, created_at, local_day, updated_at, server_revision)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7) ON CONFLICT (id) DO NOTHING",
                params![
                    e.id,
                    e.body,
                    e.shared_with_mira_at,
                    e.created_at,
                    e.local_day,
                    e.updated_at,
                    e.sync_revision
                ],
            )?;
        }

        // A refused compare-write keeps the member's local row as the visible
        // copy. Keep the authoritative row beside it, device-local only, so an
        // explicit resolution can either rebase the local words or accept the
        // server's row without another network read. The read marker matters:
        // an absent copy is proof of server deletion only after this pull.
        let conflicted: Vec<String> = tx
            .prepare(
                "SELECT id FROM journal_entries
                 WHERE error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        for id in conflicted {
            let server = entries.iter().find(|row| row.id == id);
            if let Some(server) = server {
                tx.execute(
                    "UPDATE journal_entries SET server_copy_read = 1,
                       server_copy_body = ?2, server_copy_shared_at = ?3,
                       server_copy_created_at = ?4, server_copy_local_day = ?5,
                       server_copy_updated_at = ?6, server_copy_revision = ?7
                     WHERE id = ?1",
                    params![
                        id,
                        server.body,
                        server.shared_with_mira_at,
                        server.created_at,
                        server.local_day,
                        server.updated_at,
                        server.sync_revision
                    ],
                )?;
            } else {
                tx.execute(
                    "UPDATE journal_entries SET server_copy_read = 1,
                       server_copy_body = NULL, server_copy_shared_at = NULL,
                       server_copy_created_at = NULL, server_copy_local_day = NULL,
                       server_copy_updated_at = NULL, server_copy_revision = NULL
                     WHERE id = ?1",
                    [id],
                )?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    /// Replaces one conflicted local journal row with the authoritative copy
    /// last read, or removes it when the server no longer has it. Returns
    /// false when the row is missing, not conflicted, or no post-refusal pull
    /// has read the server state.
    pub(crate) fn journal_use_server_row(&self, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT error, server_copy_read, server_copy_body, server_copy_shared_at,
                        server_copy_created_at, server_copy_local_day, server_copy_updated_at,
                        server_copy_revision
                 FROM journal_entries WHERE id = ?1",
                [id],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, Option<String>>(3)?,
                        r.get::<_, Option<String>>(4)?,
                        r.get::<_, Option<String>>(5)?,
                        r.get::<_, Option<String>>(6)?,
                        r.get::<_, Option<i64>>(7)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, body, shared_at, created_at, local_day, updated_at, revision)) =
            current
        else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        if body.is_none() {
            tx.execute("DELETE FROM journal_entries WHERE id = ?1", [id])?;
        } else {
            let (Some(body), Some(created_at), Some(updated_at), Some(revision)) =
                (body, created_at, updated_at, revision)
            else {
                return Ok(false);
            };
            tx.execute(
                "UPDATE journal_entries SET body = ?2, shared_at = ?3, created_at = ?4,
                   local_day = ?5, updated_at = ?6, deleted = 0, embed = 0,
                   revision = 0, sent = 0, error = NULL, sync_op_id = NULL,
                   server_revision = ?7, server_copy_read = 0,
                   server_copy_body = NULL, server_copy_shared_at = NULL,
                   server_copy_created_at = NULL, server_copy_local_day = NULL,
                   server_copy_updated_at = NULL, server_copy_revision = NULL
                 WHERE id = ?1",
                params![
                    id, body, shared_at, created_at, local_day, updated_at, revision
                ],
            )?;
        }
        tx.commit()?;
        Ok(true)
    }

    /// Requeues the conflicted local journal mutation as a new deliberate
    /// mutation on top of the authoritative revision last read. Returns false
    /// under the same conditions as [`Store::journal_use_server_row`].
    pub(crate) fn journal_keep_local_row(&self, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT error, server_copy_read, server_copy_body, server_copy_revision,
                        revision, deleted
                 FROM journal_entries WHERE id = ?1",
                [id],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, Option<i64>>(3)?,
                        r.get::<_, i64>(4)?,
                        r.get::<_, i64>(5)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, server_body, server_revision, revision, deleted)) = current
        else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        if deleted == 1 && server_body.is_none() {
            // The server already reached the same end state. Keeping this
            // device's deletion therefore resolves rather than retrying a
            // delete that can never compare-write again.
            tx.execute("DELETE FROM journal_entries WHERE id = ?1", [id])?;
            tx.commit()?;
            return Ok(true);
        }
        tx.execute(
            "UPDATE journal_entries SET revision = ?2, error = NULL,
               server_revision = ?3, sync_op_id = ?4,
               server_copy_read = 0, server_copy_body = NULL,
               server_copy_shared_at = NULL, server_copy_created_at = NULL,
               server_copy_local_day = NULL, server_copy_updated_at = NULL,
               server_copy_revision = NULL
             WHERE id = ?1",
            params![
                id,
                revision + 1,
                server_revision,
                Uuid::new_v4().to_string()
            ],
        )?;
        tx.commit()?;
        Ok(true)
    }

    fn letter(&self, week_key: &str) -> Result<Option<Letter>> {
        self.conn
            .query_row(
                "SELECT week_key, body, lang FROM letters WHERE week_key = ?1",
                [week_key],
                |r| {
                    Ok(Letter {
                        week_key: r.get(0)?,
                        body: r.get(1)?,
                        lang: r.get(2)?,
                    })
                },
            )
            .optional()
            .map_err(Into::into)
    }

    fn keep_letter(&self, l: &ServerLetter) -> Result<()> {
        self.conn.execute(
            "INSERT INTO letters (week_key, lang, body, created_at) VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT (week_key) DO UPDATE SET lang = excluded.lang, body = excluded.body",
            params![l.week_key, l.lang, l.body, l.created_at],
        )?;
        Ok(())
    }
}

impl WellnessCoreRef<'_> {
    fn journal_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// The member's journal entries, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn journal_entries(&self) -> Result<Vec<JournalEntry>> {
        self.db().journal_entries()
    }

    /// Writes a private entry; its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an empty or long entry, or a
    /// product without a journal.
    pub(crate) fn add_journal_entry(&self, body: &str) -> Result<String> {
        self.journal_product()?;
        let body = clean_body(body)?;
        self.db().add_entry(&body)
    }

    /// Replaces an entry's words. A shared entry is indexed again.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for empty or long words or an entry
    /// that is gone.
    pub(crate) fn edit_journal_entry(&self, id: &str, body: &str) -> Result<()> {
        let body = clean_body(body)?;
        let now = stamp(OffsetDateTime::now_utc());
        let db = self.db();
        db.change_entry(id, "body = ?2", &body)?;
        db.conn.execute(
            "UPDATE journal_entries SET updated_at = ?2,
               embed = CASE WHEN shared_at IS NOT NULL THEN 1 ELSE embed END
             WHERE id = ?1",
            params![id, now],
        )?;
        Ok(())
    }

    /// Lets Mira read an entry, or takes that back.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an entry that is gone.
    pub(crate) fn share_journal_entry(&self, id: &str, shared: bool) -> Result<()> {
        let at = shared.then(|| stamp(OffsetDateTime::now_utc()));
        let db = self.db();
        db.change_entry(id, "shared_at = ?2", &at)?;
        db.conn
            .execute("UPDATE journal_entries SET embed = 1 WHERE id = ?1", [id])?;
        Ok(())
    }

    /// Deletes an entry, here at once and on the server with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an entry that is gone.
    pub(crate) fn delete_journal_entry(&self, id: &str) -> Result<()> {
        self.db().change_entry(id, "deleted = ?2", &true)
    }

    /// Accepts the authoritative journal copy last read for one conflicted
    /// entry, or the server's deletion of it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub(crate) fn journal_use_server_row(&self, id: &str) -> Result<()> {
        self.journal_product()?;
        if self.db().journal_use_server_row(id)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Reapplies this device's conflicting journal mutation over the server
    /// revision read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub(crate) fn journal_keep_local_row(&self, id: &str) -> Result<()> {
        self.journal_product()?;
        if self.db().journal_keep_local_row(id)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// This week's Sunday letter: the one kept, or, on a Sunday with
    /// `write`, a new one Mira writes now (in `lang`). `None` when there is
    /// none, and quietly when the server cannot be reached.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or an unknown
    /// language; any store failure.
    pub(crate) fn sunday_letter(
        &self,
        today: &str,
        lang: &str,
        write: bool,
    ) -> Result<Option<Letter>> {
        let day = Date::parse(
            today,
            time::macros::format_description!("[year]-[month]-[day]"),
        )
        .map_err(|_| CoreError::InvalidCheckin)?;
        if !matches!(lang, "en" | "fr") {
            return Err(CoreError::InvalidCheckin);
        }
        self.journal_product()?;
        let key = letter_week_key(day);
        if let Some(l) = self.db().letter(&key)? {
            return Ok(Some(l));
        }
        // Mira on this device or the member's own model (ADR-0018): she
        // writes it here, from what this device keeps, and it stays on
        // this device. A model on this device runs in the app
        // (`assistant_ask` "letter"); the member's own is called here.
        if self.thinks_here() {
            if !write || self.assistant_brain()? != "own" {
                return Ok(None);
            }
            let Ok(lines) = self.assistant_ask("letter", lang, today) else {
                return Ok(None);
            };
            if lines.is_empty() {
                return Ok(None);
            }
            let Ok(body) = self.call_own(&lines, None) else {
                return Ok(None);
            };
            self.keep_local_letter(today, lang, &body)?;
            return self.db().letter(&key);
        }
        let fetched = self.letter_online(|t| self.remote.fetch_letter(t, &key));
        if let Ok(Some(l)) = fetched {
            self.db().keep_letter(&l)?;
            return self.db().letter(&key);
        }
        if !write || day.weekday() != Weekday::Sunday || fetched.is_err() {
            return Ok(None);
        }
        let Ok(text) = self.letter_online(|t| self.remote.write_letter(t, lang)) else {
            return Ok(None);
        };
        let body = text.trim();
        if body.is_empty() {
            return Ok(None);
        }
        let letter = ServerLetter {
            week_key: key.clone(),
            lang: lang.to_owned(),
            body: body.to_owned(),
            created_at: stamp(OffsetDateTime::now_utc()),
        };
        // As the web: a letter the server did not keep is not shown.
        if self
            .letter_online(|t| self.remote.save_letter(t, &letter))
            .is_err()
        {
            return Ok(None);
        }
        self.db().keep_letter(&letter)?;
        self.db().letter(&key)
    }

    fn letter_online<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// Sends queued entries, then refreshes them. Stops at the first change
    /// that cannot be delivered; a refusal is kept.
    pub(crate) fn sync_journal(&self, session: &mut crate::remote::Session) -> Result<()> {
        // Bound first: the store's lock is released before each push.
        let entries = self.db().queued_entries()?;
        for q in entries {
            let sent = match self
                .remote
                .push_journal_entry(&session.access_token, &q.item)
            {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote
                        .push_journal_entry(&session.access_token, &q.item)
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .entry_sent(&q.item.id, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db()
                        .entry_sent(&q.item.id, q.revision, Some(&code), None)?;
                }
                Err(error) => return Err(error),
            }
        }
        let entries = match self.remote.fetch_journal(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.fetch_journal(&session.access_token)
            }
            other => other,
        }?;
        self.db().apply_entries(&entries)
    }
}

/// Mira's Sunday letter written by a model on this device or the member's
/// own (assistant.rs).
impl WellnessCoreRef<'_> {
    /// What a local Mira is asked for this week's letter on `today`: the
    /// last seven days as this device keeps them, only what the member
    /// lets Mira read (a check-in Mira may read, while the mood chart is
    /// open to her; a journal page shared with her, while the journal is),
    /// told as words, never scores. `None` off a Sunday, when this week's
    /// letter is kept, or when the week holds nothing she may read.
    pub(crate) fn letter_ask(&self, today: &str, lang: &str) -> Result<Option<String>> {
        let day = parse_day(today)?;
        if day.weekday() != Weekday::Sunday || self.db().letter(&letter_week_key(day))?.is_some() {
            return Ok(None);
        }
        let from = (day - time::Duration::days(6)).to_string();
        let to = day.to_string();
        let fr = lang == "fr";
        let lines = self.week_lines(&from, &to, fr)?;
        if lines.is_empty() {
            return Ok(None);
        }
        Ok(Some(if fr {
            format!(
                "Voici la semaine du membre (du {from} au {to}), seulement ce qu’il t’a permis de lire :
{}

Écris la lettre hebdomadaire de Mira : trois courts paragraphes — ce que la semaine a contenu (nomme les vraies choses, n’invente rien), une observation douce offerte avec prudence, une petite suggestion ou question pour la semaine qui vient. Pas de langage clinique, pas de diagnostic, pas d’émoji, pas de point d’exclamation, pas de listes ni de titres, 120 à 180 mots.",
                lines.join("
")
            )
        } else {
            format!(
                "Here is the member's week ({from} to {to}), only what they let you read:
{}

Write Mira's weekly letter: three short paragraphs — what the week held (name the real things, never invent), one gentle observation offered tentatively, one small suggestion or question to carry into next week. No clinical language, no diagnosis, no emoji, no exclamation marks, no lists or headers, 120 to 180 words.",
                lines.join("
")
            )
        }))
    }

    /// Keeps a letter a local Mira wrote as this week's; returns it.
    pub(crate) fn keep_local_letter(
        &self,
        today: &str,
        lang: &str,
        body: &str,
    ) -> Result<Option<String>> {
        let day = parse_day(today)?;
        let body = body.trim();
        if body.is_empty() {
            return Ok(None);
        }
        self.db().keep_letter(&ServerLetter {
            week_key: letter_week_key(day),
            lang: lang.to_owned(),
            body: body.to_owned(),
            created_at: stamp(OffsetDateTime::now_utc()),
        })?;
        Ok(Some(body.to_owned()))
    }

    /// Shared journal rows with each row's effective member-local day. Captured
    /// days are immutable history; only legacy rows use the explicit calendar
    /// zone, with the old UTC prefix retained for a malformed/unconvertible
    /// instant.
    fn journal_rows_in_member_days(
        rows: Vec<(Option<String>, String, String)>,
        from: &str,
        to: &str,
        zone: Option<&jiff::tz::TimeZone>,
    ) -> Vec<(String, String, String)> {
        let mut out = Vec::new();
        for (captured, created_at, body) in rows {
            let day = captured
                .or_else(|| {
                    zone.and_then(|zone| crate::member_zone::rfc3339_day_in_zone(&created_at, zone))
                })
                .unwrap_or_else(|| {
                    created_at
                        .get(..10)
                        .unwrap_or(created_at.as_str())
                        .to_owned()
                });
            if day.as_str() >= from && day.as_str() <= to {
                out.push((day, created_at, body));
            }
        }
        out.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
        out
    }

    /// Shared journal rows in one calendar window. SQL cannot apply the
    /// zone's historical rules, but the member-local day of a real instant is
    /// never more than a day away from its UTC date. A two-day widened UTC
    /// scan keeps the weekly read bounded; exact conversion still decides
    /// inclusion and ordering.
    fn shared_journal_rows_in_member_days(
        conn: &rusqlite::Connection,
        from: &str,
        to: &str,
        zone: Option<&jiff::tz::TimeZone>,
    ) -> Result<Vec<(String, String, String)>> {
        let scan_from = shift_day(from, -2)?;
        let scan_to = shift_day(to, 2)?;
        let mut stmt = conn.prepare(
            "SELECT local_day, created_at, body
             FROM journal_entries
             WHERE deleted = 0 AND shared_at IS NOT NULL
               AND (
                 (local_day IS NOT NULL AND local_day BETWEEN ?1 AND ?2)
                 OR (local_day IS NULL AND substr(created_at, 1, 10) BETWEEN ?3 AND ?4)
               )",
        )?;
        let rows = stmt.query_map(params![from, to, scan_from, scan_to], |r| {
            Ok((
                r.get::<_, Option<String>>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        })?;
        let mut raw_rows = Vec::new();
        for row in rows {
            raw_rows.push(row?);
        }
        Ok(Self::journal_rows_in_member_days(raw_rows, from, to, zone))
    }

    /// The week's lines as the letter is told them (see [`Core::letter_ask`]).
    fn week_lines(&self, from: &str, to: &str, fr: bool) -> Result<Vec<String>> {
        let zone = crate::member_zone::system_zone();
        self.week_lines_in_zone(from, to, fr, zone.as_ref())
    }

    /// The week's lines with the device calendar zone explicit in tests.
    /// Captured journal days are immutable history; only legacy rows without
    /// one need conversion, and that conversion uses the zone's historical
    /// rules rather than a UTC prefix or today's fixed offset.
    fn week_lines_in_zone(
        &self,
        from: &str,
        to: &str,
        fr: bool,
        zone: Option<&jiff::tz::TimeZone>,
    ) -> Result<Vec<String>> {
        let words = |scale: [&'static str; 5], n: i64| {
            usize::try_from(n - 1)
                .ok()
                .and_then(|i| scale.get(i).copied())
        };
        let mood = if fr {
            ["en difficulté", "bas", "stable", "bien", "lumineux"]
        } else {
            ["struggling", "low", "steady", "good", "bright"]
        };
        let energy = if fr {
            ["vidé", "fatigué", "égal", "éveillé", "plein"]
        } else {
            ["drained", "tired", "even", "awake", "full"]
        };
        let mut lines = Vec::new();
        {
            let db = self.db();
            let open = |part: &str| -> Result<bool> {
                Ok(db
                    .conn
                    .query_row(
                        "SELECT allowed FROM journey_privacy WHERE part = ?1",
                        [part],
                        |r| r.get::<_, bool>(0),
                    )
                    .optional()?
                    .unwrap_or(true))
            };
            if open("mood_chart")? {
                let mut stmt = db.conn.prepare(
                    "SELECT day, mood, energy, note FROM checkins
                     WHERE day BETWEEN ?1 AND ?2 AND mira_reads = 1 ORDER BY day",
                )?;
                let rows = stmt.query_map(params![from, to], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, Option<i64>>(1)?,
                        r.get::<_, Option<i64>>(2)?,
                        r.get::<_, Option<String>>(3)?,
                    ))
                })?;
                for row in rows {
                    let (d, m, e, note) = row?;
                    let mut parts = Vec::new();
                    if let Some(w) = m.and_then(|m| words(mood, m)) {
                        parts.push(if fr {
                            format!("humeur {w}")
                        } else {
                            format!("mood {w}")
                        });
                    }
                    if let Some(w) = e.and_then(|e| words(energy, e)) {
                        parts.push(if fr {
                            format!("énergie {w}")
                        } else {
                            format!("energy {w}")
                        });
                    }
                    if let Some(n) = note.filter(|n| !n.trim().is_empty()) {
                        parts.push(format!("« {} »", n.trim()));
                    }
                    if !parts.is_empty() {
                        lines.push(format!("{d} — {}", parts.join(", ")));
                    }
                }
            }
            if open("journal")? {
                let journal_rows =
                    Self::shared_journal_rows_in_member_days(&db.conn, from, to, zone)?;
                for (d, _, body) in journal_rows {
                    let body: String = body.chars().take(600).collect();
                    lines.push(if fr {
                        format!("{d} — page du journal : « {body} »")
                    } else {
                        format!("{d} — journal page: “{body}”")
                    });
                }
            }
        }
        Ok(lines)
    }
}

fn parse_day(today: &str) -> Result<Date> {
    Date::parse(
        today,
        time::macros::format_description!("[year]-[month]-[day]"),
    )
    .map_err(|_| CoreError::InvalidCheckin)
}

fn shift_day(day: &str, days: i64) -> Result<String> {
    let day = parse_day(day)?;
    let shifted = if days >= 0 {
        day.checked_add(Duration::days(days))
    } else {
        day.checked_sub(Duration::days(-days))
    };
    shifted
        .map(|day| day.to_string())
        .ok_or(CoreError::InvalidCheckin)
}

// ── Mira's suggestions (ADR-0034) ────────────────────────────────────

/// Wellness: write this week's Sunday letter (the app writes it, with
/// Mira wherever she thinks).
pub const WELLNESS_LETTER: &str = "wellness.letter";
/// Wellness: give a habit a small version for low-battery days (the
/// member writes it).
pub const WELLNESS_SMALL_VERSION: &str = "wellness.small_version";
/// Wellness: move the check-in reminder, unanswered most days of late
/// (the member picks the time).
pub const WELLNESS_MOVE_REMINDER: &str = "wellness.move_reminder";
/// How many low-battery days in the last seven make Mira suggest small
/// versions.
pub const WELLNESS_LOW_DAYS: usize = 2;
/// How many of the last seven reminder days without a check-in make Mira
/// suggest moving the reminder.
pub const WELLNESS_MISSED_DAYS: usize = 4;

/// Of the last seven days the check-in reminder rang (on, not in a quiet
/// week, on its weekdays), how many had no check-in, and how many it rang:
/// `Some` once [`WELLNESS_MISSED_DAYS`] went unanswered.
#[cfg(all(feature = "agent", feature = "reminders"))]
fn missed_reminders(
    r: &crate::reminders::ReminderPrefs,
    recent: &[crate::checkin::CheckinView],
    today: Date,
) -> Option<(usize, usize)> {
    let to = today.to_string();
    if !r.checkin || r.quiet_until.as_deref().is_some_and(|q| q >= to.as_str()) {
        return None;
    }
    let rang: Vec<String> = (0..7)
        .map(|i| today - time::Duration::days(i))
        .filter(|d| r.days & (1u8 << d.weekday().number_days_from_monday()) != 0)
        .map(|d| d.to_string())
        .collect();
    let missed = rang
        .iter()
        .filter(|d| !recent.iter().any(|c| &c.day == *d))
        .count();
    (missed >= WELLNESS_MISSED_DAYS).then_some((missed, rang.len()))
}

#[cfg(all(feature = "agent", feature = "reminders"))]
impl WellnessCoreRef<'_> {
    /// Mira's proposals (ADR-0034), each finished by the member in the app
    /// (approving only opens it), none ever sent anywhere:
    ///
    /// - **The Sunday letter** (`draft`): on a Sunday with none kept yet and
    ///   a week holding something Mira may read.
    /// - **A small version** (`organize`): in a week with
    ///   [`WELLNESS_LOW_DAYS`] low-battery days (the day's mode `low`, or
    ///   energy 2 or less), each habit with no small version, once.
    /// - **The reminder** (`remind`): the check-in reminder on, and no
    ///   check-in on [`WELLNESS_MISSED_DAYS`] of the last seven days it
    ///   rang; read from the server, so skipped quietly offline.
    pub(crate) fn wellness_agent_candidates(
        &self,
        now: OffsetDateTime,
    ) -> Result<Vec<crate::agent::Candidate>> {
        use crate::agent::Candidate;
        use serde_json::json;
        self.journal_product()?;
        let today = now.date();
        let week = letter_week_key(today);
        let mut out = Vec::new();

        if today.weekday() == Weekday::Sunday
            && self.db().letter(&week)?.is_none()
            && self.letter_ask(&today.to_string(), "en")?.is_some()
        {
            out.push(Candidate {
                kind: "draft",
                action: WELLNESS_LETTER,
                dedupe: format!("wellness.letter:{week}"),
                subject: vec![week.clone()],
                args: Vec::new(),
                payload: json!({ "week": week }),
                sources: Vec::new(),
            });
        }

        let from = (today - time::Duration::days(6)).to_string();
        let to = today.to_string();
        let recent: Vec<crate::checkin::CheckinView> = self
            .recent_checkins()?
            .into_iter()
            .filter(|c| c.day >= from && c.day <= to)
            .collect();
        let low = recent
            .iter()
            .filter(|c| c.day_mode.as_deref() == Some("low") || c.energy.is_some_and(|e| e <= 2))
            .count();
        if low >= WELLNESS_LOW_DAYS {
            for h in self.habits(&to)? {
                if h.small_version.is_some() {
                    continue;
                }
                out.push(Candidate {
                    kind: "organize",
                    action: WELLNESS_SMALL_VERSION,
                    dedupe: format!("wellness.small:{}", h.id),
                    subject: vec![h.id.clone()],
                    args: vec![h.name.clone(), low.to_string()],
                    payload: json!({ "habit": h.id }),
                    sources: vec![h.id.clone()],
                });
            }
        }

        if let Ok(r) = self.reminder_prefs()
            && let Some((missed, rang)) = missed_reminders(&r, &recent, today)
        {
            out.push(Candidate {
                kind: "remind",
                action: WELLNESS_MOVE_REMINDER,
                dedupe: format!("wellness.reminder:{}:{week}", r.time_local),
                subject: Vec::new(),
                args: vec![r.time_local.clone(), missed.to_string(), rang.to_string()],
                payload: json!({ "time": r.time_local }),
                sources: Vec::new(),
            });
        }
        Ok(out)
    }

    /// Nothing changes here: the app opens what the member finishes.
    #[allow(clippy::unused_self, clippy::unnecessary_wraps)]
    pub(crate) fn wellness_agent_do(
        &self,
        action: &str,
        _payload: &serde_json::Value,
    ) -> Result<serde_json::Value> {
        match action {
            WELLNESS_LETTER | WELLNESS_SMALL_VERSION | WELLNESS_MOVE_REMINDER => {
                Ok(serde_json::Value::Null)
            }
            _ => Err(CoreError::Rejected("unknown_action".into())),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(s: &str) -> Date {
        Date::parse(s, time::macros::format_description!("[year]-[month]-[day]")).unwrap()
    }

    #[test]
    fn the_letter_week_is_the_iso_week_of_the_last_sunday() {
        // Sunday 8 November 2026 is in ISO week 45; the week after keeps it.
        assert_eq!(letter_week_key(d("2026-11-08")), "2026-W45");
        assert_eq!(letter_week_key(d("2026-11-11")), "2026-W45");
        assert_eq!(letter_week_key(d("2026-11-14")), "2026-W45");
        assert_eq!(letter_week_key(d("2026-11-15")), "2026-W46");
        // Sunday 3 January 2027 is in 2026's last ISO week (53).
        assert_eq!(letter_week_key(d("2027-01-05")), "2026-W53");
    }

    #[test]
    fn an_entry_is_trimmed_and_never_empty() {
        assert_eq!(clean_body("  A page.  ").unwrap(), "A page.");
        assert!(clean_body("   ").is_err());
        assert!(clean_body(&"x".repeat(MAX_BODY + 1)).is_err());
    }

    use crate::Core;

    fn wellness_core() -> Core {
        Core::with_store(
            Store::open_in_memory(&[3; 32]).unwrap(),
            Box::new(crate::offline::Offline("wellness")),
        )
    }

    #[test]
    fn legacy_journal_week_lines_follow_historical_iana_rules() {
        let core = wellness_core();
        let page = core.wellness().add_journal_entry("A summer night").unwrap();
        core.wellness().share_journal_entry(&page, true).unwrap();
        {
            let store = core.db();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET created_at = '2026-03-08T04:30:00Z',
                       local_day = NULL WHERE id = ?1",
                    [&page],
                )
                .unwrap();
        }
        let toronto = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        let lines = core
            .wellness()
            .week_lines_in_zone("2026-03-07", "2026-03-13", false, Some(&toronto))
            .unwrap();
        assert!(
            lines
                .iter()
                .any(|line| line.starts_with("2026-03-07 — journal page")),
            "{lines:?}"
        );
        assert!(
            !lines
                .iter()
                .any(|line| line.starts_with("2026-03-08 — journal page")),
            "{lines:?}"
        );
    }

    #[test]
    fn captured_journal_days_stay_immutable_in_week_lines() {
        let core = wellness_core();
        let page = core
            .wellness()
            .add_journal_entry("A captured night")
            .unwrap();
        core.wellness().share_journal_entry(&page, true).unwrap();
        {
            let store = core.db();
            store
                .conn
                .execute(
                    "UPDATE journal_entries SET created_at = '2026-06-01T04:30:00Z',
                       local_day = '2026-05-30' WHERE id = ?1",
                    [&page],
                )
                .unwrap();
        }
        let toronto = jiff::tz::TimeZone::get("America/Toronto").unwrap();
        let lines = core
            .wellness()
            .week_lines_in_zone("2026-05-30", "2026-06-06", false, Some(&toronto))
            .unwrap();
        assert!(
            lines
                .iter()
                .any(|line| line.starts_with("2026-05-30 — journal page")),
            "{lines:?}"
        );
    }

    #[cfg(all(
        feature = "agent",
        feature = "reminders",
        any(feature = "shelf", feature = "preview")
    ))]
    mod assistant {
        use super::super::*;
        use crate::checkin::CheckinView;
        use crate::reminders::ReminderPrefs;
        use crate::store::Store;

        fn d(s: &str) -> Date {
            Date::parse(s, time::macros::format_description!("[year]-[month]-[day]")).unwrap()
        }

        use crate::Core;
        fn wellness() -> Core {
            Core::with_store(
                Store::open_in_memory(&[3; 32]).unwrap(),
                Box::new(crate::offline::Offline("wellness")),
            )
        }

        fn day(s: &str) -> CheckinView {
            CheckinView {
                day: s.into(),
                mood: Some(3),
                energy: None,
                sensory_load: None,
                mira_reads: false,
                note: None,
                day_mode: None,
                pending_sync: false,
                refused: None,
                mode_refused: None,
            }
        }

        #[test]
        fn a_low_week_suggests_a_small_version_once_and_never_sends_anything() {
            let core = wellness();
            let walk = core.wellness().add_habit("Walk after lunch").unwrap();
            let tea = core.wellness().add_habit("Tea outside").unwrap();
            core.wellness()
                .set_habit_small_version(&tea, "Tea by the window")
                .unwrap();
            let today = time::OffsetDateTime::now_utc().date();
            for i in 0..2 {
                let at = (today - time::Duration::days(i)).to_string();
                core.wellness()
                    .save_checkin(&at, Some(3), Some(1), None, None, false)
                    .unwrap();
            }
            core.agent_set_level("prepare").unwrap();
            core.agent_run().unwrap();
            let ps: Vec<_> = core
                .agent_proposals()
                .unwrap()
                .into_iter()
                .filter(|p| p.action == WELLNESS_SMALL_VERSION)
                .collect();
            assert_eq!(ps.len(), 1);
            assert_eq!(ps[0].subject, [walk]);
            assert_eq!(ps[0].args, ["Walk after lunch", "2"]);
            assert_eq!(ps[0].kind, "organize");
            // Approving changes nothing here: the app opens the habit.
            assert_eq!(core.agent_approve(&ps[0].id).unwrap().state, "done");
            assert_eq!(
                core.wellness().habits(&today.to_string()).unwrap()[0].small_version,
                None
            );
            // Once.
            assert_eq!(core.agent_run().unwrap().proposed, 0);
        }

        #[test]
        fn the_reminder_unanswered_most_days_is_suggested_to_move() {
            let prefs = ReminderPrefs {
                checkin: true,
                habits: false,
                time_local: "19:30".into(),
                days: 127,
                quiet_until: None,
            };
            let today = d("2026-11-27");
            let some = vec![day("2026-11-27"), day("2026-11-26"), day("2026-11-25")];
            assert_eq!(missed_reminders(&prefs, &some, today), Some((4, 7)));
            let more = vec![
                day("2026-11-24"),
                some[0].clone(),
                some[1].clone(),
                some[2].clone(),
            ];
            assert_eq!(missed_reminders(&prefs, &more, today), None);
            // Weekdays only: five rang, four missed.
            let weekdays = ReminderPrefs {
                days: 31,
                ..prefs.clone()
            };
            assert_eq!(
                missed_reminders(&weekdays, &[day("2026-11-27")], today),
                Some((4, 5))
            );
            // A quiet week, or the reminder off: nothing.
            let quiet = ReminderPrefs {
                quiet_until: Some("2026-11-30".into()),
                ..prefs.clone()
            };
            assert_eq!(missed_reminders(&quiet, &[], today), None);
            let off = ReminderPrefs {
                checkin: false,
                ..prefs
            };
            assert_eq!(missed_reminders(&off, &[], today), None);
        }
    }
}
