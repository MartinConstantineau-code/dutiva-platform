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
use time::{Date, OffsetDateTime, Weekday};
use uuid::Uuid;

use crate::api::Core;
use crate::days::JournalEntry;
use crate::error::{CoreError, Result};
use crate::store::Store;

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
    /// RFC 3339.
    pub updated_at: String,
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
    /// RFC 3339.
    pub updated_at: String,
}

/// This week's Sunday letter.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Letter {
    /// `2026-W45`.
    pub week_key: String,
    /// Mira's words.
    pub body: String,
    /// The language it was written in.
    pub lang: String,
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
        let now = stamp(OffsetDateTime::now_utc());
        self.conn.execute(
            "INSERT INTO journal_entries (id, body, created_at, updated_at, revision)
             VALUES (?1, ?2, ?3, ?3, 1)",
            params![id, body, now],
        )?;
        Ok(id)
    }

    fn change_entry(&self, id: &str, set: &str, value: &dyn rusqlite::ToSql) -> Result<()> {
        let n = self.conn.execute(
            &format!(
                "UPDATE journal_entries SET {set}, revision = revision + 1, error = NULL
                 WHERE id = ?1 AND deleted = 0"
            ),
            params![id, value],
        )?;
        if n == 0 {
            return Err(CoreError::InvalidCheckin);
        }
        Ok(())
    }

    fn queued_entries(&self) -> Result<Vec<Queued<JournalPush>>> {
        let may_read = self.journey_allowed("journal")?;
        self.conn
            .prepare(
                "SELECT revision, id, body, shared_at, created_at, updated_at, deleted, embed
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
                        updated_at: r.get(5)?,
                        deleted: r.get(6)?,
                        mira_may_read: shared_at.is_some() && may_read,
                        embed: r.get(7)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn entry_sent(&self, id: &str, revision: i64, error: Option<&str>) -> Result<()> {
        self.conn.execute(
            "UPDATE journal_entries SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               embed = CASE WHEN revision = ?2 AND ?3 IS NULL THEN 0 ELSE embed END
             WHERE id = ?1",
            params![id, revision, error],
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
                "INSERT INTO journal_entries (id, body, shared_at, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT (id) DO NOTHING",
                params![
                    e.id,
                    e.body,
                    e.shared_with_mira_at,
                    e.created_at,
                    e.updated_at
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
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

impl Core {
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
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>> {
        self.db().journal_entries()
    }

    /// Writes a private entry; its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an empty or long entry, or a
    /// product without a journal.
    pub fn add_journal_entry(&self, body: &str) -> Result<String> {
        self.journal_product()?;
        let body = clean_body(body)?;
        self.db().add_entry(&body)
    }

    /// Replaces an entry's words. A shared entry is indexed again.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for empty or long words or an entry
    /// that is gone.
    pub fn edit_journal_entry(&self, id: &str, body: &str) -> Result<()> {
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
    pub fn share_journal_entry(&self, id: &str, shared: bool) -> Result<()> {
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
    pub fn delete_journal_entry(&self, id: &str) -> Result<()> {
        self.db().change_entry(id, "deleted = ?2", &true)
    }

    /// This week's Sunday letter: the one kept, or, on a Sunday with
    /// `write`, a new one Mira writes now (in `lang`). `None` when there is
    /// none, and quietly when the server cannot be reached.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or an unknown
    /// language; any store failure.
    pub fn sunday_letter(&self, today: &str, lang: &str, write: bool) -> Result<Option<Letter>> {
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
        // Mira on the member's own model (ADR-0012): she writes it here,
        // from what this device keeps, and it stays on this device.
        if self.mira_local() {
            if !write || day.weekday() != Weekday::Sunday {
                return Ok(None);
            }
            let Ok(Some(body)) = self.local_letter(day, lang) else {
                return Ok(None);
            };
            self.db().keep_letter(&ServerLetter {
                week_key: key.clone(),
                lang: lang.to_owned(),
                body,
                created_at: stamp(OffsetDateTime::now_utc()),
            })?;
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
            let sent =
                self.with_renewal(session, |t| self.remote.push_journal_entry(t, &q.item))?;
            self.db()
                .entry_sent(&q.item.id, q.revision, sent.as_deref())?;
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
}
