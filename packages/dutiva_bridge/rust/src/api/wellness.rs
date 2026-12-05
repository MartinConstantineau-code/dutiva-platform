//! Wellness's product surface (ADR-0031): check-ins, community, the
//! journey, guide, Mira, voice, reminders, habits, and the shared
//! account/sync/memory/assistant services. It adapts the owned
//! `dutiva_core::WellnessCore`; no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, AssistantEvent, AssistantReply, AssistantTurn,
    ChatLine, Checkin, CommunityMe, CommunityPost, CommunityProfile, CommunityPulse,
    CommunityRoomPulse, CommunitySpace, CommunityThread, CommunityTopic, DayCard, Exercise,
    ExerciseAnswer, ExerciseRun, Failure, FailureKind, FeedItemView, Glance, Guide, GuideVersion,
    Habit, HabitKeep, JournalEntry, JourneyPrivacy, KnowledgeTopic, Letter, LibraryRead, LiveEvent,
    LocalProposal, Memory, MilestoneView, MiraEvent, MiraFeedback, MiraPage, MiraRetry,
    MiraThreadSummary, MiraUnsent, NewMemory, NoteLine, NoteRequestOutcome, NoteThreadView,
    NotesInbox, OwnModel, OwnSpeechPart, OwnVoice, Paths, PostOutcome, PrivateMomentView,
    ProviderNote, RankedPost, RecordItem, ReminderPrefs, ReviewDesk, SharedCheckin, SyncResult,
    TopicView, assistant_event, checkin, community_post, community_profile, community_space,
    exercise, feed_item, guide_view, journey_privacy, knowledge_topic, live_event, memory,
    mira_event, paths_view, private_moment, review_desk, shared_checkin,
};
use crate::api::wellness_voice::{CrisisSignal, VoiceCaps};
use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;
use std::path::Path;

/// Where a person's own model usually listens (Ollama, LM Studio, and the
/// common local ports), for "find it for me".
#[frb(sync)]
#[must_use]
pub fn own_model_suggestions() -> Vec<String> {
    dutiva_core::assistant::OWN_MODEL_SUGGESTIONS
        .iter()
        .map(|s| (*s).to_owned())
        .collect()
}

/// A model's address as the core would keep it, or why not.
#[frb(sync)]
pub fn own_model_address(url: String) -> Result<String, Failure> {
    Ok(dutiva_core::assistant::chat_base(&url)?.0)
}

/// Whether an address is a cloud provider's.
#[frb(sync)]
#[must_use]
pub fn own_model_is_cloud(url: String) -> bool {
    dutiva_core::assistant::chat_base(&url).is_ok_and(|(_, cloud)| cloud)
}

/// The core's version, for the app's "about" line.
#[frb(sync)]
#[must_use]
pub fn core_version() -> String {
    dutiva_core::version().to_owned()
}

// ------------------------------------------------- Dutiva Wellness

/// The Wellness product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct WellnessCore(dutiva_core::WellnessCore);

impl WellnessCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::WellnessCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Wellness: the member's account, memory vault and assistant memory.
    pub fn open_wellness(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<WellnessCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::WellnessCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// Wellness' preview book: seeded local rows, nobody signed in, no network.
    #[cfg(feature = "preview")]
    pub fn wellness_preview() -> Result<WellnessCore, Failure> {
        dutiva_core::WellnessCore::open_wellness_preview()
            .map(Self)
            .map_err(Into::into)
    }

    /// Preview is out of release builds (ADR-0031).
    #[cfg(not(feature = "preview"))]
    #[allow(unused_variables, clippy::unused_self)]
    pub fn wellness_preview() -> Result<WellnessCore, Failure> {
        Err(Failure {
            kind: FailureKind::Server,
            code: "unsupported_product".to_owned(),
        })
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// Starts a sign-in code for the member's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued changes and reads the member's records again.
    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now because the person asked.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Approves a proposal.
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a proposal.
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Undoes a settled proposal where Wellness can.
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self.0.memories()?.into_iter().map(memory).collect())
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memory(&self, id: String) -> Result<Memory, Failure> {
        Ok(memory(self.0.memory(&id)?))
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn remember(&self, new: NewMemory) -> Result<String, Failure> {
        Ok(self.0.remember(&new)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn edit_memory(&self, id: String, text: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_memory(&id, &text, &kind)?)
    }
    /// The words to carry to another Dutiva app (a confirmed memory, not
    /// one kept on this device only).
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn carry_text(&self, id: String) -> Result<String, Failure> {
        Ok(self.0.carry_text(&id)?)
    }
    /// Keeps what the member carried in: `imported`, no assistant consent.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn keep_carried(
        &self,
        text: String,
        kind: String,
        device_only: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_carried(&text, &kind, device_only)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn confirm_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.confirm_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn decline_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.decline_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_consent(&self, id: String, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_memory_consent(&id, allow)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn revoke_all_memory_consent(&self) -> Result<(), Failure> {
        Ok(self.0.revoke_all_memory_consent()?)
    }
    /// Returns the memory's id afterwards: moving it to the device gives it a new one.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_memory_device_only(&self, id: String, device_only: bool) -> Result<String, Failure> {
        Ok(self.0.set_memory_device_only(&id, device_only)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn forget_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.forget_memory(&id)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn memories_due_for_review(&self) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .memories_due_for_review()?
            .into_iter()
            .map(memory)
            .collect())
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn answer_memory_review(&self, id: String, still_true: bool) -> Result<(), Failure> {
        Ok(self.0.answer_memory_review(&id, still_true)?)
    }
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_context(&self, limit: u32) -> Result<Vec<Memory>, Failure> {
        Ok(self
            .0
            .assistant_context(limit)?
            .into_iter()
            .map(memory)
            .collect())
    }
    /// Where the assistant thinks on this device: `dutiva`, `device` or
    /// `own`.
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_brain(&self) -> Result<String, Failure> {
        Ok(self.0.assistant_brain()?)
    }
    /// Chooses where the assistant thinks.
    /// # Errors
    /// `Rejected` (`unknown_brain`, `no_own_model`); a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_assistant_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_assistant_brain(&brain)?)
    }
    /// The person's own model, if one is kept.
    /// # Errors
    /// A product without an assistant; a vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model(&self) -> Result<Option<OwnModel>, Failure> {
        Ok(self.0.own_model()?)
    }
    /// Keeps the person's own model and key or token (`Some("")` forgets
    /// it, `None` keeps the one kept for the same address).
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`); `InvalidMessage` for an
    /// empty model name; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn set_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_own_model(&url, &model, key)?)
    }
    /// Forgets the person's own model and its key; the conversations kept
    /// here go too when `forget_talks`.
    /// # Errors
    /// A vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn clear_own_model(&self, forget_talks: bool) -> Result<(), Failure> {
        Ok(self.0.clear_own_model(forget_talks)?)
    }
    /// The models an address serves.
    /// # Errors
    /// `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn own_model_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.own_model_probe(&url, key)?)
    }
    /// Builds a turn for a model on this device, after the crisis check;
    /// the person's words are filed (a crisis turn files the fixed reply,
    /// or nothing).
    /// # Errors
    /// `Rejected` (`empty_message`, `message_too_long`,
    /// `thread_not_found`, `dutiva_brain`); another product or language.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
    ) -> Result<AssistantTurn, Failure> {
        Ok(self.0.assistant_turn(thread_id.as_deref(), &text, &lang)?)
    }
    /// Files a device model's whole reply, kept on this device only.
    /// # Errors
    /// `Rejected` (`thread_not_found`), `Server` (`local_empty`); a vault
    /// write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_answer(
        &self,
        thread_id: String,
        message_id: String,
        reply: String,
    ) -> Result<AssistantReply, Failure> {
        Ok(self.0.assistant_answer(&thread_id, &message_id, &reply)?)
    }
    /// A turn with the person's own model, streamed: `turn`, the reply's
    /// pieces as the model writes them, then `done` with the reply as
    /// filed. A crisis turn ends after `turn` and reaches no model.
    /// Cancelling the stream stops it; what arrived is filed.
    /// # Errors
    /// `Rejected` (`not_own_brain`, `empty_message`, `thread_not_found`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing`), `Server`.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_own_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        sink: StreamSink<AssistantEvent>,
    ) -> Result<(), Failure> {
        self.0
            .assistant_own_send(thread_id.as_deref(), &text, &lang, &mut |e| {
                sink.add(assistant_event(e)).is_ok()
            })?;
        Ok(())
    }
    /// Takes back the person's words (the model could not answer); returns
    /// them.
    /// # Errors
    /// `InvalidMessage` for words not in that thread; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_take_back(
        &self,
        thread_id: String,
        message_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.assistant_take_back(&thread_id, &message_id)?)
    }
    /// What a local model proposed in one conversation, oldest first.
    /// # Errors
    /// A vault read.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_proposals(&self, thread_id: String) -> Result<Vec<LocalProposal>, Failure> {
        Ok(self.0.assistant_proposals(&thread_id)?)
    }
    /// A one-off ask for a model on this device (`greeting`, `letter` on
    /// `today`): its lines, or none when there is nothing to ask.
    /// # Errors
    /// `InvalidMessage` for an unknown ask, language or day.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_ask(
        &self,
        kind: String,
        lang: String,
        today: String,
    ) -> Result<Vec<ChatLine>, Failure> {
        Ok(self.0.assistant_ask(&kind, &lang, &today)?)
    }
    /// Files a device model's answer to a one-off ask: the greeting's line,
    /// or the letter, kept.
    /// # Errors
    /// As `assistant_ask`; a vault write.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn assistant_asked(
        &self,
        kind: String,
        lang: String,
        today: String,
        reply: String,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.assistant_asked(&kind, &lang, &today, &reply)?)
    }
    /// A copy of everything the member owns, as JSON.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn export_data(&self) -> Result<String, Failure> {
        Ok(self.0.export_data()?)
    }
    /// Erases the account on the server, then forgets this device's copy.
    #[cfg(any(feature = "invest", feature = "wellness"))]
    pub fn delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.delete_account()?)
    }

    pub fn last_sync_at(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.last_sync_at()?)
    }

    /// Whether Dutiva cloud AI answers on this build.
    pub fn cloud_ai_on(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_on())
    }

    /// The check-in for `day` (`YYYY-MM-DD`), if there is one.
    #[cfg(feature = "wellness")]
    pub fn checkin(&self, day: String) -> Result<Option<Checkin>, Failure> {
        Ok(self.0.checkin(&day)?.map(checkin))
    }
    /// The device's recent check-ins, newest day first.
    #[cfg(feature = "wellness")]
    pub fn recent_checkins(&self) -> Result<Vec<Checkin>, Failure> {
        Ok(self.0.recent_checkins()?.into_iter().map(checkin).collect())
    }
    /// Saves `day`'s check-in, replacing its mood, energy, sensory load, note and who may read it.
    #[cfg(feature = "wellness")]
    pub fn save_checkin(
        &self,
        day: String,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<String>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.save_checkin(
            &day,
            mood,
            energy,
            note.as_deref(),
            sensory_load,
            mira_reads,
        )?))
    }
    /// The guided-exercise catalogue.
    #[cfg(feature = "wellness")]
    pub fn exercises(&self) -> Result<Vec<Exercise>, Failure> {
        Ok(self.0.exercises()?.into_iter().map(exercise).collect())
    }
    /// Starts a run of an exercise; returns its id.
    #[cfg(feature = "wellness")]
    pub fn start_exercise(
        &self,
        exercise_id: String,
        proposed_by_mira: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.start_exercise(&exercise_id, proposed_by_mira)?)
    }
    /// Finishes a run, keeping what the member wrote.
    #[cfg(feature = "wellness")]
    pub fn finish_exercise(
        &self,
        run_id: String,
        answers: Vec<ExerciseAnswer>,
        closing: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .finish_exercise(&run_id, &answers, closing.as_deref())?)
    }
    /// The paths and the member's place on them.
    #[cfg(feature = "wellness")]
    pub fn paths(&self) -> Result<Paths, Failure> {
        Ok(paths_view(self.0.paths()?))
    }
    /// Starts a path (one active at a time); returns the enrolment's id.
    #[cfg(feature = "wellness")]
    pub fn start_path(&self, path_id: String) -> Result<String, Failure> {
        Ok(self.0.start_path(&path_id)?)
    }
    /// Checks or unchecks a step of the active path.
    #[cfg(feature = "wellness")]
    pub fn set_path_step(
        &self,
        enrollment_id: String,
        position: u32,
        done: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.set_path_step(&enrollment_id, position, done)?)
    }
    /// Leaves the active path.
    #[cfg(feature = "wellness")]
    pub fn leave_path(&self, enrollment_id: String) -> Result<(), Failure> {
        Ok(self.0.leave_path(&enrollment_id)?)
    }
    /// Starts an exercise Mira suggested, on the member's yes.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_exercise(
        &self,
        message_id: String,
        index: u32,
    ) -> Result<ExerciseRun, Failure> {
        let (run_id, e) = self.0.keep_mira_exercise(&message_id, index)?;
        Ok(ExerciseRun {
            run_id,
            exercise: exercise(e),
        })
    }
    /// Starts a path Mira suggested, on the member's yes.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_path(&self, message_id: String, index: u32) -> Result<String, Failure> {
        Ok(self.0.keep_mira_path(&message_id, index)?)
    }
    /// The member's handle, standing and rooms.
    #[cfg(feature = "wellness")]
    pub fn community_me(&self) -> Result<CommunityMe, Failure> {
        Ok(self.0.community_me()?)
    }
    /// The rooms, in order.
    #[cfg(feature = "wellness")]
    pub fn spaces(&self) -> Result<Vec<CommunitySpace>, Failure> {
        Ok(self.0.spaces()?.into_iter().map(community_space).collect())
    }
    /// Joins or leaves a room.
    #[cfg(feature = "wellness")]
    pub fn set_space_joined(&self, space_id: String, joined: bool) -> Result<(), Failure> {
        Ok(self.0.set_space_joined(&space_id, joined)?)
    }
    /// A room's threads, 30 at a time.
    /// The server's fixed topic list, in order.
    #[cfg(feature = "wellness")]
    pub fn topic_list(&self) -> Result<Vec<CommunityTopic>, Failure> {
        Ok(self.0.topic_list()?)
    }
    /// The member's topics, oldest first — never sent anywhere.
    #[cfg(feature = "wellness")]
    pub fn topics(&self) -> Result<Vec<TopicView>, Failure> {
        Ok(self.0.topics()?)
    }
    /// The "not interested" keys.
    #[cfg(feature = "wellness")]
    pub fn topic_blocks(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.topic_blocks()?)
    }
    /// Pick a topic (`source` `member` or `mira`).
    #[cfg(feature = "wellness")]
    pub fn add_topic(&self, key: String, source: String) -> Result<(), Failure> {
        Ok(self.0.add_topic(&key, &source)?)
    }
    /// Take a topic off.
    #[cfg(feature = "wellness")]
    pub fn remove_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.remove_topic(&key)?)
    }
    /// "Not interested in this topic".
    #[cfg(feature = "wellness")]
    pub fn block_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.block_topic(&key)?)
    }
    /// Undo a "not interested".
    #[cfg(feature = "wellness")]
    pub fn unblock_topic(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock_topic(&key)?)
    }
    /// For you, ranked on the device.
    #[cfg(feature = "wellness")]
    pub fn for_you(&self) -> Result<Vec<RankedPost>, Failure> {
        Ok(self
            .0
            .for_you()?
            .into_iter()
            .map(|r| RankedPost {
                post: community_post(r.post),
                reason: r.reason,
            })
            .collect())
    }
    /// Today's private moments, in priority order.
    #[cfg(feature = "wellness")]
    pub fn moments(&self, today: String) -> Result<Vec<PrivateMomentView>, Failure> {
        Ok(self
            .0
            .moments(&today)?
            .into_iter()
            .map(private_moment)
            .collect())
    }
    /// For you, whole: ranked posts with private moments woven in.
    #[cfg(feature = "wellness")]
    pub fn for_you_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .for_you_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }
    #[cfg(feature = "wellness")]
    pub fn following_feed(&self, today: String) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .following_feed(&today)?
            .into_iter()
            .map(feed_item)
            .collect())
    }
    /// Following's next older page, thirty posts per tap.
    #[cfg(feature = "wellness")]
    pub fn following_feed_page(
        &self,
        today: String,
        before: Option<String>,
    ) -> Result<Vec<FeedItemView>, Failure> {
        Ok(self
            .0
            .following_feed_page(&today, before.as_deref())?
            .into_iter()
            .map(feed_item)
            .collect())
    }
    /// Today's shared check-in row: the member's own circle first.
    #[cfg(feature = "wellness")]
    pub fn shared_checkins(&self) -> Result<Vec<SharedCheckin>, Failure> {
        Ok(self
            .0
            .shared_checkins()?
            .into_iter()
            .map(shared_checkin)
            .collect())
    }
    /// Marks a circle opened; kept on this device only.
    #[cfg(feature = "wellness")]
    pub fn mark_checkin_opened(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.mark_checkin_opened(&id)?)
    }
    /// Shares today's check-in to the row; the server decides its status.
    #[cfg(feature = "wellness")]
    pub fn share_checkin(
        &self,
        mood: String,
        line: Option<String>,
        lang: String,
    ) -> Result<PostOutcome, Failure> {
        let out = self.0.share_checkin(&mood, line.as_deref(), &lang)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }
    /// Holds a shared check-in, or unholds it.
    #[cfg(feature = "wellness")]
    pub fn set_checkin_held(&self, checkin_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_checkin_held(&checkin_id, held)?)
    }
    /// Takes the member's own shared check-in down.
    #[cfg(feature = "wellness")]
    pub fn take_down_checkin(&self, checkin_id: String) -> Result<(), Failure> {
        Ok(self.0.take_down_checkin(&checkin_id)?)
    }
    /// A handle's profile, with shared milestones and posts.
    #[cfg(feature = "wellness")]
    pub fn profile(&self, handle: String) -> Result<CommunityProfile, Failure> {
        Ok(community_profile(self.0.profile(&handle)?))
    }
    /// Follows a handle, or unfollows it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_following(&self, handle: String, following: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_following(&handle, following)?)
    }
    /// Blocks a handle, or unblocks it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_blocked(&self, handle: String, blocked: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_blocked(&handle, blocked)?)
    }
    /// Shares a vault milestone as its own kind of post.
    #[cfg(feature = "wellness")]
    pub fn share_milestone(
        &self,
        space_id: String,
        milestone_id: String,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
        let out = self
            .0
            .share_milestone(&space_id, &milestone_id, &audience)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }
    /// Saves the profile's one about line; the server moderates it.
    #[cfg(feature = "wellness")]
    pub fn set_about(&self, about: String) -> Result<PostOutcome, Failure> {
        let out = self.0.set_about(&about)?;
        Ok(PostOutcome {
            status: out.status,
            post_id: out.post_id,
            reason: out.reason,
            crisis: out.crisis,
        })
    }
    /// Whether "Private moments in my feed" is on.
    #[cfg(feature = "wellness")]
    pub fn private_moments_on(&self) -> Result<bool, Failure> {
        Ok(self.0.private_moments_on()?)
    }
    /// Turns private moments in the feed on or off.
    #[cfg(feature = "wellness")]
    pub fn set_private_moments_on(&self, on: bool) -> Result<(), Failure> {
        Ok(self.0.set_private_moments_on(on)?)
    }
    /// The milestones the member marked in Story, newest first.
    #[cfg(feature = "wellness")]
    pub fn milestones(&self) -> Result<Vec<MilestoneView>, Failure> {
        Ok(self.0.milestones()?)
    }
    /// Marks a milestone: the member's words and the day they chose.
    #[cfg(feature = "wellness")]
    pub fn mark_milestone(&self, text: String, day: String) -> Result<String, Failure> {
        Ok(self.0.mark_milestone(&text, &day)?)
    }
    /// Takes a milestone mark off.
    #[cfg(feature = "wellness")]
    pub fn unmark_milestone(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.unmark_milestone(&id)?)
    }
    /// Notes the milestone became a post.
    #[cfg(feature = "wellness")]
    pub fn milestone_shared(&self, id: String, post_id: String) -> Result<(), Failure> {
        Ok(self.0.milestone_shared(&id, &post_id)?)
    }
    /// Holds a post, or unholds it — the feed's one gesture.
    #[cfg(feature = "wellness")]
    pub fn set_post_held(&self, post_id: String, held: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_held(&post_id, held)?)
    }
    /// Saves a post to the private shelf, or takes it off.
    #[cfg(feature = "wellness")]
    pub fn set_post_saved(&self, post_id: String, saved: bool) -> Result<(), Failure> {
        Ok(self.0.set_post_saved(&post_id, saved)?)
    }
    /// The shelf: saved posts, newest save first.
    #[cfg(feature = "wellness")]
    pub fn saved_posts(&self) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .saved_posts()?
            .into_iter()
            .map(community_post)
            .collect())
    }
    /// Muted handles, on the device.
    #[cfg(feature = "wellness")]
    pub fn muted_handles(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.muted_handles()?)
    }
    /// Mutes a handle, or unmutes it. Quiet — they are never told.
    #[cfg(feature = "wellness")]
    pub fn set_handle_muted(&self, handle: String, muted: bool) -> Result<(), Failure> {
        Ok(self.0.set_handle_muted(&handle, muted)?)
    }
    #[cfg(feature = "wellness")]
    pub fn threads(
        &self,
        space_id: String,
        before: Option<String>,
    ) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .threads(&space_id, before.as_deref())?
            .into_iter()
            .map(community_post)
            .collect())
    }
    /// A thread with its replies.
    #[cfg(feature = "wellness")]
    pub fn thread(&self, post_id: String) -> Result<CommunityThread, Failure> {
        let (first, replies) = self.0.thread(&post_id)?;
        Ok(CommunityThread {
            first: community_post(first),
            replies: replies.into_iter().map(community_post).collect(),
        })
    }
    /// Chooses the member's handle.
    #[cfg(feature = "wellness")]
    pub fn create_handle(&self, handle: String) -> Result<(), Failure> {
        Ok(self.0.create_handle(&handle)?)
    }
    /// Posts or replies; the server decides what happens to it.
    #[cfg(feature = "wellness")]
    pub fn post(
        &self,
        space_id: String,
        parent_id: Option<String>,
        body: String,
        media_path: Option<String>,
        audience: String,
    ) -> Result<PostOutcome, Failure> {
        let o = self.0.post(
            &space_id,
            parent_id.as_deref(),
            &body,
            media_path.as_deref(),
            &audience,
        )?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Published posts in a room containing the words (two characters or more).
    #[cfg(feature = "wellness")]
    pub fn search_room(
        &self,
        space_id: String,
        query: String,
    ) -> Result<Vec<CommunityPost>, Failure> {
        Ok(self
            .0
            .search_room(&space_id, &query)?
            .into_iter()
            .map(community_post)
            .collect())
    }
    /// Shares a check-in's note to the public square; the server decides it.
    #[cfg(feature = "wellness")]
    pub fn share_to_square(&self, note: String) -> Result<PostOutcome, Failure> {
        let o = self.0.share_to_square(&note)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Changes the words of the member's own post; the server decides again.
    #[cfg(feature = "wellness")]
    pub fn edit_post(&self, post_id: String, body: String) -> Result<PostOutcome, Failure> {
        let o = self.0.edit_post(&post_id, &body)?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Asks a person to look again (`post`, `note` or `request`).
    #[cfg(feature = "wellness")]
    pub fn appeal(&self, kind: String, id: String, note: Option<String>) -> Result<(), Failure> {
        Ok(self.0.appeal(&kind, &id, note.as_deref())?)
    }
    /// The community on Today: the square's newest posts by people, this
    /// week's count, and up to two joined rooms' newest.
    #[cfg(feature = "wellness")]
    pub fn community_pulse(&self) -> Result<CommunityPulse, Failure> {
        let p = self.0.community_pulse()?;
        Ok(CommunityPulse {
            square: p.square.map(community_space),
            posts: p.posts.into_iter().map(community_post).collect(),
            week_count: p.week_count,
            rooms: p
                .rooms
                .into_iter()
                .map(|r| CommunityRoomPulse {
                    space: community_space(r.space),
                    post: community_post(r.post),
                })
                .collect(),
        })
    }
    /// Whether the house bot's posts are hidden ("Bot replies" off).
    #[cfg(feature = "wellness")]
    pub fn hide_bots(&self) -> Result<bool, Failure> {
        Ok(self.0.hide_bots()?)
    }
    /// Hides or shows the house bot's posts (the device keeps it at once).
    #[cfg(feature = "wellness")]
    pub fn set_hide_bots(&self, hidden: bool) -> Result<(), Failure> {
        Ok(self.0.set_hide_bots(hidden)?)
    }
    /// Deletes one of the member's own posts.
    #[cfg(feature = "wellness")]
    pub fn delete_post(&self, post_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_post(&post_id)?)
    }
    /// Reports a post.
    #[cfg(feature = "wellness")]
    pub fn report_post(
        &self,
        post_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.report_post(&post_id, &reason, note.as_deref())?)
    }
    /// The notes inbox.
    #[cfg(feature = "wellness")]
    pub fn notes(&self) -> Result<NotesInbox, Failure> {
        Ok(self.0.notes()?)
    }
    /// A thread's notes, oldest first; older with `before`.
    #[cfg(feature = "wellness")]
    pub fn note_thread(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<NoteThreadView, Failure> {
        Ok(self.0.note_thread(&thread_id, before.as_deref())?)
    }
    /// Asks to write to a post's author.
    #[cfg(feature = "wellness")]
    pub fn request_note(
        &self,
        post_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        let o = self
            .0
            .request_note(&post_id, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Asks to write to a handle directly, from a profile or check-in.
    #[cfg(feature = "wellness")]
    pub fn request_note_to_handle(
        &self,
        handle: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<NoteRequestOutcome, Failure> {
        let o = self
            .0
            .request_note_to_handle(&handle, &body, media_path.as_deref())?;
        Ok(NoteRequestOutcome {
            status: o.status,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Accepts a request (the new thread's id) or lets it go.
    #[cfg(feature = "wellness")]
    pub fn respond_note(
        &self,
        request_id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.respond_note(&request_id, accept)?)
    }
    /// Sends a note; the server decides it.
    #[cfg(feature = "wellness")]
    pub fn send_note(
        &self,
        thread_id: String,
        body: String,
        media_path: Option<String>,
    ) -> Result<PostOutcome, Failure> {
        let o = self.0.send_note(&thread_id, &body, media_path.as_deref())?;
        Ok(PostOutcome {
            status: o.status,
            post_id: o.post_id,
            reason: o.reason,
            crisis: o.crisis,
        })
    }
    /// Blocks the other member in a thread.
    #[cfg(feature = "wellness")]
    pub fn block_in_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.block_in_thread(&thread_id)?)
    }
    /// Unblocks someone, by the inbox's key.
    #[cfg(feature = "wellness")]
    pub fn unblock(&self, key: String) -> Result<(), Failure> {
        Ok(self.0.unblock(&key)?)
    }
    /// Reports a note.
    #[cfg(feature = "wellness")]
    pub fn report_note(
        &self,
        message_id: String,
        reason: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.report_note(&message_id, &reason, note.as_deref())?)
    }
    /// Uploads a photo the member picked (re-encoded, no metadata); its path.
    #[cfg(feature = "wellness")]
    pub fn upload_photo(&self, bytes: Vec<u8>) -> Result<String, Failure> {
        Ok(self.0.upload_photo(&bytes)?)
    }
    /// A link to show a photo, good for an hour.
    #[cfg(feature = "wellness")]
    pub fn photo_url(&self, path: String) -> Result<String, Failure> {
        Ok(self.0.photo_url(&path)?)
    }
    /// The Knowledge Centre's topics (members see published ones only).
    #[cfg(feature = "wellness")]
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>, Failure> {
        Ok(self
            .0
            .knowledge_topics()?
            .into_iter()
            .map(knowledge_topic)
            .collect())
    }
    /// Whether the member is staff (the way to the review desk).
    #[cfg(feature = "wellness")]
    pub fn knowledge_staff(&self) -> Result<bool, Failure> {
        Ok(self.0.knowledge_staff()?)
    }
    /// The review desk (staff only).
    #[cfg(feature = "wellness")]
    pub fn knowledge_review(&self) -> Result<ReviewDesk, Failure> {
        Ok(review_desk(self.0.knowledge_review()?))
    }
    /// Decides one item: approve, publish, send back (with a note), retire.
    #[cfg(feature = "wellness")]
    pub fn review_knowledge_item(
        &self,
        kind: String,
        key: String,
        action: String,
        note: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .review_knowledge_item(&kind, &key, &action, note.as_deref())?)
    }
    /// The library's reads in `lang`.
    #[cfg(feature = "wellness")]
    pub fn library_reads(&self, lang: String) -> Result<Vec<LibraryRead>, Failure> {
        Ok(self
            .0
            .library_reads(&lang)?
            .into_iter()
            .map(|x| LibraryRead {
                minutes: dutiva_core::library::read_minutes(&x.body),
                slug: x.slug,
                title: x.title,
                body: x.body,
                source_label: x.source_label,
                source_url: x.source_url,
                theme: x.theme,
                exercise_slug: x.exercise_slug,
            })
            .collect())
    }
    /// The member's field guide.
    #[cfg(feature = "wellness")]
    pub fn guide(&self) -> Result<Guide, Failure> {
        Ok(guide_view(self.0.guide()?))
    }
    /// Adds a line in the member's words; returns its id. `kind` defaults
    /// to the section's first, `mode` (s4 only) to steady.
    #[cfg(feature = "wellness")]
    pub fn add_guide_line(
        &self,
        section: String,
        kind: Option<String>,
        body: String,
        mode: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .add_guide_line(&section, kind.as_deref(), &body, mode.as_deref())?)
    }
    /// Changes a line's words and kind; new words re-affirm it.
    #[cfg(feature = "wellness")]
    pub fn edit_guide_line(&self, id: String, body: String, kind: String) -> Result<(), Failure> {
        Ok(self.0.edit_guide_line(&id, &body, &kind)?)
    }
    /// "Still true?" — yes.
    #[cfg(feature = "wellness")]
    pub fn affirm_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.affirm_guide_line(&id)?)
    }
    /// Points a line at one thing, or at nothing when both are `None`.
    #[cfg(feature = "wellness")]
    pub fn set_guide_line_link(
        &self,
        id: String,
        link_type: Option<String>,
        link_ref: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .set_guide_line_link(&id, link_type.as_deref(), link_ref.as_deref())?)
    }
    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    #[cfg(feature = "wellness")]
    pub fn pair_guide_line(&self, id: String, sign_id: Option<String>) -> Result<(), Failure> {
        Ok(self.0.pair_guide_line(&id, sign_id.as_deref())?)
    }
    /// The glance for the seven days ending `today`.
    #[cfg(feature = "wellness")]
    pub fn glance(&self, today: String) -> Result<Glance, Failure> {
        let g = self.0.glance(&today)?;
        Ok(Glance {
            week: g.week,
            checkins: g.checkins,
            mood_avg_tenths: g.mood_avg_tenths,
            energy_avg_tenths: g.energy_avg_tenths,
            habit_keeps: g
                .habit_keeps
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            keeps: g.keeps,
            empty: g.empty,
            low_days: g.low_days,
            low_kept: g.low_kept,
        })
    }
    /// "Your days": earlier days with a check-in, a habit kept or a journal
    /// entry, and today for its entries; newest first. `offset_minutes` is
    /// the member's offset east of UTC.
    #[cfg(feature = "wellness")]
    pub fn your_days(
        &self,
        today: String,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>, Failure> {
        Ok(self.0.your_days(&today, count, offset_minutes)?)
    }
    /// The journal, newest first.
    #[cfg(feature = "wellness")]
    pub fn journal_entries(&self) -> Result<Vec<JournalEntry>, Failure> {
        Ok(self.0.journal_entries()?)
    }
    /// Writes a private journal entry; its id.
    #[cfg(feature = "wellness")]
    pub fn add_journal_entry(&self, body: String) -> Result<String, Failure> {
        Ok(self.0.add_journal_entry(&body)?)
    }
    /// Replaces an entry's words.
    #[cfg(feature = "wellness")]
    pub fn edit_journal_entry(&self, id: String, body: String) -> Result<(), Failure> {
        Ok(self.0.edit_journal_entry(&id, &body)?)
    }
    /// Lets Mira read an entry, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_journal_entry(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_journal_entry(&id, shared)?)
    }
    /// Deletes an entry.
    #[cfg(feature = "wellness")]
    pub fn delete_journal_entry(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.delete_journal_entry(&id)?)
    }
    /// This week's Sunday letter; on a Sunday with `write`, Mira writes it.
    #[cfg(feature = "wellness")]
    pub fn sunday_letter(
        &self,
        today: String,
        lang: String,
        write: bool,
    ) -> Result<Option<Letter>, Failure> {
        Ok(self.0.sunday_letter(&today, &lang, write)?)
    }
    /// Your record, newest first.
    #[cfg(feature = "wellness")]
    pub fn record_items(&self) -> Result<Vec<RecordItem>, Failure> {
        Ok(self.0.record_items()?)
    }
    /// Adds an item to Your record; its id.
    #[cfg(feature = "wellness")]
    pub fn add_record_item(
        &self,
        kind: String,
        title: String,
        note: Option<String>,
        occurred_on: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .add_record_item(&kind, &title, note.as_deref(), occurred_on.as_deref())?)
    }
    /// Lets Mira read a record item, or takes that back.
    #[cfg(feature = "wellness")]
    pub fn share_record_item(&self, id: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.share_record_item(&id, shared)?)
    }
    /// Removes a record item.
    #[cfg(feature = "wellness")]
    pub fn remove_record_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_record_item(&id)?)
    }
    /// The name on the member's account, if they gave one.
    #[cfg(feature = "wellness")]
    pub fn member_name(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.member_name()?)
    }
    /// What the product's speech service can do.
    #[cfg(feature = "wellness")]
    pub fn voice_caps(&self) -> Result<VoiceCaps, Failure> {
        let c = self.0.voice_caps()?;
        Ok(VoiceCaps {
            stt: c.stt,
            tts: c.tts,
        })
    }
    /// One phrase (16-bit mono PCM at `sample_rate`) to text, through the
    /// product's own service; nothing is kept.
    #[cfg(feature = "wellness")]
    pub fn transcribe(
        &self,
        pcm: Vec<u8>,
        sample_rate: u32,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.transcribe(&pcm, sample_rate, &lang)?)
    }
    /// A text said aloud by the product's own service: the audio.
    #[cfg(feature = "wellness")]
    pub fn synthesize(&self, text: String, lang: String) -> Result<Vec<u8>, Failure> {
        Ok(self.0.synthesize(&text, &lang)?)
    }
    /// How many pages, record items and check-ins Mira may read, on this
    /// device (S7: the count includes check-ins, and a part whose
    /// journey switch is off counts nothing).
    #[cfg(feature = "wellness")]
    pub fn shared_with_mira_count(&self) -> Result<u32, Failure> {
        Ok(self.0.shared_with_mira_count()?)
    }
    /// Stops Mira reading every page, record item and check-in; how many
    /// there were.
    #[cfg(feature = "wellness")]
    pub fn stop_sharing_everything(&self) -> Result<u32, Failure> {
        Ok(self.0.stop_sharing_everything()?)
    }
    /// Which parts of the journey Mira may read (S7).
    #[cfg(feature = "wellness")]
    pub fn journey_privacy(&self) -> Result<JourneyPrivacy, Failure> {
        Ok(journey_privacy(self.0.journey_privacy()?))
    }
    /// Opens or closes one part of the journey to Mira (S7).
    #[cfg(feature = "wellness")]
    pub fn set_journey_privacy(&self, part: String, allowed: bool) -> Result<(), Failure> {
        Ok(self.0.set_journey_privacy(&part, allowed)?)
    }
    /// Whether Mira may use services outside Canada (online).
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_consent(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_consent()?)
    }
    /// Gives or takes back consent to services outside Canada.
    #[cfg(feature = "wellness")]
    pub fn set_cloud_ai_consent(&self, allow: bool) -> Result<(), Failure> {
        Ok(self.0.set_cloud_ai_consent(allow)?)
    }
    /// Makes reviewed knowledge findable by Mira; how many are left.
    #[cfg(feature = "wellness")]
    pub fn index_reviewed_knowledge(&self) -> Result<u32, Failure> {
        Ok(self.0.index_reviewed_knowledge()?)
    }
    /// The member's reminder settings, or the web's defaults.
    #[cfg(feature = "wellness")]
    pub fn reminder_prefs(&self) -> Result<ReminderPrefs, Failure> {
        let p = self.0.reminder_prefs()?;
        Ok(ReminderPrefs {
            checkin: p.checkin,
            habits: p.habits,
            time_local: p.time_local,
            days: p.days,
            quiet_until: p.quiet_until,
        })
    }
    /// Saves the member's reminder settings.
    #[cfg(feature = "wellness")]
    pub fn save_reminder_prefs(&self, prefs: ReminderPrefs) -> Result<(), Failure> {
        Ok(self
            .0
            .save_reminder_prefs(&dutiva_core::reminders::ReminderPrefs {
                checkin: prefs.checkin,
                habits: prefs.habits,
                time_local: prefs.time_local,
                days: prefs.days,
                quiet_until: prefs.quiet_until,
            })?)
    }
    /// Keeps where to reach this browser or device for reminders: its push
    /// endpoint and keys.
    #[cfg(feature = "wellness")]
    pub fn save_push_endpoint(
        &self,
        endpoint: String,
        p256dh: String,
        auth: String,
    ) -> Result<(), Failure> {
        Ok(self.0.save_push_endpoint(&endpoint, &p256dh, &auth)?)
    }
    /// Forgets a push endpoint on the server.
    #[cfg(feature = "wellness")]
    pub fn drop_push_endpoint(&self, endpoint: String) -> Result<(), Failure> {
        Ok(self.0.drop_push_endpoint(&endpoint)?)
    }
    /// Keeps a native device's push address (`apns` or `fcm`), saved
    /// again whenever the OS rotates the token.
    #[cfg(feature = "wellness")]
    pub fn save_device_token(&self, platform: String, token: String) -> Result<(), Failure> {
        Ok(self.0.save_device_token(&platform, &token)?)
    }
    /// Forgets a native device's push address.
    #[cfg(feature = "wellness")]
    pub fn drop_device_token(&self, token: String) -> Result<(), Failure> {
        Ok(self.0.drop_device_token(&token)?)
    }
    /// The member's habits, each ticked or not on `day`.
    #[cfg(feature = "wellness")]
    pub fn habits(&self, day: String) -> Result<Vec<Habit>, Failure> {
        Ok(self.0.habits(&day)?)
    }
    /// Adds a habit; its id.
    #[cfg(feature = "wellness")]
    pub fn add_habit(&self, name: String) -> Result<String, Failure> {
        Ok(self.0.add_habit(&name)?)
    }
    /// Ticks a habit on `day`, or unticks it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_done(&self, id: String, day: String, done: bool) -> Result<(), Failure> {
        Ok(self.0.set_habit_done(&id, &day, done)?)
    }
    /// Sets a habit's low-battery version; empty clears it.
    #[cfg(feature = "wellness")]
    pub fn set_habit_small_version(&self, id: String, text: String) -> Result<(), Failure> {
        Ok(self.0.set_habit_small_version(&id, &text)?)
    }
    /// Removes a habit (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_habit(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_habit(&id)?)
    }
    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    #[cfg(feature = "wellness")]
    pub fn set_guide_line_provider(&self, id: String, include: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_line_provider(&id, include)?)
    }
    /// Keeps a version of the guide as it is now.
    #[cfg(feature = "wellness")]
    pub fn save_guide_version(&self) -> Result<(), Failure> {
        Ok(self.0.save_guide_version()?)
    }
    /// The guide's earlier versions, newest first.
    #[cfg(feature = "wellness")]
    pub fn guide_versions(&self) -> Result<Vec<GuideVersion>, Failure> {
        Ok(self.0.guide_versions()?)
    }
    /// Brings an earlier version back; the result is kept as a new one.
    #[cfg(feature = "wellness")]
    pub fn restore_guide_version(&self, version_id: String) -> Result<(), Failure> {
        Ok(self.0.restore_guide_version(&version_id)?)
    }
    /// What the provider notes hold for the `days` days ending `today`.
    #[cfg(feature = "wellness")]
    pub fn provider_note(&self, today: String, days: u32) -> Result<ProviderNote, Failure> {
        let n = self.0.provider_note(&today, days)?;
        Ok(ProviderNote {
            days: n.days,
            checkins: n.checkins,
            mood_avg_tenths: n.mood_avg_tenths,
            energy_avg_tenths: n.energy_avg_tenths,
            guide_lines: n.guide_lines,
            notes: n
                .notes
                .into_iter()
                .map(|(day, note)| NoteLine { day, note })
                .collect(),
            habits: n
                .habits
                .into_iter()
                .map(|(name, days)| HabitKeep { name, days })
                .collect(),
            record: n.record,
        })
    }
    /// Removes a line (archived).
    #[cfg(feature = "wellness")]
    pub fn remove_guide_line(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.remove_guide_line(&id)?)
    }
    /// Lets Mira read a section, or stops her (never `s6`).
    #[cfg(feature = "wellness")]
    pub fn set_guide_section_shared(&self, section: String, shared: bool) -> Result<(), Failure> {
        Ok(self.0.set_guide_section_shared(&section, shared)?)
    }
    /// The day's mode, as the member picks it (`None` clears it).
    #[cfg(feature = "wellness")]
    pub fn set_day_mode(&self, day: String, mode: Option<String>) -> Result<Checkin, Failure> {
        Ok(checkin(self.0.set_day_mode(&day, mode.as_deref())?))
    }
    /// Adds a line Mira proposed, in the member's final words; returns its id.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_guide_line(
        &self,
        message_id: String,
        index: u32,
        body: String,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_mira_guide_line(&message_id, index, &body)?)
    }
    /// Mira's greeting for the member arriving, or `None`.
    #[cfg(feature = "wellness")]
    pub fn mira_greeting(&self, lang: String) -> Result<Option<String>, Failure> {
        Ok(self.0.mira_greeting(&lang)?)
    }
    /// Mira's reflection on the check-in just saved, or `None`.
    #[cfg(feature = "wellness")]
    pub fn mira_checkin_reflection(
        &self,
        mood: Option<u8>,
        energy: Option<u8>,
        sensory_load: Option<u8>,
        note: String,
        lang: String,
    ) -> Result<Option<String>, Failure> {
        Ok(self
            .0
            .mira_checkin_reflection(mood, energy, sensory_load, &note, &lang)?)
    }
    /// The member's conversation with Mira (the newest, or a new one).
    #[cfg(feature = "wellness")]
    pub fn mira_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_thread()?)
    }
    /// A page of the conversation, oldest first.
    #[cfg(feature = "wellness")]
    pub fn mira_messages(
        &self,
        thread_id: String,
        before: Option<String>,
    ) -> Result<MiraPage, Failure> {
        Ok(self.0.mira_messages(&thread_id, before.as_deref())?)
    }
    /// Sends the member's message; Mira's answer arrives on the stream.
    /// Cancelling the stream stops reading (the server still saves the
    /// reply). A failure arrives as the stream's error.
    #[cfg(feature = "wellness")]
    pub fn mira_send(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        self.0.mira_send(&thread_id, &message, &lang, &mut |e| {
            sink.add(mira_event(e)).is_ok()
        })?;
        Ok(())
    }
    /// Watches `topic` (`space`/`note_thread` with an id, `member`
    /// without): `live` when joined and with each heartbeat, `changed`
    /// when the screen should fetch again, `ended` last. The watch runs on
    /// its own thread; cancelling the stream stops it within a heartbeat.
    #[cfg(feature = "wellness")]
    pub fn live_watch(
        &self,
        topic: String,
        id: Option<String>,
        sink: StreamSink<LiveEvent>,
    ) -> Result<(), Failure> {
        let watch = self.0.live_watch(&topic, id.as_deref())?;
        // In the browser the watch runs here and ends at once (the core
        // has no socket there), so the screen polls (ADR-0008). A browser
        // has no threads to spawn: trying panicked the bridge's worker and
        // left every later call on it unanswered, Mira's sends among them
        // (2026-11-20).
        #[cfg(target_arch = "wasm32")]
        watch.run(&mut |e| sink.add(live_event(e)).is_ok());
        #[cfg(not(target_arch = "wasm32"))]
        std::thread::spawn(move || {
            watch.run(&mut |e| sink.add(live_event(e)).is_ok());
        });
        Ok(())
    }
    /// The member's conversations, most recently active first.
    #[cfg(feature = "wellness")]
    pub fn mira_threads(&self) -> Result<Vec<MiraThreadSummary>, Failure> {
        Ok(self.0.mira_threads()?)
    }
    /// A new conversation (the newest is reused while empty); its id.
    #[cfg(feature = "wellness")]
    pub fn mira_new_thread(&self) -> Result<String, Failure> {
        Ok(self.0.mira_new_thread()?)
    }
    /// Deletes a conversation and its messages.
    #[cfg(feature = "wellness")]
    pub fn delete_mira_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.delete_mira_thread(&thread_id)?)
    }
    /// Takes back the member's message and what followed; its words.
    #[cfg(feature = "wellness")]
    pub fn mira_take_back(&self, thread_id: String, message_id: String) -> Result<String, Failure> {
        Ok(self.0.mira_take_back(&thread_id, &message_id)?)
    }
    /// `helpful` or `unhelpful` on one of Mira's replies.
    #[cfg(feature = "wellness")]
    pub fn mira_feedback(&self, message_id: String, signal: String) -> Result<(), Failure> {
        Ok(self.0.mira_feedback(&message_id, &signal)?)
    }
    /// The member's answers on these replies.
    #[cfg(feature = "wellness")]
    pub fn mira_feedback_for(
        &self,
        message_ids: Vec<String>,
    ) -> Result<Vec<MiraFeedback>, Failure> {
        Ok(self
            .0
            .mira_feedback_for(&message_ids)?
            .into_iter()
            .map(|(message_id, signal)| MiraFeedback { message_id, signal })
            .collect())
    }
    /// As `mira_send`, with one to three photos (re-encoded on the device,
    /// sent with this turn only); the words may be empty.
    #[cfg(feature = "wellness")]
    pub fn mira_send_with_photos(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        sink: StreamSink<MiraEvent>,
    ) -> Result<(), Failure> {
        self.0
            .mira_send_with_photos(&thread_id, &message, &lang, &photos, &mut |e| {
                sink.add(mira_event(e)).is_ok()
            })?;
        Ok(())
    }
    /// Gives a conversation the member's own title; empty resets it.
    #[cfg(feature = "wellness")]
    pub fn rename_mira_thread(&self, thread_id: String, title: String) -> Result<(), Failure> {
        Ok(self.0.rename_mira_thread(&thread_id, &title)?)
    }
    /// The member's own speech provider, if one is kept.
    #[cfg(feature = "wellness")]
    pub fn own_voice(&self) -> Result<Option<OwnVoice>, Failure> {
        Ok(self.0.own_voice()?)
    }
    /// Keeps the member's own provider: `https` anywhere or `http` at a private
    /// address, the models and the voice's name, and their key (`None` keeps
    /// the kept one, empty forgets it). A new address turns both switches off.
    #[cfg(feature = "wellness")]
    pub fn set_own_voice(
        &self,
        url: String,
        key: Option<String>,
        tts_model: String,
        voice: String,
        stt_model: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .set_own_voice(&url, key, &tts_model, &voice, &stt_model)?)
    }
    /// Her voice (`speak`) and her ears (`listen`) on the member's provider.
    #[cfg(feature = "wellness")]
    pub fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<(), Failure> {
        Ok(self.0.set_own_voice_use(speak, listen)?)
    }
    /// Forgets the member's provider, its key and both switches.
    #[cfg(feature = "wellness")]
    pub fn clear_own_voice(&self) -> Result<(), Failure> {
        Ok(self.0.clear_own_voice()?)
    }
    /// The voice the service speaks a call in: `own@1` while the member's
    /// provider speaks, else empty.
    #[cfg(feature = "wellness")]
    pub fn voice_server_voice(&self, lang: String) -> Result<String, Failure> {
        Ok(self.0.voice_server_voice(&lang)?)
    }
    /// What Mira says in the member's voice: one part per sentence, in order.
    #[cfg(feature = "wellness")]
    pub fn own_speech(&self, text: String, lang: String) -> Result<Vec<OwnSpeechPart>, Failure> {
        Ok(self
            .0
            .own_speech(&text, &lang)?
            .into_iter()
            .map(|(track, wav)| OwnSpeechPart { track, wav })
            .collect())
    }
    /// Where the member's own records are kept: `synced` or `device`.
    #[cfg(feature = "wellness")]
    pub fn storage_mode(&self) -> Result<String, Failure> {
        Ok(self.0.storage_mode()?)
    }
    /// Sets where the member's own records are kept. `Rejected`
    /// (`unknown_storage`).
    #[cfg(feature = "wellness")]
    pub fn set_storage_mode(&self, mode: String) -> Result<(), Failure> {
        Ok(self.0.set_storage_mode(&mode)?)
    }
    /// Whether the product's server lets this member use its cloud AI
    /// (invite-only for now, ADR-0011): the server decides.
    #[cfg(feature = "wellness")]
    pub fn cloud_ai_access(&self) -> Result<bool, Failure> {
        Ok(self.0.cloud_ai_access()?)
    }
    /// Holds a crisis turn in the vault before its send is tried
    /// (ADR-0005, decision 3), so the words survive a restart. One per
    /// thread; a new one replaces the old. `InvalidMessage` when the
    /// signal is not a crisis.
    #[cfg(feature = "wellness")]
    pub fn mira_hold_unsent(
        &self,
        thread_id: String,
        message: String,
        lang: String,
        photos: Vec<Vec<u8>>,
        signal: CrisisSignal,
    ) -> Result<(), Failure> {
        Ok(self.0.mira_hold_unsent(
            &thread_id,
            &message,
            &lang,
            &photos,
            dutiva_core::CrisisSignal {
                self_harm: signal.self_harm,
                others: signal.others,
            },
        )?)
    }
    /// The unsent crisis turn the device holds: the thread's, or the
    /// newest held one when none is named. Local — reads before any
    /// network call, so the words and the route come back offline.
    #[cfg(feature = "wellness")]
    pub fn mira_unsent(&self, thread_id: Option<String>) -> Result<Option<MiraUnsent>, Failure> {
        Ok(self.0.mira_unsent(thread_id.as_deref())?)
    }
    /// Forgets the held turn: the send landed, or the member removed it.
    #[cfg(feature = "wellness")]
    pub fn mira_clear_unsent(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.mira_clear_unsent(&thread_id)?)
    }
    /// Sends the held turn when it still needs sending — on the
    /// network's return, a foreground or a backoff, and on the member's
    /// "Send now" (`force`). No double send: a newest page already
    /// holding the words clears the hold instead. Streams like
    /// `mira_send`.
    #[cfg(feature = "wellness")]
    pub fn mira_retry_unsent(
        &self,
        thread_id: String,
        force: bool,
        sink: StreamSink<MiraEvent>,
    ) -> Result<MiraRetry, Failure> {
        Ok(
            match self
                .0
                .mira_retry_unsent(&thread_id, force, &mut |e| sink.add(mira_event(e)).is_ok())?
            {
                dutiva_core::mira::MiraRetry::Sent => MiraRetry::Sent,
                dutiva_core::mira::MiraRetry::Stopped => MiraRetry::Stopped,
                dutiva_core::mira::MiraRetry::AlreadySent => MiraRetry::AlreadySent,
                dutiva_core::mira::MiraRetry::Stale => MiraRetry::Stale,
                dutiva_core::mira::MiraRetry::NotHeld => MiraRetry::NotHeld,
            },
        )
    }
    /// Keeps a memory Mira proposed; returns the memory's id.
    #[cfg(feature = "wellness")]
    pub fn keep_mira_proposal(
        &self,
        message_id: String,
        index: u32,
        device_only: bool,
    ) -> Result<String, Failure> {
        Ok(self.0.keep_mira_proposal(&message_id, index, device_only)?)
    }
    /// Declines a proposal.
    #[cfg(feature = "wellness")]
    pub fn decline_mira_proposal(&self, message_id: String, index: u32) -> Result<(), Failure> {
        Ok(self.0.decline_mira_proposal(&message_id, index)?)
    }
}
