//! A voice call with Mira, as a state machine with no audio in it: the
//! web's `useCallSession`, ported so its rules are tested once and shared
//! by every app and device.
//!
//! The app reports what happened ([`CallEvent`]) and does what the call
//! asks ([`CallEffect`]); [`Call::view`] is what the call strip shows.
//! Every microphone session, timer and turn carries an id, and anything
//! from an old one is ignored, so a late signal can never act.
//!
//! The rules:
//! - the turn order is listening, thinking, speaking, listening; the mic
//!   is closed while she thinks and speaks (half-duplex), and a tap on
//!   the call interrupts her;
//! - the member's turn ends at their pause (the ear's own end), or after
//!   [`SILENCE_MS`] with no new word, or on a tap; an unfinished phrase
//!   still counts, finished ones win;
//! - nothing heard keeps an open mic listening, but parks tap-to-talk;
//!   no speech twice in a row parks too, with its note;
//! - she speaks each finished sentence as her reply streams
//!   ([`crate::voice::next_sentence`]), and the turn ends when the reply
//!   is done and every sentence has been said;
//! - a reply the server marks a safety reply ([`CallEvent::ReplyDelta`]'s
//!   `safety`) is one from the mark on: every sentence said after it,
//!   whatever was still waiting to be finished, is a safety sentence
//!   ([`CallEffect::Speak`]'s `safety`), which the app asks
//!   [`crate::voice::line_source`] about as one, so it is never given to a
//!   generated voice (ADR-0004, decision 4); her greeting never is;
//! - every wait is bounded: a reply not done after [`REPLY_MS`] is
//!   stopped and noted;
//! - notes about the ear (`denied`, `no-speech`, `unavailable`) park the
//!   call until a tap; notes about her turn (`no-reply`, `no-voice`) show
//!   after the mic has reopened, so reopening never wipes them; a
//!   member's interruption is never a note;
//! - an ear failure closes its session, and the end that follows it is
//!   ignored, so a broken recognizer cannot loop;
//! - mute is true silence: the phrase being heard is dropped, never sent,
//!   and taps do nothing until unmuted;
//! - a call may open with her greeting ([`CallEvent::Greet`], the video
//!   call's): the screen is kept awake at once, the mic stays closed while
//!   she says it, and when it ends (or a tap cuts it short) the call goes
//!   on as [`CallEvent::Start`] would, in the mode chosen meanwhile. A
//!   greeting her voice could not say is noted like any other sentence.

use crate::voice::{next_sentence, spoken_text};

/// After this long with no new word, the member's turn ends.
pub const SILENCE_MS: u32 = 2_200;
/// A reply not done after this long is stopped (above the server's own
/// model timeout, so a real timeout surfaces first).
pub const REPLY_MS: u32 = 75_000;

/// Where the call is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CallState {
    /// She is saying her greeting; the call listens once it ends.
    Greeting,
    /// The mic is open (or would be, but for mute) and the member has the floor.
    Listening,
    /// Their words are sent; her reply has not started aloud yet.
    Thinking,
    /// She is speaking.
    Speaking,
    /// Parked: a tap opens the mic (tap-to-talk, or after a note).
    Quiet,
    /// The call is over.
    Ended,
}

impl CallState {
    /// The state's name, for the bindings.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Greeting => "greeting",
            Self::Listening => "listening",
            Self::Thinking => "thinking",
            Self::Speaking => "speaking",
            Self::Quiet => "quiet",
            Self::Ended => "ended",
        }
    }
}

/// What went wrong, as the strip says it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CallNote {
    /// The microphone was refused.
    Denied,
    /// Nothing was heard.
    NoSpeech,
    /// No ear could listen.
    Unavailable,
    /// Her reply did not come (failed, empty or too slow).
    NoReply,
    /// Her reply came but could not be said.
    NoVoice,
}

impl CallNote {
    /// The note's name, for the bindings.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Denied => "denied",
            Self::NoSpeech => "no-speech",
            Self::Unavailable => "unavailable",
            Self::NoReply => "no-reply",
            Self::NoVoice => "no-voice",
        }
    }

    const fn about_the_ear(self) -> bool {
        matches!(self, Self::Denied | Self::NoSpeech | Self::Unavailable)
    }
}

/// How an ear failed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EarFailure {
    /// The microphone was refused.
    Denied,
    /// It heard nothing.
    NoSpeech,
    /// It could not listen.
    Unavailable,
}

/// What happened, as the app reports it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CallEvent {
    /// The member started the call.
    Start,
    /// The member started the call, and she greets them first with this
    /// (as said aloud).
    Greet {
        /// Her greeting.
        text: String,
    },
    /// The ear heard words: a phrase still forming, or a finished one.
    Heard {
        /// The ear session that heard them.
        session: u32,
        /// The words.
        text: String,
        /// A finished phrase.
        is_final: bool,
    },
    /// The ear session ended (the member paused, or it was stopped).
    EarEnded {
        /// The session.
        session: u32,
    },
    /// The ear session failed.
    EarFailed {
        /// The session.
        session: u32,
        /// How.
        failure: EarFailure,
    },
    /// A silence timer ran out.
    Silence {
        /// The timer.
        token: u32,
    },
    /// Her turn is working with tools (to say "searching the web").
    ReplyBusy {
        /// The turn.
        turn: u32,
        /// Tool names.
        tools: Vec<String>,
    },
    /// More of her reply arrived.
    ReplyDelta {
        /// The turn.
        turn: u32,
        /// The next piece.
        text: String,
        /// The server marked this piece part of a safety reply
        /// ([`crate::mira::MiraEvent::Delta`]'s `safety`): the reply is one
        /// from here on.
        safety: bool,
    },
    /// What streamed of her reply so far is discarded; the reply starts over.
    /// Buffered exact speech has not been spoken yet, so this makes its
    /// accumulated bytes match the server artifact. Unbuffered speech keeps
    /// its existing sentence-at-a-time behavior.
    ReplyRestart {
        /// The turn.
        turn: u32,
    },
    /// Her reply is this text instead (the server's guard or final filing
    /// replaced what streamed). Buffered exact speech uses this whole final
    /// artifact; unbuffered speech keeps its existing sentence-at-a-time
    /// behavior.
    ReplyReplace {
        /// The turn.
        turn: u32,
        /// The whole reply.
        text: String,
        /// The server marked the replacement a safety reply.
        safety: bool,
    },
    /// Her reply is complete, or failed.
    ReplyDone {
        /// The turn.
        turn: u32,
        /// It arrived whole.
        ok: bool,
    },
    /// The reply deadline ran out.
    ReplyDeadline {
        /// The turn.
        turn: u32,
    },
    /// Her voice reached the speaker.
    SpeechStarted {
        /// The turn.
        turn: u32,
    },
    /// One sentence finished, or was cut short.
    SpeechEnded {
        /// The turn.
        turn: u32,
        /// It finished (false: stopped or failed).
        finished: bool,
    },
    /// The member tapped the call.
    Tap,
    /// The member muted or unmuted.
    ToggleMute,
    /// The member switched between open mic and tap-to-talk.
    ToggleQuiet,
    /// The member ended the call (or left it).
    End,
}

/// What the app must do now.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CallEffect {
    /// Open the ear for one phrase, as this session.
    OpenMic {
        /// The session.
        session: u32,
    },
    /// Close the ear and deliver what it heard.
    StopMic {
        /// The session.
        session: u32,
    },
    /// Close the ear and drop what it heard.
    CancelMic {
        /// The session.
        session: u32,
    },
    /// Report [`CallEvent::Silence`] with this token after `ms`.
    ArmSilence {
        /// The timer.
        token: u32,
        /// How long.
        ms: u32,
    },
    /// Send the member's words to Mira as this turn.
    Send {
        /// The turn.
        turn: u32,
        /// The words.
        text: String,
    },
    /// Report [`CallEvent::ReplyDeadline`] for this turn after `ms`.
    ArmReplyDeadline {
        /// The turn.
        turn: u32,
        /// How long.
        ms: u32,
    },
    /// Stop her reply arriving (the record keeps what came).
    StopReply {
        /// The turn.
        turn: u32,
    },
    /// Say this, after anything already queued.
    Speak {
        /// The turn.
        turn: u32,
        /// The words, as said aloud.
        text: String,
        /// A sentence of a safety reply: where it is spoken is
        /// [`crate::voice::line_source`]'s answer for a safety line.
        safety: bool,
    },
    /// Stop speaking and drop what is queued.
    StopSpeaking,
    /// Keep the screen awake (true while the call lasts).
    KeepAwake(bool),
}

/// What the call strip shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallView {
    /// Where the call is.
    pub state: CallState,
    /// What went wrong, if anything.
    pub note: Option<CallNote>,
    /// What she heard of this turn so far, or the words sent.
    pub heard: String,
    /// Tools her turn is using.
    pub busy: Vec<String>,
    /// The mic is muted.
    pub muted: bool,
    /// Tap-to-talk instead of open mic.
    pub quiet: bool,
}

#[derive(Debug)]
#[allow(clippy::struct_excessive_bools)] // four independent facts about one turn
struct Turn {
    id: u32,
    buffer: String,
    done: bool,
    /// Sentences asked for and not yet ended.
    pending: u32,
    /// Any sentence was asked for.
    queued_any: bool,
    /// The member interrupted, or her voice failed: say nothing more.
    silenced: bool,
    fail: Option<CallNote>,
    /// The server marked the reply a safety reply.
    safety: bool,
}

/// A voice call.
#[derive(Debug)]
pub struct Call {
    state: CallState,
    note: Option<CallNote>,
    finals: Vec<String>,
    interim: String,
    sent: String,
    busy: Vec<String>,
    muted: bool,
    quiet: bool,
    mic: Option<u32>,
    silence: u32,
    turn: Option<Turn>,
    no_speech: u8,
    next: u32,
    /// Generated replies are held until the server's final `done`, so a
    /// one-use exact-speech permit can bind the whole trusted reply.
    buffer_replies: bool,
}

impl Default for Call {
    fn default() -> Self {
        Self::new()
    }
}

impl Call {
    /// A call not yet started.
    #[must_use]
    pub const fn new() -> Self {
        Self {
            state: CallState::Quiet,
            note: None,
            finals: Vec::new(),
            interim: String::new(),
            sent: String::new(),
            busy: Vec::new(),
            muted: false,
            quiet: false,
            mic: None,
            silence: 0,
            turn: None,
            no_speech: 0,
            next: 0,
            buffer_replies: false,
        }
    }

    /// Holds generated reply speech until the reply's final `done`. Exact
    /// server speech needs this: its permit binds the whole trusted reply,
    /// never an unverified streaming prefix. Platform/device speech keeps
    /// the default sentence-at-a-time behavior.
    pub fn set_buffer_replies(&mut self, on: bool) {
        self.buffer_replies = on;
    }

    /// What the strip shows.
    #[must_use]
    pub fn view(&self) -> CallView {
        let heard = if self.sent.is_empty() {
            let mut words = self.finals.clone();
            if !self.interim.is_empty() {
                words.push(self.interim.clone());
            }
            words.join(" ")
        } else {
            self.sent.clone()
        };
        CallView {
            state: self.state,
            note: self.note,
            heard,
            busy: self.busy.clone(),
            muted: self.muted,
            quiet: self.quiet,
        }
    }

    fn id(&mut self) -> u32 {
        self.next += 1;
        self.next
    }

    fn current(&self, turn: u32) -> bool {
        self.turn.as_ref().is_some_and(|t| t.id == turn)
    }

    /// Handles one event; what the app must do, in order.
    pub fn handle(&mut self, event: CallEvent) -> Vec<CallEffect> {
        let mut out = Vec::new();
        if self.state == CallState::Ended {
            return out;
        }
        match event {
            e @ (CallEvent::Heard { .. }
            | CallEvent::Silence { .. }
            | CallEvent::EarEnded { .. }
            | CallEvent::EarFailed { .. }) => self.ear(e, &mut out),
            e @ (CallEvent::Start
            | CallEvent::Greet { .. }
            | CallEvent::Tap
            | CallEvent::ToggleMute
            | CallEvent::ToggleQuiet
            | CallEvent::End) => self.member(&e, &mut out),
            e => self.reply(e, &mut out),
        }
        out
    }

    /// What the ear reported.
    fn ear(&mut self, event: CallEvent, out: &mut Vec<CallEffect>) {
        match event {
            CallEvent::Heard {
                session,
                text,
                is_final,
            } => {
                if self.mic != Some(session) {
                    return;
                }
                if is_final {
                    self.finals.push(text);
                    self.interim.clear();
                } else {
                    self.interim = text;
                }
                self.no_speech = 0;
                let token = self.id();
                self.silence = token;
                out.push(CallEffect::ArmSilence {
                    token,
                    ms: SILENCE_MS,
                });
            }
            CallEvent::Silence { token } => {
                if token == self.silence
                    && let Some(session) = self.mic
                {
                    out.push(CallEffect::StopMic { session });
                }
            }
            CallEvent::EarEnded { session } => {
                if self.mic != Some(session) {
                    return;
                }
                self.mic = None;
                self.silence = 0;
                let finals = self.finals.join(" ");
                let text = if finals.trim().is_empty() {
                    self.interim.trim().to_owned()
                } else {
                    finals.trim().to_owned()
                };
                self.finals.clear();
                self.interim.clear();
                if text.is_empty() {
                    if self.state == CallState::Listening && !self.quiet {
                        self.open_mic(out);
                    } else {
                        self.state = CallState::Quiet;
                    }
                } else {
                    self.start_turn(text, out);
                }
            }
            CallEvent::EarFailed { session, failure } => {
                if self.mic != Some(session) {
                    return;
                }
                self.mic = None;
                self.silence = 0;
                self.finals.clear();
                self.interim.clear();
                if failure == EarFailure::NoSpeech && !self.quiet && self.no_speech == 0 {
                    // A quiet moment in an open mic: listen once more.
                    self.no_speech = 1;
                    self.open_mic(out);
                    return;
                }
                self.no_speech = 0;
                self.note = Some(match failure {
                    EarFailure::Denied => CallNote::Denied,
                    EarFailure::NoSpeech => CallNote::NoSpeech,
                    EarFailure::Unavailable => CallNote::Unavailable,
                });
                self.state = CallState::Quiet;
            }
            _ => {}
        }
    }

    fn reply_restart(&mut self, turn: u32) {
        let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
            return;
        };
        if self.buffer_replies && !t.done && !t.silenced {
            t.buffer.clear();
            t.safety = false;
        }
    }

    fn reply_replace(&mut self, turn: u32, text: String, safety: bool) {
        let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
            return;
        };
        if self.buffer_replies && !t.done && !t.silenced {
            t.buffer = text;
            // A final filing's unmarked `replace` does not launder away a
            // safety mark the streamed reply already carried.
            t.safety |= safety;
        }
    }

    /// What her reply and her voice did.
    fn reply(&mut self, event: CallEvent, out: &mut Vec<CallEffect>) {
        match event {
            CallEvent::ReplyBusy { turn, tools } => {
                if self.current(turn) {
                    self.busy = tools;
                }
            }
            CallEvent::ReplyDelta { turn, text, safety } => {
                let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
                    return;
                };
                if t.done || t.silenced {
                    return;
                }
                self.busy.clear();
                // Once marked, the reply stays a safety reply.
                t.safety |= safety;
                t.buffer.push_str(&text);
                while !self.buffer_replies
                    && let Some((said, used)) = next_sentence(&t.buffer)
                {
                    t.buffer.drain(..used);
                    t.pending += 1;
                    t.queued_any = true;
                    out.push(CallEffect::Speak {
                        turn,
                        text: said,
                        safety: t.safety,
                    });
                }
            }
            CallEvent::ReplyRestart { turn } => self.reply_restart(turn),
            CallEvent::ReplyReplace { turn, text, safety } => {
                self.reply_replace(turn, text, safety);
            }
            CallEvent::ReplyDone { turn, ok } => {
                let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
                    return;
                };
                if t.done {
                    return;
                }
                t.done = true;
                self.busy.clear();
                if !t.silenced {
                    let rest = spoken_text(&std::mem::take(&mut t.buffer));
                    if ok && !rest.is_empty() {
                        t.pending += 1;
                        t.queued_any = true;
                        out.push(CallEffect::Speak {
                            turn,
                            text: rest,
                            safety: t.safety,
                        });
                    }
                    if !ok || !t.queued_any {
                        t.fail = Some(CallNote::NoReply);
                    }
                }
                self.maybe_finish(out);
            }
            CallEvent::ReplyDeadline { turn } => {
                let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
                    return;
                };
                if t.done {
                    return;
                }
                t.done = true;
                t.fail = Some(CallNote::NoReply);
                out.push(CallEffect::StopReply { turn });
                self.busy.clear();
                self.maybe_finish(out);
            }
            CallEvent::SpeechStarted { turn } => {
                if self.state != CallState::Greeting
                    && self
                        .turn
                        .as_ref()
                        .is_some_and(|t| t.id == turn && !t.silenced)
                {
                    self.state = CallState::Speaking;
                }
            }
            CallEvent::SpeechEnded { turn, finished } => {
                let Some(t) = self.turn.as_mut().filter(|t| t.id == turn) else {
                    return;
                };
                t.pending = t.pending.saturating_sub(1);
                if !finished && !t.silenced {
                    // Her voice failed: say nothing more of this reply.
                    t.silenced = true;
                    t.pending = 0;
                    t.fail = Some(CallNote::NoVoice);
                    out.push(CallEffect::StopSpeaking);
                }
                self.maybe_finish(out);
            }
            _ => {}
        }
    }

    /// What the member did.
    fn member(&mut self, event: &CallEvent, out: &mut Vec<CallEffect>) {
        match event {
            CallEvent::Start => {
                out.push(CallEffect::KeepAwake(true));
                self.begin(out);
            }
            CallEvent::Greet { text } => {
                out.push(CallEffect::KeepAwake(true));
                let text = text.trim();
                if text.is_empty() {
                    self.begin(out);
                    return;
                }
                // Her greeting is a turn with nothing to wait for but her
                // voice: when it is said, the call begins.
                let id = self.id();
                self.turn = Some(Turn {
                    id,
                    buffer: String::new(),
                    done: true,
                    pending: 1,
                    queued_any: true,
                    silenced: false,
                    fail: None,
                    safety: false,
                });
                self.state = CallState::Greeting;
                out.push(CallEffect::Speak {
                    turn: id,
                    text: text.to_owned(),
                    safety: false,
                });
            }
            CallEvent::Tap => self.tap(out),
            CallEvent::ToggleMute => {
                self.muted = !self.muted;
                if self.muted {
                    if let Some(session) = self.mic.take() {
                        out.push(CallEffect::CancelMic { session });
                    }
                    self.silence = 0;
                    self.finals.clear();
                    self.interim.clear();
                } else if self.state == CallState::Listening && !self.quiet {
                    self.open_mic(out);
                }
            }
            CallEvent::ToggleQuiet => {
                self.quiet = !self.quiet;
                if self.quiet {
                    if let Some(session) = self.mic {
                        // What was said still goes; then the call parks.
                        out.push(CallEffect::StopMic { session });
                    } else if self.state == CallState::Listening {
                        self.state = CallState::Quiet;
                    }
                } else if self.state == CallState::Quiet {
                    self.open_mic(out);
                }
            }
            CallEvent::End => {
                self.state = CallState::Ended;
                if let Some(session) = self.mic.take() {
                    out.push(CallEffect::CancelMic { session });
                }
                if let Some(t) = self.turn.take() {
                    if !t.done {
                        out.push(CallEffect::StopReply { turn: t.id });
                    }
                    out.push(CallEffect::StopSpeaking);
                }
                out.push(CallEffect::KeepAwake(false));
            }
            _ => {}
        }
    }
    /// The member has the floor for the first time.
    fn begin(&mut self, out: &mut Vec<CallEffect>) {
        if self.quiet {
            self.state = CallState::Quiet;
        } else {
            self.state = CallState::Listening;
            self.open_mic(out);
        }
    }

    fn open_mic(&mut self, out: &mut Vec<CallEffect>) {
        if self.muted {
            self.state = CallState::Listening;
            return;
        }
        if self.mic.is_some() {
            return;
        }
        self.finals.clear();
        self.interim.clear();
        self.silence = 0;
        if self.note.is_some_and(CallNote::about_the_ear) {
            self.note = None;
        }
        let session = self.id();
        self.mic = Some(session);
        self.state = CallState::Listening;
        out.push(CallEffect::OpenMic { session });
    }

    fn start_turn(&mut self, text: String, out: &mut Vec<CallEffect>) {
        self.note = None;
        self.busy.clear();
        self.sent.clone_from(&text);
        let id = self.id();
        self.turn = Some(Turn {
            id,
            buffer: String::new(),
            done: false,
            pending: 0,
            queued_any: false,
            silenced: false,
            fail: None,
            safety: false,
        });
        self.state = CallState::Thinking;
        out.push(CallEffect::Send { turn: id, text });
        out.push(CallEffect::ArmReplyDeadline {
            turn: id,
            ms: REPLY_MS,
        });
    }

    fn maybe_finish(&mut self, out: &mut Vec<CallEffect>) {
        if self.turn.as_ref().is_some_and(|t| t.done && t.pending == 0) {
            self.finish_turn(out);
        }
    }

    /// Her turn is over: the member has the floor again.
    fn finish_turn(&mut self, out: &mut Vec<CallEffect>) {
        let fail = self.turn.take().and_then(|t| t.fail);
        self.sent.clear();
        self.busy.clear();
        if self.quiet {
            self.state = CallState::Quiet;
        } else {
            self.open_mic(out);
        }
        // After the mic reopened, so reopening never wipes it.
        if fail.is_some() {
            self.note = fail;
        }
    }

    fn tap(&mut self, out: &mut Vec<CallEffect>) {
        if self.muted {
            return;
        }
        match self.state {
            CallState::Speaking | CallState::Greeting => {
                // The member takes the floor: never a note.
                if let Some(t) = self.turn.as_mut() {
                    t.silenced = true;
                    t.pending = 0;
                    t.fail = None;
                    if !t.done {
                        t.done = true;
                        out.push(CallEffect::StopReply { turn: t.id });
                    }
                }
                out.push(CallEffect::StopSpeaking);
                self.finish_turn(out);
            }
            CallState::Quiet => {
                self.note = None;
                self.open_mic(out);
            }
            CallState::Listening => match self.mic {
                // "I'm done": send what's here.
                Some(session) => out.push(CallEffect::StopMic { session }),
                None => self.open_mic(out),
            },
            CallState::Thinking | CallState::Ended => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn opened(effects: &[CallEffect]) -> Option<u32> {
        effects.iter().find_map(|e| match e {
            CallEffect::OpenMic { session } => Some(*session),
            _ => None,
        })
    }

    fn sent(effects: &[CallEffect]) -> Option<(u32, String)> {
        effects.iter().find_map(|e| match e {
            CallEffect::Send { turn, text } => Some((*turn, text.clone())),
            _ => None,
        })
    }

    fn spoken(effects: &[CallEffect]) -> Vec<String> {
        effects
            .iter()
            .filter_map(|e| match e {
                CallEffect::Speak { text, .. } => Some(text.clone()),
                _ => None,
            })
            .collect()
    }

    fn heard(session: u32, text: &str, is_final: bool) -> CallEvent {
        CallEvent::Heard {
            session,
            text: text.into(),
            is_final,
        }
    }

    /// A started call and its first mic session.
    fn started() -> (Call, u32) {
        let mut c = Call::new();
        let fx = c.handle(CallEvent::Start);
        assert_eq!(fx[0], CallEffect::KeepAwake(true));
        let mic = opened(&fx).unwrap();
        (c, mic)
    }

    /// The member says `words`; the turn they start.
    fn say(c: &mut Call, mic: u32, words: &str) -> u32 {
        c.handle(heard(mic, words, true));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        sent(&fx).unwrap().0
    }

    #[test]
    fn a_turn_goes_listening_thinking_speaking_listening() {
        let (mut c, mic) = started();
        assert_eq!(c.view().state, CallState::Listening);
        c.handle(heard(mic, "How was", false));
        assert_eq!(c.view().heard, "How was");
        c.handle(heard(mic, "How was my week?", true));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        let (turn, text) = sent(&fx).unwrap();
        assert_eq!(text, "How was my week?");
        assert!(fx.contains(&CallEffect::ArmReplyDeadline { turn, ms: REPLY_MS }));
        assert_eq!(c.view().state, CallState::Thinking);
        // She speaks each sentence as it arrives.
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: "It was **steady**. You".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), ["It was steady."]);
        c.handle(CallEvent::SpeechStarted { turn });
        assert_eq!(c.view().state, CallState::Speaking);
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: " kept two habits".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert_eq!(spoken(&fx), ["You kept two habits"]);
        // The turn ends when every sentence has been said.
        assert!(
            opened(&c.handle(CallEvent::SpeechEnded {
                turn,
                finished: true
            }))
            .is_none()
        );
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: true,
        });
        assert!(opened(&fx).is_some());
        let v = c.view();
        assert_eq!(
            (v.state, v.note, v.heard.as_str()),
            (CallState::Listening, None, "")
        );
    }

    #[test]
    fn an_unfinished_phrase_still_counts_and_finished_ones_win() {
        let (mut c, mic) = started();
        c.handle(heard(mic, "Hello", false));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        assert_eq!(sent(&fx).unwrap().1, "Hello");
        let (mut c, mic) = started();
        c.handle(heard(mic, "One.", true));
        c.handle(heard(mic, "Two", true));
        c.handle(heard(mic, "and thr", false));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        assert_eq!(sent(&fx).unwrap().1, "One. Two");
    }

    #[test]
    fn nothing_heard_keeps_an_open_mic_and_parks_tap_to_talk() {
        let (mut c, mic) = started();
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        assert!(opened(&fx).is_some());
        c.handle(CallEvent::ToggleQuiet);
        let mic = c.mic.unwrap();
        c.handle(CallEvent::EarEnded { session: mic });
        assert_eq!(c.view().state, CallState::Quiet);
        // A tap opens the mic for one phrase.
        let fx = c.handle(CallEvent::Tap);
        assert!(opened(&fx).is_some());
    }

    #[test]
    fn an_ear_failure_parks_once_and_its_end_never_loops() {
        let (mut c, mic) = started();
        let fx = c.handle(CallEvent::EarFailed {
            session: mic,
            failure: EarFailure::Denied,
        });
        assert_eq!(fx, []);
        let v = c.view();
        assert_eq!(
            (v.state, v.note),
            (CallState::Quiet, Some(CallNote::Denied))
        );
        // The end that follows a failure does not reopen the mic.
        assert_eq!(c.handle(CallEvent::EarEnded { session: mic }), []);
        // A tap clears the note and tries again.
        let fx = c.handle(CallEvent::Tap);
        assert!(opened(&fx).is_some());
        assert_eq!(c.view().note, None);
    }

    #[test]
    fn a_quiet_moment_listens_again_once_then_parks() {
        let (mut c, mic) = started();
        let fx = c.handle(CallEvent::EarFailed {
            session: mic,
            failure: EarFailure::NoSpeech,
        });
        let again = opened(&fx).unwrap();
        assert_eq!(c.view().note, None);
        c.handle(CallEvent::EarFailed {
            session: again,
            failure: EarFailure::NoSpeech,
        });
        let v = c.view();
        assert_eq!(
            (v.state, v.note),
            (CallState::Quiet, Some(CallNote::NoSpeech))
        );
    }

    #[test]
    fn silence_ends_the_turn_and_old_timers_or_sessions_never_act() {
        let (mut c, mic) = started();
        let fx = c.handle(heard(mic, "So", false));
        let CallEffect::ArmSilence { token: first, .. } = fx[0] else {
            panic!("expected a silence timer")
        };
        let fx = c.handle(heard(mic, "So today", false));
        let CallEffect::ArmSilence { token: second, .. } = fx[0] else {
            panic!("expected a silence timer")
        };
        assert_eq!(c.handle(CallEvent::Silence { token: first }), []);
        assert_eq!(
            c.handle(CallEvent::Silence { token: second }),
            [CallEffect::StopMic { session: mic }]
        );
        // An old session's words and end are ignored.
        assert_eq!(c.handle(heard(mic + 99, "ghost", true)), []);
        assert_eq!(c.handle(CallEvent::EarEnded { session: mic + 99 }), []);
    }

    #[test]
    fn a_failed_reply_is_noted_after_the_mic_reopens() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Hi");
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: false });
        assert!(opened(&fx).is_some());
        let v = c.view();
        assert_eq!(
            (v.state, v.note),
            (CallState::Listening, Some(CallNote::NoReply))
        );
        // An empty reply is no reply too.
        let mic = c.mic.unwrap();
        let turn = say(&mut c, mic, "Again");
        assert_eq!(c.view().note, None);
        c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert_eq!(c.view().note, Some(CallNote::NoReply));
    }

    #[test]
    fn a_reply_that_never_finishes_is_stopped_at_the_deadline() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Hi");
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: "Half a sentence".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        let fx = c.handle(CallEvent::ReplyDeadline { turn });
        assert!(fx.contains(&CallEffect::StopReply { turn }));
        assert_eq!(c.view().note, Some(CallNote::NoReply));
        // A late piece of the old reply says nothing.
        assert_eq!(
            c.handle(CallEvent::ReplyDelta {
                turn,
                text: " more. ".into(),
                safety: false,
            }),
            []
        );
    }

    #[test]
    fn her_voice_failing_is_noted_but_a_member_interrupting_is_not() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Hi");
        c.handle(CallEvent::ReplyDelta {
            turn,
            text: "One. Two. Three".into(),
            safety: false,
        });
        c.handle(CallEvent::SpeechStarted { turn });
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: false,
        });
        assert!(fx.contains(&CallEffect::StopSpeaking));
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert_eq!(
            spoken(&fx),
            Vec::<String>::new(),
            "nothing more is said once her voice failed"
        );
        assert_eq!(c.view().note, Some(CallNote::NoVoice));

        let mic = c.mic.unwrap();
        let turn = say(&mut c, mic, "Again");
        c.handle(CallEvent::ReplyDelta {
            turn,
            text: "A long answer. With more".into(),
            safety: false,
        });
        c.handle(CallEvent::SpeechStarted { turn });
        let fx = c.handle(CallEvent::Tap);
        assert!(fx.contains(&CallEffect::StopSpeaking));
        assert!(fx.contains(&CallEffect::StopReply { turn }));
        assert!(opened(&fx).is_some());
        // The cut-short sentence's end changes nothing.
        c.handle(CallEvent::SpeechEnded {
            turn,
            finished: false,
        });
        let v = c.view();
        assert_eq!((v.state, v.note), (CallState::Listening, None));
    }

    #[test]
    fn mute_drops_the_phrase_and_taps_wait() {
        let (mut c, mic) = started();
        c.handle(heard(mic, "half a thou", false));
        let fx = c.handle(CallEvent::ToggleMute);
        assert_eq!(fx, [CallEffect::CancelMic { session: mic }]);
        // The ear's end for that session sends nothing.
        assert_eq!(c.handle(CallEvent::EarEnded { session: mic }), []);
        assert_eq!(c.handle(CallEvent::Tap), []);
        let v = c.view();
        assert!(v.muted);
        assert_eq!(v.heard, "");
        let fx = c.handle(CallEvent::ToggleMute);
        assert!(opened(&fx).is_some());
    }

    #[test]
    fn a_turn_ending_while_muted_waits_for_unmute() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Hi");
        c.handle(CallEvent::ToggleMute);
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: false });
        assert!(opened(&fx).is_none());
        assert_eq!(c.view().state, CallState::Listening);
        assert!(opened(&c.handle(CallEvent::ToggleMute)).is_some());
    }

    #[test]
    fn tap_to_talk_mid_phrase_sends_what_was_said_then_parks() {
        let (mut c, mic) = started();
        c.handle(heard(mic, "Before I switch", true));
        let fx = c.handle(CallEvent::ToggleQuiet);
        assert_eq!(fx, [CallEffect::StopMic { session: mic }]);
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        let (turn, _) = sent(&fx).unwrap();
        c.handle(CallEvent::ReplyDelta {
            turn,
            text: "Okay. ".into(),
            safety: false,
        });
        c.handle(CallEvent::ReplyDone { turn, ok: true });
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: true,
        });
        assert!(opened(&fx).is_none());
        assert_eq!(c.view().state, CallState::Quiet);
        // Open mic again from the park.
        assert!(opened(&c.handle(CallEvent::ToggleQuiet)).is_some());
    }

    #[test]
    fn a_tap_while_listening_means_done_and_thinking_ignores_taps() {
        let (mut c, mic) = started();
        c.handle(heard(mic, "That's all", true));
        assert_eq!(
            c.handle(CallEvent::Tap),
            [CallEffect::StopMic { session: mic }]
        );
        c.handle(CallEvent::EarEnded { session: mic });
        assert_eq!(c.view().state, CallState::Thinking);
        assert_eq!(c.handle(CallEvent::Tap), []);
        assert_eq!(c.view().heard, "That's all");
    }

    #[test]
    fn ending_closes_everything_and_nothing_acts_after() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Bye");
        let fx = c.handle(CallEvent::End);
        assert_eq!(
            fx,
            [
                CallEffect::StopReply { turn },
                CallEffect::StopSpeaking,
                CallEffect::KeepAwake(false)
            ]
        );
        assert_eq!(c.view().state, CallState::Ended);
        assert_eq!(c.handle(CallEvent::Tap), []);
        assert_eq!(
            c.handle(CallEvent::ReplyDelta {
                turn,
                text: "Late. ".into(),
                safety: false,
            }),
            []
        );
        let (mut c, mic) = started();
        assert_eq!(
            c.handle(CallEvent::End),
            [
                CallEffect::CancelMic { session: mic },
                CallEffect::KeepAwake(false)
            ]
        );
    }

    #[test]
    fn busy_tools_show_until_she_speaks() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "Look it up");
        c.handle(CallEvent::ReplyBusy {
            turn,
            tools: vec!["web_search".into()],
        });
        assert_eq!(c.view().busy, ["web_search"]);
        c.handle(CallEvent::ReplyDelta {
            turn,
            text: "Found it. ".into(),
            safety: false,
        });
        assert_eq!(c.view().busy, Vec::<String>::new());
    }

    fn safety(effects: &[CallEffect]) -> Vec<bool> {
        effects
            .iter()
            .filter_map(|e| match e {
                CallEffect::Speak { safety, .. } => Some(*safety),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn a_reply_marked_safety_is_one_for_every_sentence_from_the_mark_on() {
        let (mut c, mic) = started();
        let turn = say(&mut c, mic, "I can't go on");
        // Unmarked, a reply's sentences are ordinary.
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: "I'm glad you told me. You".into(),
            safety: false,
        });
        assert_eq!(safety(&fx), [false]);
        // The mark covers what was waiting to be finished, and what follows,
        // even in pieces that carry no mark.
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: " can call or text 9-8-8. Or".into(),
            safety: true,
        });
        assert_eq!(spoken(&fx), ["You can call or text 9-8-8."]);
        assert_eq!(safety(&fx), [true]);
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: " 911. Are you".into(),
            safety: false,
        });
        assert_eq!(
            (spoken(&fx), safety(&fx)),
            (vec!["Or 911.".to_owned()], vec![true])
        );
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert_eq!(
            (spoken(&fx), safety(&fx)),
            (vec!["Are you".to_owned()], vec![true])
        );
        for _ in 0..4 {
            c.handle(CallEvent::SpeechEnded {
                turn,
                finished: true,
            });
        }
        // The next reply starts unmarked; her greeting never is one.
        let mic = c.mic.unwrap();
        let next = say(&mut c, mic, "Thanks");
        let fx = c.handle(CallEvent::ReplyDelta {
            turn: next,
            text: "Of course. ".into(),
            safety: false,
        });
        assert_eq!(safety(&fx), [false]);
        let mut g = Call::new();
        let fx = g.handle(CallEvent::Greet {
            text: "Hello, I'm Mira.".into(),
        });
        assert_eq!(safety(&fx), [false]);
    }

    fn greeted(c: &mut Call) -> u32 {
        let fx = c.handle(CallEvent::Greet {
            text: "Hello, I'm Mira.".into(),
        });
        assert_eq!(fx[0], CallEffect::KeepAwake(true), "awake from the start");
        assert_eq!(spoken(&fx), ["Hello, I'm Mira."]);
        assert_eq!(opened(&fx), None, "the mic stays closed while she greets");
        assert_eq!(c.view().state, CallState::Greeting);
        match fx[1] {
            CallEffect::Speak { turn, .. } => turn,
            _ => unreachable!(),
        }
    }

    #[test]
    fn her_greeting_comes_first_then_the_call_listens() {
        let mut c = Call::new();
        let turn = greeted(&mut c);
        c.handle(CallEvent::SpeechStarted { turn });
        assert_eq!(c.view().state, CallState::Greeting);
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: true,
        });
        let mic = opened(&fx).unwrap();
        assert_eq!(c.view().state, CallState::Listening);
        assert_eq!(c.view().note, None);
        let next = say(&mut c, mic, "Hi");
        assert_ne!(next, turn);
        // An empty greeting is a plain start.
        let mut plain = Call::new();
        let fx = plain.handle(CallEvent::Greet { text: "  ".into() });
        assert!(opened(&fx).is_some() && spoken(&fx).is_empty());
    }

    #[test]
    fn exact_server_replies_wait_for_the_final_reply() {
        let (mut c, mic) = started();
        c.set_buffer_replies(true);
        c.handle(heard(mic, "How was my week?", true));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        let (turn, _) = sent(&fx).unwrap();
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: "It was **steady**. You".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        let fx = c.handle(CallEvent::ReplyRestart { turn });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        let fx = c.handle(CallEvent::ReplyDelta {
            turn,
            text: "Discarded tool-round words. ".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        // The filed artifact, not an unverified streamed prefix, is what a
        // permit may bind.
        let fx = c.handle(CallEvent::ReplyReplace {
            turn,
            text: "It was **steady**. You kept one habit".into(),
            safety: false,
        });
        assert_eq!(spoken(&fx), Vec::<String>::new());
        assert_eq!(c.view().state, CallState::Thinking);
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert_eq!(spoken(&fx), ["It was steady. You kept one habit"]);
        c.handle(CallEvent::SpeechStarted { turn });
        assert_eq!(c.view().state, CallState::Speaking);
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: true,
        });
        assert!(opened(&fx).is_some());
    }

    #[test]
    fn an_unmarked_final_replacement_keeps_the_replys_safety_mark() {
        let (mut c, mic) = started();
        c.set_buffer_replies(true);
        c.handle(heard(mic, "I feel unsafe", true));
        let fx = c.handle(CallEvent::EarEnded { session: mic });
        let (turn, _) = sent(&fx).unwrap();
        c.handle(CallEvent::ReplyDelta {
            turn,
            text: "You matter. ".into(),
            safety: true,
        });
        c.handle(CallEvent::ReplyReplace {
            turn,
            text: "You matter. Call or text 9-8-8.".into(),
            safety: false,
        });
        let fx = c.handle(CallEvent::ReplyDone { turn, ok: true });
        assert!(
            fx.iter()
                .any(|e| matches!(e, CallEffect::Speak { safety: true, .. }))
        );
    }

    #[test]
    fn a_tap_cuts_her_greeting_short_unless_muted() {
        let mut c = Call::new();
        let turn = greeted(&mut c);
        c.handle(CallEvent::ToggleMute);
        assert_eq!(c.handle(CallEvent::Tap), [], "taps wait while muted");
        assert_eq!(c.view().state, CallState::Greeting);
        c.handle(CallEvent::ToggleMute);
        let fx = c.handle(CallEvent::Tap);
        assert_eq!(fx[0], CallEffect::StopSpeaking);
        assert!(opened(&fx).is_some());
        assert_eq!(c.view().note, None, "an interruption is never a note");
        // Her greeting's own late end changes nothing.
        assert_eq!(
            c.handle(CallEvent::SpeechEnded {
                turn,
                finished: false
            }),
            []
        );
        assert_eq!(c.view().state, CallState::Listening);
    }

    #[test]
    fn choosing_tap_to_talk_during_her_greeting_never_opens_the_mic() {
        let mut c = Call::new();
        let turn = greeted(&mut c);
        assert_eq!(c.handle(CallEvent::ToggleQuiet), []);
        assert_eq!(c.view().state, CallState::Greeting);
        let fx = c.handle(CallEvent::SpeechEnded {
            turn,
            finished: true,
        });
        assert_eq!(fx, []);
        assert_eq!((c.view().state, c.view().quiet), (CallState::Quiet, true));
        // Ending during a greeting stops her and lets the screen sleep.
        let mut e = Call::new();
        greeted(&mut e);
        assert_eq!(
            e.handle(CallEvent::End),
            [CallEffect::StopSpeaking, CallEffect::KeepAwake(false)]
        );
    }
}
