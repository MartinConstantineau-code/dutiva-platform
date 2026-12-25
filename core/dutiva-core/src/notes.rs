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

use crate::community::{MAX_NOTE, MAX_POST, PostOutcome, REPORT_REASONS};
use crate::error::{CoreError, Result};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::{
    BlockedMember, NoteMessage, NoteRequest, NoteThread, NoteThreadView, NotesInbox,
};

/// Messages read at once in a thread.
pub(crate) const NOTE_PAGE: u32 = 150;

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
    #[serde(default)]
    created_at: String,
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

fn valid_uuid_key(id: &str) -> bool {
    uuid::Uuid::parse_str(id).is_ok() && id.bytes().all(|byte| !byte.is_ascii_uppercase())
}

fn check_body(body: &str) -> Result<&str> {
    let b = body.trim();
    if b.is_empty() || b.chars().count() > MAX_POST {
        return Err(CoreError::InvalidPost);
    }
    Ok(b)
}

impl WellnessCoreRef<'_> {
    fn rows<T: for<'de> Deserialize<'de>>(&self, path: &str) -> Result<Vec<T>> {
        let v = self.online_call(|t| self.remote.get_rows(t, path))?;
        serde_json::from_value(v).map_err(|_| CoreError::Server("bad_response".into()))
    }

    fn me_id(&self) -> Result<String> {
        Ok(self.fresh_session()?.user_id)
    }

    fn latest_note_rows(&self, ids: &[&str]) -> Result<Vec<MessageRow>> {
        let mut waiting: std::collections::HashSet<&str> = ids.iter().copied().collect();
        let mut latest = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        while !waiting.is_empty() {
            let mut path = format!(
                "/rest/v1/community_note_messages?select=id,thread_id,author_id,created_at\
                 &thread_id=in.({})&order=created_at.desc,id.desc&limit=500",
                ids.join(",")
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let page: Vec<MessageRow> = self.rows(&path)?;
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
                if row
                    .thread_id
                    .as_deref()
                    .is_some_and(|id| waiting.remove(id))
                {
                    latest.push(row);
                }
            }
        }
        Ok(latest)
    }

    fn note_thread_side_rows(&self, column: &str, me: &str) -> Result<Vec<ThreadRow>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_note_threads?select=id,member_a,member_b,handle_a,handle_b,created_at&{column}=eq.{me}&order=created_at.desc,id.desc&limit=500"
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let page: Vec<ThreadRow> = self.rows(&path)?;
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

    fn blocked_member_rows(&self, me: &str) -> Result<Vec<BlockRow>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<String> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_note_blocks?select=blocked_id,blocked_handle&blocker_id=eq.{me}&order=blocked_id.asc&limit=500"
            );
            if let Some(id) = cursor.as_ref() {
                if !valid_uuid_key(id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                path.push_str("&blocked_id=gt.");
                path.push_str(id);
            }
            let page: Vec<BlockRow> = self.rows(&path)?;
            if page.is_empty() {
                break;
            }
            for row in page {
                if !valid_uuid_key(&row.blocked_id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(row.blocked_id.clone())
                    || cursor
                        .as_ref()
                        .is_some_and(|previous| row.blocked_id.as_str() <= previous.as_str())
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some(row.blocked_id.clone());
                rows.push(row);
            }
        }
        Ok(rows)
    }

    fn note_request_side_rows(&self, column: &str, me: &str) -> Result<Vec<RequestRow>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/community_note_requests?select=id,sender_id,recipient_id,sender_handle,body,status,thread_id,created_at,media_path&{column}=eq.{me}&order=created_at.desc,id.desc&limit=500"
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            }
            let page: Vec<RequestRow> = self.rows(&path)?;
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

    /// The notes inbox: requests waiting, the member's own refused or
    /// expired ones, conversations newest first, and who they blocked.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn notes(&self) -> Result<NotesInbox> {
        self.community_ready()?;
        let me = self.me_id()?;
        let mut reqs = self.note_request_side_rows("sender_id", &me)?;
        reqs.extend(self.note_request_side_rows("recipient_id", &me)?);
        reqs.sort_by(|a, b| {
            (b.created_at.as_str(), b.id.as_str()).cmp(&(a.created_at.as_str(), a.id.as_str()))
        });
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
        let mut threads = self.note_thread_side_rows("member_a", &me)?;
        threads.extend(self.note_thread_side_rows("member_b", &me)?);
        threads.sort_by(|a, b| {
            (b.created_at.as_str(), b.id.as_str()).cmp(&(a.created_at.as_str(), a.id.as_str()))
        });
        let latest: Vec<MessageRow> = if threads.is_empty() {
            Vec::new()
        } else {
            let ids: Vec<&str> = threads.iter().map(|t| t.id.as_str()).collect();
            self.latest_note_rows(&ids)?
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
        let blocked: Vec<BlockRow> = self.blocked_member_rows(&me)?;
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
            "/rest/v1/community_note_threads?select=id,member_a,member_b,handle_a,handle_b,created_at&id=eq.{}",
            crate::community::path_value(thread_id)
        ))?;
        rows.into_iter().next().ok_or(CoreError::InvalidPost)
    }

    /// A thread's notes, 150 at a time, oldest first; older with `before`
    /// (`created_at|id` of the oldest visible note, or a legacy bare timestamp).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for a thread that is not there; the
    /// online errors.
    pub(crate) fn note_thread(
        &self,
        thread_id: &str,
        before: Option<&str>,
    ) -> Result<NoteThreadView> {
        self.community_ready()?;
        let first_before = before
            .map(crate::supabase::parse_backward_before)
            .transpose()
            .map_err(|()| CoreError::InvalidPost)?;
        let me = self.me_id()?;
        let t = self.thread_row(thread_id)?;
        let (other_id, other_handle) = t.other(&me);
        let wanted = NOTE_PAGE as usize + 1;
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        while rows.len() < wanted {
            let remaining = wanted - rows.len();
            let mut path = format!(
                "/rest/v1/community_note_messages?select=*&thread_id=eq.{}&order=created_at.desc,id.desc&limit={remaining}",
                crate::community::path_value(thread_id)
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter(&mut path, created_at, id);
            } else {
                match first_before.as_ref() {
                    Some(crate::supabase::BackwardBefore::Key { created_at, id }) => {
                        crate::supabase::push_backward_key_filter(&mut path, created_at, id);
                    }
                    Some(crate::supabase::BackwardBefore::Timestamp(b)) => {
                        path.push_str("&created_at=lt.");
                        path.push_str(&crate::community::path_value(b));
                    }
                    None => {}
                }
            }
            let page: Vec<MessageRow> = self.rows(&path)?;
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
                if rows.len() == wanted {
                    break;
                }
            }
        }
        let has_more = rows.len() > NOTE_PAGE as usize;
        rows.truncate(NOTE_PAGE as usize);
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
    pub(crate) fn request_note(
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
    pub(crate) fn request_note_to_handle(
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
    pub(crate) fn respond_note(&self, request_id: &str, accept: bool) -> Result<Option<String>> {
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
    pub(crate) fn send_note(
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
    pub(crate) fn block_in_thread(&self, thread_id: &str) -> Result<()> {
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
    pub(crate) fn unblock(&self, key: &str) -> Result<()> {
        self.community_ready()?;
        self.online_call(|t| self.remote.unblock(t, key))
    }

    /// Reports a note in a thread.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note; the
    /// online errors.
    pub(crate) fn report_note(
        &self,
        message_id: &str,
        reason: &str,
        note: Option<&str>,
    ) -> Result<()> {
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
            created_at: "2026-12-19T00:00:00Z".into(),
        };
        assert_eq!(t.other("a"), ("b", "bo"));
        assert_eq!(t.other("b"), ("a", "ana"));
    }
}
