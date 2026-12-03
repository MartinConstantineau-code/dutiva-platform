//! The member's topics, in the vault on the device (ADR-0009, decision 2).
//!
//! The rules live here, not in the apps:
//! - topics never leave the device: no outbox, no sync, no server copy.
//!   The fixed list itself is the server's (`community_topics`); what the
//!   member picks from it is theirs;
//! - each topic has a source: the member's own pick or a suggestion from
//!   Mira they confirmed — the same rule as any memory;
//! - "not interested" takes a topic out of For you on this device, and
//!   can be undone in Story;
//! - For you is ranked here, never on the server: the topic overlap, how
//!   recent the post is, and variety. Reactions, replies, views, time
//!   spent and anything about the people who wrote the posts never
//!   count. A post the server marked as a hard topic is never chosen.

use rusqlite::params;
use serde::Serialize;
use time::OffsetDateTime;

use crate::api::Core;
use crate::community::Post;
use crate::error::Result;
use crate::store::Store;

/// The most posts For you ever shows (spec section 7).
pub const FOR_YOU_CAP: usize = 30;

/// One topic the member is working on.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct TopicView {
    /// A key from the server's fixed list (`sleep`, `grief`…).
    pub key: String,
    /// `member` or `mira` (a suggestion they confirmed).
    pub source: String,
    /// RFC 3339.
    pub created_at: String,
}

fn now() -> String {
    let f = time::format_description::well_known::Rfc3339;
    OffsetDateTime::now_utc().format(&f).unwrap_or_default()
}

/// A post as For you shows it: the post, why it's here, and nothing
/// about its author beyond what the card already carries.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RankedPost {
    /// The post.
    pub post: Post,
    /// The first overlapping topic, when the member follows one of its
    /// topics — the header's "Because you follow sleep".
    pub reason: Option<String>,
}

/// Rank the pool for For you (ADR-0009, decision 2):
/// - hard-topic posts are never chosen;
/// - a post carrying a "not interested" topic is never chosen;
/// - what counts: overlap with the member's topics, then how recent;
/// - variety: never more than two posts in a row from one room or one
///   person — a post that would make three waits for the next different
///   one;
/// - at most [`FOR_YOU_CAP`] posts.
#[must_use]
pub fn rank_for_you(
    pool: Vec<Post>,
    member_topics: &[String],
    blocked: &[String],
) -> Vec<RankedPost> {
    let overlap = |p: &Post| {
        p.topics
            .iter()
            .filter(|t| member_topics.contains(t))
            .count()
    };
    let mut sorted: Vec<Post> = pool
        .into_iter()
        .filter(|p| !p.hard_topic)
        .filter(|p| !p.topics.iter().any(|t| blocked.contains(t)))
        .collect();
    sorted.sort_by(|a, b| {
        overlap(b)
            .cmp(&overlap(a))
            .then_with(|| b.published_at.cmp(&a.published_at))
    });

    // The variety pass: walk the sorted pool, holding back a post that
    // would make three in a row from one room or one person until
    // something different has run.
    let mut out: Vec<RankedPost> = Vec::new();
    let mut rest = sorted.into_iter().peekable();
    let would_streak = |out: &[RankedPost], p: &Post| {
        let n = out.len();
        n >= 2 && out[n - 1].post.space_id == p.space_id && out[n - 2].post.space_id == p.space_id
            || n >= 2
                && out[n - 1].post.handle_text == p.handle_text
                && out[n - 2].post.handle_text == p.handle_text
    };
    let mut pending: Vec<Post> = Vec::new();
    for p in rest.by_ref() {
        if out.len() >= FOR_YOU_CAP {
            break;
        }
        if would_streak(&out, &p) {
            pending.push(p);
            continue;
        }
        out.push(RankedPost {
            reason: p.topics.iter().find(|t| member_topics.contains(t)).cloned(),
            post: p,
        });
        // A different post just ran — the held-back ones may go now.
        let mut retry = std::mem::take(&mut pending);
        while let Some(q) = retry.first() {
            if out.len() >= FOR_YOU_CAP || would_streak(&out, q) {
                break;
            }
            let q = retry.remove(0);
            out.push(RankedPost {
                reason: q.topics.iter().find(|t| member_topics.contains(t)).cloned(),
                post: q,
            });
        }
        pending = retry;
    }
    // Variety is best-effort, never a filter: when nothing different is
    // left, the held-back posts still run — the feed never starves.
    for q in pending {
        if out.len() >= FOR_YOU_CAP {
            break;
        }
        out.push(RankedPost {
            reason: q.topics.iter().find(|t| member_topics.contains(t)).cloned(),
            post: q,
        });
    }
    out.truncate(FOR_YOU_CAP);
    out
}

impl Store {
    /// The member's topics, oldest first.
    pub(crate) fn vault_topics(&self) -> Result<Vec<TopicView>> {
        let c = &self.conn;
        let mut q = c.prepare(
            "SELECT topic_key, source, created_at FROM vault_topics ORDER BY created_at, topic_key",
        )?;
        let rows = q.query_map([], |r| {
            Ok(TopicView {
                key: r.get(0)?,
                source: r.get(1)?,
                created_at: r.get(2)?,
            })
        })?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    /// The "not interested" keys.
    pub(crate) fn vault_topic_blocks(&self) -> Result<Vec<String>> {
        let c = &self.conn;
        let mut q = c.prepare("SELECT topic_key FROM vault_topic_blocks ORDER BY created_at")?;
        let rows = q.query_map([], |r| r.get(0))?;
        Ok(rows.collect::<std::result::Result<_, _>>()?)
    }

    /// Add or confirm a topic. Adding it again refreshes nothing — the
    /// first choice stands. A blocked key unblocks when chosen.
    pub(crate) fn add_vault_topic(&self, key: &str, source: &str) -> Result<()> {
        let c = &self.conn;
        c.execute(
            "INSERT OR IGNORE INTO vault_topics (topic_key, source, created_at) VALUES (?1, ?2, ?3)",
            params![key, source, now()],
        )?;
        c.execute(
            "DELETE FROM vault_topic_blocks WHERE topic_key = ?1",
            params![key],
        )?;
        Ok(())
    }

    /// Take a topic off.
    pub(crate) fn remove_vault_topic(&self, key: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM vault_topics WHERE topic_key = ?1",
            params![key],
        )?;
        Ok(())
    }

    /// "Not interested in this topic" — out of For you until undone.
    pub(crate) fn block_vault_topic(&self, key: &str) -> Result<()> {
        let c = &self.conn;
        c.execute(
            "INSERT OR IGNORE INTO vault_topic_blocks (topic_key, created_at) VALUES (?1, ?2)",
            params![key, now()],
        )?;
        c.execute(
            "DELETE FROM vault_topics WHERE topic_key = ?1",
            params![key],
        )?;
        Ok(())
    }

    /// Undo a "not interested".
    pub(crate) fn unblock_vault_topic(&self, key: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM vault_topic_blocks WHERE topic_key = ?1",
            params![key],
        )?;
        Ok(())
    }
}

impl Core {
    /// The member's topics, oldest first — what they're working on, in
    /// the vault on this device. Never sent anywhere.
    ///
    /// # Errors
    /// The store errors.
    pub fn topics(&self) -> Result<Vec<TopicView>> {
        self.db().vault_topics()
    }

    /// The "not interested" keys.
    ///
    /// # Errors
    /// The store errors.
    pub fn topic_blocks(&self) -> Result<Vec<String>> {
        self.db().vault_topic_blocks()
    }

    /// Pick a topic (`source` `member` or `mira` — a suggestion they
    /// confirmed). Picking a blocked key unblocks it.
    ///
    /// # Errors
    /// The store errors; [`crate::CoreError::Validation`] on a bad source.
    pub fn add_topic(&self, key: &str, source: &str) -> Result<()> {
        if !matches!(source, "member" | "mira") {
            return Err(crate::CoreError::InvalidTopic);
        }
        self.db().add_vault_topic(key, source)
    }

    /// Take a topic off.
    ///
    /// # Errors
    /// The store errors.
    pub fn remove_topic(&self, key: &str) -> Result<()> {
        self.db().remove_vault_topic(key)
    }

    /// "Not interested in this topic" — out of For you on this device
    /// until undone in Story.
    ///
    /// # Errors
    /// The store errors.
    pub fn block_topic(&self, key: &str) -> Result<()> {
        self.db().block_vault_topic(key)
    }

    /// Undo a "not interested".
    ///
    /// # Errors
    /// The store errors.
    pub fn unblock_topic(&self, key: &str) -> Result<()> {
        self.db().unblock_vault_topic(key)
    }

    /// For you: the server's pool, ranked on the device (ADR-0009,
    /// decision 2) — the topic overlap, how recent, and variety; never
    /// reactions, replies, views, time spent or anything about the
    /// people who wrote the posts. Hard topics and "not interested"
    /// topics are never chosen. At most 30.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn for_you(&self) -> Result<Vec<RankedPost>> {
        self.community_product()?;
        let pool = self.online_call(|t| self.remote.fetch_for_you_pool(t, None, 200))?;
        let topics = self
            .db()
            .vault_topics()?
            .into_iter()
            .map(|t| t.key)
            .collect::<Vec<_>>();
        let blocked = self.db().vault_topic_blocks()?;
        let mut ranked = rank_for_you(pool, &topics, &blocked);
        let me = self.member_id()?;
        let muted = self.muted_handles()?;
        ranked.retain(|r| !muted.contains(&r.post.handle_text));
        for r in &mut ranked {
            r.post.mine = r.post.author_id.as_deref() == Some(me.as_str());
        }
        {
            let mut flat: Vec<Post> = ranked.iter_mut().map(|r| r.post.clone()).collect();
            // The read is enriched in place, then handed back — the
            // clone keeps the borrow simple and the pool is at most 30.
            self.enrich_actions(&mut flat)?;
            for (r, p) in ranked.iter_mut().zip(flat) {
                r.post = p;
                r.post.author_id = None;
            }
        }
        Ok(ranked)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn post(id: &str, space: &str, handle: &str, topics: &[&str], hard: bool, at: &str) -> Post {
        Post {
            id: id.into(),
            space_id: space.into(),
            parent_id: None,
            handle_text: handle.into(),
            body: String::new(),
            status: "published".into(),
            status_reason: None,
            is_bot: false,
            is_prompt: false,
            pinned: false,
            author_id: None,
            created_at: at.into(),
            published_at: Some(at.into()),
            edited_at: None,
            mine: false,
            editable: false,
            media_path: None,
            topics: topics.iter().map(ToString::to_string).collect(),
            hard_topic: hard,
            kind: "post".into(),
            milestone_on: None,
            held: false,
            saved: false,
            hold_count: None,
        }
    }

    fn ids(ranked: &[RankedPost]) -> Vec<&str> {
        ranked.iter().map(|r| r.post.id.as_str()).collect()
    }

    #[test]
    fn overlap_outranks_recency_and_carries_the_reason() {
        let pool = vec![
            post("new", "s1", "a", &[], false, "2026-12-02T10:00:00Z"),
            post(
                "match",
                "s1",
                "b",
                &["sleep"],
                false,
                "2026-12-01T10:00:00Z",
            ),
        ];
        let out = rank_for_you(pool, &["sleep".into()], &[]);
        assert_eq!(ids(&out), ["match", "new"]);
        assert_eq!(out[0].reason.as_deref(), Some("sleep"));
        assert_eq!(out[1].reason, None);
    }

    #[test]
    fn hard_topics_and_blocked_topics_are_never_chosen() {
        let pool = vec![
            post("hard", "s1", "a", &["sleep"], true, "2026-12-02T10:00:00Z"),
            post(
                "blocked",
                "s1",
                "a",
                &["grief"],
                false,
                "2026-12-02T09:00:00Z",
            ),
            post("kept", "s1", "a", &["sleep"], false, "2026-12-01T10:00:00Z"),
        ];
        let out = rank_for_you(pool, &["sleep".into()], &["grief".into()]);
        assert_eq!(ids(&out), ["kept"]);
    }

    #[test]
    fn never_three_in_a_row_from_one_room_or_person() {
        let pool = vec![
            post("r1", "s1", "a", &[], false, "2026-12-02T10:00:00Z"),
            post("r2", "s1", "b", &[], false, "2026-12-02T09:00:00Z"),
            post("r3", "s1", "c", &[], false, "2026-12-02T08:00:00Z"),
            post("diff", "s2", "d", &[], false, "2026-12-02T07:00:00Z"),
        ];
        let out = rank_for_you(pool, &[], &[]);
        assert_eq!(ids(&out), ["r1", "r2", "diff", "r3"]);

        let people = vec![
            post("p1", "s1", "same", &[], false, "2026-12-02T10:00:00Z"),
            post("p2", "s2", "same", &[], false, "2026-12-02T09:00:00Z"),
            post("p3", "s3", "same", &[], false, "2026-12-02T08:00:00Z"),
            post("other", "s4", "other", &[], false, "2026-12-02T07:00:00Z"),
        ];
        let out = rank_for_you(people, &[], &[]);
        assert_eq!(ids(&out), ["p1", "p2", "other", "p3"]);
    }

    #[test]
    fn engagement_never_changes_the_order() {
        let mut held = post("held", "s1", "a", &[], false, "2026-12-01T10:00:00Z");
        held.hold_count = Some(1000);
        let fresh = post("fresh", "s1", "b", &[], false, "2026-12-02T10:00:00Z");
        let out = rank_for_you(vec![held, fresh], &[], &[]);
        assert_eq!(ids(&out), ["fresh", "held"]);
    }

    #[test]
    fn for_you_is_capped() {
        let pool: Vec<Post> = (0..40)
            .map(|i| {
                post(
                    &format!("p{i}"),
                    "s1",
                    &format!("h{i}"),
                    &[],
                    false,
                    "2026-12-02T10:00:00Z",
                )
            })
            .collect();
        assert_eq!(rank_for_you(pool, &[], &[]).len(), FOR_YOU_CAP);
    }

    #[test]
    fn vault_roundtrip() {
        let store = Store::open_in_memory(&[9; 32]).unwrap();
        store.add_vault_topic("sleep", "member").unwrap();
        store.add_vault_topic("grief", "mira").unwrap();
        let topics = store.vault_topics().unwrap();
        assert_eq!(topics.len(), 2);
        assert_eq!(topics[0].key, "sleep");
        assert_eq!(topics[0].source, "member");
        assert_eq!(topics[1].source, "mira");

        store.block_vault_topic("work").unwrap();
        assert_eq!(store.vault_topic_blocks().unwrap(), ["work"]);
        store.add_vault_topic("work", "member").unwrap();
        assert!(
            store.vault_topic_blocks().unwrap().is_empty(),
            "choosing unblocks"
        );

        store.block_vault_topic("grief").unwrap();
        assert_eq!(
            store.vault_topics().unwrap().len(),
            2,
            "blocking removes the pick"
        );
        store.unblock_vault_topic("grief").unwrap();
        assert_eq!(store.vault_topic_blocks().unwrap(), Vec::<String>::new());
        store.remove_vault_topic("sleep").unwrap();
        assert_eq!(
            store.vault_topics().unwrap().len(),
            1,
            "work is still picked"
        );
        store.remove_vault_topic("work").unwrap();
        assert_eq!(store.vault_topics().unwrap(), Vec::new());
    }
}
