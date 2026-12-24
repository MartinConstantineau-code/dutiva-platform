//! Dutiva Wellness's owned product facade (ADR-0031).
//!
//! `WellnessCore` is the object product adapters hold. Wellness's rules stay in
//! its product modules; this facade exposes Wellness plus the shared account,
//! sync, vault, memory and assistant services without exposing another
//! product's core surface.

use std::path::Path;

use crate::account::JourneyPrivacy;
use crate::api::{Core, SyncReport};
use crate::assistant::{
    AssistantEvent, AssistantReply, AssistantTurn, ChatLine, LocalProposal, OwnModel,
};
use crate::checkin::CheckinView;
use crate::community::{
    CommunityMe, CommunityTopic, Post, PostOutcome, Profile, Pulse, SharedCheckin, Space,
};
use crate::days::{DayCard, Glance, JournalEntry};
use crate::error::Result;
use crate::guide::{GuideVersion, GuideView, ProviderNote};
use crate::habits::Habit;
use crate::journal::Letter;
use crate::library::{KnowledgeTopic, LibraryRead, ReviewDesk};
use crate::live::LiveWatch;
use crate::memory::{MemoryView, NewMemory};
use crate::mira::{MiraEvent, MiraPage, MiraRetry, MiraThreadSummary, MiraUnsent};
use crate::moments::{FeedItem, MilestoneView, PrivateMoment};
use crate::notes::{NoteRequestOutcome, NoteThreadView, NotesInbox};
use crate::own_voice::OwnVoice;
use crate::practice::{Exercise, ExerciseAnswer, PathsView};
use crate::record::RecordItem;
use crate::reminders::ReminderPrefs;
use crate::safety::CrisisSignal;
use crate::topics::{RankedPost, TopicView};
use crate::voice::{VoiceCaps, VoicePermit};

/// Wellness' owned product core. Thread-safe; hold one for the app's lifetime.
pub struct WellnessCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl WellnessCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding method on [`Core`].
                pub fn $name(&self $(, $arg: $ty)*) -> $ret {
                    self.core.wellness().$name($($arg),*)
                }
            )*
        }
    };
}

impl WellnessCore {
    /// Opens Dutiva Wellness against its Supabase project: the member's
    /// check-ins, journey, memories and Mira in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_wellness(db_path, key, url, anon_key).map(|core| Self { core })
    }

    /// Wellness's preview: seeded local memories and check-ins, no network.
    ///
    /// # Errors
    /// Any store failure.
    #[cfg(feature = "preview")]
    pub fn open_wellness_preview() -> Result<Self> {
        Core::open_wellness_preview().map(|core| Self { core })
    }

    /// Wellness' preview book: seeded local rows, nobody signed in, no network.
    ///
    /// # Errors
    /// Any store failure.
    #[cfg(feature = "preview")]
    pub fn open_preview() -> Result<Self> {
        Core::open_preview().map(|core| Self { core })
    }

    /// How many changes the vault has taken since it opened.
    #[must_use]
    pub fn vault_changes(&self) -> u64 {
        self.core.vault_changes()
    }

    /// Puts a vault's saved bytes back before it is opened (the browser).
    ///
    /// # Errors
    /// As [`Core::restore_vault_snapshot`].
    pub fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()> {
        Core::restore_vault_snapshot(db_path, bytes)
    }
}

delegate! {
    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>>;
    /// Starts a sign-in code for the member's email.
    pub fn request_code(&self, email: &str) -> Result<()>;
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: &str, code: &str) -> Result<()>;
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: &str) -> Result<()>;
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>>;
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<()>;
    /// Sends queued changes and reads the desk's records again.
    pub fn sync(&self) -> Result<SyncReport>;

    /// Accounts with synced and projected balances.
    ///
    /// # Errors
    /// Any store failure.
    /// Live memories the member can see, newest first; drafts included,
    /// lapsed ones left out. A lapsed device-only memory is deleted here,
    /// since no server will do it.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn memories(&self) -> Result<Vec<MemoryView>>;
    /// One live memory.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn memory(&self, id: &str) -> Result<MemoryView>;
    /// Writes a memory the member typed, or carried in (`imported`).
    /// It is confirmed by being written; a carried copy arrives with no
    /// assistant consent (ADR-0002).
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`] for blank or long text, an unknown kind,
    /// half a subject or a bad date.
    pub fn remember(&self, new: &NewMemory) -> Result<String>;
    /// Changes a memory's words and kind. Source and provenance stay.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`], [`CoreError::InvalidMemory`].
    pub fn edit_memory(&self, id: &str, text: &str, kind: &str) -> Result<()>;
    /// The words to carry to another Dutiva app: the memory's text and
    /// nothing else (no id, kind, source or account). Only a confirmed
    /// memory can be sent, and never one kept on this device only, which
    /// was promised never to leave it (ADR-0002).
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// draft or a device-only memory.
    pub fn carry_text(&self, id: &str) -> Result<String>;
    /// Keeps what the member carried in, after they read it in full and
    /// said so: a new memory, confirmed by that act, `imported`, with no
    /// provenance and no assistant consent until they allow it here
    /// (ADR-0002). `kind` is theirs to pick; `device_only` keeps it here.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`]: nothing left after cleaning, over
    /// 4,000 characters, or an unknown kind.
    pub fn keep_carried(&self, text: &str, kind: &str, device_only: bool) -> Result<String>;
    /// Confirms a draft the model proposed, and lets the assistant read it
    /// in the same act. Confirming twice is fine. A pattern confirmed
    /// while the patterns journey switch is closed gains no consent:
    /// the member closed that part, and confirming is not reopening it.
    /// The server is told the same, in case its confirm grants consent
    /// on its side.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn confirm_memory(&self, id: &str) -> Result<()>;
    /// Declines a draft the model proposed: it is deleted.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// memory that is not a draft.
    pub fn decline_memory(&self, id: &str) -> Result<()>;
    /// Lets the assistant read a confirmed, synced memory, or stops it.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// draft, a device-only memory (which reaches the assistant only
    /// when the member shares it in a turn), or letting the assistant
    /// read a pattern while the patterns journey switch is closed.
    pub fn set_memory_consent(&self, id: &str, allow: bool) -> Result<()>;
    /// Retries synchronization after the member reviews a held or refused
    /// operation. Reconciliation never turns an old positive intent into a
    /// new grant: assistant access remains a separate explicit choice.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a
    /// device-only memory.
    pub fn retry_memory_sync(&self, id: &str) -> Result<()>;
    /// Withdraws the assistant's access to every memory at once.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn revoke_all_memory_consent(&self) -> Result<()>;
    /// Moves a memory to this device only, or back to syncing. Moving it to
    /// the device gives it a new id and deletes the server's copy, so the
    /// server's tombstone can never remove the device's. Returns the
    /// memory's id afterwards.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`]; [`CoreError::InvalidMemory`] for a draft.
    pub fn set_memory_device_only(&self, id: &str, device_only: bool) -> Result<String>;
    /// Deletes a memory: gone from this device now, and from the server and
    /// every other device on the next sync. A memory the server never saw
    /// is simply removed.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn forget_memory(&self, id: &str) -> Result<()>;
    /// Confirmed memories whose review date has passed: the app asks the
    /// member whether each is still true.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn memories_due_for_review(&self) -> Result<Vec<MemoryView>>;
    /// The member's answer to "still true?": yes asks again in 90 days, no
    /// deletes it.
    ///
    /// # Errors
    /// [`CoreError::MemoryNotFound`].
    pub fn answer_memory_review(&self, id: &str, still_true: bool) -> Result<()>;
    /// What the assistant may read (spec section 5): confirmed, consented,
    /// synced, not lapsed and not waiting for review; the newest `limit`.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<MemoryView>>;
    /// Where the assistant thinks on this device: `dutiva` (the default),
    /// `device` or `own`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a product without an assistant;
    /// a vault read.
    pub fn assistant_brain(&self) -> Result<String>;
    /// Chooses where the assistant thinks: one of [`BRAINS`]. `own` needs
    /// the person's model kept first ([`Core::set_own_model`]). Whether a
    /// device has a model is the app's to know (its engines).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_brain`, or `no_own_model` for
    /// `own` without one; a vault write.
    pub fn set_assistant_brain(&self, brain: &str) -> Result<()>;
    /// The person's own model, if one is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a product without an assistant;
    /// a vault read.
    pub fn own_model(&self) -> Result<Option<OwnModel>>;
    /// Keeps the person's own model: its address ([`chat_base`]), its
    /// name, and their key or token (`Some("")` forgets it; `None` keeps
    /// the one kept for the same address). A new address forgets the old
    /// key.
    ///
    /// # Errors
    /// The address's refusals; [`CoreError::InvalidMessage`] for an empty
    /// or overlong model name; a vault write.
    pub fn set_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()>;
    /// Forgets the person's own model and its key; the assistant goes back
    /// to the product's server if it was on it. The conversations kept
    /// here stay unless `forget_talks`.
    ///
    /// # Errors
    /// A vault write.
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<()>;
    /// The models an address serves, sorted: the `OpenAI` listing
    /// (`{base}/models`), then, at a private address, Ollama's own
    /// (`/api/tags`). `key` is used as given (`None`: the one kept for
    /// that address).
    ///
    /// # Errors
    /// The address's refusals; `Rejected` `needs_key` when it refuses
    /// without one; [`CoreError::Offline`] when nothing answers.
    pub fn own_model_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>>;
    /// Builds a turn for a model on this device or the person's own, in
    /// `thread_id` (a new conversation when none). The crisis rule runs
    /// first, over the words and the thread's recent turns: a crisis turn
    /// is `crisis` with no lines, and the product's fixed reply (when it
    /// has one) is filed with the words. Otherwise the person's words are
    /// filed, and the lines are the assistant's rules and context, the
    /// conversation's last turns, then the words; the app runs the model
    /// and files its reply ([`Core::assistant_answer`]), or takes the
    /// words back ([`Core::assistant_take_back`]) when it can't.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain` (the assistant thinks on the
    /// product's server); [`CoreError::InvalidMessage`] for another
    /// language or a product without an assistant; a vault write.
    pub fn assistant_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<AssistantTurn>;
    /// Files a model's reply to the person's words `message_id` in
    /// `thread_id`, kept on this device only: a reasoning model's working
    /// dropped, its proposals lifted out (each open until the person says).
    /// An empty reply takes the words back.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for words not in that thread;
    /// [`CoreError::Server`] `local_empty` for an empty reply; a vault
    /// write.
    pub fn assistant_answer(
        &self,
        thread_id: &str,
        message_id: &str,
        reply: &str,
    ) -> Result<AssistantReply>;
    /// One turn with the person's own model, streamed (ADR-0018: words show
    /// as they come, on every local mind). The events, in order: `Turn`
    /// (the turn as built, the person's words filed; a crisis turn ends
    /// there and reaches no model), then `Piece`s of the reply as the model
    /// writes them (its thinking held back), then `Done` with the whole reply as filed (proposals
    /// lifted out then). `on_event` returning false stops it: what had
    /// arrived is the reply, filed, and no `Done` follows. Returns whether
    /// it ran to the end.
    ///
    /// # Errors
    /// [`Core::assistant_turn`]'s; `Rejected` `not_own_brain` when the
    /// assistant doesn't think on the person's own model; [`Core::call_own`]'s
    /// (the words are taken back).
    pub fn assistant_own_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        on_event: &mut dyn FnMut(AssistantEvent) -> bool,
    ) -> Result<bool>;
    /// Takes back the person's words `message_id` and everything after
    /// them (a model that could not answer, or the person's own say);
    /// returns the words, for the composer.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for words not in that thread; a vault
    /// write.
    pub fn assistant_take_back(&self, thread_id: &str, message_id: &str) -> Result<String>;
    /// What a local model proposed in one conversation, oldest first
    /// (none for a thread not kept here).
    ///
    /// # Errors
    /// A vault read.
    pub fn assistant_proposals(&self, thread_id: &str) -> Result<Vec<LocalProposal>>;
    /// A one-off ask of the assistant that isn't a turn of a conversation
    /// (Mira's `greeting` on Today, her Sunday `letter` on `today`), for a
    /// model on this device: its lines, or none when there is nothing to
    /// ask (no letter due, or a week with nothing she may read).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown ask, language or day,
    /// or a product whose assistant has no such ask; a vault read.
    pub fn assistant_ask(&self, kind: &str, lang: &str, today: &str) -> Result<Vec<ChatLine>>;
    /// Files what a model on this device answered to [`Core::assistant_ask`]:
    /// a greeting comes back as one short line (`None` when empty); a
    /// letter is kept as this week's and comes back.
    ///
    /// # Errors
    /// As [`Core::assistant_ask`]; a vault write.
    pub fn assistant_asked(
        &self,
        kind: &str,
        lang: &str,
        today: &str,
        reply: &str,
    ) -> Result<Option<String>>;
    /// A copy of everything the member owns, as one JSON document: each
    /// table's own rows (a table the server does not have yet is empty),
    /// and what lives only on this device. Syncs first, so what was saved
    /// here is in it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online errors.
    pub fn export_data(&self) -> Result<String>;
    /// Erases the account: the server removes the member's media, every
    /// row and the account itself (`portal-account`); then this device
    /// forgets everything, as signing out does. Cannot be undone.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for another product; the online
    /// errors, and then nothing here is forgotten.
    pub fn delete_account(&self) -> Result<()>;
    /// RFC 3339 time of the last complete sync, if any.
    ///
    /// # Errors
    /// Any store failure.
    pub fn last_sync_at(&self) -> Result<Option<String>>;
    pub fn cloud_ai_on(&self) -> bool;

    /// The check-in for `day` (`YYYY-MM-DD`), if the member made one.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub fn checkin(&self, day: &str) -> Result<Option<CheckinView>>;
    /// The device's recent check-ins, newest day first.
    ///
    /// # Errors
    /// Any store failure.
    pub fn recent_checkins(&self) -> Result<Vec<CheckinView>>;
    /// Saves the check-in for `day`, replacing its mood, energy, sensory
    /// load, note and who may read it. It lands on the device at once and
    /// syncs with the next [`Core::sync`].
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day, a mood, energy or
    /// sensory load outside 1 to 5, or nothing said at all (no mood,
    /// energy, sensory load, note or day mode); any store failure.
    pub fn save_checkin(
        &self,
        day: &str,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<&str>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<CheckinView>;
    /// Accepts the authoritative check-in content copy last read after a
    /// compare-write conflict. Device-local reconciliation only; the
    /// independent day-mode group is untouched.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the day is malformed, missing, not
    /// conflicted, or the server state has not been read since the refusal.
    pub fn checkin_use_server_content(&self, day: &str) -> Result<()>;
    /// Reapplies this device's conflicting check-in content over the server
    /// revision read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] under the same conditions as
    /// [`WellnessCore::checkin_use_server_content`].
    pub fn checkin_keep_local_content(&self, day: &str) -> Result<()>;
    /// The guided-exercise catalogue.
    ///
    /// # Errors
    /// The online errors; [`CoreError::InvalidPractice`] without them.
    pub fn exercises(&self) -> Result<Vec<Exercise>>;
    /// Starts a run of an exercise the member chose (or Mira suggested
    /// and they accepted); returns the run's id.
    ///
    /// # Errors
    /// The online errors.
    pub fn start_exercise(&self, exercise_id: &str, proposed_by_mira: bool) -> Result<String>;
    /// Finishes a run, keeping what the member wrote (each answered step,
    /// then the closing line), or nothing.
    ///
    /// # Errors
    /// The online errors.
    pub fn finish_exercise(
        &self,
        run_id: &str,
        answers: &[ExerciseAnswer],
        closing: Option<&str>,
    ) -> Result<()>;
    /// The paths and the member's place on them.
    ///
    /// # Errors
    /// The online errors.
    pub fn paths(&self) -> Result<PathsView>;
    /// Starts a path; returns the enrolment's id. One active path at a time.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] while a path is active; the online
    /// errors.
    pub fn start_path(&self, path_id: &str) -> Result<String>;
    /// Checks or unchecks a step of the active path. Checking the last one
    /// finishes the path.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a path that is not active or a
    /// step it does not have; the online errors.
    pub fn set_path_step(&self, enrollment_id: &str, position: u32, done: bool) -> Result<()>;
    /// Leaves the active path. Nothing is lost or counted.
    ///
    /// # Errors
    /// The online errors.
    pub fn leave_path(&self, enrollment_id: &str) -> Result<()>;
    pub fn keep_mira_exercise(
        &self,
        message_id: &str,
        index: u32,
    ) -> Result<(String, crate::practice::Exercise)>;
    pub fn keep_mira_path(&self, message_id: &str, index: u32) -> Result<String>;
    /// The member's handle, standing and rooms.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_me(&self) -> Result<CommunityMe>;
    /// The rooms, in order.
    ///
    /// # Errors
    /// The online errors.
    pub fn spaces(&self) -> Result<Vec<Space>>;
    /// Joins a room (or leaves it).
    ///
    /// # Errors
    /// The online errors.
    pub fn set_space_joined(&self, space_id: &str, joined: bool) -> Result<()>;
    /// The server's fixed topic list, in order — the picker's choices.
    /// What the member picks is kept in the vault on the device and is
    /// never sent back.
    ///
    /// # Errors
    /// The online errors.
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>>;
    /// The member's topics, oldest first — what they're working on, in
    /// the vault on this device. Never sent anywhere.
    ///
    /// # Errors
    /// The store errors.
    pub fn topics(&self) -> Result<Vec<TopicView>>;
    /// The "not interested" keys.
    ///
    /// # Errors
    /// The store errors.
    pub fn topic_blocks(&self) -> Result<Vec<String>>;
    /// Pick a topic (`source` `member` or `mira` — a suggestion they
    /// confirmed). Picking a blocked key unblocks it.
    ///
    /// # Errors
    /// The store errors; [`crate::CoreError::Validation`] on a bad source.
    pub fn add_topic(&self, key: &str, source: &str) -> Result<()>;
    /// Take a topic off.
    ///
    /// # Errors
    /// The store errors.
    pub fn remove_topic(&self, key: &str) -> Result<()>;
    /// "Not interested in this topic" — out of For you on this device
    /// until undone in Story.
    ///
    /// # Errors
    /// The store errors.
    pub fn block_topic(&self, key: &str) -> Result<()>;
    /// Undo a "not interested".
    ///
    /// # Errors
    /// The store errors.
    pub fn unblock_topic(&self, key: &str) -> Result<()>;
    /// For you: the server's pool, ranked on the device (ADR-0009,
    /// decision 2) — the topic overlap, how recent, and variety; never
    /// reactions, replies, views, time spent or anything about the
    /// people who wrote the posts. Hard topics and "not interested"
    /// topics are never chosen. At most 30.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn for_you(&self) -> Result<Vec<RankedPost>>;
    /// Today's private moments, in priority order, drawn from the
    /// vault. With "Private moments in my feed" off, empty — the app
    /// shows the check-in link instead.
    ///
    /// # Errors
    /// The store errors.
    pub fn moments(&self, today: &str) -> Result<Vec<PrivateMoment>>;
    /// For you, whole: the ranked posts with the private moments woven
    /// in (ADR-0009, decisions 2 and 3). With "Private moments in my
    /// feed" off, only today's check-in stays — as a one-line link to
    /// Story at the top. This is the feed the app renders; the rules
    /// live here.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn for_you_feed(&self, today: &str) -> Result<Vec<FeedItem>>;
    /// Following, whole: the pool in posting order — no ranking, no
    /// cap (ADR-0009, decision 2 ranks For you only), no private
    /// moments: they are For you's reading, woven there; Following is
    /// the member's chosen order, posts only. The quiet rules still
    /// hold: muted handles leave, hard-topic posts stay (the
    /// safe-messaging cover is the card's, as in the rooms).
    ///
    /// # Errors
    /// The online and store errors.
    pub fn following_feed(&self, today: &str) -> Result<Vec<FeedItem>>;
    /// Following's next older page: thirty posts before `before`, still
    /// in posting order. `before` is the oldest visible post's composite
    /// `published_at|id` cursor; a bare timestamp keeps timestamp-only
    /// semantics. One tap asks for one page; it never loads itself.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn following_feed_page(&self, today: &str, before: Option<&str>) -> Result<Vec<FeedItem>>;
    /// Today's shared check-in row: the member's own shared circle first,
    /// then the fresh published circles newest first. Rows older than 24
    /// hours are out by rule; opened rings are kept on this device only.
    ///
    /// # Errors
    /// The online and store errors.
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>>;
    /// Marks a circle opened. The ring is the only newness signal, and
    /// this fact never leaves the device.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub fn mark_checkin_opened(&self, id: &str) -> Result<()>;
    /// Shares today's check-in to the row, off by default every time. The
    /// server applies the same crisis check and moderation verdict as a
    /// post; the core never decides it here.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for bad length or language; the online errors.
    pub fn share_checkin(&self, mood: &str, line: Option<&str>, lang: &str) -> Result<PostOutcome>;
    /// Holds a shared check-in, or unholds it. Quiet: no notification,
    /// no count, no list of who.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_checkin_held(&self, checkin_id: &str, held: bool) -> Result<()>;
    /// Takes the member's own shared check-in down before the row fades.
    ///
    /// # Errors
    /// The online errors.
    pub fn take_down_checkin(&self, checkin_id: &str) -> Result<()>;
    /// A handle's profile, with its shared milestones and posts. The
    /// server answers only the safe public shape; the core never adds
    /// counts, dates, trust or follower lists.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] when the handle is not there; the online errors.
    pub fn profile(&self, handle: &str) -> Result<Profile>;
    /// Follows a handle, or unfollows it. Quiet by rule: they are never
    /// told, nobody can list followers, and there are no counts.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_handle_following(&self, handle: &str, following: bool) -> Result<()>;
    /// Blocks a handle, or unblocks it. Quiet by rule: they are never
    /// told, the block drops follows both ways on the server, and the
    /// member's own row is the only one they can read.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_handle_blocked(&self, handle: &str, blocked: bool) -> Result<()>;
    /// Shares a vault milestone as its own kind of post. The member's
    /// words and chosen day come from the vault, never retyped by the
    /// client; once the server accepts the submission (published or
    /// held), the milestone stops appearing as a private moment.
    ///
    /// # Errors
    /// [`CoreError::InvalidMemory`] when the milestone is not in the
    /// vault; the online errors.
    pub fn share_milestone(
        &self,
        space_id: &str,
        milestone_id: &str,
        audience: &str,
    ) -> Result<PostOutcome>;
    /// Saves the profile's one about line; the server screens and
    /// moderates it like any public words (140 characters at most).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for a long line; the online errors.
    pub fn set_about(&self, about: &str) -> Result<PostOutcome>;
    /// Whether "Private moments in my feed" is on (the default).
    ///
    /// # Errors
    /// The store errors.
    pub fn private_moments_on(&self) -> Result<bool>;
    /// Turns private moments in the feed on or off. Off, only today's
    /// check-in stays, as a one-line link to Story.
    ///
    /// # Errors
    /// The store errors.
    pub fn set_private_moments_on(&self, on: bool) -> Result<()>;
    /// The milestones the member marked in Story, newest first.
    ///
    /// # Errors
    /// The store errors.
    pub fn milestones(&self) -> Result<Vec<MilestoneView>>;
    /// Marks a milestone: the member's words and the day they chose,
    /// kept in the vault.
    ///
    /// # Errors
    /// [`crate::CoreError::InvalidMemory`] on empty words or a bad day;
    /// the store errors.
    pub fn mark_milestone(&self, text: &str, day: &str) -> Result<String>;
    /// Takes a milestone mark off.
    ///
    /// # Errors
    /// The store errors.
    pub fn unmark_milestone(&self, id: &str) -> Result<()>;
    /// Notes the milestone became a post — the member shared it
    /// themselves. It stops appearing as a moment.
    ///
    /// # Errors
    /// The store errors.
    pub fn milestone_shared(&self, id: &str, post_id: &str) -> Result<()>;
    /// Holds a post, or unholds it — the feed's one gesture. Quiet: no
    /// notification, no list of who.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_post_held(&self, post_id: &str, held: bool) -> Result<()>;
    /// Saves a post to the private shelf in Story, or takes it off.
    /// Nobody else ever reads the shelf.
    ///
    /// # Errors
    /// The online errors.
    pub fn set_post_saved(&self, post_id: &str, saved: bool) -> Result<()>;
    /// The shelf: saved posts, newest save first. A post since removed
    /// or expired leaves the shelf quietly.
    ///
    /// # Errors
    /// The online errors.
    pub fn saved_posts(&self) -> Result<Vec<Post>>;
    /// Muted handles, on the device. A muted handle's posts leave every
    /// read; unmuting is in the same list.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub fn muted_handles(&self) -> Result<Vec<String>>;
    /// Mutes a handle (quiet — they are never told), or unmutes it.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub fn set_handle_muted(&self, handle: &str, muted: bool) -> Result<()>;
    /// A room's threads, pinned first then newest, 30 at a time; older ones
    /// with `before` (a thread's composite `published_at|id|pinned` cursor,
    /// with an empty `published_at` for an unpublished author-visible row;
    /// legacy two-part or bare timestamp cursors keep their compatibility
    /// boundaries).
    ///
    /// # Errors
    /// The online errors.
    pub fn threads(&self, space_id: &str, before: Option<&str>) -> Result<Vec<Post>>;
    /// A thread: its first post and its replies, oldest first.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] when the post is not there; the online
    /// errors.
    pub fn thread(&self, post_id: &str) -> Result<(Post, Vec<Post>)>;
    /// Chooses the member's handle (the community rules accepted).
    ///
    /// # Errors
    /// [`CoreError::Rejected`] with `handle_invalid:<reason>` or
    /// `handle_taken`; the online errors.
    pub fn create_handle(&self, handle: &str) -> Result<()>;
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
        audience: &str,
    ) -> Result<PostOutcome>;
    /// Published posts in a room whose words contain `query` (at least two
    /// characters; fewer finds nothing), newest first, 30 at most. As on
    /// the web, the term travels in the request's query string: the server
    /// has no search function to post it to. It is never stored.
    ///
    /// # Errors
    /// The online errors.
    pub fn search_room(&self, space_id: &str, query: &str) -> Result<Vec<Post>>;
    /// Shares a check-in's note to the public square, under the member's
    /// handle, as the web's "Also share to the public square" does. Opt-in
    /// each time, never remembered; the server decides it like any post,
    /// and nothing links it back to the check-in.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an empty or long note, or no public
    /// square; the online errors.
    pub fn share_to_square(&self, note: &str) -> Result<PostOutcome>;
    /// Changes the words of one of the member's own posts. The server
    /// screens them again and decides, as for a new post; a post waiting
    /// for a person, or removed, cannot be edited (`not_editable`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for empty or long words;
    /// [`CoreError::Rejected`] (`not_editable`, `not_found`); the online
    /// errors.
    pub fn edit_post(&self, post_id: &str, body: &str) -> Result<PostOutcome>;
    /// Asks a person to look again at something of the member's that was
    /// refused, removed, hidden or expired: a `post`, a `note` (message) or
    /// a `request` (to write), with an optional line of why.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown kind or a long line;
    /// [`CoreError::Rejected`] (`not_appealable`, `bad_subject`); the
    /// online errors.
    pub fn appeal(&self, kind: &str, id: &str, note: Option<&str>) -> Result<()>;
    /// The community on Today ([`Pulse`]): what the web's pulse card shows.
    /// Without a public square, an empty pulse.
    ///
    /// # Errors
    /// The online errors.
    pub fn community_pulse(&self) -> Result<Pulse>;
    /// Whether the house bot's posts are hidden ("Bot replies" off). Kept on
    /// the device; [`Core::community_me`] brings in the account's choice.
    ///
    /// # Errors
    /// [`CoreError::Store`].
    pub fn hide_bots(&self) -> Result<bool>;
    /// Hides the house bot's posts, or shows them again: at once on the
    /// device, then on the account.
    ///
    /// # Errors
    /// [`CoreError::Store`]; the online errors (the device keeps the
    /// choice).
    pub fn set_hide_bots(&self, hide: bool) -> Result<()>;
    /// Deletes one of the member's own posts.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_post(&self, post_id: &str) -> Result<()>;
    /// Reports someone else's published post, with a reason and an
    /// optional note for the review.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note;
    /// the online errors.
    pub fn report_post(&self, post_id: &str, reason: &str, note: Option<&str>) -> Result<()>;
    /// The notes inbox: requests waiting, the member's own refused or
    /// expired ones, conversations newest first, and who they blocked.
    ///
    /// # Errors
    /// The online errors.
    pub fn notes(&self) -> Result<NotesInbox>;
    /// A thread's notes, 150 at a time, oldest first; older with `before`
    /// (`created_at|id` of the oldest visible note, or a legacy bare timestamp).
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for a thread that is not there; the
    /// online errors.
    pub fn note_thread(&self, thread_id: &str, before: Option<&str>) -> Result<NoteThreadView>;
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
    ) -> Result<NoteRequestOutcome>;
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
    ) -> Result<NoteRequestOutcome>;
    /// Accepts a request (returns the new thread's id) or lets it go.
    ///
    /// # Errors
    /// The online errors.
    pub fn respond_note(&self, request_id: &str, accept: bool) -> Result<Option<String>>;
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
    ) -> Result<PostOutcome>;
    /// Blocks the other member in a thread: they can no longer write.
    ///
    /// # Errors
    /// The online errors.
    pub fn block_in_thread(&self, thread_id: &str) -> Result<()>;
    /// Unblocks someone, by the key the inbox gave.
    ///
    /// # Errors
    /// The online errors.
    pub fn unblock(&self, key: &str) -> Result<()>;
    /// Reports a note in a thread.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for an unknown reason or a long note; the
    /// online errors.
    pub fn report_note(&self, message_id: &str, reason: &str, note: Option<&str>) -> Result<()>;
    /// Uploads a photo the member picked; returns the path to attach to a
    /// post or a note.
    ///
    /// # Errors
    /// [`CoreError::InvalidPhoto`] with `type` or `size`; the online errors.
    pub fn upload_photo(&self, bytes: &[u8]) -> Result<String>;
    /// A link to show a photo, good for an hour.
    ///
    /// # Errors
    /// The online errors.
    pub fn photo_url(&self, path: &str) -> Result<String>;
    /// The Knowledge Centre's topics, in the order the server keeps them.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a product without a library; the
    /// online errors.
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>>;
    /// Whether the member is staff, for the way to the review desk. The
    /// server decides what the desk shows and allows.
    ///
    /// # Errors
    /// The online errors.
    pub fn knowledge_staff(&self) -> Result<bool>;
    /// The review desk (staff only; the server refuses anyone else).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for another product; the online
    /// errors (a refusal for someone who is not staff).
    pub fn knowledge_review(&self) -> Result<ReviewDesk>;
    /// Decides one item on the desk: an `appraisal` (by source key) or a
    /// `topic` (by slug) is approved, published, sent back with a note, or
    /// withdrawn. The server checks staff and the rules (a topic waits for
    /// its sources).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for an unknown kind or action, a
    /// send-back without a note, or a note over 500 characters; the online
    /// errors.
    pub fn review_knowledge_item(
        &self,
        kind: &str,
        key: &str,
        action: &str,
        note: Option<&str>,
    ) -> Result<()>;
    /// The shelf's reads in `lang` (`en` or `fr`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for an unknown language or a product
    /// without a library; the online errors.
    pub fn library_reads(&self, lang: &str) -> Result<Vec<LibraryRead>>;
    /// The member's field guide: every live line, in order, and the
    /// sections Mira may read.
    ///
    /// # Errors
    /// Any store failure.
    pub fn guide(&self) -> Result<GuideView>;
    /// Adds a line in the member's words. `kind` defaults to the section's
    /// first; `mode` belongs to day-modes lines only (steady unless given).
    /// Returns the line's id.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for an unknown section, a kind the
    /// section does not take, blank or long words, a mode outside s4 or an
    /// unknown one, or a product without a guide.
    pub fn add_guide_line(
        &self,
        section: &str,
        kind: Option<&str>,
        body: &str,
        mode: Option<&str>,
    ) -> Result<String>;
    /// Changes a line's words and kind. New words re-affirm it.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone, a kind its
    /// section does not take, or blank or long words.
    pub fn edit_guide_line(&self, id: &str, body: &str, kind: &str) -> Result<()>;
    /// "Still true?" — yes: the line is affirmed today.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub fn affirm_guide_line(&self, id: &str) -> Result<()>;
    /// Points a line at one thing (`practice`, `exercise`, `path`, `read`,
    /// `habit` or `record`, with its id or slug), or at nothing when both
    /// are `None`. Saved here, synced with the line.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a kind without a reference (or the
    /// other way round), an unknown kind, or a line that is gone.
    pub fn set_guide_line_link(
        &self,
        id: &str,
        link_type: Option<&str>,
        link_ref: Option<&str>,
    ) -> Result<()>;
    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] unless the line is a live move in s5 and
    /// the sign a live sign in s5.
    pub fn pair_guide_line(&self, id: &str, sign_id: Option<&str>) -> Result<()>;
    /// Accepts the authoritative guide copy last read after a compare-write conflict.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] when the line is missing, not conflicted,
    /// or no post-refusal pull has read the server state.
    pub fn guide_use_server_line(&self, id: &str) -> Result<()>;
    /// Reapplies the conflicted local guide mutation over the authoritative revision last read.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] when the line is missing, not conflicted,
    /// or no post-refusal pull has read the server state.
    pub fn guide_keep_local_line(&self, id: &str) -> Result<()>;
    /// The glance for the seven days ending `today` (the member's own day).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub fn glance(&self, today: &str) -> Result<Glance>;
    /// "Your days": the days before `today` that have a check-in, a habit
    /// kept or a journal entry, and today when it has an entry (today's
    /// check-in has its own card above), newest first, at most `count`.
    /// An entry's captured member-local day is immutable history. Legacy rows
    /// without one use the device's IANA calendar rules where available;
    /// `offset_minutes` east of UTC is only the portable fallback.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or offset; any
    /// store failure.
    pub fn your_days(&self, today: &str, count: u32, offset_minutes: i32) -> Result<Vec<DayCard>>;
    /// The member's journal entries, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>>;
    /// Writes a private entry; its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an empty or long entry, or a
    /// product without a journal.
    pub fn add_journal_entry(&self, body: &str) -> Result<String>;
    /// Replaces an entry's words. A shared entry is indexed again.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for empty or long words or an entry
    /// that is gone.
    pub fn edit_journal_entry(&self, id: &str, body: &str) -> Result<()>;
    /// Lets Mira read an entry, or takes that back.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an entry that is gone.
    pub fn share_journal_entry(&self, id: &str, shared: bool) -> Result<()>;
    /// Deletes an entry, here at once and on the server with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an entry that is gone.
    pub fn delete_journal_entry(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative journal copy last read for one conflicted
    /// entry, or the server's deletion of it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub fn journal_use_server_row(&self, id: &str) -> Result<()>;
    /// Reapplies this device's conflicting journal mutation over the server
    /// revision read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub fn journal_keep_local_row(&self, id: &str) -> Result<()>;
    /// This week's Sunday letter: the one kept, or, on a Sunday with
    /// `write`, a new one Mira writes now (in `lang`). `None` when there is
    /// none, and quietly when the server cannot be reached.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or an unknown
    /// language; any store failure.
    pub fn sunday_letter(&self, today: &str, lang: &str, write: bool) -> Result<Option<Letter>>;
    /// Your record, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub fn record_items(&self) -> Result<Vec<RecordItem>>;
    /// Adds an item; its id. Mira does not read it until the member says so.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an unknown kind, an empty or long
    /// name, a long note, a malformed date, or a product without a record.
    pub fn add_record_item(
        &self,
        kind: &str,
        title: &str,
        note: Option<&str>,
        occurred_on: Option<&str>,
    ) -> Result<String>;
    /// Lets Mira read an item, or takes that back.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an item that is gone.
    pub fn share_record_item(&self, id: &str, shared: bool) -> Result<()>;
    /// Removes an item, here at once and on the server with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an item that is gone.
    pub fn remove_record_item(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative record row last read after a compare-write conflict.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or no post-refusal pull has read the server state.
    pub fn record_use_server_row(&self, id: &str) -> Result<()>;
    /// Reapplies the visible local record mutation over the authoritative revision last read.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or no post-refusal pull has read the server state.
    pub fn record_keep_local_row(&self, id: &str) -> Result<()>;
    /// The name the member gave their account, for the provider notes.
    /// `None` when they gave none.
    ///
    /// # Errors
    /// The online errors.
    pub fn member_name(&self) -> Result<Option<String>>;
    /// What the product's speech service can do (`portal-voice` status).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; the online
    /// errors.
    pub fn voice_caps(&self) -> Result<VoiceCaps>;
    /// One phrase to text through the product's own service: `pcm` is
    /// 16-bit little-endian mono at `sample_rate`; nothing is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, no audio,
    /// more than a minute, or another product; `Server`
    /// (`voice_not_configured`) when the service has no ear; the online
    /// errors.
    pub fn transcribe(&self, pcm: &[u8], sample_rate: u32, lang: &str) -> Result<String>;
    /// A text said aloud by the product's own service: the audio, as the
    /// service sends it. The text is said as [`spoken_text`] has it.
    ///
    /// Superseded by speech parts ([`crate::speech`]): once `portal-voice`
    /// streams them, the core reads its answer into a
    /// [`crate::speech::SpeechStream`]. Kept until then; nothing plays it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, nothing to
    /// say, or another product; `Server` (`voice_not_configured`) when the
    /// service has no voice; the online errors.
    pub fn synthesize(&self, text: &str, lang: &str) -> Result<Vec<u8>>;
    /// Issues the server-bound one-use permit for a trusted generated-text
    /// identity. The client supplies no text, voice or safety verdict.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for malformed input; `Server`
    /// (`bad_response`) for a malformed answer; `Rejected` for the server's
    /// refusal; the online errors.
    pub fn voice_permit(
        &self,
        trusted_text_id: &str,
        route: &str,
        lang: &str,
    ) -> Result<VoicePermit>;
    /// Generated speech authorized by a one-use permit. The bytes are the
    /// route's wire format (NDJSON parts or legacy provider audio).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for malformed input or a
    /// permit/language mismatch; `Rejected` (`voice_permit_refused`) when
    /// the server refuses the permit; the online errors.
    pub fn synthesize_with_permit(
        &self,
        text: &str,
        lang: &str,
        permit: &VoicePermit,
    ) -> Result<Vec<u8>>;
    /// Generated speech authorized by a one-use permit, streamed as the
    /// route's wire bytes. `false` from the chunk callback stops reading and
    /// returns `false`; `true` means the answer ended whole.
    ///
    /// # Errors
    /// As [`WellnessCore::synthesize_with_permit`].
    pub fn synthesize_with_permit_stream(
        &self,
        text: &str,
        lang: &str,
        permit: &VoicePermit,
        on_chunk: &mut dyn FnMut(&[u8]) -> bool,
    ) -> Result<bool>;
    pub fn shared_with_mira_count(&self) -> Result<u32>;
    pub fn stop_sharing_everything(&self) -> Result<u32>;
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy>;
    pub fn set_journey_privacy(&self, part: &str, allowed: bool) -> Result<()>;
    /// The server refusal currently held for one journey-consent part; transport state, not copy.
    pub fn journey_sync_error(&self, part: &str) -> Result<Option<String>>;
    /// Accepts the authoritative journey-consent choice last read after a compare-write conflict.
    /// Device-local reconciliation; its privacy consequences follow the same rules as a switch.
    pub fn journey_use_server_part(&self, part: &str) -> Result<()>;
    /// Reapplies the conflicted local journey-consent choice over the authoritative revision last read.
    pub fn journey_keep_local_part(&self, part: &str) -> Result<()>;
    pub fn cloud_ai_consent(&self) -> Result<bool>;
    pub fn set_cloud_ai_consent(&self, on: bool) -> Result<()>;
    /// Makes what review let through findable by Mira, as the web's desk
    /// does after it loads and after each decision: counts the reviewed
    /// items Mira cannot find yet (`knowledge_index_pending`), embeds a
    /// batch (`portal-embed`, `knowledge_index`), and repeats up to five
    /// rounds while each one makes progress. Returns how many are left; more
    /// than none means the embedding model is not running.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a product without the desk; the
    /// online errors (`forbidden` for anyone who is not staff).
    pub fn index_reviewed_knowledge(&self) -> Result<u32>;
    /// The member's reminder settings, or the defaults before any are saved.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs>;
    /// Saves the member's reminder settings.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for a malformed time, days or date;
    /// `SignedOut`, `Offline`, `Server`.
    pub fn save_reminder_prefs(&self, prefs: &ReminderPrefs) -> Result<()>;
    /// Keeps where to reach this browser (its push subscription): the
    /// endpoint and its two keys, as the browser gave them.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for an endpoint that isn't `https` or
    /// keys that aren't base64url; `SignedOut`, `Offline`, `Server`.
    pub fn save_push_endpoint(&self, endpoint: &str, p256dh: &str, auth: &str) -> Result<()>;
    /// Forgets this browser's push address on the server.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn drop_push_endpoint(&self, endpoint: &str) -> Result<()>;
    /// Keeps a native device's push address: the token the OS issues
    /// (`apns` on iOS, `fcm` on Android), saved again whenever the OS
    /// rotates it. The server fans the same fixed-text wake to it as to
    /// the web endpoints — nothing member-shaped rides this either.
    ///
    /// # Errors
    /// `Rejected("invalid_reminder")` for a platform other than `apns`/
    /// `fcm` or a token outside the server's 8–4096 bound; `SignedOut`,
    /// `Offline`, `Server`.
    pub fn save_device_token(&self, platform: &str, token: &str) -> Result<()>;
    /// Forgets a native device's push address — sign-out, a rotated-away
    /// token, reminders off. RLS scopes the delete to the member's rows.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`.
    pub fn drop_device_token(&self, token: &str) -> Result<()>;
    /// The member's habits, in their order, each ticked or not on `day`.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub fn habits(&self, day: &str) -> Result<Vec<Habit>>;
    /// Adds a habit in the member's words; its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an empty or long name, or a
    /// product without habits.
    pub fn add_habit(&self, name: &str) -> Result<String>;
    /// Ticks a habit on `day`, or unticks it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or a habit that is
    /// gone.
    pub fn set_habit_done(&self, id: &str, day: &str, done: bool) -> Result<()>;
    /// Sets a habit's low-battery version; an empty one clears it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a long version or a habit that is
    /// gone.
    pub fn set_habit_small_version(&self, id: &str, text: &str) -> Result<()>;
    /// Removes a habit (archived; its past days stay).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a habit that is gone.
    pub fn remove_habit(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative habit copy last read for one conflicted row,
    /// or the server's removal of it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub fn habit_use_server_row(&self, id: &str) -> Result<()>;
    /// Reapplies this device's conflicting habit mutation over the server
    /// revision read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the row is missing, not conflicted,
    /// unread since the refusal, or would reopen an archived server habit.
    pub fn habit_keep_local_row(&self, id: &str) -> Result<()>;
    /// Accepts the authoritative tick state last read for one conflicted
    /// habit/day, including an intentionally absent tick.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the state is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub fn habit_tick_use_server(&self, id: &str, day: &str) -> Result<()>;
    /// Reapplies this device's conflicting tick over the server state revision
    /// read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the state is missing, not conflicted,
    /// or the server state has not been read since the refusal.
    pub fn habit_tick_keep_local(&self, id: &str, day: &str) -> Result<()>;
    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line elsewhere, or gone.
    pub fn set_guide_line_provider(&self, id: &str, include: bool) -> Result<()>;
    /// Keeps a version of the guide as it is now (the device's live lines),
    /// on the server, as the web does once per editing session.
    ///
    /// # Errors
    /// The online errors.
    pub fn save_guide_version(&self) -> Result<()>;
    /// The guide's earlier versions, newest first (at most 50).
    ///
    /// # Errors
    /// The online errors.
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>>;
    /// Brings an earlier version back: its lines return, the others are
    /// archived, all on the device's queue; then the result is kept as a
    /// new version (`restore`), so nothing is lost.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a version that is not there; the
    /// online errors.
    pub fn restore_guide_version(&self, version_id: &str) -> Result<()>;
    /// What the provider notes hold for the `days` days ending `today`
    /// (1 to 365): check-ins and their averages, the member's notes
    /// verbatim, each habit's days kept, the guide lines they ticked, and
    /// Your record. Journal entries never go in (another consent).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a malformed day or window; any store
    /// failure.
    pub fn provider_note(&self, today: &str, days: u32) -> Result<ProviderNote>;
    /// Removes a line from the guide (archived, as the web does).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub fn remove_guide_line(&self, id: &str) -> Result<()>;
    /// Lets Mira read a section, or stops her. Never the hard-day card.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for `s6` or an unknown section.
    pub fn set_guide_section_shared(&self, section: &str, shared: bool) -> Result<()>;
    pub fn set_day_mode(&self, day: &str, mode: Option<&str>) -> Result<CheckinView>;
    /// Accepts the authoritative day mode last read after a compare-write
    /// conflict, including an authoritative cleared mode. Device-local
    /// reconciliation only; the independent content group is untouched.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] when the day is malformed, missing, not
    /// conflicted, or the server state has not been read since the refusal.
    pub fn checkin_use_server_mode(&self, day: &str) -> Result<()>;
    /// Reapplies this device's conflicting day mode over the server revision
    /// read with the conflict, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] under the same conditions as
    /// [`WellnessCore::checkin_use_server_mode`].
    pub fn checkin_keep_local_mode(&self, day: &str) -> Result<()>;
    pub fn keep_mira_guide_line(&self, message_id: &str, index: u32, body: &str) -> Result<String>;
    /// Mira's greeting for the member arriving on Today: one short line,
    /// or `None` when she has nothing (the app then shows its own line).
    /// Fetched each time Today opens, as on the web; nothing is stored.
    /// She mentions only today's or yesterday's check-in, and is gentle
    /// after a heavy record: the server decides and guards it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language or a product
    /// without Mira; the online errors.
    pub fn mira_greeting(&self, lang: &str) -> Result<Option<String>>;
    /// Mira's reflection on the check-in just saved (`mira-chat`, `kind:
    /// checkin_reflection`): one short reflection in her own words, from
    /// the saved check-in — mood, energy and sensory load as 1 to 5, the
    /// note in the member's words — rendered as words by the server,
    /// never numbers, never a score. The server guards the words;
    /// nothing is stored, no thread is touched, no memory is written.
    /// `None` when she has nothing (or nothing was said): the app shows
    /// nothing then, never an error.
    ///
    /// The device's crisis rule runs first: a note that trips it never
    /// leaves the device — `None`, and the app's support card answers
    /// instead. The note is Mira-readable by the consent line where it
    /// is written, so sending it to `mira-chat` stays inside what the
    /// member chose to share.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a scale outside 1–5, an unknown
    /// language or a product without Mira; the online errors.
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: &str,
        lang: &str,
    ) -> Result<Option<String>>;
    /// The member's conversation with Mira: the newest one, or a new one.
    ///
    /// A crisis turn held before any thread could be had
    /// ([`UNSENT_NO_THREAD`]) moves onto this one, so it goes with the
    /// thread's next retry; when this thread already holds a turn, the
    /// newer of the two is kept.
    ///
    /// # Errors
    /// [`CoreError::SignedOut`], [`CoreError::Offline`],
    /// [`CoreError::Server`]; [`CoreError::InvalidMessage`] for a product
    /// without Mira.
    pub fn mira_thread(&self) -> Result<String>;
    /// A page of the conversation, oldest first: the newest messages, or
    /// those before `before` (`created_at|id` of the oldest visible message,
    /// or a legacy bare timestamp).
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_messages(&self, thread_id: &str, before: Option<&str>) -> Result<MiraPage>;
    /// Sends the member's message and streams Mira's answer to `on_event`,
    /// which returns false to stop reading. Returns true when the reply is
    /// complete, false when the member stopped it (reload later: the
    /// server still saves it).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an empty or long message or an
    /// unknown language; [`CoreError::Rejected`] (`rate_limited`,
    /// `not_a_member`, `thread_not_found`); [`CoreError::Server`]
    /// (`mira_not_configured`, `mira_unavailable`, `mira_failed`);
    /// [`CoreError::Offline`]; [`CoreError::SignedOut`]. On any of these the
    /// member's message, if it was stored, is deleted again.
    pub fn mira_send(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool>;
    /// A live watch on `topic` (`space` or `note_thread` with its id;
    /// `member` without one), ready to run.
    ///
    /// # Errors
    /// [`CoreError::InvalidPost`] for another product, an unknown topic or
    /// an id that is not a plain identifier; [`CoreError::SignedOut`];
    /// [`CoreError::Offline`] where the server has no live channel.
    pub fn live_watch(&self, topic: &str, id: Option<&str>) -> Result<LiveWatch>;
    /// The member's conversations, most recently active first, each with a
    /// preview of its newest message.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>>;
    /// A new conversation, keeping the others; the newest is reused while it
    /// is still empty. Its id.
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_new_thread(&self) -> Result<String>;
    /// Deletes a conversation and all its messages.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id; as
    /// [`Core::mira_thread`].
    pub fn delete_mira_thread(&self, thread_id: &str) -> Result<()>;
    /// Takes back one of the member's messages to change it: removes it and
    /// everything after it in the conversation. Returns its words, for the
    /// composer.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a malformed id or a message that is
    /// not the member's; as [`Core::mira_thread`].
    pub fn mira_take_back(&self, thread_id: &str, message_id: &str) -> Result<String>;
    /// Says whether a reply helped: `helpful` or `unhelpful`; a second
    /// answer replaces the first.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another signal or a malformed id;
    /// as [`Core::mira_thread`].
    pub fn mira_feedback(&self, message_id: &str, signal: &str) -> Result<()>;
    /// The member's answers on these replies, as (message id, signal).
    ///
    /// # Errors
    /// As [`Core::mira_thread`].
    pub fn mira_feedback_for(&self, message_ids: &[String]) -> Result<Vec<(String, String)>>;
    pub fn mira_send_with_photos(
        &self,
        thread_id: &str,
        message: &str,
        lang: &str,
        photos: &[Vec<u8>],
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<bool>;
    /// Gives a conversation a title of the member's own (at most 80
    /// characters); an empty one goes back to "Conversation".
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a long title or a malformed id; as
    /// [`Core::mira_thread`].
    pub fn rename_mira_thread(&self, thread_id: &str, title: &str) -> Result<()>;
    /// The member's own provider, if one is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault read.
    pub fn own_voice(&self) -> Result<Option<OwnVoice>>;
    /// Keeps the member's own provider: its address ([`own_endpoint`]),
    /// the speaking and listening models and the voice's name; a key if it
    /// wants one (`None` keeps the one kept for the same address,
    /// `Some("")` forgets it). Both switches go off on a new address.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `bad_address` / `not_private`;
    /// [`CoreError::InvalidMessage`] for no model at all, a name over 200
    /// characters, or another product; a vault write.
    pub fn set_own_voice(
        &self,
        url: &str,
        key: Option<String>,
        tts_model: &str,
        voice: &str,
        stt_model: &str,
    ) -> Result<()>;
    /// Turns her voice (`speak`) and her ears (`listen`) on or off. A
    /// switch needs its model.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `no_own_voice` with no provider kept, or
    /// `no_model` for a switch whose model is not set;
    /// [`CoreError::InvalidMessage`] for another product.
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<()>;
    /// Forgets the member's provider, its key and both switches.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault write.
    pub fn clear_own_voice(&self) -> Result<()>;
    /// The voice the service speaks a call in: [`OWN_VOICE`] while the
    /// member's provider speaks, else none (Dutiva's own server voice is
    /// not built: ADR-0004).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product.
    pub fn voice_server_voice(&self, _lang: &str) -> Result<String>;
    /// What Mira says, in the member's voice: one part per sentence, each
    /// its lip track (JSON, version 1) and its WAV, in order.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `no_own_voice` while her voice is not the
    /// member's; `own_voice_key` (refused key) or `own_voice_limit` (out of
    /// credit or rate-limited); [`CoreError::Offline`] when the provider
    /// doesn't answer; [`CoreError::Server`] for its other refusals;
    /// [`CoreError::InvalidMessage`] for nothing to say.
    pub fn own_speech(&self, text: &str, lang: &str) -> Result<Vec<(String, Vec<u8>)>>;
    /// Where the member's own records are kept: `synced` (the default) or
    /// `device` (this device only: nothing personal is pushed or pulled).
    ///
    /// # Errors
    /// A vault read failing.
    pub fn storage_mode(&self) -> Result<String>;
    /// Sets where the member's own records are kept. Going back to
    /// `synced` sends what waited at the next sync.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `unknown_storage`; a vault write failing.
    pub fn set_storage_mode(&self, mode: &str) -> Result<()>;
    pub fn cloud_ai_access(&self) -> Result<bool>;
    /// Writes (or replaces) the thread's held crisis turn.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_hold_unsent(
        &self,
        thread_id: &str,
        text: &str,
        lang: &str,
        photos: &[Vec<u8>],
        signal: CrisisSignal,
    ) -> Result<()>;
    /// The held turn: `thread_id`'s, or the newest held one when `None`.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_unsent(&self, thread_id: Option<&str>) -> Result<Option<MiraUnsent>>;
    /// Forgets the thread's held turn, if it has one.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn mira_clear_unsent(&self, thread_id: &str) -> Result<()>;
    /// Sends the held turn, when it still needs sending: the app's call
    /// when the network returns, on a foreground or a backoff — and on
    /// the member's "Send now" (`force`), which is the one way a stale
    /// hold goes.
    ///
    /// No double send: the thread's newest page is read first, and when
    /// its last member message is the held text written after the hold —
    /// a send whose response was lost — the hold clears instead. A hold
    /// past [`UNSENT_MAX_AGE_SECS`] goes only with `force`.
    ///
    /// # Errors
    /// As [`Core::mira_send`]; the hold stays on any of them.
    pub fn mira_retry_unsent(
        &self,
        thread_id: &str,
        force: bool,
        on_event: &mut dyn FnMut(MiraEvent) -> bool,
    ) -> Result<MiraRetry>;
    pub fn keep_mira_proposal(
        &self,
        message_id: &str,
        index: u32,
        device_only: bool,
    ) -> Result<String>;
    /// Declines a proposal: nothing is written, and the message records it.
    ///
    /// # Errors
    /// As [`Core::keep_mira_proposal`].
    pub fn decline_mira_proposal(&self, message_id: &str, index: u32) -> Result<()>;

}

#[cfg(feature = "agent")]
delegate! {
    /// The person's assistant settings.
    pub fn agent_settings(&self) -> Result<crate::agent::AgentSettings>;
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: &str) -> Result<crate::agent::AgentSettings>;
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<crate::agent::AgentSettings>;
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<crate::agent::AgentSettings>;
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<crate::agent::AgentRun>;
    /// Asks the assistant to look now.
    pub fn agent_ask(&self) -> Result<crate::agent::AgentRun>;
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<crate::agent::AgentProposal>>;
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<crate::agent::AgentProposal>>;
    /// Approves a proposal.
    pub fn agent_approve(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Declines a proposal.
    pub fn agent_decline(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Undoes a settled proposal where the product can.
    pub fn agent_undo(&self, id: &str) -> Result<crate::agent::AgentProposal>;
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: &str, days: u32) -> Result<crate::agent::AgentProposal>;
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: &str) -> Result<crate::agent::AgentSettings>;
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: &str) -> Result<crate::agent::AgentSettings>;
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<crate::agent::AgentSettings>;
}
