//! Private moments, woven into the feed on the device (ADR-0009,
//! decision 3).
//!
//! The rules live here, not in the apps:
//! - a moment is drawn from the vault — today's check-in, a day exactly
//!   7, 30 or 365 days back, a milestone the member marked in Story,
//!   Mira's line, today's small kindnesses. Nothing is sent anywhere to
//!   make one;
//! - moments are never posts: no `PersonMark`, no handle, no engagement,
//!   always marked "Only you";
//! - at most one moment every five posts, never two in a row; today's
//!   check-in is first until it's done;
//! - with "Private moments in my feed" off, only today's check-in
//!   stays, as a one-line link to Story;
//! - a milestone leaves the device only when the member shares it as a
//!   post themselves — Mira never makes or posts one.

use rusqlite::params;
use serde::Serialize;
use time::format_description::well_known::Rfc3339;
use time::{Date, OffsetDateTime};

use crate::api::Core;
use crate::error::Result;
use crate::store::Store;
use crate::topics::RankedPost;

/// "Private moments in my feed" — on unless the member turned it off.
const MOMENTS_OFF_KEY: &str = "private_moments_off";
/// Mira's latest line and its day, kept when a reflection arrives.
const MIRA_LINE_KEY: &str = "mira_line";
const MIRA_LINE_DAY_KEY: &str = "mira_line_day";

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

fn parse_day(day: &str) -> Option<Date> {
    Date::parse(
        day,
        time::macros::format_description!("[year]-[month]-[day]"),
    )
    .ok()
}

fn uuid() -> String {
    format!(
        "{}{}",
        OffsetDateTime::now_utc().unix_timestamp_nanos(),
        std::process::id()
    )
}

/// One private moment in the feed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PrivateMoment {
    /// Today's check-in: first in the feed until done, then a one-line
    /// summary once. `done` says which.
    CheckinToday {
        /// The check-in is done for today.
        done: bool,
    },
    /// A journal page or check-in from exactly 7, 30 or 365 days ago.
    WeekAgo {
        /// 7, 30 or 365.
        days: i64,
        /// The day, `YYYY-MM-DD` — "Open the day" lands in Story.
        day: String,
    },
    /// A milestone the member marked in Story, not yet shared.
    MilestoneShare {
        /// The vault milestone's id.
        id: String,
        /// The member's words.
        text: String,
        /// The day they chose.
        day: String,
    },
    /// Mira's line, once a day when she has one.
    MiraLine {
        /// Her line, in the member's language.
        line: String,
    },
    /// Today's small kindnesses, once a day until ticked.
    Habits {
        /// The unticked habits: id, name, and the low-battery version
        /// when there is one.
        open: Vec<(String, String, Option<String>)>,
    },
}

/// The "Private moments in my feed" switch is off: only today's
/// check-in stays, as a one-line link to Story.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum FeedItem {
    /// A post, ranked (boxed — a post is much larger than a moment).
    Post(Box<RankedPost>),
    /// A private moment.
    Moment(PrivateMoment),
    /// Today's check-in as a one-line link to Story (the switch off, or
    /// the done summary).
    CheckinLink,
}

/// A milestone the member marked in Story.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct MilestoneView {
    /// The device's id.
    pub id: String,
    /// The member's words ("Back at work, three days a week").
    pub text: String,
    /// The day they chose, `YYYY-MM-DD`.
    pub day: String,
    /// RFC 3339.
    pub created_at: String,
    /// The post it became, once shared — set by the core when the
    /// member shares it themselves.
    pub shared_post_id: Option<String>,
}

impl Store {
    pub(crate) fn vault_milestones(&self) -> Result<Vec<MilestoneView>> {
        let c = &self.conn;
        let mut q = c.prepare(
            "SELECT id, text, day, created_at, shared_post_id FROM vault_milestones ORDER BY created_at DESC",
        )?;
        let rows = q.query_map([], |r| {
            Ok(MilestoneView {
                id: r.get(0)?,
                text: r.get(1)?,
                day: r.get(2)?,
                created_at: r.get(3)?,
                shared_post_id: r.get(4)?,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    pub(crate) fn add_vault_milestone(&self, text: &str, day: &str) -> Result<String> {
        let id = uuid();
        self.conn.execute(
            "INSERT INTO vault_milestones (id, text, day, created_at) VALUES (?1, ?2, ?3, ?4)",
            params![id, text, day, now()],
        )?;
        Ok(id)
    }

    pub(crate) fn remove_vault_milestone(&self, id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM vault_milestones WHERE id = ?1", params![id])?;
        Ok(())
    }

    pub(crate) fn share_vault_milestone(&self, id: &str, post_id: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE vault_milestones SET shared_post_id = ?2 WHERE id = ?1",
            params![id, post_id],
        )?;
        Ok(())
    }
}

/// Weave moments into the ranked posts (ADR-0009, decision 3): at most
/// one moment every five posts, never two in a row; a not-done check-in
/// is always first. The moments come in priority order; any that don't
/// fit are dropped — a moment never pushes a post out.
///
/// # Panics
/// Never in practice: the removals are guarded by `position` and
/// `is_empty` — the lint wants the section named.
#[must_use]
pub fn weave(posts: Vec<RankedPost>, moments: Vec<PrivateMoment>) -> Vec<FeedItem> {
    let mut out: Vec<FeedItem> = Vec::new();
    let mut since_moment = usize::MAX; // the first slot may always take one
    let mut moments: std::collections::VecDeque<PrivateMoment> = moments.into();
    // A not-done check-in leads the feed whatever the cadence says.
    if let Some(pos) = moments
        .iter()
        .position(|m| matches!(m, PrivateMoment::CheckinToday { done: false }))
    {
        out.push(FeedItem::Moment(moments.remove(pos).unwrap()));
        since_moment = 0;
    }
    for post in posts {
        if since_moment >= 5 && !moments.is_empty() {
            out.push(FeedItem::Moment(moments.pop_front().unwrap()));
            since_moment = 0;
        }
        out.push(FeedItem::Post(Box::new(post)));
        since_moment += 1;
    }
    out
}

impl Core {
    /// Today's private moments, in priority order, drawn from the
    /// vault. With "Private moments in my feed" off, empty — the app
    /// shows the check-in link instead.
    ///
    /// # Errors
    /// The store errors.
    pub fn moments(&self, today: &str) -> Result<Vec<PrivateMoment>> {
        let mut out = Vec::new();
        let done = self.checkin(today)?.is_some_and(|c| c.mood.is_some());
        out.push(PrivateMoment::CheckinToday { done });
        if self.db().meta_get(MOMENTS_OFF_KEY)?.is_some() {
            return Ok(out);
        }

        // A day exactly 7, 30 or 365 back with a page or a check-in.
        if let Some(day) = parse_day(today) {
            let entries = self.journal_entries()?;
            for days in [7i64, 30, 365] {
                let Some(back) = day.checked_sub(time::Duration::days(days)) else {
                    continue;
                };
                let back = back.to_string();
                let in_checkins = self.checkin(&back)?.is_some();
                let in_journal = entries.iter().any(|e| e.created_at.starts_with(&back));
                if in_checkins || in_journal {
                    out.push(PrivateMoment::WeekAgo { days, day: back });
                    break;
                }
            }
        }

        // Milestones marked in Story, not yet shared.
        for m in self
            .db()
            .vault_milestones()?
            .into_iter()
            .filter(|m| m.shared_post_id.is_none())
        {
            out.push(PrivateMoment::MilestoneShare {
                id: m.id,
                text: m.text,
                day: m.day,
            });
        }

        // Mira's line, once a day.
        if self.db().meta_get(MIRA_LINE_DAY_KEY)?.as_deref() == Some(today)
            && let Some(line) = self.db().meta_get(MIRA_LINE_KEY)?
        {
            out.push(PrivateMoment::MiraLine { line });
        }

        // Today's small kindnesses, once a day, until ticked. The
        // moment also stands when there are none yet — it is the only
        // way a first kindness is ever added — and it leaves for the
        // day once everything is ticked.
        let all = self.habits(today)?;
        let open: Vec<(String, String, Option<String>)> = all
            .iter()
            .filter(|h| !h.done)
            .map(|h| (h.id.clone(), h.name.clone(), h.small_version.clone()))
            .collect();
        if !open.is_empty() || all.is_empty() {
            out.push(PrivateMoment::Habits { open });
        }
        Ok(out)
    }

    /// Weaves the private moments into a feed's posts, or leaves only
    /// the check-in link when the switch is off.
    fn finish_feed(&self, posts: Vec<RankedPost>, today: &str) -> Result<Vec<FeedItem>> {
        if self.db().meta_get(MOMENTS_OFF_KEY)?.is_some() {
            let mut out = vec![FeedItem::CheckinLink];
            out.extend(posts.into_iter().map(|p| FeedItem::Post(Box::new(p))));
            return Ok(out);
        }
        let moments = self.moments(today)?;
        Ok(weave(posts, moments))
    }

    /// For you, whole: the ranked posts with the private moments woven
    /// in (ADR-0009, decisions 2 and 3). With "Private moments in my
    /// feed" off, only today's check-in stays — as a one-line link to
    /// Story at the top. This is the feed the app renders; the rules
    /// live here.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn for_you_feed(&self, today: &str) -> Result<Vec<FeedItem>> {
        let posts = self.for_you()?;
        self.finish_feed(posts, today)
    }

    /// Following, whole: the pool in posting order — no ranking, no
    /// cap (ADR-0009, decision 2 ranks For you only), no private
    /// moments: they are For you's reading, woven there; Following is
    /// the member's chosen order, posts only. The quiet rules still
    /// hold: muted handles leave, hard-topic posts stay (the
    /// safe-messaging cover is the card's, as in the rooms).
    ///
    /// # Errors
    /// The online and store errors.
    pub fn following_feed(&self, today: &str) -> Result<Vec<FeedItem>> {
        self.following_feed_page(today, None)
    }

    /// Following's next older page: thirty posts before `before`, still
    /// in posting order. One tap asks for one page; it never loads itself.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn following_feed_page(&self, today: &str, before: Option<&str>) -> Result<Vec<FeedItem>> {
        self.community_product()?;
        let mut pool = self.online_call(|t| self.remote.fetch_following_pool(t, before, 30))?;
        let me = self.member_id()?;
        let muted = self.muted_handles()?;
        pool.retain(|p| !muted.contains(&p.handle_text));
        for p in &mut pool {
            p.mine = p.author_id.as_deref() == Some(me.as_str());
        }
        self.enrich_actions(&mut pool)?;
        for p in &mut pool {
            p.author_id = None;
        }
        let _ = today;
        Ok(pool
            .into_iter()
            .map(|post| FeedItem::Post(Box::new(RankedPost { post, reason: None })))
            .collect())
    }

    /// Whether "Private moments in my feed" is on (the default).
    ///
    /// # Errors
    /// The store errors.
    pub fn private_moments_on(&self) -> Result<bool> {
        Ok(self.db().meta_get(MOMENTS_OFF_KEY)?.is_none())
    }

    /// Turns private moments in the feed on or off. Off, only today's
    /// check-in stays, as a one-line link to Story.
    ///
    /// # Errors
    /// The store errors.
    pub fn set_private_moments_on(&self, on: bool) -> Result<()> {
        self.db().meta_set(MOMENTS_OFF_KEY, (!on).then_some("off"))
    }

    /// The milestones the member marked in Story, newest first.
    ///
    /// # Errors
    /// The store errors.
    pub fn milestones(&self) -> Result<Vec<MilestoneView>> {
        self.db().vault_milestones()
    }

    /// Marks a milestone: the member's words and the day they chose,
    /// kept in the vault.
    ///
    /// # Errors
    /// [`crate::CoreError::InvalidMemory`] on empty words or a bad day;
    /// the store errors.
    pub fn mark_milestone(&self, text: &str, day: &str) -> Result<String> {
        if text.trim().is_empty() || parse_day(day).is_none() {
            return Err(crate::CoreError::InvalidMemory);
        }
        self.db().add_vault_milestone(text.trim(), day)
    }

    /// Takes a milestone mark off.
    ///
    /// # Errors
    /// The store errors.
    pub fn unmark_milestone(&self, id: &str) -> Result<()> {
        self.db().remove_vault_milestone(id)
    }

    /// Notes the milestone became a post — the member shared it
    /// themselves. It stops appearing as a moment.
    ///
    /// # Errors
    /// The store errors.
    pub fn milestone_shared(&self, id: &str, post_id: &str) -> Result<()> {
        self.db().share_vault_milestone(id, post_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::community::Post;

    fn ranked(id: &str) -> RankedPost {
        RankedPost {
            post: Post {
                id: id.into(),
                space_id: "s".into(),
                parent_id: None,
                handle_text: "h".into(),
                body: String::new(),
                status: "published".into(),
                status_reason: None,
                is_bot: false,
                is_prompt: false,
                pinned: false,
                author_id: None,
                created_at: "2026-12-02T10:00:00Z".into(),
                published_at: None,
                edited_at: None,
                mine: false,
                editable: false,
                media_path: None,
                topics: vec![],
                hard_topic: false,
                kind: "post".into(),
                milestone_on: None,
                held: false,
                saved: false,
                hold_count: None,
            },
            reason: None,
        }
    }

    fn kind(item: &FeedItem) -> &'static str {
        match item {
            FeedItem::Post(_) => "post",
            FeedItem::Moment(PrivateMoment::CheckinToday { .. }) => "checkin",
            FeedItem::Moment(PrivateMoment::WeekAgo { .. }) => "week",
            FeedItem::Moment(PrivateMoment::MilestoneShare { .. }) => "milestone",
            FeedItem::Moment(PrivateMoment::MiraLine { .. }) => "mira",
            FeedItem::Moment(PrivateMoment::Habits { .. }) => "habits",
            FeedItem::CheckinLink => "link",
        }
    }

    #[test]
    fn an_undone_checkin_leads_the_feed() {
        let posts = (0..8).map(|i| ranked(&format!("p{i}"))).collect();
        let moments = vec![
            PrivateMoment::CheckinToday { done: false },
            PrivateMoment::MiraLine { line: "l".into() },
        ];
        let out = weave(posts, moments);
        assert_eq!(kind(&out[0]), "checkin");
        assert_eq!(kind(&out[1]), "post");
    }

    #[test]
    fn at_most_one_moment_every_five_posts_and_never_two_in_a_row() {
        let posts = (0..20).map(|i| ranked(&format!("p{i}"))).collect();
        let moments = vec![
            PrivateMoment::CheckinToday { done: true },
            PrivateMoment::MiraLine { line: "l".into() },
            PrivateMoment::WeekAgo {
                days: 7,
                day: "2026-11-25".into(),
            },
            PrivateMoment::Habits {
                open: vec![("h1".into(), "n".into(), None)],
            },
        ];
        let out = weave(posts, moments);
        let kinds: Vec<&str> = out.iter().map(kind).collect();
        let mut posts_since_moment = usize::MAX;
        let mut prev_was_moment = false;
        let mut gaps = vec![];
        for (i, k) in kinds.iter().enumerate() {
            let is_moment = *k != "post";
            if is_moment {
                assert!(!prev_was_moment, "never two in a row at {i}");
                gaps.push(posts_since_moment);
                posts_since_moment = 0;
            } else {
                posts_since_moment += 1;
            }
            prev_was_moment = is_moment;
        }
        for gap in gaps.iter().skip(1) {
            assert!(*gap >= 5, "at least five posts between moments, got {gap}");
        }
        let n_posts = kinds.iter().filter(|k| **k == "post").count();
        assert_eq!(n_posts, 20, "a moment never pushes a post out");
    }

    #[test]
    fn the_vault_milestone_roundtrip() {
        let store = Store::open_in_memory(&[5; 32]).unwrap();
        let id = store
            .add_vault_milestone("Back at work, three days a week", "2026-11-30")
            .unwrap();
        let all = store.vault_milestones().unwrap();
        assert_eq!(all.len(), 1);
        assert_eq!(all[0].text, "Back at work, three days a week");
        assert_eq!(all[0].shared_post_id, None);
        store.share_vault_milestone(&id, "post-1").unwrap();
        assert_eq!(
            store.vault_milestones().unwrap()[0]
                .shared_post_id
                .as_deref(),
            Some("post-1")
        );
        store.remove_vault_milestone(&id).unwrap();
        assert_eq!(store.vault_milestones().unwrap(), vec![]);
    }
}
