//! Wellness's product implementation context (ADR-0031).
//!
//! It borrows the shared core but exposes only shared store, account,
//! session, memory, sync and assistant services plus Wellness's remote;
//! product rules implement it rather than dereferencing the whole core.

use std::sync::MutexGuard;

#[cfg(any(feature = "journal", feature = "invest"))]
use crate::account::JourneyPrivacy;
use crate::api::{Core, SyncReport};
#[cfg(any(feature = "mira", feature = "tally"))]
use crate::assistant::{AssistantEvent, LocalProposal, OwnModel};
use crate::error::Result;
#[cfg(feature = "memory")]
use crate::memory::{MemoryView, NewMemory};
use crate::remote::Session;
use crate::store::Store;

pub(crate) struct WellnessCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> WellnessCoreRef<'a> {
    pub(crate) fn new(core: &'a Core) -> Self {
        Self {
            core,
            remote: &*core.remote,
        }
    }

    pub(crate) fn db(&self) -> MutexGuard<'_, Store> {
        self.core.db()
    }

    pub(crate) fn fresh_session(&self) -> Result<Session> {
        self.core.fresh_session()
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn thinks_here(&self) -> bool {
        self.core.thinks_here()
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_brain(&self) -> Result<String> {
        self.core.assistant_brain()
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<crate::assistant::AssistantTurn> {
        self.core.assistant_turn(thread_id, text, lang)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_answer(
        &self,
        thread_id: &str,
        message_id: &str,
        reply: &str,
    ) -> Result<crate::assistant::AssistantReply> {
        self.core.assistant_answer(thread_id, message_id, reply)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_ask(
        &self,
        kind: &str,
        lang: &str,
        today: &str,
    ) -> Result<Vec<crate::assistant::ChatLine>> {
        self.core.assistant_ask(kind, lang, today)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_asked(
        &self,
        kind: &str,
        lang: &str,
        today: &str,
        reply: &str,
    ) -> Result<Option<String>> {
        self.core.assistant_asked(kind, lang, today, reply)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn call_own(
        &self,
        lines: &[crate::assistant::ChatLine],
        on_piece: Option<&mut dyn FnMut(&str) -> bool>,
    ) -> Result<String> {
        self.core.call_own(lines, on_piece)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn assistant_context(&self, limit: u32) -> Result<Vec<crate::memory::MemoryView>> {
        self.core.assistant_context(limit)
    }

    pub(crate) fn keep_mira_line(&self, today: &str, line: &str) -> Result<()> {
        self.core.keep_mira_line(today, line)
    }
}

impl Core {
    pub(crate) fn wellness(&self) -> WellnessCoreRef<'_> {
        WellnessCoreRef::new(self)
    }
}

// Shared account, memory, assistant and autonomy services the facade borrows.
impl WellnessCoreRef<'_> {
    pub(crate) fn vault_snapshot(&self) -> Result<Vec<u8>> {
        self.core.vault_snapshot()
    }

    pub(crate) fn request_code(&self, email: &str) -> Result<()> {
        self.core.request_code(email)
    }

    pub(crate) fn verify_code(&self, email: &str, code: &str) -> Result<()> {
        self.core.verify_code(email, code)
    }

    pub(crate) fn accept_link(&self, url: &str) -> Result<()> {
        self.core.accept_link(url)
    }

    pub(crate) fn signed_in_email(&self) -> Result<Option<String>> {
        self.core.signed_in_email()
    }

    pub(crate) fn sign_out(&self) -> Result<()> {
        self.core.sign_out()
    }

    pub(crate) fn sync(&self) -> Result<SyncReport> {
        self.core.sync()
    }

    #[cfg(any(feature = "journal", feature = "invest"))]
    pub(crate) fn export_data(&self) -> Result<String> {
        self.core.export_data()
    }

    #[cfg(any(feature = "journal", feature = "invest"))]
    pub(crate) fn delete_account(&self) -> Result<()> {
        self.core.delete_account()
    }

    pub(crate) fn last_sync_at(&self) -> Result<Option<String>> {
        self.core.last_sync_at()
    }

    pub(crate) fn cloud_ai_on(&self) -> bool {
        self.core.cloud_ai_on()
    }

    #[cfg(feature = "memory")]
    pub(crate) fn memories(&self) -> Result<Vec<MemoryView>> {
        self.core.memories()
    }

    #[cfg(feature = "memory")]
    pub(crate) fn memory(&self, id: &str) -> Result<MemoryView> {
        self.core.memory(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn remember(&self, new: &NewMemory) -> Result<String> {
        self.core.remember(new)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn edit_memory(&self, id: &str, text: &str, kind: &str) -> Result<()> {
        self.core.edit_memory(id, text, kind)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn carry_text(&self, id: &str) -> Result<String> {
        self.core.carry_text(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn keep_carried(&self, text: &str, kind: &str, device_only: bool) -> Result<String> {
        self.core.keep_carried(text, kind, device_only)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn confirm_memory(&self, id: &str) -> Result<()> {
        self.core.confirm_memory(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn decline_memory(&self, id: &str) -> Result<()> {
        self.core.decline_memory(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn set_memory_consent(&self, id: &str, allow: bool) -> Result<()> {
        self.core.set_memory_consent(id, allow)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn retry_memory_sync(&self, id: &str) -> Result<()> {
        self.core.retry_memory_sync(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn revoke_all_memory_consent(&self) -> Result<()> {
        self.core.revoke_all_memory_consent()
    }

    #[cfg(feature = "memory")]
    pub(crate) fn set_memory_device_only(&self, id: &str, device_only: bool) -> Result<String> {
        self.core.set_memory_device_only(id, device_only)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn forget_memory(&self, id: &str) -> Result<()> {
        self.core.forget_memory(id)
    }

    #[cfg(feature = "memory")]
    pub(crate) fn memories_due_for_review(&self) -> Result<Vec<MemoryView>> {
        self.core.memories_due_for_review()
    }

    #[cfg(feature = "memory")]
    pub(crate) fn answer_memory_review(&self, id: &str, still_true: bool) -> Result<()> {
        self.core.answer_memory_review(id, still_true)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn set_assistant_brain(&self, brain: &str) -> Result<()> {
        self.core.set_assistant_brain(brain)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn own_model(&self) -> Result<Option<OwnModel>> {
        self.core.own_model()
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn set_own_model(&self, url: &str, model: &str, key: Option<String>) -> Result<()> {
        self.core.set_own_model(url, model, key)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn clear_own_model(&self, forget_talks: bool) -> Result<()> {
        self.core.clear_own_model(forget_talks)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn own_model_probe(&self, url: &str, key: Option<String>) -> Result<Vec<String>> {
        self.core.own_model_probe(url, key)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_own_send(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        on_event: &mut dyn FnMut(AssistantEvent) -> bool,
    ) -> Result<bool> {
        self.core
            .assistant_own_send(thread_id, text, lang, on_event)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_take_back(&self, thread_id: &str, message_id: &str) -> Result<String> {
        self.core.assistant_take_back(thread_id, message_id)
    }

    #[cfg(any(feature = "mira", feature = "tally"))]
    pub(crate) fn assistant_proposals(&self, thread_id: &str) -> Result<Vec<LocalProposal>> {
        self.core.assistant_proposals(thread_id)
    }

    #[cfg(feature = "journal")]
    pub(crate) fn shared_with_mira_count(&self) -> Result<u32> {
        self.core.shared_with_mira_count()
    }

    #[cfg(feature = "journal")]
    pub(crate) fn stop_sharing_everything(&self) -> Result<u32> {
        self.core.stop_sharing_everything()
    }

    #[cfg(feature = "journal")]
    pub(crate) fn journey_privacy(&self) -> Result<JourneyPrivacy> {
        self.core.journey_privacy()
    }

    #[cfg(feature = "journal")]
    pub(crate) fn set_journey_privacy(&self, part: &str, allowed: bool) -> Result<()> {
        self.core.set_journey_privacy(part, allowed)
    }

    #[cfg(feature = "journal")]
    pub(crate) fn journey_sync_error(&self, part: &str) -> Result<Option<String>> {
        self.core.journey_sync_error(part)
    }

    #[cfg(feature = "journal")]
    pub(crate) fn journey_use_server_part(&self, part: &str) -> Result<()> {
        self.core.journey_use_server_part(part)
    }

    #[cfg(feature = "journal")]
    pub(crate) fn journey_keep_local_part(&self, part: &str) -> Result<()> {
        self.core.journey_keep_local_part(part)
    }

    #[cfg(feature = "journal")]
    pub(crate) fn cloud_ai_consent(&self) -> Result<bool> {
        self.core.cloud_ai_consent()
    }

    #[cfg(feature = "journal")]
    pub(crate) fn set_cloud_ai_consent(&self, on: bool) -> Result<()> {
        self.core.set_cloud_ai_consent(on)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_settings(&self) -> Result<crate::agent::AgentSettings> {
        self.core.agent_settings()
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_set_level(&self, level: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_level(level)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_set_paused(&self, paused: bool) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_paused(paused)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_set_act(
        &self,
        kind: &str,
        on: bool,
    ) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_act(kind, on)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_run(&self) -> Result<crate::agent::AgentRun> {
        self.core.agent_run()
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_ask(&self) -> Result<crate::agent::AgentRun> {
        self.core.agent_ask()
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_proposals(&self) -> Result<Vec<crate::agent::AgentProposal>> {
        self.core.agent_proposals()
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_log(&self, limit: u32) -> Result<Vec<crate::agent::AgentProposal>> {
        self.core.agent_log(limit)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_approve(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_approve(id)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_decline(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_decline(id)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_undo(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_undo(id)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_later(&self, id: &str, days: u32) -> Result<crate::agent::AgentProposal> {
        self.core.agent_later(id, days)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_mute(&self, id: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_mute(id)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_unmute(&self, action: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_unmute(action)
    }

    #[cfg(feature = "agent")]
    pub(crate) fn agent_set_weekly(&self, day: Option<u32>) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_weekly(day)
    }
}
