//! The community (Wellness): rooms, the public square, posts and replies,
//! under handles. Reads come straight from the tables (RLS decides who
//! sees what); every post goes through the `community-submit` edge
//! function, which screens it and decides its status. Online only.
//!
//! The rules live here, not in the apps:
//! - the server decides every post's status: published, held for review,
//!   or not posted with its reason. The core never publishes anything;
//! - a post the server holds for crisis comes back with `crisis: true`,
//!   and the app answers with support (9-8-8), never a violation frame;
//! - a handle is 3 to 24 characters of letters, numbers, spaces and
//!   `. _ -`, never a reserved word, an email or a phone number (checked
//!   here first, decided by the server);
//! - a post is 1 to 1,200 characters; a report note at most 280;
//! - the member appears only by their handle: no name, no record, and
//!   nothing from the community ever reaches Mira.

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::error::{CoreError, Result};

/// The longest post, in characters.
pub const MAX_POST: usize = 1200;
/// The longest report note, in characters.
pub const MAX_NOTE: usize = 280;
/// Threads per page, as the web reads them.
pub(crate) const THREAD_PAGE: u32 = 30;
/// Replies per thread read at once.
pub(crate) const REPLY_PAGE: u32 = 100;
/// Report reasons the server's table takes.
pub const REPORT_REASONS: [&str; 5] = ["harm", "abuse", "privacy", "spam", "other"];
/// Handles nobody may take.
const RESERVED: [&str; 16] = [
    "admin",
    "administrator",
    "staff",
    "moderator",
    "mod",
    "dutiva",
    "mira",
    "support",
    "system",
    "official",
    "team",
    "help",
    "911",
    "988",
    "you",
    "me",
];

/// Why a handle is refused before it is sent (the server's own reasons).
#[must_use]
pub fn handle_problem(handle: &str) -> Option<&'static str> {
    let h = handle.trim();
    let n = h.chars().count();
    if n < 3 {
        return Some("too_short");
    }
    if n > 24 {
        return Some("too_long");
    }
    let ok_char = |c: char| c.is_ascii_alphanumeric() || "_. -".contains(c);
    let edge = |c: Option<char>| c.is_some_and(|c| c.is_ascii_alphanumeric() || c == '_');
    if !h.chars().all(ok_char) || !edge(h.chars().next()) || !edge(h.chars().last()) {
        return Some("bad_chars");
    }
    if RESERVED.contains(&h.to_ascii_lowercase().as_str()) {
        return Some("reserved");
    }
    let digits = h
        .chars()
        .filter(|c| c.is_ascii_digit() || "+-() ".contains(*c))
        .count();
    if h.contains('@') || (digits >= 7 && h.chars().filter(char::is_ascii_digit).count() >= 7) {
        return Some("contact");
    }
    None
}

/// The member's place in the community.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CommunityMe {
    /// Their handle, if they chose one.
    pub handle: Option<String>,
    /// `active`, `held` or `rejected`.
    pub handle_status: Option<String>,
    /// `new`, `established` or `restricted`.
    pub tier: String,
    /// Posting is paused until this time (RFC 3339).
    pub muted_until: Option<String>,
    /// The account cannot post.
    pub suspended: bool,
    /// The rooms they joined.
    pub joined: Vec<String>,
}

/// A room.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Space {
    /// The room's id.
    pub id: String,
    /// Stable name (`open-floor`).
    pub slug: String,
    /// `prompted` or `open`.
    pub kind: String,
    /// Its name, English.
    pub name_en: String,
    /// Its name, French.
    pub name_fr: String,
    /// What it is for, English.
    #[serde(default)]
    pub desc_en: Option<String>,
    /// What it is for, French.
    #[serde(default)]
    pub desc_fr: Option<String>,
    /// Its prompt, English.
    #[serde(default)]
    pub prompt_en: Option<String>,
    /// Its prompt, French.
    #[serde(default)]
    pub prompt_fr: Option<String>,
    /// Open to every member (the public square).
    #[serde(default)]
    pub is_public: bool,
    /// Its place in the list.
    #[serde(default)]
    pub position: i64,
}

/// A post or a reply, as the member may see it.
// The flags are the post's own fields, each shown on its own.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Post {
    /// The post's id.
    pub id: String,
    /// Its room.
    pub space_id: String,
    /// The thread it answers, for a reply.
    #[serde(default)]
    pub parent_id: Option<String>,
    /// The author's handle, as posted.
    pub handle_text: String,
    /// The words.
    #[serde(default)]
    pub body: String,
    /// `published`, `held`, `removed`, `rejected`, `hidden` or `expired`.
    pub status: String,
    /// Why, for the author's own unpublished post.
    #[serde(default)]
    pub status_reason: Option<String>,
    /// The house helper's post (always marked).
    #[serde(default)]
    pub is_bot: bool,
    /// Dutiva's prompt.
    #[serde(default)]
    pub is_prompt: bool,
    /// Pinned to the top.
    #[serde(default)]
    pub pinned: bool,
    /// The author, read only to tell the member's own posts; cleared
    /// before a post leaves the core.
    #[serde(default)]
    pub author_id: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// RFC 3339, once published.
    #[serde(default)]
    pub published_at: Option<String>,
    /// RFC 3339, if edited.
    #[serde(default)]
    pub edited_at: Option<String>,
    /// The member's own post (set by the core; the author id never leaves it).
    #[serde(skip)]
    pub mine: bool,
    /// A photo with it (held for a person to look at first).
    #[serde(default)]
    pub media_path: Option<String>,
}

/// Marks the member's own posts and forgets every author id.
fn mark_mine(posts: &mut [Post], me: &str) {
    for p in posts {
        p.mine = p.author_id.as_deref() == Some(me);
        p.author_id = None;
    }
}

/// An id or a time placed in a `PostgREST` path: everything but unreserved
/// characters percent-encoded.
#[must_use]
pub fn path_value(v: &str) -> String {
    v.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                (b as char).to_string()
            }
            _ => format!("%{b:02X}"),
        })
        .collect()
}

/// A search term as a `LIKE` pattern's middle: its own `\`, `%` and `_`
/// escaped, so the member's words match as written.
#[must_use]
pub fn like_escape(term: &str) -> String {
    term.replace('\\', "\\\\")
        .replace('%', "\\%")
        .replace('_', "\\_")
}

/// What the server decided about a post.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PostOutcome {
    /// `published`, `held` or `rejected`.
    pub status: String,
    /// The post's id.
    pub post_id: Option<String>,
    /// The approved sentence for a hold or a refusal.
    pub reason: Option<String>,
    /// Held so support could reach the member: show 9-8-8, not a refusal.
    pub crisis: bool,
}

impl PostOutcome {
    /// Reads `community-submit`'s answer to a post.
    #[must_use]
    pub fn from_server(v: &Value) -> Self {
        let s = |k: &str| v[k].as_str().filter(|x| !x.is_empty()).map(str::to_owned);
        Self {
            status: s("status").unwrap_or_else(|| "held".into()),
            post_id: s("postId"),
            reason: s("reason"),
            crisis: v["crisis"].as_bool().unwrap_or(false),
        }
    }
}

impl Core {
    /// Wellness only; for the notes module too.
    pub(crate) fn community_ready(&self) -> Result<()> {
        self.community_product()
    }

    fn community_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidPost)
        }
    }

    fn member_id(&self) -> Result<String> {
        Ok(self.fresh_session()?.user_id)
    }

    /// The member's handle, standing and rooms.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_me(&self) -> Result<CommunityMe> {
        self.community_product()?;
        let me = self.member_id()?;
        self.online_call(|t| self.remote.fetch_community_me(t, &me))
    }

    /// The rooms, in order.
    ///
    /// # Errors
    /// The online errors.
    pub fn spaces(&self) -> Result<Vec<Space>> {
        self.community_product()?;
        let mut s = self.online_call(|t| self.remote.fetch_spaces(t))?;
        s.sort_by_key(|x| x.position);
        Ok(s)
    }

    /// Joins a room (or leaves it).
    ///
    /// # Errors
    /// The online errors.
    pub fn set_space_joined(&self, space_id: &str, joined: bool) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| self.remote.set_space_joined(t, space_id, joined))
    }

    /// A room's threads, pinned first then newest, 30 at a time; older ones
    /// with `before` (a thread's `published_at`).
    ///
    /// # Errors
    /// The online errors.
    pub fn threads(&self, space_id: &str, before: Option<&str>) -> Result<Vec<Post>> {
        self.community_product()?;
        let me = self.member_id()?;
        let mut posts = self.online_call(|t| {
            self.remote
                .fetch_posts(t, space_id, None, before, THREAD_PAGE)
        })?;
        mark_mine(&mut posts, &me);
        Ok(posts)
    }

    /// A thread: its first post and its replies, oldest first.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] when the post is not there; the online
    /// errors.
    pub fn thread(&self, post_id: &str) -> Result<(Post, Vec<Post>)> {
        self.community_product()?;
        let first = self
            .online_call(|t| self.remote.fetch_post(t, post_id))?
            .ok_or(CoreError::InvalidPost)?;
        let mut replies = self.online_call(|t| {
            self.remote
                .fetch_posts(t, &first.space_id, Some(post_id), None, REPLY_PAGE)
        })?;
        replies.reverse();
        let me = self.member_id()?;
        let mut first = [first];
        mark_mine(&mut first, &me);
        mark_mine(&mut replies, &me);
        let [first] = first;
        Ok((first, replies))
    }

    /// Chooses the member's handle (the community rules accepted).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] with `handle_invalid:<reason>` or
    /// `handle_taken`; the online errors.
    pub fn create_handle(&self, handle: &str) -> Result<()> {
        self.community_product()?;
        let h = handle.trim();
        if let Some(why) = handle_problem(h) {
            return Err(CoreError::Rejected(format!("handle_invalid:{why}")));
        }
        self.online_call(|t| {
            self.remote
                .community_submit(t, &json!({ "action": "create_handle", "handle": h }))
        })
        .map(|_| ())
    }

    /// Posts in a room, or replies in a thread, with a photo when given
    /// (from `upload_photo`). The server decides what happens to it.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an empty or long post;
    /// [`CoreError::Rejected`] (`rate_limited`, `muted`, `suspended`,
    /// `not_joined`, `no_handle`, `bad_parent`); the online errors.
    pub fn post(
        &self,
        space_id: &str,
        parent_id: Option<&str>,
        body: &str,
        media_path: Option<&str>,
    ) -> Result<PostOutcome> {
        self.community_product()?;
        let b = body.trim();
        // A photo may stand without words; words never pass the limit.
        if (b.is_empty() && media_path.is_none()) || b.chars().count() > MAX_POST {
            return Err(CoreError::InvalidPost);
        }
        let mut req = json!({ "action": "post", "spaceId": space_id, "body": b });
        if let Some(p) = parent_id {
            req["parentId"] = json!(p);
        }
        if let Some(m) = media_path {
            req["mediaPath"] = json!(m);
        }
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        Ok(PostOutcome::from_server(&v))
    }

    /// Published posts in a room whose words contain `query` (at least two
    /// characters; fewer finds nothing), newest first, 30 at most. As on
    /// the web, the term travels in the request's query string: the server
    /// has no search function to post it to. It is never stored.
    ///
    /// # Errors
    /// The online errors.
    pub fn search_room(&self, space_id: &str, query: &str) -> Result<Vec<Post>> {
        self.community_product()?;
        let q = query.trim();
        if q.chars().count() < 2 {
            return Ok(Vec::new());
        }
        let me = self.member_id()?;
        let pattern = like_escape(q);
        let mut posts = self.online_call(|t| self.remote.search_posts(t, space_id, &pattern))?;
        mark_mine(&mut posts, &me);
        Ok(posts)
    }

    /// Shares a check-in's note to the public square, under the member's
    /// handle, as the web's "Also share to the public square" does. Opt-in
    /// each time, never remembered; the server decides it like any post,
    /// and nothing links it back to the check-in.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an empty or long note, or no public
    /// square; the online errors.
    pub fn share_to_square(&self, note: &str) -> Result<PostOutcome> {
        self.community_product()?;
        let b = note.trim();
        if b.is_empty() || b.chars().count() > MAX_POST {
            return Err(CoreError::InvalidPost);
        }
        let square = self
            .spaces()?
            .into_iter()
            .find(|s| s.is_public)
            .ok_or(CoreError::InvalidPost)?;
        let req = json!({
            "action": "post", "spaceId": square.id, "body": b, "source": "record_share",
        });
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        Ok(PostOutcome::from_server(&v))
    }

    /// Changes the words of one of the member's own posts. The server
    /// screens them again and decides, as for a new post; a post waiting
    /// for a person, or removed, cannot be edited (`not_editable`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for empty or long words;
    /// [`CoreError::Rejected`] (`not_editable`, `not_found`); the online
    /// errors.
    pub fn edit_post(&self, post_id: &str, body: &str) -> Result<PostOutcome> {
        self.community_product()?;
        let b = body.trim();
        if b.is_empty() || b.chars().count() > MAX_POST {
            return Err(CoreError::InvalidPost);
        }
        let req = json!({ "action": "edit_post", "postId": post_id, "body": b });
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        Ok(PostOutcome::from_server(&v))
    }

    /// Asks a person to look again at something of the member's that was
    /// refused, removed, hidden or expired: a `post`, a `note` (message) or
    /// a `request` (to write), with an optional line of why.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown kind or a long line;
    /// [`CoreError::Rejected`] (`not_appealable`, `bad_subject`); the
    /// online errors.
    pub fn appeal(&self, kind: &str, id: &str, note: Option<&str>) -> Result<()> {
        self.community_product()?;
        let key = match kind {
            "post" => "postId",
            "note" => "noteMessageId",
            "request" => "noteRequestId",
            _ => return Err(CoreError::InvalidPost),
        };
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        if note.is_some_and(|n| n.chars().count() > MAX_NOTE) {
            return Err(CoreError::InvalidPost);
        }
        let mut req = json!({ "action": "appeal" });
        req[key] = json!(id);
        if let Some(n) = note {
            req["note"] = json!(n);
        }
        self.online_call(|t| self.remote.community_submit(t, &req))
            .map(|_| ())
    }

    /// Deletes one of the member's own posts.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_post(&self, post_id: &str) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| self.remote.delete_post(t, post_id))
    }

    /// Reports someone else's published post, with a reason and an
    /// optional note for the review.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note;
    /// the online errors.
    pub fn report_post(&self, post_id: &str, reason: &str, note: Option<&str>) -> Result<()> {
        self.community_product()?;
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        if !REPORT_REASONS.contains(&reason) || note.is_some_and(|n| n.chars().count() > MAX_NOTE) {
            return Err(CoreError::InvalidPost);
        }
        self.online_call(|t| self.remote.report_post(t, post_id, reason, note))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_search_term_matches_as_written() {
        assert_eq!(like_escape("50% off_sale"), "50\\% off\\_sale");
        assert_eq!(like_escape("a\\b"), "a\\\\b");
    }

    #[test]
    fn handles_follow_the_communitys_rules() {
        assert_eq!(handle_problem("Ana_B"), None);
        assert_eq!(handle_problem("quiet river"), None);
        assert_eq!(handle_problem("ab"), Some("too_short"));
        assert_eq!(handle_problem(&"a".repeat(25)), Some("too_long"));
        assert_eq!(handle_problem("hi!there"), Some("bad_chars"));
        assert_eq!(handle_problem(".dot"), Some("bad_chars"));
        assert_eq!(handle_problem("Mira"), Some("reserved"));
        assert_eq!(handle_problem("a@b.ca"), Some("bad_chars"));
        assert_eq!(handle_problem("514 555 0199"), Some("contact"));
    }

    #[test]
    fn a_crisis_hold_reads_as_crisis_and_a_refusal_keeps_its_reason() {
        let o =
            PostOutcome::from_server(&json!({ "status": "held", "postId": "p1", "crisis": true }));
        assert!(o.crisis);
        assert_eq!(o.status, "held");
        let o = PostOutcome::from_server(
            &json!({ "status": "rejected", "reason": "This didn’t fit this space." }),
        );
        assert!(!o.crisis);
        assert_eq!(o.reason.as_deref(), Some("This didn’t fit this space."));
        // An answer the core does not understand is never "published".
        assert_eq!(PostOutcome::from_server(&json!({})).status, "held");
    }
}
