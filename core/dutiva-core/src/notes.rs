//! Private notes (Wellness community): one-to-one, between handles. A
//! member asks to write to someone from their post; the other sees the
//! request only if it is pending and answers it; once accepted, the two
//! have one thread, forever. Every note goes through `community-submit`,
//! screened like everything else. Online only.
//!
//! The rules live here, not in the apps:
//! - only an established member may ask (the server says `tier_gate`);
//! - a declined request stays quiet: the sender never sees "declined";
//!   only their refused or expired requests are shown back to them;
//! - who to write to is found from the post, and who to block from the
//!   thread: no member's id ever leaves the core (an unblock key is the
//!   one opaque exception);
//! - a note held for crisis comes back as `crisis`, met with support.

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::community::{MAX_NOTE, MAX_POST, PostOutcome, REPORT_REASONS};
use crate::error::{CoreError, Result};

/// Messages read at once in a thread.
pub(crate) const NOTE_PAGE: u32 = 150;

/// A request to write, as the member may see it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NoteRequest {
    /// The request's id.
    pub id: String,
    /// Who asked.
    pub sender_handle: String,
    /// Why they are reaching out.
    pub body: String,
    /// `pending` (incoming), or `rejected` / `expired` (the member's own).
    pub status: String,
    /// When it was sent (RFC 3339).
    pub created_at: String,
    /// A photo with it, if any.
    pub media_path: Option<String>,
}

/// A thread in the inbox.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NoteThread {
    /// The thread's id.
    pub id: String,
    /// The other member's handle.
    pub other_handle: String,
    /// The newest message's time, if any.
    pub last_at: Option<String>,
    /// The newest message is from the other member (the app compares it
    /// with when the member last looked).
    pub last_from_them: bool,
}

/// Someone the member blocked.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BlockedMember {
    /// Opaque: what `unblock` takes. Not shown.
    pub key: String,
    /// Their handle, if known.
    pub handle: Option<String>,
}

/// The notes inbox.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct NotesInbox {
    /// Requests waiting for the member's answer.
    pub incoming: Vec<NoteRequest>,
    /// The member's own requests that were refused or expired.
    pub sent: Vec<NoteRequest>,
    /// Conversations, newest first.
    pub threads: Vec<NoteThread>,
    /// People the member blocked.
    pub blocked: Vec<BlockedMember>,
}

/// One note in a thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NoteMessage {
    /// The note's id.
    pub id: String,
    /// Its author's handle.
    pub handle_text: String,
    /// The words.
    pub body: String,
    /// `published`, or the member's own `held`, `removed`, `rejected`…
    pub status: String,
    /// Why, for the member's own unpublished note.
    pub status_reason: Option<String>,
    /// The member wrote it.
    pub mine: bool,
    /// RFC 3339.
    pub created_at: String,
    /// A photo with it, if any.
    pub media_path: Option<String>,
}

/// A thread opened: the other member and the notes, oldest first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NoteThreadView {
    /// The other member's handle.
    pub other_handle: String,
    /// The member blocked them.
    pub blocked: bool,
    /// The notes, oldest first.
    pub messages: Vec<NoteMessage>,
    /// Older notes exist (ask with `before` = the first one's time).
    pub has_more: bool,
}

/// What the server said about a request to write.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct NoteRequestOutcome {
    /// `pending`, `held` or `rejected`; `thread_exists` when the two
    /// already have a thread (its id in `thread_id`).
    pub status: String,
    /// The approved sentence for a refusal.
    pub reason: Option<String>,
    /// Held for crisis: show support.
    pub crisis: bool,
    /// The existing thread, for `thread_exists`.
    pub thread_id: Option<String>,
}

#[derive(Deserialize)]
struct RequestRow {
    id: String,
    sender_id: String,
    recipient_id: String,
    sender_handle: String,
    body: String,
    status: String,
    created_at: String,
    #[serde(default)]
    media_path: Option<String>,
}

#[derive(Deserialize)]
struct ThreadRow {
    id: String,
    member_a: String,
    member_b: String,
    handle_a: String,
    handle_b: String,
}

#[derive(Deserialize)]
struct MessageRow {
    id: String,
    #[serde(default)]
    thread_id: Option<String>,
    author_id: String,
    #[serde(default)]
    handle_text: String,
    #[serde(default)]
    body: String,
    #[serde(default)]
    status: String,
    #[serde(default)]
    status_reason: Option<String>,
    created_at: String,
    #[serde(default)]
    media_path: Option<String>,
}

#[derive(Deserialize)]
struct BlockRow {
    blocked_id: String,
    #[serde(default)]
    blocked_handle: Option<String>,
}

impl ThreadRow {
    /// The other member's id and handle.
    fn other(&self, me: &str) -> (&str, &str) {
        if self.member_a == me {
            (&self.member_b, &self.handle_b)
        } else {
            (&self.member_a, &self.handle_a)
        }
    }
}

fn check_body(body: &str) -> Result<&str> {
    let b = body.trim();
    if b.is_empty() || b.chars().count() > MAX_POST {
        return Err(CoreError::InvalidPost);
    }
    Ok(b)
}

impl Core {
    fn rows<T: for<'de> Deserialize<'de>>(&self, path: &str) -> Result<Vec<T>> {
        let v = self.online_call(|t| self.remote.get_rows(t, path))?;
        serde_json::from_value(v).map_err(|_| CoreError::Server("bad_response".into()))
    }

    fn me_id(&self) -> Result<String> {
        Ok(self.fresh_session()?.user_id)
    }

    /// The notes inbox: requests waiting, the member's own refused or
    /// expired ones, conversations newest first, and who they blocked.
    ///
    /// # Errors
    /// The online errors.
    pub fn notes(&self) -> Result<NotesInbox> {
        self.community_ready()?;
        let me = self.me_id()?;
        let reqs: Vec<RequestRow> = self.rows(&format!(
            "/rest/v1/community_note_requests?select=id,sender_id,recipient_id,sender_handle,body,\
             status,thread_id,created_at,media_path&or=(sender_id.eq.{me},recipient_id.eq.{me})\
             &order=created_at.desc&limit=50"
        ))?;
        let view = |r: RequestRow| NoteRequest {
            id: r.id,
            sender_handle: r.sender_handle,
            body: r.body,
            status: r.status,
            created_at: r.created_at,
            media_path: r.media_path,
        };
        let (mut incoming, mut sent) = (Vec::new(), Vec::new());
        for r in reqs {
            if r.recipient_id == me && r.status == "pending" {
                incoming.push(view(r));
            } else if r.sender_id == me && ["rejected", "expired"].contains(&r.status.as_str()) {
                sent.push(view(r));
            }
        }
        let threads: Vec<ThreadRow> = self.rows(&format!(
            "/rest/v1/community_note_threads?select=id,member_a,member_b,handle_a,handle_b\
             &or=(member_a.eq.{me},member_b.eq.{me})&order=created_at.desc"
        ))?;
        let latest: Vec<MessageRow> = if threads.is_empty() {
            Vec::new()
        } else {
            let ids: Vec<&str> = threads.iter().map(|t| t.id.as_str()).collect();
            self.rows(&format!(
                "/rest/v1/community_note_messages?select=id,thread_id,author_id,created_at\
                 &thread_id=in.({})&order=created_at.desc&limit=500",
                ids.join(",")
            ))?
        };
        let mut threads: Vec<NoteThread> = threads
            .iter()
            .map(|t| {
                let last = latest
                    .iter()
                    .find(|m| m.thread_id.as_deref() == Some(t.id.as_str()));
                NoteThread {
                    id: t.id.clone(),
                    other_handle: t.other(&me).1.to_owned(),
                    last_at: last.map(|m| m.created_at.clone()),
                    last_from_them: last.is_some_and(|m| m.author_id != me),
                }
            })
            .collect();
        threads.sort_by(|a, b| b.last_at.cmp(&a.last_at));
        let blocked: Vec<BlockRow> = self.rows(&format!(
            "/rest/v1/community_note_blocks?select=blocked_id,blocked_handle&blocker_id=eq.{me}"
        ))?;
        Ok(NotesInbox {
            incoming,
            sent,
            threads,
            blocked: blocked
                .into_iter()
                .map(|b| BlockedMember {
                    key: b.blocked_id,
                    handle: b.blocked_handle,
                })
                .collect(),
        })
    }

    fn thread_row(&self, thread_id: &str) -> Result<ThreadRow> {
        let rows: Vec<ThreadRow> = self.rows(&format!(
            "/rest/v1/community_note_threads?select=id,member_a,member_b,handle_a,handle_b&id=eq.{}",
            crate::community::path_value(thread_id)
        ))?;
        rows.into_iter().next().ok_or(CoreError::InvalidPost)
    }

    /// A thread's notes, 150 at a time, oldest first; older with `before`.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for a thread that is not there; the
    /// online errors.
    pub fn note_thread(&self, thread_id: &str, before: Option<&str>) -> Result<NoteThreadView> {
        self.community_ready()?;
        let me = self.me_id()?;
        let t = self.thread_row(thread_id)?;
        let (other_id, other_handle) = t.other(&me);
        let mut path = format!(
            "/rest/v1/community_note_messages?select=*&thread_id=eq.{}&order=created_at.desc&limit={NOTE_PAGE}",
            crate::community::path_value(thread_id)
        );
        if let Some(b) = before {
            path.push_str("&created_at=lt.");
            path.push_str(&crate::community::path_value(b));
        }
        let mut rows: Vec<MessageRow> = self.rows(&path)?;
        let has_more = rows.len() >= NOTE_PAGE as usize;
        rows.reverse();
        let blocks: Vec<BlockRow> = self.rows(&format!(
            "/rest/v1/community_note_blocks?select=blocked_id,blocked_handle&blocker_id=eq.{me}"
        ))?;
        Ok(NoteThreadView {
            other_handle: other_handle.to_owned(),
            blocked: blocks.iter().any(|b| b.blocked_id == other_id),
            messages: rows
                .into_iter()
                .map(|m| NoteMessage {
                    mine: m.author_id == me,
                    id: m.id,
                    handle_text: m.handle_text,
                    body: m.body,
                    status: m.status,
                    status_reason: m.status_reason,
                    created_at: m.created_at,
                    media_path: m.media_path,
                })
                .collect(),
            has_more,
        })
    }

    /// Asks to write to the author of a post (an established member's
    /// right; the server decides).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an empty or long note, or a post that
    /// is gone; [`CoreError::Rejected`] (`tier_gate`, `request_pending`,
    /// `unavailable`, `rate_limited`, `self_note`); the online errors.
    pub fn request_note(
        &self,
        post_id: &str,
        body: &str,
        media_path: Option<&str>,
    ) -> Result<NoteRequestOutcome> {
        self.community_ready()?;
        let b = if media_path.is_some() {
            body.trim()
        } else {
            check_body(body)?
        };
        let author = self
            .online_call(|t| self.remote.fetch_post(t, post_id))?
            .and_then(|p| p.author_id)
            .ok_or(CoreError::InvalidPost)?;
        let mut req = json!({ "action": "note_request", "recipientId": author, "body": b });
        if let Some(m) = media_path {
            req["mediaPath"] = json!(m);
        }
        match self.online_call(|t| self.remote.community_submit(t, &req)) {
            Ok(v) => Ok(NoteRequestOutcome {
                status: v["status"].as_str().unwrap_or("held").to_owned(),
                reason: v["reason"].as_str().map(str::to_owned),
                crisis: v["crisis"].as_bool().unwrap_or(false),
                thread_id: None,
            }),
            Err(CoreError::Rejected(code)) if code == "thread_exists" => Ok(NoteRequestOutcome {
                status: code,
                reason: None,
                crisis: false,
                // The id comes back with the refusal; a reload finds it.
                thread_id: None,
            }),
            Err(e) => Err(e),
        }
    }

    /// Asks to write to a handle directly — from a profile or a shared
    /// check-in, where there is no post to anchor the request to. The
    /// server resolves the handle, so member ids stay off the client.
    ///
    /// # Errors
    /// As [`Core::request_note`].
    pub fn request_note_to_handle(
        &self,
        handle: &str,
        body: &str,
        media_path: Option<&str>,
    ) -> Result<NoteRequestOutcome> {
        self.community_ready()?;
        let b = if media_path.is_some() {
            body.trim()
        } else {
            check_body(body)?
        };
        let mut req = json!({ "action": "note_request", "recipientHandle": handle, "body": b });
        if let Some(m) = media_path {
            req["mediaPath"] = json!(m);
        }
        match self.online_call(|t| self.remote.community_submit(t, &req)) {
            Ok(v) => Ok(NoteRequestOutcome {
                status: v["status"].as_str().unwrap_or("held").to_owned(),
                reason: v["reason"].as_str().map(str::to_owned),
                crisis: v["crisis"].as_bool().unwrap_or(false),
                thread_id: None,
            }),
            Err(CoreError::Rejected(code)) if code == "thread_exists" => Ok(NoteRequestOutcome {
                status: code,
                reason: None,
                crisis: false,
                thread_id: None,
            }),
            Err(e) => Err(e),
        }
    }

    /// Accepts a request (returns the new thread's id) or lets it go.
    ///
    /// # Errors
    /// The online errors.
    pub fn respond_note(&self, request_id: &str, accept: bool) -> Result<Option<String>> {
        self.community_ready()?;
        let v = self.online_call(|t| {
            self.remote.community_submit(
                t,
                &json!({ "action": "note_respond", "requestId": request_id, "accept": accept }),
            )
        })?;
        Ok(v["threadId"].as_str().map(str::to_owned))
    }

    /// Sends a note in a thread; the server decides it like a post.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`]; [`CoreError::Rejected`] (`unavailable`,
    /// `muted`, `suspended`, `rate_limited`); the online errors.
    pub fn send_note(
        &self,
        thread_id: &str,
        body: &str,
        media_path: Option<&str>,
    ) -> Result<PostOutcome> {
        self.community_ready()?;
        let b = if media_path.is_some() {
            body.trim()
        } else {
            check_body(body)?
        };
        let mut req = json!({ "action": "note_send", "threadId": thread_id, "body": b });
        if let Some(m) = media_path {
            req["mediaPath"] = json!(m);
        }
        let v: Value = self.online_call(|t| self.remote.community_submit(t, &req))?;
        let mut o = PostOutcome::from_server(&v);
        // A note the server takes without a status was published.
        if v["status"].is_null() && v["messageId"].is_string() {
            o.status = "published".into();
        }
        Ok(o)
    }

    /// Blocks the other member in a thread: they can no longer write.
    ///
    /// # Errors
    /// The online errors.
    pub fn block_in_thread(&self, thread_id: &str) -> Result<()> {
        self.community_ready()?;
        let me = self.me_id()?;
        let t = self.thread_row(thread_id)?;
        let (other, handle) = t.other(&me);
        let body = json!({ "blocked_id": other, "blocked_handle": handle });
        self.online_call(|tok| {
            self.remote
                .insert_member_row(tok, "community_note_blocks", &body)
        })
    }

    /// Unblocks someone, by the key the inbox gave.
    ///
    /// # Errors
    /// The online errors.
    pub fn unblock(&self, key: &str) -> Result<()> {
        self.community_ready()?;
        self.online_call(|t| self.remote.unblock(t, key))
    }

    /// Reports a note in a thread.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note; the
    /// online errors.
    pub fn report_note(&self, message_id: &str, reason: &str, note: Option<&str>) -> Result<()> {
        self.community_ready()?;
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        if !REPORT_REASONS.contains(&reason) || note.is_some_and(|n| n.chars().count() > MAX_NOTE) {
            return Err(CoreError::InvalidPost);
        }
        let body = json!({ "message_id": message_id, "reason": reason, "note": note });
        self.online_call(|t| {
            self.remote
                .insert_member_row(t, "community_note_reports", &body)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_other_member_is_whoever_the_member_is_not() {
        let t = ThreadRow {
            id: "t".into(),
            member_a: "a".into(),
            member_b: "b".into(),
            handle_a: "ana".into(),
            handle_b: "bo".into(),
        };
        assert_eq!(t.other("a"), ("b", "bo"));
        assert_eq!(t.other("b"), ("a", "ana"));
    }
}
