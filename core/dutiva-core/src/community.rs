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
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::{CommunityMe, CommunityTopic};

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

/// One joined room's newest post by a person, for the pulse.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RoomPulse {
    /// The room.
    pub space: Space,
    /// Its newest published post by a person.
    pub post: Post,
}

/// The community on Today: the public square's newest posts by people,
/// how many were published there this week, and the newest post in up to
/// two rooms the member joined.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Pulse {
    /// The public square, if there is one.
    pub square: Option<Space>,
    /// Its newest published top-level posts, people only, at most five.
    pub posts: Vec<Post>,
    /// Posts published in the square over the last seven days (counted up
    /// to [`PULSE_WEEK_CAP`]).
    pub week_count: u32,
    /// Up to two joined rooms, each with its newest post by a person.
    pub rooms: Vec<RoomPulse>,
}

/// Where the member's "Bot replies" choice is kept on the device.
const HIDE_BOTS_KEY: &str = "community_hide_bots";
/// Handles the member muted — on the device only, like the topics.
const MUTED_KEY: &str = "community_muted_handles";
/// Shared check-ins the member opened today — on the device only.
const OPENED_CHECKINS_KEY: &str = "community_opened_checkins";

/// Drops the house bot's posts when the member hid them.
fn without_bots(posts: &mut Vec<Post>, hide: bool) {
    if hide {
        posts.retain(|p| !p.is_bot);
    }
}

/// Muted handles leave every read. Quiet — a muted member is never
/// told, and the list never leaves the device.
fn without_muted(posts: &mut Vec<Post>, muted: &[String]) {
    if !muted.is_empty() {
        posts.retain(|p| !muted.contains(&p.handle_text));
    }
}

/// The week's count stops here: a pulse, not a statistic.
pub const PULSE_WEEK_CAP: u32 = 500;

const PULSE_COLS: &str = "id,space_id,parent_id,handle_text,body,status,status_reason,is_bot,topics,hard_topic,kind,milestone_on,\
     is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path";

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
    /// The member may change its words while their own post is published,
    /// or resubmit one whose review expired. One waiting for a person,
    /// refused, hidden or removed goes through appeal instead (set by the core).
    #[serde(skip)]
    pub editable: bool,
    /// A photo with it (held for a person to look at first).
    #[serde(default)]
    pub media_path: Option<String>,
    /// The judge's topic labels, from the server's fixed list
    /// (ADR-0009). The device ranks For you by them; the member's own
    /// topics never leave the vault.
    #[serde(default)]
    pub topics: Vec<String>,
    /// The server marked this post as about self-harm or suicide. Never
    /// chosen for For you; shown in rooms and Following under the
    /// safe-messaging cover.
    #[serde(default)]
    pub hard_topic: bool,
    /// `post` or `milestone` — a shared milestone draws its own card
    /// style (ADR-0009, section 5).
    #[serde(default = "post_kind")]
    pub kind: String,
    /// The date the member chose for a shared milestone, `YYYY-MM-DD`.
    #[serde(default)]
    pub milestone_on: Option<String>,
    /// The member holds it (set by the core, never sent).
    #[serde(skip)]
    pub held: bool,
    /// The member saved it to the private shelf (set by the core).
    #[serde(skip)]
    pub saved: bool,
    /// How many held it — only ever set on the member's own post, the
    /// feed's one number; anyone else's post carries none.
    #[serde(skip)]
    pub hold_count: Option<i64>,
}

fn post_kind() -> String {
    "post".into()
}

/// Marks the member's own posts and forgets every author id.
fn mark_mine(posts: &mut [Post], me: &str) {
    for p in posts {
        p.mine = p.author_id.as_deref() == Some(me);
        p.editable = p.mine && matches!(p.status.as_str(), "published" | "expired");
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

/// One circle in today's shared check-in row. The author id is read only
/// to tell the member's own circle, then cleared before it leaves the core.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct SharedCheckin {
    /// The shared check-in's id.
    pub id: String,
    /// The author, read only to mark `mine`; cleared by the core.
    #[serde(default)]
    pub user_id: Option<String>,
    /// The author's handle, as shared.
    pub handle_text: String,
    /// The mood word.
    pub mood: String,
    /// The optional line.
    #[serde(default)]
    pub line: Option<String>,
    /// `held`, `published`, `removed`, `rejected`, `hidden` or `expired`.
    pub status: String,
    /// RFC 3339.
    pub created_at: String,
    /// RFC 3339, once published.
    #[serde(default)]
    pub published_at: Option<String>,
    /// The member's own circle (set by the core).
    #[serde(skip)]
    pub mine: bool,
    /// Already opened today (kept on this device; never sent).
    #[serde(skip)]
    pub opened: bool,
    /// The member holds it (their own row only; never a count).
    #[serde(skip)]
    pub held: bool,
}

/// A handle's profile (ADR-0009, decision 6): only what the member chose
/// to show — the about line, shared milestones and posts. No counts, join
/// date, trust level or follower list.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Profile {
    /// The handle.
    pub handle: String,
    /// The published about line, empty until the member writes one.
    pub about: String,
    /// The reader follows this handle.
    pub following: bool,
    /// This is the reader's own profile.
    pub mine: bool,
    /// Shared milestones, newest first.
    pub milestones: Vec<Post>,
    /// Other posts, newest first.
    pub posts: Vec<Post>,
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

impl WellnessCoreRef<'_> {
    /// Wellness only; for the notes module too.
    pub(crate) fn community_ready(&self) -> Result<()> {
        self.community_product()
    }

    pub(crate) fn community_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidPost)
        }
    }

    pub(crate) fn member_id(&self) -> Result<String> {
        Ok(self.fresh_session()?.user_id)
    }

    /// The member's handle, standing and rooms.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn community_me(&self) -> Result<CommunityMe> {
        self.community_product()?;
        let me = self.member_id()?;
        let got = self.online_call(|t| self.remote.fetch_community_me(t, &me))?;
        // The "Bot replies" choice follows the account; a failed read keeps
        // the device's copy.
        if let Ok(v) = self.online_call(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/portal_members?select=community_hide_bots&user_id=eq.{}",
                    path_value(&me)
                ),
            )
        }) && let Some(on) = v[0]["community_hide_bots"].as_bool()
        {
            self.db().meta_set(HIDE_BOTS_KEY, on.then_some("on"))?;
        }
        Ok(got)
    }

    /// Whether the house bot's posts are hidden ("Bot replies" off). Kept on
    /// the device; [`Core::community_me`] brings in the account's choice.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub(crate) fn hide_bots(&self) -> Result<bool> {
        Ok(self.db().meta_get(HIDE_BOTS_KEY)?.is_some())
    }

    /// Hides the house bot's posts, or shows them again: at once on the
    /// device, then on the account.
    ///
    /// # Errors
    /// [`CoreError::Store`]; the online errors (the device keeps the
    /// choice).
    pub(crate) fn set_hide_bots(&self, hide: bool) -> Result<()> {
        self.community_product()?;
        self.db().meta_set(HIDE_BOTS_KEY, hide.then_some("on"))?;
        let me = self.member_id()?;
        self.online_call(|t| {
            self.remote.patch_rows(
                t,
                &format!("/rest/v1/portal_members?user_id=eq.{}", path_value(&me)),
                &json!({ "community_hide_bots": hide }),
            )
        })
    }

    /// The rooms, in order.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn spaces(&self) -> Result<Vec<Space>> {
        self.community_product()?;
        let mut s = self.online_call(|t| self.remote.fetch_spaces(t))?;
        s.sort_by_key(|x| x.position);
        Ok(s)
    }

    /// The server's fixed topic list, in order — the picker's choices.
    /// What the member picks is kept in the vault on the device and is
    /// never sent back.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn topic_list(&self) -> Result<Vec<CommunityTopic>> {
        self.community_product()?;
        let mut t = self.online_call(|t2| self.remote.fetch_topic_list(t2))?;
        t.sort_by_key(|x| x.position);
        Ok(t)
    }

    /// Muted handles, on the device. A muted handle's posts leave every
    /// read; unmuting is in the same list.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub(crate) fn muted_handles(&self) -> Result<Vec<String>> {
        let raw = self.db().meta_get(MUTED_KEY)?;
        Ok(raw
            .and_then(|r| serde_json::from_str(&r).ok())
            .unwrap_or_default())
    }

    /// Mutes a handle (quiet — they are never told), or unmutes it.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub(crate) fn set_handle_muted(&self, handle: &str, muted: bool) -> Result<()> {
        let mut list = self.muted_handles()?;
        list.retain(|h| h != handle);
        if muted {
            list.push(handle.to_owned());
        }
        let raw = serde_json::to_string(&list).unwrap_or_else(|_| "[]".into());
        self.db().meta_set(MUTED_KEY, Some(&raw))
    }

    /// Holds a post, or unholds it — the feed's one gesture. Quiet: no
    /// notification, no list of who.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_post_held(&self, post_id: &str, held: bool) -> Result<()> {
        self.community_product()?;
        if held {
            self.online_call(|t| {
                self.remote
                    .insert_row(
                        t,
                        "community_holds",
                        &serde_json::json!({ "post_id": post_id }),
                    )
                    .map(|_| ())
            })
        } else {
            self.online_call(|t| {
                self.remote.delete_rows(
                    t,
                    &format!(
                        "/rest/v1/community_holds?post_id=eq.{}",
                        path_value(post_id)
                    ),
                )
            })
        }
    }

    /// Saves a post to the private shelf in Story, or takes it off.
    /// Nobody else ever reads the shelf.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_post_saved(&self, post_id: &str, saved: bool) -> Result<()> {
        self.community_product()?;
        if saved {
            self.online_call(|t| {
                self.remote
                    .insert_row(
                        t,
                        "community_saves",
                        &serde_json::json!({ "post_id": post_id }),
                    )
                    .map(|_| ())
            })
        } else {
            self.online_call(|t| {
                self.remote.delete_rows(
                    t,
                    &format!(
                        "/rest/v1/community_saves?post_id=eq.{}",
                        path_value(post_id)
                    ),
                )
            })
        }
    }

    /// Every saved-post row, paged by the member-scoped immutable post id
    /// until the server's terminal empty page. Newest-first display order is
    /// applied locally after the complete scan.
    fn saved_post_rows(&self) -> Result<Vec<(String, String)>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        loop {
            let mut path =
                "/rest/v1/community_saves?select=post_id,created_at&order=post_id.asc&limit=200"
                    .to_owned();
            if !after.is_empty() {
                path.push_str("&post_id=gt.");
                path.push_str(&after);
            }
            let answer = self.online_call(|t| self.remote.get_rows(t, &path))?;
            let Some(page) = answer.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let Some(post_id) = row["post_id"].as_str() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                let Some(created_at) = row["created_at"].as_str() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if Uuid::parse_str(post_id).is_err()
                    || post_id.bytes().any(|byte| byte.is_ascii_uppercase())
                    || !crate::supabase::rfc3339_cursor(created_at)
                {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(post_id.to_owned())
                    || (!after.is_empty() && post_id <= after.as_str())
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                post_id.clone_into(&mut after);
                rows.push((post_id.to_owned(), created_at.to_owned()));
            }
        }
        rows.sort_by(|a, b| (b.1.as_str(), b.0.as_str()).cmp(&(a.1.as_str(), a.0.as_str())));
        Ok(rows)
    }

    /// Reads published posts for bounded id batches. One batch stays below
    /// both the server collection cap and the request-path length boundary.
    fn posts_by_id_batches(&self, ids: &[String]) -> Result<Vec<Post>> {
        let mut posts = Vec::new();
        for chunk in ids.chunks(100) {
            let list = chunk.join(",");
            let rows = self.online_call(|t| {
                self.remote.get_rows(
                    t,
                    &format!(
                        "/rest/v1/community_posts?select=id,space_id,parent_id,handle_text,body,status,status_reason,is_bot,is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on&id=in.({list})&status=eq.published"
                    ),
                )
            })?;
            let page: Vec<Post> = serde_json::from_value(rows)
                .map_err(|_| CoreError::Server("bad_response".into()))?;
            for post in page {
                if !chunk.iter().any(|id| id == &post.id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                posts.push(post);
            }
        }
        Ok(posts)
    }

    /// Reads one member-owned post flag table for bounded id batches.
    fn post_flags_by_id_batches(
        &self,
        table: &str,
        ids: &[String],
    ) -> Result<std::collections::HashSet<String>> {
        let mut flags = std::collections::HashSet::new();
        for chunk in ids.chunks(100) {
            let list = chunk.join(",");
            let rows = self.online_call(|t| {
                self.remote.get_rows(
                    t,
                    &format!("/rest/v1/{table}?select=post_id&post_id=in.({list})"),
                )
            })?;
            let Some(page) = rows.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            for row in page {
                let Some(post_id) = row["post_id"].as_str() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if !chunk.iter().any(|id| id == post_id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                flags.insert(post_id.to_owned());
            }
        }
        Ok(flags)
    }

    /// The shelf: saved posts, newest save first. A post since removed
    /// or expired leaves the shelf quietly.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn saved_posts(&self) -> Result<Vec<Post>> {
        self.community_product()?;
        let me = self.member_id()?;
        let save_rows = self.saved_post_rows()?;
        if save_rows.is_empty() {
            return Ok(vec![]);
        }
        let ids: Vec<String> = save_rows.into_iter().map(|(post_id, _)| post_id).collect();
        let mut posts = self.posts_by_id_batches(&ids)?;
        // RLS reads own rows only for the authors; the saved order is
        // the shelf's order.
        posts.sort_by_key(|p| ids.iter().position(|i| i == &p.id).unwrap_or(usize::MAX));
        mark_mine(&mut posts, &me);
        self.enrich_actions(&mut posts)?;
        for p in &mut posts {
            p.author_id = None;
        }
        Ok(posts)
    }

    /// Marks the member's holds and saves on the posts, and the
    /// author-only hold count on their own. Never a list of who.
    pub(crate) fn enrich_actions(&self, posts: &mut [Post]) -> Result<()> {
        if posts.is_empty() {
            return Ok(());
        }
        let ids: Vec<String> = posts.iter().map(|p| p.id.clone()).collect();
        let held_ids = self.post_flags_by_id_batches("community_holds", &ids)?;
        let saved_ids = self.post_flags_by_id_batches("community_saves", &ids)?;
        for p in posts.iter_mut() {
            p.held = held_ids.contains(&p.id);
            p.saved = saved_ids.contains(&p.id);
            if p.mine {
                let n = self.online_call(|t| {
                    self.remote.get_rows(
                        t,
                        &format!(
                            "/rest/v1/rpc/community_hold_count?p_post={}",
                            path_value(&p.id)
                        ),
                    )
                })?;
                p.hold_count = n.as_i64();
            }
        }
        Ok(())
    }

    fn shared_checkin_rows(&self, cutoff: &str) -> Result<Vec<SharedCheckin>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_checkins?select=id,user_id,handle_text,mood,line,status,created_at,published_at&created_at=gt.{}&order=created_at.desc,id.desc&limit=200",
                path_value(cutoff)
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let answer = self.online_call(|t| self.remote.get_rows(t, &path))?;
            let page: Vec<SharedCheckin> = serde_json::from_value(answer)
                .map_err(|_| CoreError::Server("bad_response".into()))?;
            if page.is_empty() {
                break;
            }
            for row in page {
                if !crate::supabase::valid_backward_key(&row.created_at, &row.id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(row.id.clone())
                    || !crate::supabase::backward_key_is_before(
                        cursor.as_ref(),
                        &row.created_at,
                        &row.id,
                    )
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((row.created_at.clone(), row.id.clone()));
                rows.push(row);
            }
        }
        Ok(rows)
    }

    fn checkin_hold_ids(&self, ids: &[String]) -> Result<std::collections::HashSet<String>> {
        let mut held = std::collections::HashSet::new();
        for chunk in ids.chunks(100) {
            let list = chunk.join(",");
            let rows = self.online_call(|t| {
                self.remote.get_rows(
                    t,
                    &format!(
                        "/rest/v1/community_checkin_holds?select=checkin_id&checkin_id=in.({list})"
                    ),
                )
            })?;
            let Some(page) = rows.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            for row in page {
                let Some(checkin_id) = row["checkin_id"].as_str() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if uuid::Uuid::parse_str(checkin_id).is_err()
                    || checkin_id.bytes().any(|byte| byte.is_ascii_uppercase())
                    || !chunk.iter().any(|id| id == checkin_id)
                {
                    return Err(CoreError::Server("bad_response".into()));
                }
                held.insert(checkin_id.to_owned());
            }
        }
        Ok(held)
    }

    /// Today's shared check-in row: the member's own shared circle first,
    /// then the fresh published circles newest first. Rows older than 24
    /// hours are out by rule; opened rings are kept on this device only.
    ///
    /// # Errors
    /// The online and store errors.
    pub(crate) fn shared_checkins(&self) -> Result<Vec<SharedCheckin>> {
        self.community_product()?;
        let me = self.member_id()?;
        let cutoff = (time::OffsetDateTime::now_utc() - time::Duration::hours(24))
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap_or_default();
        let mut items = self.shared_checkin_rows(&cutoff)?;
        let opened = self.opened_checkins()?;
        let ids = items.iter().map(|c| c.id.clone()).collect::<Vec<_>>();
        let held = self.checkin_hold_ids(&ids)?;
        for c in &mut items {
            c.mine = c.user_id.as_deref() == Some(me.as_str());
            c.opened = opened.contains(&c.id);
            c.held = held.contains(&c.id);
            c.user_id = None;
        }
        items.sort_by_key(|c| (!c.mine, c.created_at.clone()));
        items.reverse();
        items.sort_by_key(|c| !c.mine);
        Ok(items)
    }

    fn opened_checkins(&self) -> Result<Vec<String>> {
        Ok(self
            .db()
            .meta_get(OPENED_CHECKINS_KEY)?
            .and_then(|raw| serde_json::from_str(&raw).ok())
            .unwrap_or_default())
    }

    /// Marks a circle opened. The ring is the only newness signal, and
    /// this fact never leaves the device.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub(crate) fn mark_checkin_opened(&self, id: &str) -> Result<()> {
        let mut opened = self.opened_checkins()?;
        if !opened.iter().any(|x| x == id) {
            opened.push(id.to_owned());
        }
        // The row fades every day; keeping a bounded recent list is enough.
        if opened.len() > 200 {
            let start = opened.len() - 200;
            opened = opened.split_off(start);
        }
        self.db().meta_set(
            OPENED_CHECKINS_KEY,
            Some(&serde_json::to_string(&opened).unwrap_or_else(|_| "[]".into())),
        )
    }

    /// Shares today's check-in to the row, off by default every time. The
    /// server applies the same crisis check and moderation verdict as a
    /// post; the core never decides it here.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for bad length or language; the online errors.
    pub(crate) fn share_checkin(
        &self,
        mood: &str,
        line: Option<&str>,
        lang: &str,
    ) -> Result<PostOutcome> {
        self.community_product()?;
        let mood = mood.trim();
        let line = line.map(str::trim).filter(|x| !x.is_empty());
        if mood.is_empty()
            || mood.chars().count() > 40
            || line.is_some_and(|x| x.chars().count() > MAX_NOTE)
            || !matches!(lang, "en" | "fr")
        {
            return Err(CoreError::InvalidPost);
        }
        let mut req = json!({ "action": "share_checkin", "mood": mood, "lang": lang });
        if let Some(line) = line {
            req["line"] = json!(line);
        }
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        let mut out = PostOutcome::from_server(&v);
        out.post_id = v["checkinId"].as_str().map(str::to_owned).or(out.post_id);
        Ok(out)
    }

    /// Holds a shared check-in, or unholds it. Quiet: no notification,
    /// no count, no list of who.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_checkin_held(&self, checkin_id: &str, held: bool) -> Result<()> {
        self.community_product()?;
        if held {
            self.online_call(|t| {
                self.remote
                    .insert_row(
                        t,
                        "community_checkin_holds",
                        &json!({ "checkin_id": checkin_id }),
                    )
                    .map(|_| ())
            })
        } else {
            self.online_call(|t| {
                self.remote.delete_rows(
                    t,
                    &format!(
                        "/rest/v1/community_checkin_holds?checkin_id=eq.{}",
                        path_value(checkin_id)
                    ),
                )
            })
        }
    }

    /// Reads every published top-level post on one handle's profile in
    /// backward composite `published_at`/`id` keyset pages. Only an empty
    /// page proves completion; malformed or repeated server evidence fails
    /// closed rather than silently truncating the profile.
    fn profile_post_rows(&self, handle: &str) -> Result<Vec<Post>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_posts?select=id,space_id,parent_id,handle_text,body,status,status_reason,is_bot,is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on&handle_text=ilike.{}&status=eq.published&parent_id=is.null&order=published_at.desc,id.desc&limit=200",
                path_value(&like_escape(handle))
            );
            if let Some((published_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(published_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter_on(
                    &mut path,
                    "published_at",
                    published_at,
                    id,
                );
            }
            let answer = self.online_call(|t| self.remote.get_rows(t, &path))?;
            let page: Vec<Post> = serde_json::from_value(answer)
                .map_err(|_| CoreError::Server("bad_response".into()))?;
            if page.is_empty() {
                break;
            }
            for post in page {
                let Some(published_at) = post.published_at.clone() else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if !crate::supabase::valid_backward_key(&published_at, &post.id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(post.id.clone())
                    || !crate::supabase::backward_key_is_before(
                        cursor.as_ref(),
                        &published_at,
                        &post.id,
                    )
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((published_at, post.id.clone()));
                rows.push(post);
            }
        }
        Ok(rows)
    }

    /// Takes the member's own shared check-in down before the row fades.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn take_down_checkin(&self, checkin_id: &str) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| {
            self.remote.rpc(
                t,
                "community_take_down_checkin",
                &json!({ "p_checkin": checkin_id }),
            )
        })
        .map(|_| ())
    }

    /// A handle's profile, with its shared milestones and posts. The
    /// server answers only the safe public shape; the core never adds
    /// counts, dates, trust or follower lists.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] when the handle is not there; the online errors.
    pub(crate) fn profile(&self, handle: &str) -> Result<Profile> {
        self.community_product()?;
        let v = self.online_call(|t| {
            self.remote
                .rpc(t, "community_profile_page", &json!({ "p_handle": handle }))
        })?;
        let row = v
            .as_array()
            .and_then(|a| a.first())
            .cloned()
            .ok_or(CoreError::InvalidPost)?;
        let me = self.member_id()?;
        let h = row["handle"].as_str().unwrap_or(handle).to_owned();
        let mut posts = self.profile_post_rows(&h)?;
        mark_mine(&mut posts, &me);
        self.enrich_actions(&mut posts)?;
        for p in &mut posts {
            p.author_id = None;
        }
        let milestones = posts
            .iter()
            .filter(|p| p.kind == "milestone")
            .cloned()
            .collect::<Vec<_>>();
        let posts = posts
            .into_iter()
            .filter(|p| p.kind != "milestone")
            .collect::<Vec<_>>();
        Ok(Profile {
            handle: h,
            about: row["about"].as_str().unwrap_or_default().to_owned(),
            following: row["following"].as_bool().unwrap_or(false),
            mine: row["mine"].as_bool().unwrap_or(false),
            milestones,
            posts,
        })
    }

    /// Follows a handle, or unfollows it. Quiet by rule: they are never
    /// told, nobody can list followers, and there are no counts.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_handle_following(&self, handle: &str, following: bool) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| {
            self.remote.rpc(
                t,
                "community_set_follow",
                &json!({ "p_handle": handle, "p_follow": following }),
            )
        })
        .map(|_| ())
    }

    /// Blocks a handle, or unblocks it. Quiet by rule: they are never
    /// told, the block drops follows both ways on the server, and the
    /// member's own row is the only one they can read.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_handle_blocked(&self, handle: &str, blocked: bool) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| {
            self.remote.rpc(
                t,
                "community_set_block",
                &json!({ "p_handle": handle, "p_block": blocked }),
            )
        })
        .map(|_| ())
    }

    /// Shares a vault milestone as its own kind of post. The member's
    /// words and chosen day come from the vault, never retyped by the
    /// client; once the server accepts the submission (published or
    /// held), the milestone stops appearing as a private moment.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`] when the milestone is not in the
    /// vault; the online errors.
    pub(crate) fn share_milestone(
        &self,
        space_id: &str,
        milestone_id: &str,
        audience: &str,
    ) -> Result<PostOutcome> {
        self.community_product()?;
        let milestone = self
            .db()
            .vault_milestones()?
            .into_iter()
            .find(|m| m.id == milestone_id)
            .ok_or(crate::CoreError::InvalidMemory)?;
        let audience = if audience == "followers" {
            "followers"
        } else {
            "square"
        };
        let req = json!({
            "action": "post",
            "spaceId": space_id,
            "body": milestone.text,
            "audience": audience,
            "kind": "milestone",
            "milestoneOn": milestone.day,
        });
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        let out = PostOutcome::from_server(&v);
        if out.status != "rejected"
            && let Some(post_id) = out.post_id.clone()
        {
            self.db().share_vault_milestone(milestone_id, &post_id)?;
        }
        Ok(out)
    }

    /// Saves the profile's one about line; the server screens and
    /// moderates it like any public words (140 characters at most).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for a long line; the online errors.
    pub(crate) fn set_about(&self, about: &str) -> Result<PostOutcome> {
        self.community_product()?;
        let about = about.trim();
        if about.chars().count() > 140 {
            return Err(CoreError::InvalidPost);
        }
        let req = json!({ "action": "set_about", "about": about });
        let v = self.online_call(|t| self.remote.community_submit(t, &req))?;
        Ok(PostOutcome::from_server(&v))
    }

    /// Joins a room (or leaves it).
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn set_space_joined(&self, space_id: &str, joined: bool) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| self.remote.set_space_joined(t, space_id, joined))
    }

    /// A room's threads, pinned first then newest, 30 at a time; older ones
    /// with `before` (a thread's composite `published_at|id|pinned` cursor,
    /// with an empty `published_at` for an unpublished author-visible row;
    /// legacy two-part or bare timestamp cursors keep their compatibility
    /// boundaries).
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn threads(&self, space_id: &str, before: Option<&str>) -> Result<Vec<Post>> {
        self.community_product()?;
        let me = self.member_id()?;
        let mut posts = self.online_call(|t| {
            self.remote
                .fetch_posts(t, space_id, None, before, THREAD_PAGE)
        })?;
        mark_mine(&mut posts, &me);
        without_bots(&mut posts, self.hide_bots()?);
        without_muted(&mut posts, &self.muted_handles()?);
        self.enrich_actions(&mut posts)?;
        for p in &mut posts {
            p.author_id = None;
        }
        Ok(posts)
    }

    /// Reads every visible reply in backward composite `created_at`/`id`
    /// keyset pages. Only an empty page proves completion; malformed or
    /// repeated server evidence fails closed rather than silently dropping
    /// replies behind a transport row cap.
    fn thread_reply_rows(&self, post_id: &str) -> Result<Vec<Post>> {
        const COLS: &str = "id,space_id,parent_id,handle_text,body,status,status_reason,is_bot,is_prompt,pinned,author_id,created_at,published_at,edited_at,media_path,topics,hard_topic,kind,milestone_on";
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_posts?select={COLS}&parent_id=eq.{}&order=created_at.desc,id.desc&limit={REPLY_PAGE}",
                path_value(post_id)
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let answer = self.online_call(|t| self.remote.get_rows(t, &path))?;
            let page: Vec<Post> = serde_json::from_value(answer)
                .map_err(|_| CoreError::Server("bad_response".into()))?;
            if page.is_empty() {
                break;
            }
            for post in page {
                if !crate::supabase::valid_backward_key(&post.created_at, &post.id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(post.id.clone())
                    || !crate::supabase::backward_key_is_before(
                        cursor.as_ref(),
                        &post.created_at,
                        &post.id,
                    )
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((post.created_at.clone(), post.id.clone()));
                rows.push(post);
            }
        }
        Ok(rows)
    }

    /// A thread: its first post and its replies, oldest first.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] when the post is not there; the online
    /// errors.
    pub(crate) fn thread(&self, post_id: &str) -> Result<(Post, Vec<Post>)> {
        self.community_product()?;
        let first = self
            .online_call(|t| self.remote.fetch_post(t, post_id))?
            .ok_or(CoreError::InvalidPost)?;
        let mut replies = self.thread_reply_rows(post_id)?;
        replies.reverse();
        let me = self.member_id()?;
        let mut first = [first];
        mark_mine(&mut first, &me);
        mark_mine(&mut replies, &me);
        without_bots(&mut replies, self.hide_bots()?);
        without_muted(&mut replies, &self.muted_handles()?);
        self.enrich_actions(&mut first)?;
        self.enrich_actions(&mut replies)?;
        let [mut first] = first;
        first.author_id = None;
        for p in &mut replies {
            p.author_id = None;
        }
        Ok((first, replies))
    }

    /// Chooses the member's handle (the community rules accepted).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] with `handle_invalid:<reason>` or
    /// `handle_taken`; the online errors.
    pub(crate) fn create_handle(&self, handle: &str) -> Result<()> {
        self.community_product()?;
        let h = handle.trim();
        if let Some(why) = handle_problem(h) {
            return Err(CoreError::Rejected(format!("handle_invalid:{why}")));
        }
        self.online_call(|t| {
            self.remote.community_submit(
                t,
                &json!({ "action": "create_handle", "handle": h, "adult": true }),
            )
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
    pub(crate) fn post(
        &self,
        space_id: &str,
        parent_id: Option<&str>,
        body: &str,
        media_path: Option<&str>,
        audience: &str,
    ) -> Result<PostOutcome> {
        self.community_product()?;
        let b = body.trim();
        // A photo may stand without words; words never pass the limit.
        if (b.is_empty() && media_path.is_none()) || b.chars().count() > MAX_POST {
            return Err(CoreError::InvalidPost);
        }
        let audience = if audience == "followers" {
            "followers"
        } else {
            "square"
        };
        let mut req =
            json!({ "action": "post", "spaceId": space_id, "body": b, "audience": audience });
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
    pub(crate) fn search_room(&self, space_id: &str, query: &str) -> Result<Vec<Post>> {
        self.community_product()?;
        let q = query.trim();
        if q.chars().count() < 2 {
            return Ok(Vec::new());
        }
        let me = self.member_id()?;
        let pattern = like_escape(q);
        let mut posts = self.online_call(|t| self.remote.search_posts(t, space_id, &pattern))?;
        mark_mine(&mut posts, &me);
        without_muted(&mut posts, &self.muted_handles()?);
        without_bots(&mut posts, self.hide_bots()?);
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
    pub(crate) fn share_to_square(&self, note: &str) -> Result<PostOutcome> {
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

    /// Changes the words of one of the member's own published posts, or
    /// resubmits one whose review expired. The server screens them again
    /// and decides, as for a new post; anything waiting, refused, hidden
    /// or removed goes through appeal instead (`not_editable`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for empty or long words;
    /// [`CoreError::Rejected`] (`not_editable`, `not_found`); the online
    /// errors.
    pub(crate) fn edit_post(&self, post_id: &str, body: &str) -> Result<PostOutcome> {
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
    /// [`CoreError::Rejected`] (`not_appealable`, `already_appealed`,
    /// `bad_subject`); the online errors.
    pub(crate) fn appeal(&self, kind: &str, id: &str, note: Option<&str>) -> Result<()> {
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

    /// Newest published top-level posts in a room, people only (the house
    /// bot's welcomes are not news).
    fn newest_by_people(&self, space_id: &str, limit: u32, me: &str) -> Result<Vec<Post>> {
        let v = self.online_call(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/community_posts?select={PULSE_COLS}&space_id=eq.{}\
                     &parent_id=is.null&status=eq.published\
                     &order=published_at.desc.nullslast&limit={limit}",
                    path_value(space_id)
                ),
            )
        })?;
        let mut posts: Vec<Post> =
            serde_json::from_value(v).map_err(|_| CoreError::Server("bad_response".into()))?;
        posts.retain(|p| !p.is_bot);
        mark_mine(&mut posts, me);
        Ok(posts)
    }

    /// The community on Today ([`Pulse`]): what the web's pulse card shows.
    /// Without a public square, an empty pulse.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn community_pulse(&self) -> Result<Pulse> {
        self.community_product()?;
        let me = self.member_id()?;
        let spaces = self.spaces()?;
        let Some(square) = spaces.iter().find(|s| s.is_public).cloned() else {
            return Ok(Pulse::default());
        };
        let posts = self.newest_by_people(&square.id, 5, &me)?;
        let since = (time::OffsetDateTime::now_utc() - time::Duration::days(7))
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap_or_default();
        let week = self.online_call(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/community_posts?select=id&space_id=eq.{}&status=eq.published\
                     &published_at=gte.{}&limit={PULSE_WEEK_CAP}",
                    path_value(&square.id),
                    path_value(&since)
                ),
            )
        })?;
        let week_count =
            u32::try_from(week.as_array().map_or(0, Vec::len)).unwrap_or(PULSE_WEEK_CAP);
        let joined = self.community_me()?.joined;
        let mut rooms = Vec::new();
        for space in spaces
            .into_iter()
            .filter(|s| !s.is_public && joined.contains(&s.id))
            .take(2)
        {
            if let Some(post) = self.newest_by_people(&space.id, 5, &me)?.into_iter().next() {
                rooms.push(RoomPulse { space, post });
            }
        }
        Ok(Pulse {
            square: Some(square),
            posts,
            week_count,
            rooms,
        })
    }

    /// Deletes one of the member's own posts.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn delete_post(&self, post_id: &str) -> Result<()> {
        self.community_product()?;
        self.online_call(|t| self.remote.delete_post(t, post_id))
    }

    /// Reports someone else's published post, with a reason and an
    /// optional note for the review.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note;
    /// the online errors.
    pub(crate) fn report_post(
        &self,
        post_id: &str,
        reason: &str,
        note: Option<&str>,
    ) -> Result<()> {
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
    fn a_live_or_expired_own_post_is_editable() {
        let post = |status: &str| Post {
            id: "p".into(),
            space_id: "s".into(),
            parent_id: None,
            handle_text: "river".into(),
            body: "words".into(),
            status: status.into(),
            status_reason: None,
            is_bot: false,
            is_prompt: false,
            pinned: false,
            author_id: Some("me".into()),
            created_at: "2026-12-12T00:00:00Z".into(),
            published_at: None,
            edited_at: None,
            mine: false,
            editable: false,
            media_path: None,
            topics: Vec::new(),
            hard_topic: false,
            kind: "post".into(),
            milestone_on: None,
            held: false,
            saved: false,
            hold_count: None,
        };
        let mut posts = vec![
            post("published"),
            post("held"),
            post("rejected"),
            post("hidden"),
            post("expired"),
        ];
        mark_mine(&mut posts, "me");
        assert_eq!(
            posts.iter().map(|p| p.editable).collect::<Vec<_>>(),
            [true, false, false, false, true]
        );
        assert!(posts.iter().all(|p| p.author_id.is_none() && p.mine));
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
