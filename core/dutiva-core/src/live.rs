//! Live updates (Wellness): the server's Realtime channel tells a screen
//! when something it shows has changed, so the screen fetches again. The
//! event carries no content: what the member may read still comes through
//! the usual reads, under the same rules.
//!
//! The rules live here, not in the apps:
//! - three topics, as the web has them: `space` (a room's posts, by space
//!   id), `note_thread` (one conversation's notes, by thread id) and
//!   `member` (the member's own note requests and notes; no id, the
//!   signed-in member's);
//! - an id is a plain identifier (letters, digits, `-`), never a filter;
//! - the channel is joined with the member's access token, private, and
//!   kept alive with a heartbeat every 25 s;
//! - a refusal, a close or a lost connection ends the watch with
//!   [`LiveEvent::Ended`]; the screen keeps its slower poll and may watch
//!   again later. A watch never retries on its own.
//!
//! [`Core::live_watch`] checks the topic and the session and returns a
//! [`LiveWatch`]; [`LiveWatch::run`] connects and blocks until the watch
//! ends, so each adapter runs it on a thread of its own.
//!
//! In the browser (ADR-0008) the core cannot block on a socket. There the
//! adapter carries the bytes over the page's own WebSocket and asks the
//! watch what to send and what each frame means ([`LiveWatch::url`],
//! [`LiveWatch::join`], [`LiveWatch::heartbeat`], [`LiveWatch::read`]);
//! the rules stay here. [`LiveWatch::run`] there ends at once.

#[cfg(not(target_arch = "wasm32"))]
use std::net::TcpStream;
use std::time::Duration;
#[cfg(not(target_arch = "wasm32"))]
use std::time::Instant;

use serde_json::{Value, json};
#[cfg(not(target_arch = "wasm32"))]
use tungstenite::stream::MaybeTlsStream;
#[cfg(not(target_arch = "wasm32"))]
use tungstenite::{Message, WebSocket};

use crate::api::Core;
use crate::error::{CoreError, Result};

/// How often the channel says it is still there.
pub const HEARTBEAT: Duration = Duration::from_secs(25);

/// What a watch reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LiveEvent {
    /// The channel is up (on joining, then with each heartbeat).
    Live,
    /// Something the screen shows changed: fetch again.
    Changed,
    /// The watch is over; nothing follows.
    Ended,
}

/// One table the channel listens to, with its row filter.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Listen {
    table: &'static str,
    filter: Option<String>,
}

/// A watch ready to run.
#[derive(Debug, Clone)]
pub struct LiveWatch {
    url: String,
    topic: String,
    token: String,
    listens: Vec<Listen>,
}

fn plain_id(id: Option<&str>) -> Result<&str> {
    match id {
        Some(id)
            if !id.is_empty()
                && id.len() <= 64
                && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-') =>
        {
            Ok(id)
        }
        _ => Err(CoreError::InvalidPost),
    }
}

/// The channel's name and what it listens to.
fn channel(topic: &str, id: Option<&str>, member: &str) -> Result<(String, Vec<Listen>)> {
    Ok(match topic {
        "space" => {
            let id = plain_id(id)?;
            (
                format!("space:{id}"),
                vec![Listen {
                    table: "community_posts",
                    filter: Some(format!("space_id=eq.{id}")),
                }],
            )
        }
        "note_thread" => {
            let id = plain_id(id)?;
            (
                format!("note-thread:{id}"),
                vec![Listen {
                    table: "community_note_messages",
                    filter: Some(format!("thread_id=eq.{id}")),
                }],
            )
        }
        "member" if id.is_none() => (
            format!("member:{}", plain_id(Some(member))?),
            vec![
                Listen {
                    table: "community_note_requests",
                    filter: None,
                },
                Listen {
                    table: "community_note_messages",
                    filter: None,
                },
            ],
        ),
        _ => return Err(CoreError::InvalidPost),
    })
}

/// The join frame (Phoenix protocol, `vsn=1.0.0`).
fn join_frame(topic: &str, token: &str, listens: &[Listen]) -> String {
    let changes: Vec<Value> = listens
        .iter()
        .map(|l| {
            let mut c = json!({ "event": "*", "schema": "public", "table": l.table });
            if let Some(f) = &l.filter {
                c["filter"] = json!(f);
            }
            c
        })
        .collect();
    json!({
        "topic": format!("realtime:{topic}"),
        "event": "phx_join",
        "payload": {
            "config": {
                "broadcast": { "self": false },
                "presence": { "key": "" },
                "postgres_changes": changes,
                "private": true,
            },
            "access_token": token,
        },
        "ref": "1",
        "join_ref": "1",
    })
    .to_string()
}

fn heartbeat_frame(n: u64) -> String {
    json!({ "topic": "phoenix", "event": "heartbeat", "payload": {}, "ref": n.to_string() })
        .to_string()
}

/// What one frame from the server means.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Frame {
    Joined,
    Changed,
    Ended,
    Other,
}

fn classify(text: &str, topic: &str) -> Frame {
    let Ok(v) = serde_json::from_str::<Value>(text) else {
        return Frame::Other;
    };
    let ours = v["topic"].as_str() == Some(&format!("realtime:{topic}"));
    let status = v["payload"]["status"].as_str();
    match v["event"].as_str() {
        Some("postgres_changes") if ours => Frame::Changed,
        Some("phx_reply") if ours && v["ref"].as_str() == Some("1") => {
            if status == Some("ok") {
                Frame::Joined
            } else {
                Frame::Ended
            }
        }
        Some("phx_error" | "phx_close") if ours => Frame::Ended,
        Some("system") if ours && status == Some("error") => Frame::Ended,
        _ => Frame::Other,
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn set_read_timeout(ws: &mut WebSocket<MaybeTlsStream<TcpStream>>, d: Duration) {
    let tcp: &TcpStream = match ws.get_mut() {
        MaybeTlsStream::Plain(s) => s,
        MaybeTlsStream::Rustls(s) => s.get_ref(),
        _ => return,
    };
    let _ = tcp.set_read_timeout(Some(d));
}

impl LiveWatch {
    /// The channel's topic (`space:<id>`, `note-thread:<id>`, `member:<id>`).
    #[must_use]
    pub fn topic(&self) -> &str {
        &self.topic
    }

    /// The socket to open (driving a watch over a socket the core does not
    /// own, as the browser's).
    #[must_use]
    pub fn url(&self) -> &str {
        &self.url
    }

    /// The first frame to send once the socket is open.
    #[must_use]
    pub fn join(&self) -> String {
        join_frame(&self.topic, &self.token, &self.listens)
    }

    /// The `n`th frame to send every [`HEARTBEAT`] (the join is the first,
    /// so `n` starts at 2).
    #[must_use]
    pub fn heartbeat(&self, n: u64) -> String {
        heartbeat_frame(n)
    }

    /// What a text frame from the server means: `Live` once joined,
    /// `Changed` to fetch again, `Ended` to close; `None` to ignore. After
    /// `Ended`, or a close or a lost socket, the adapter reports `Ended`
    /// and stops.
    #[must_use]
    pub fn read(&self, text: &str) -> Option<LiveEvent> {
        match classify(text, &self.topic) {
            Frame::Joined => Some(LiveEvent::Live),
            Frame::Changed => Some(LiveEvent::Changed),
            Frame::Ended => Some(LiveEvent::Ended),
            Frame::Other => None,
        }
    }

    /// Connects, joins and reports until the watch ends. `on_event`
    /// returns false to stop. The last event is always
    /// [`LiveEvent::Ended`] (its answer is not read).
    pub fn run(self, on_event: &mut dyn FnMut(LiveEvent) -> bool) {
        self.listen(on_event);
        on_event(LiveEvent::Ended);
    }

    /// In the browser: the adapter drives the page's socket instead.
    #[cfg(target_arch = "wasm32")]
    #[allow(clippy::unused_self)] // the device version's signature
    fn listen(&self, _on_event: &mut dyn FnMut(LiveEvent) -> bool) {}

    #[cfg(not(target_arch = "wasm32"))]
    fn listen(&self, on_event: &mut dyn FnMut(LiveEvent) -> bool) {
        let Ok((mut ws, _)) = tungstenite::connect(self.url.as_str()) else {
            return;
        };
        set_read_timeout(&mut ws, Duration::from_secs(1));
        if ws.send(Message::text(self.join())).is_err() {
            return;
        }
        let mut beat = Instant::now();
        let mut n = 1_u64;
        loop {
            match ws.read() {
                Ok(Message::Text(t)) => match self.read(t.as_str()) {
                    Some(LiveEvent::Ended) => break,
                    Some(e) if !on_event(e) => break,
                    Some(_) | None => {}
                },
                Ok(Message::Close(_)) => break,
                Ok(_) => {}
                Err(tungstenite::Error::Io(e))
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                    ) => {}
                Err(_) => return,
            }
            if beat.elapsed() >= HEARTBEAT {
                n += 1;
                if ws.send(Message::text(self.heartbeat(n))).is_err() || !on_event(LiveEvent::Live)
                {
                    break;
                }
                beat = Instant::now();
            }
        }
        let _ = ws.close(None);
        let _ = ws.flush();
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl Core {
    /// A live watch on `topic` (`space` or `note_thread` with its id;
    /// `member` without one), ready to run.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for another product, an unknown topic or
    /// an id that is not a plain identifier; [`CoreError::SignedOut`];
    /// [`CoreError::Offline`] where the server has no live channel.
    pub(crate) fn live_watch(&self, topic: &str, id: Option<&str>) -> Result<LiveWatch> {
        self.community_ready()?;
        // A malformed topic or id is refused before the session is asked.
        channel(topic, id, "member")?;
        let session = self.fresh_session()?;
        let (topic, listens) = channel(topic, id, &session.user_id)?;
        let url = self.remote.realtime_url().ok_or(CoreError::Offline)?;
        Ok(LiveWatch {
            url,
            topic,
            token: session.access_token,
            listens,
        })
    }
}

#[cfg(test)]
mod tests {
    use std::net::TcpListener;

    use super::*;

    #[test]
    fn topics_name_their_channel_and_never_take_a_filter() {
        let (name, l) = channel("space", Some("s-1"), "u1").unwrap();
        assert_eq!(name, "space:s-1");
        assert_eq!(l[0].filter.as_deref(), Some("space_id=eq.s-1"));
        let (name, l) = channel("member", None, "u1").unwrap();
        assert_eq!((name.as_str(), l.len()), ("member:u1", 2));
        for (topic, id) in [
            ("space", Some("s1&or=(1)")),
            ("space", None),
            ("member", Some("u2")),
            ("room", Some("s1")),
        ] {
            assert!(
                matches!(channel(topic, id, "u1"), Err(CoreError::InvalidPost)),
                "{topic}"
            );
        }
    }

    #[test]
    fn the_join_carries_the_token_and_the_filters() {
        let (_, l) = channel("note_thread", Some("t1"), "u1").unwrap();
        let v: Value = serde_json::from_str(&join_frame("note-thread:t1", "tok", &l)).unwrap();
        assert_eq!(v["topic"], "realtime:note-thread:t1");
        assert_eq!(v["payload"]["access_token"], "tok");
        assert_eq!(v["payload"]["config"]["private"], true);
        assert_eq!(
            v["payload"]["config"]["postgres_changes"][0]["filter"],
            "thread_id=eq.t1"
        );
    }

    #[test]
    fn frames_mean_joined_changed_or_ended() {
        let t = "space:s1";
        let f = |s: Value| classify(&s.to_string(), t);
        assert_eq!(
            f(
                json!({"topic":"realtime:space:s1","event":"phx_reply","ref":"1","payload":{"status":"ok"}})
            ),
            Frame::Joined
        );
        assert_eq!(
            f(
                json!({"topic":"realtime:space:s1","event":"phx_reply","ref":"1","payload":{"status":"error"}})
            ),
            Frame::Ended
        );
        assert_eq!(
            f(json!({"topic":"realtime:space:s1","event":"postgres_changes","payload":{}})),
            Frame::Changed
        );
        assert_eq!(
            f(json!({"topic":"realtime:space:s2","event":"postgres_changes"})),
            Frame::Other
        );
        assert_eq!(
            f(json!({"topic":"phoenix","event":"phx_reply","ref":"2"})),
            Frame::Other
        );
        assert_eq!(classify("not json", t), Frame::Other);
    }

    #[test]
    fn a_watch_driven_over_another_socket_says_what_to_send_and_what_frames_mean() {
        let (topic, listens) = channel("space", Some("s1"), "m1").unwrap();
        let watch = LiveWatch {
            url: "wss://x/realtime/v1/websocket".into(),
            topic,
            token: "tok".into(),
            listens,
        };
        assert_eq!(watch.url(), "wss://x/realtime/v1/websocket");
        let join: Value = serde_json::from_str(&watch.join()).unwrap();
        assert_eq!(join["event"], "phx_join");
        assert_eq!(join["payload"]["access_token"], "tok");
        let beat: Value = serde_json::from_str(&watch.heartbeat(2)).unwrap();
        assert_eq!(
            (beat["event"].as_str(), beat["ref"].as_str()),
            (Some("heartbeat"), Some("2"))
        );
        let frame = |v: Value| watch.read(&v.to_string());
        assert_eq!(
            frame(
                json!({"topic":"realtime:space:s1","event":"phx_reply","ref":"1","payload":{"status":"ok"}})
            ),
            Some(LiveEvent::Live)
        );
        assert_eq!(
            frame(json!({"topic":"realtime:space:s1","event":"postgres_changes"})),
            Some(LiveEvent::Changed)
        );
        assert_eq!(
            frame(json!({"topic":"realtime:space:s1","event":"phx_close"})),
            Some(LiveEvent::Ended)
        );
        assert_eq!(
            frame(json!({"topic":"phoenix","event":"phx_reply","ref":"2"})),
            None
        );
    }

    /// Against a local socket server: joined, one change, then the server
    /// closes; the watch reports Live, Changed, Ended.
    #[test]
    fn a_watch_reports_until_the_server_closes() {
        let server = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = server.local_addr().unwrap().port();
        let peer = std::thread::spawn(move || {
            let (tcp, _) = server.accept().unwrap();
            let mut ws = tungstenite::accept(tcp).unwrap();
            let join: Value = serde_json::from_str(ws.read().unwrap().to_text().unwrap()).unwrap();
            assert_eq!(join["event"], "phx_join");
            assert_eq!(join["payload"]["access_token"], "tok");
            let topic = join["topic"].as_str().unwrap().to_owned();
            for frame in [
                json!({"topic": topic, "event": "phx_reply", "ref": "1", "payload": {"status": "ok"}}),
                json!({"topic": topic, "event": "postgres_changes", "payload": {}}),
            ] {
                ws.send(Message::text(frame.to_string())).unwrap();
            }
            ws.close(None).unwrap();
            while ws.read().is_ok() {}
        });
        let (topic, listens) = channel("space", Some("s1"), "u1").unwrap();
        let watch = LiveWatch {
            url: format!("ws://127.0.0.1:{port}/realtime/v1/websocket"),
            topic,
            token: "tok".into(),
            listens,
        };
        let mut seen = Vec::new();
        watch.run(&mut |e| {
            seen.push(e);
            true
        });
        peer.join().unwrap();
        assert_eq!(
            seen,
            [LiveEvent::Live, LiveEvent::Changed, LiveEvent::Ended]
        );
    }

    #[test]
    fn nothing_to_reach_ends_at_once() {
        let watch = LiveWatch {
            url: "ws://127.0.0.1:1/".into(),
            topic: "member:u1".into(),
            token: "tok".into(),
            listens: Vec::new(),
        };
        let mut seen = Vec::new();
        watch.run(&mut |e| {
            seen.push(e);
            true
        });
        assert_eq!(seen, [LiveEvent::Ended]);
    }
}
