//! Dutiva Invest's owned product facade (ADR-0031).
//!
//! `InvestCore` is the object product adapters hold. The estate's rules stay in
//! the `invest*` modules; this facade exposes Ops plus the shared account,
//! sync, vault and assistant services without exposing another product's core
//! surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::assistant::{
    AssistantEvent, AssistantReply, AssistantTurn, ChatLine, LocalProposal, OwnModel,
};
use crate::charter::CharterView;
use crate::charter_draft::CharterDraftView;
use crate::checkups::{CheckupInput, CheckupsView, GoalInput, HistoryEntry, RuleInput, TopicInput};
use crate::error::Result;
use crate::ledger::{AccountView, CashKind, CashTotal, EntryView, InvestCoreRef};
use crate::memory::{MemoryView, NewMemory};
use crate::news::NewsView;
use crate::portfolio::{OvernightItem, PortfolioView, ValueTrend};
use crate::row_sync::RejectedRowWrite;
use crate::steady::SteadyView;
use crate::tally::{MessageView, TallySent, TallyView};
use crate::trades::{
    NewPastTrade, NewTrade, RecordTrade, RecurringInput, Shock, StressView, TradeOutcome,
    TradesView,
};

/// Invest's owned product core. Thread-safe; hold one for the app's lifetime.
pub struct InvestCore {
    core: Core,
}

macro_rules! delegate {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl InvestCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding method on [`Core`].
                pub fn $name(&self $(, $arg: $ty)*) -> $ret {
                    self.core.$name($($arg),*)
                }
            )*
        }
    };
}

macro_rules! delegate_product {
    ($($(#[$meta:meta])* pub fn $name:ident(&self $(, $arg:ident : $ty:ty)* $(,)?) -> $ret:ty;)*) => {
        impl InvestCore {
            $(
                $(#[$meta])*
                /// # Errors
                /// As the corresponding crate-private implementation method.
                pub fn $name(&self $(, $arg: $ty)*) -> $ret {
                    self.borrow().$name($($arg),*)
                }
            )*
        }
    };
}

impl InvestCore {
    /// Opens Dutiva Invest against its Supabase project: the member's
    /// organizations and their estate in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_supabase(db_path, key, url, anon_key).map(|core| Self { core })
    }

    /// Invest's preview book: seeded local rows, nobody signed in, no network.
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

    pub(crate) fn borrow(&self) -> InvestCoreRef<'_> {
        InvestCoreRef::new(&self.core)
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
}

delegate_product! {
    pub fn accounts(&self) -> Result<Vec<AccountView>>;
    /// One account's ledger, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub fn entries(&self, account_id: &str) -> Result<Vec<EntryView>>;
    /// Records a deposit or withdrawal; it is pending until the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`], [`CoreError::Overdraft`], [`CoreError::AccountNotFound`].
    pub fn record_cash(
        &self,
        account_id: &str,
        kind: CashKind,
        amount: &str,
        note: Option<&str>,
    ) -> Result<String>;
    /// Cash per currency across every account; currencies never mix.
    ///
    /// # Errors
    /// Any store failure.
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>>;
    /// Takes back an entry that has never left the device.
    ///
    /// # Errors
    /// [`CoreError::AlreadySent`] while a sync is sending it, or once a
    /// send has been tried: the server may already hold it.
    pub fn cancel_pending(&self, op_id: &str) -> Result<()>;
    /// Clears a refused entry after the member has seen why.
    ///
    /// # Errors
    /// Any store failure.
    pub fn dismiss_rejected(&self, op_id: &str) -> Result<()>;
}

delegate_product! {
    /// Today as the steadying rules see it: the day's answer, whether to
    /// ask, whether amounts are hidden, and the two settings.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product; a store
    /// failure.
    pub fn steady(&self, day: &str) -> Result<SteadyView>;
    /// Records how the holder feels about money today (`settled`,
    /// `uneasy`, `anxious`) or that they skipped (`skipped`). Stays on
    /// this device.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day, an unknown feeling or another
    /// product; a store failure.
    pub fn set_money_feeling(&self, day: &str, feeling: &str) -> Result<SteadyView>;
    /// "Show amounts anyway", for this day only.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product; a store
    /// failure.
    pub fn show_amounts_today(&self, day: &str) -> Result<SteadyView>;
    /// The daily check-in on or off, and "Hide dollar amounts".
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<()>;
    /// Deletes every answer on this device; the settings stay.
    ///
    /// # Errors
    /// A store failure.
    pub fn forget_money_feelings(&self) -> Result<()>;
    /// The book marked at the last prices the device read: the total,
    /// holdings and cash, what the holdings cost, and every holding.
    ///
    /// # Errors
    /// A store failure.
    pub fn portfolio(&self) -> Result<PortfolioView>;
    pub fn invest_calls(&self) -> Result<crate::calls::InvestCallsView>;
    pub fn request_invest_ideas(&self) -> Result<()>;
    pub fn save_invest_idea_themes(&self, themes: &[String]) -> Result<()>;
    /// The whole book's value over the last `days` daily checks (2 to
    /// 400), the latest against the one before, and the market index over
    /// the same days.
    ///
    /// # Errors
    /// A store failure.
    pub fn value_trend(&self, days: u32) -> Result<ValueTrend>;
    /// What changed overnight, in `lang` (`en` or `fr`): the daily check's
    /// new insights, at most five.
    ///
    /// # Errors
    /// A store failure.
    pub fn overnight(&self, lang: &str) -> Result<Vec<OvernightItem>>;
    /// Everything Check-ups shows, in `lang` (`en` or `fr`), as of `now`
    /// (RFC 3339; the device's clock when empty): check-ups with their
    /// questions scheduled, goals, topics, alerts, rules, and every
    /// holding by its check-up's state.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, a bad time
    /// or another product; a store failure.
    pub fn checkups(&self, lang: &str, now: &str) -> Result<CheckupsView>;
    /// Answers one business check (`yes`, `no` or `unsure`; "not sure" is
    /// a fine answer). The server keeps it and evaluates the check-up
    /// again; its new status comes back and is kept.
    ///
    /// # Errors
    /// `Rejected`: `invalid_answer`, `check_not_found`, `thesis_not_found`;
    /// the online errors (an answer is never queued: no operation id).
    pub fn answer_check(&self, thesis_id: &str, check_id: &str, answer: &str) -> Result<String>;
    /// Adds a question to a check-up: `break` (a deal-breaker) or `drift`
    /// (an early warning), in the holder's words.
    ///
    /// # Errors
    /// `Rejected`: `check_question` (blank or over 200 characters),
    /// `check_bucket`, `check_max` (eight already), `thesis_not_found`;
    /// the online errors.
    pub fn add_check(&self, thesis_id: &str, question: &str, bucket: &str) -> Result<()>;
    /// Removes a question. Removing one that was reached loosens the
    /// check-up: the server then asks for the reason (`reason`, kept in
    /// the check-up's history), and refuses without one.
    ///
    /// # Errors
    /// `Rejected`: `rewrite_reason_required` (reached; say why),
    /// `check_not_found`, `thesis_not_found`; the online errors.
    pub fn remove_check(
        &self,
        thesis_id: &str,
        check_id: &str,
        reason: Option<&str>,
    ) -> Result<()>;
    pub fn save_checkup(&self, c: &CheckupInput) -> Result<String>;
    /// Writes a business check with how its condition is measured (D17
    /// §5.2): a new one, or a change to one (its id, start day and
    /// answers stay). Changing one that was reached in a way that loosens
    /// it needs `reason` (the server says so: `rewrite_reason_required`).
    ///
    /// # Errors
    /// `Rejected`: `check_question`, `check_bucket`, `check_label`,
    /// `check_driver` (not one of its drivers), `check_metric`,
    /// `check_operator`, `check_threshold`, `check_unit`,
    /// `check_persistence`, `check_source`, `check_max`,
    /// `check_not_found`, `thesis_not_found`, `rewrite_reason_required`;
    /// the online errors.
    pub fn save_check(
        &self,
        thesis_id: &str,
        check: &crate::thesis_spec::CheckInput,
        reason: Option<&str>,
    ) -> Result<()>;
    /// A check-up's history (the server's log of every change, answer
    /// and status move), newest first, in `lang`: up to 25 entries, saves
    /// of the same parts in a row on one day merged. Days follow `now`'s
    /// offset (RFC 3339; UTC when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, a bad time
    /// or another product; `Rejected("thesis_not_found")`; a store
    /// failure.
    pub fn checkup_history(
        &self,
        thesis_id: &str,
        lang: &str,
        now: &str,
    ) -> Result<Vec<HistoryEntry>>;
    pub fn thesis_archetypes(&self) -> Vec<crate::thesis_spec::ArchetypeDefault>;
    /// Writes a goal: a target for the whole portfolio, at least or at
    /// most, by a day or not. A new one, or one whose measure, target or
    /// day changes, reads "Not checked yet" until the daily check
    /// measures it; a new name alone keeps its status.
    ///
    /// # Errors
    /// `Rejected`: `goal_title` (blank or over 200 characters),
    /// `goal_metric`, `goal_op`, `goal_target`, `invalid_date`,
    /// `goal_not_found`; the online errors.
    pub fn save_goal(&self, g: &GoalInput) -> Result<String>;
    /// Deletes a goal.
    ///
    /// # Errors
    /// `Rejected("goal_not_found")`; the online errors.
    pub fn delete_goal(&self, id: &str) -> Result<()>;
    /// Writes a topic: something outside the holdings that could move
    /// them, what it could do, and which holdings it touches (none: the
    /// whole portfolio). Writing it counts as looking at it.
    ///
    /// # Errors
    /// `Rejected`: `topic_theme`, `topic_direction`, `invalid_symbol`,
    /// `topic_symbols` (over 50), `topic_note` (over 200 characters),
    /// `topic_not_found`; the online errors.
    pub fn save_topic(&self, t: &TopicInput) -> Result<String>;
    /// Marks a topic as looked at today.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`; the online errors.
    pub fn review_topic(&self, id: &str) -> Result<()>;
    /// Deletes a topic.
    ///
    /// # Errors
    /// `Rejected("topic_not_found")`; the online errors.
    pub fn delete_topic(&self, id: &str) -> Result<()>;
    /// Deletes a check-up and its questions. Its history stays on the
    /// server.
    ///
    /// # Errors
    /// `Rejected("thesis_not_found")`; the online errors.
    pub fn delete_checkup(&self, id: &str) -> Result<()>;
    /// Writes an alert rule: a new one, or a change to one the app can
    /// change ([`RuleView::editable`]). Each condition fires an alert
    /// when its measure is below, above or between its thresholds, on
    /// the holdings it watches; the server runs it on its cadence.
    ///
    /// # Errors
    /// `Rejected`: `rule_name` (blank or over 200 characters),
    /// `invalid_cadence`, `rule_conditions` (none, or over six),
    /// `rule_metric`, `rule_op`, `rule_value`, `rule_title` (blank or
    /// over 120 characters), `invalid_symbol`, `rule_scope` (nothing to
    /// watch, or over 50 tickers), `rule_not_found`,
    /// `rule_not_editable`; the online errors.
    pub fn save_rule(&self, r: &RuleInput) -> Result<()>;
    /// Turns an alert rule on or off; any rule, the web's too.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`; the online errors.
    pub fn set_rule_enabled(&self, id: &str, enabled: bool) -> Result<()>;
    /// Deletes an alert rule. The alerts it already raised stay.
    ///
    /// # Errors
    /// `Rejected("rule_not_found")`; the online errors.
    pub fn delete_rule(&self, id: &str) -> Result<()>;
    /// Adds an account (Invest): one kept at a broker (`external`), whose
    /// moves the holder records here, or a practice one (`paper`), in
    /// `CAD` or `USD`. It starts with no cash: the server keeps every
    /// balance. Needs a connection; its id comes back.
    ///
    /// # Errors
    /// `Rejected`: `account_name` (blank or over 80 characters),
    /// `invalid_kind`, `invalid_currency`; the online errors.
    pub fn add_account(&self, name: &str, kind: &str, currency: &str) -> Result<String>;
    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected`: `account_name`; [`CoreError::AccountNotFound`]; the
    /// online errors.
    pub fn rename_account(&self, id: &str, name: &str) -> Result<()>;
    /// Triage of one alert: `acknowledged` (seen) or `dismissed` (gone
    /// from the list), or `new` again. The alert's firing stays the
    /// server's.
    ///
    /// # Errors
    /// `Rejected("invalid_status")` for another word; the online errors.
    pub fn set_alert_status(&self, id: &str, status: &str) -> Result<()>;
    /// Everything the Trades screen shows, as of `now` (RFC 3339; the
    /// device's clock when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub fn trades(&self, now: &str) -> Result<TradesView>;
    /// Drafts a trade for the holder to review: nothing happens until they
    /// record it as made. Its id.
    ///
    /// # Errors
    /// `Rejected`: `invalid_side`, `invalid_quantity`, `invalid_price`,
    /// `invalid_mode`, `invalid_order_type`, `limit_price_required`,
    /// `invalid_symbol`, `invalid_asset_class`, `account_not_found`; the
    /// online errors.
    pub fn draft_trade(&self, t: &NewTrade) -> Result<String>;
    /// Approves a draft for later: it waits, approved, until the holder
    /// records it as made or cancels it.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`; the online errors.
    pub fn approve_trade(&self, id: &str) -> Result<()>;
    /// Cancels an open trade.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`; the online errors.
    pub fn cancel_trade(&self, id: &str) -> Result<()>;
    /// "I made this trade": the holder made it at their broker, and the
    /// server records it (`execute-order`), at `price` or the price asked.
    /// A trade the Charter flags comes back asking for a reason, then for
    /// the end of the cooling-off; once done, the book is read again.
    ///
    /// # Errors
    /// `Rejected`: `order_not_found`, `order_not_open`, `invalid_price`,
    /// and the server's own (`fill_price_required`, `insufficient_cash`,
    /// `insufficient_position`, …); the online errors.
    pub fn record_trade(&self, id: &str, r: &RecordTrade) -> Result<TradeOutcome>;
    /// Records a trade already made elsewhere (`import-fill`): filed as a
    /// draft, then filled at `price` on its day. The Charter's gate is
    /// not asked: it was not a decision made now.
    ///
    /// # Errors
    /// `Rejected`: as [`Self::draft_trade`], `invalid_price`,
    /// `invalid_date` (a bad or future day), and the server's own; the
    /// online errors.
    pub fn record_past_trade(&self, t: &NewPastTrade) -> Result<()>;
    /// A dividend paid on a holding (`record-dividend`), into its
    /// account's cash.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`]; `Rejected`: `position_not_found` and
    /// the server's own; the online errors.
    pub fn record_dividend(&self, account_id: &str, symbol: &str, amount: &str) -> Result<()>;
    /// A split on a holding (`record-split`): `ratio` new units for each
    /// one held (`2` for 2-for-1, `0.1` for a 1-for-10 reverse split).
    ///
    /// # Errors
    /// `Rejected`: `invalid_ratio`, `position_not_found` and the server's
    /// own; the online errors.
    pub fn record_split(&self, account_id: &str, symbol: &str, ratio: &str) -> Result<()>;
    /// Row writes the server definitively refused, oldest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn rejected_row_writes(&self) -> Result<Vec<RejectedRowWrite>>;
    /// Dismisses one refused row write after the member has seen it.
    ///
    /// # Errors
    /// `Rejected("row_write_not_found")` when it is not waiting for dismissal;
    /// a store failure.
    pub fn dismiss_rejected_row_write(&self, seq: i64) -> Result<()>;
    /// Adds an instrument to the watchlist.
    ///
    /// # Errors
    /// `Rejected`: `invalid_symbol`, `invalid_asset_class`,
    /// `already_watched`; the online errors.
    pub fn watch(&self, symbol: &str, asset_class: &str) -> Result<()>;
    /// Takes an instrument off the watchlist.
    ///
    /// # Errors
    /// The online errors.
    pub fn unwatch(&self, id: &str) -> Result<()>;
    /// Adds a recurring contribution, or changes one. Changing the amount
    /// or pausing it never moves the next day (a same-day double
    /// contribution); a new day re-anchors the schedule.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`]; `Rejected`: `invalid_cadence`,
    /// `invalid_date`, `account_not_found`; the online errors.
    pub fn save_recurring(&self, r: &RecurringInput) -> Result<()>;
    /// Stops a recurring contribution.
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_recurring(&self, id: &str) -> Result<()>;
    /// "What if prices moved?": the book under `shocks`, on the device's
    /// copy, beside the book as it is. Nothing is sent or kept.
    ///
    /// # Errors
    /// `Rejected("invalid_shock")`: none, more than twenty, a bad ticker
    /// or a move past ±1000 %; a store failure.
    pub fn stress(&self, shocks: &[Shock]) -> Result<StressView>;
    /// Keeps a "what if" by name, to run again.
    ///
    /// # Errors
    /// `Rejected`: `scenario_name` (blank or over 80 characters),
    /// `invalid_shock`; the online errors.
    pub fn save_scenario(&self, name: &str, shocks: &[Shock]) -> Result<()>;
    /// Forgets a saved "what if".
    ///
    /// # Errors
    /// The online errors.
    pub fn delete_scenario(&self, id: &str) -> Result<()>;
    /// This year's realized gains on sales as CSV text (the web's
    /// `realized-pnl-<year>.csv`), in the calendar year of `zone`: empty uses
    /// the device's current IANA zone, anything else must name an IANA zone —
    /// the member's explicit choice at export time, never stored. `now`
    /// supplies the instant (the device's clock, or the current UTC instant
    /// when empty); its numeric offset does not override the export zone.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or an unknown or
    /// unavailable time zone; a store failure.
    pub fn realized_csv(&self, now: &str, zone: &str) -> Result<String>;
    /// The Charter as of `now` (RFC 3339; the device's clock when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub fn charter(&self, now: &str) -> Result<CharterView>;
    /// Signs the draft with the holder's `name` (`sign-charter`); from the
    /// second version on, `reason` says what changed and why (twenty words
    /// at least). A risk edit made while markets are down waits seven days
    /// before it takes effect; the server decides.
    ///
    /// # Errors
    /// `Rejected`: `draft_not_found`, `name_required`, `reason_required`,
    /// the server's own (`charter_not_ready`, `charter_waiting`); the
    /// online errors.
    pub fn sign_charter(&self, draft_id: &str, name: &str, reason: Option<&str>) -> Result<()>;
    /// Signs the draft as the annual review (`sign-charter` with
    /// `review`): every falsification test answered `held`, `failed` or
    /// `unclear`. The server sets the next review a year on and logs the
    /// review in the decision log.
    ///
    /// # Errors
    /// `Rejected`: `review_incomplete`, and [`Core::sign_charter`]'s.
    pub fn sign_charter_review(
        &self,
        draft_id: &str,
        name: &str,
        reason: Option<&str>,
        answers: &[(String, String)],
    ) -> Result<()>;
    /// Confirms a risk edit once its wait is over (`confirm-charter`).
    ///
    /// # Errors
    /// `Rejected`: `nothing_waiting`, `still_waiting`; the online errors.
    pub fn confirm_charter(&self, id: &str) -> Result<()>;
    /// Drops a risk edit still waiting: the version in force stays
    /// (`withdraw-charter`).
    ///
    /// # Errors
    /// `Rejected`: `nothing_waiting`; the online errors.
    pub fn withdraw_charter(&self, id: &str) -> Result<()>;
    /// How a logged decision went: `as_expected`, `partly` or
    /// `not_as_expected`, with an optional note (`answer-decision`).
    ///
    /// # Errors
    /// `Rejected`: `bad_outcome`, `decision_not_found`,
    /// `decision_not_due`, `decision_answered`; the online errors.
    pub fn answer_decision(&self, id: &str, outcome: &str, note: Option<&str>) -> Result<()>;
    /// The draft as of `now` (RFC 3339 with the holder's offset; the
    /// device's clock when empty); none when there is no draft.
    ///
    /// # Errors
    /// `InvalidMessage` for another product or a bad time; a store
    /// failure.
    pub fn charter_draft(&self, now: &str) -> Result<Option<CharterDraftView>>;
    /// Starts a draft on the server: from the Charter in force when there
    /// is one, else blank with the spec's defaults. A draft that already
    /// exists is returned as it is.
    ///
    /// # Errors
    /// The online errors; a store failure.
    pub fn start_charter_draft(&self, now: &str) -> Result<CharterDraftView>;
    /// One edit to the draft, on this device at once (`set` a field at
    /// `path`, `add` to or `remove` from a list, move a waterfall step
    /// `up` or `down`). Sent with [`Core::save_charter_draft`].
    ///
    /// # Errors
    /// `Rejected`: `no_draft`, `unknown_field`, `unknown_list`,
    /// `unknown_edit`, `bad_number`, `bad_date`, `bad_time`,
    /// `bad_choice`; a store failure.
    pub fn edit_charter_draft(
        &self,
        op: &str,
        path: &str,
        value: &str,
        now: &str,
    ) -> Result<CharterDraftView>;
    /// Sends the draft's unsent changes to the server. Nothing to send is
    /// fine.
    ///
    /// # Errors
    /// The online errors; the changes stay on the device for the next
    /// try.
    pub fn save_charter_draft(&self) -> Result<()>;
    /// Deletes the draft on the server; the Charter in force stays.
    ///
    /// # Errors
    /// `Rejected("no_draft")`; the online errors.
    pub fn discard_charter_draft(&self) -> Result<()>;
    /// Accepts the server's current draft state, dropping this device's
    /// unsent working copy only after the server has been read.
    ///
    /// # Errors
    /// The online errors; a store failure; `Rejected("sync_conflict")` when
    /// a newer local edit arrived while the server was being read.
    pub fn accept_server_charter_draft(&self) -> Result<()>;
}

delegate_product! {
    /// Tally interviews the holder on one article of their Charter draft
    /// (`a1` to `a10`; `invest-ai` `chat` with `mode: "interview"`). Each
    /// clause she proposes waits in the review inbox; accepting it writes
    /// it into the draft. The interview is Dutiva's server's: on this
    /// device or the holder's own model it is refused.
    ///
    /// # Errors
    /// `Rejected`: `unknown_article`, `interview_on_server` (Tally thinks
    /// elsewhere), `no_draft`, and [`Core::tally_send`]'s.
    pub fn tally_interview(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
        article: &str,
    ) -> Result<TallySent>;
}

delegate_product! {
    /// Headlines for Today (`symbol` empty) or for one holding, as of
    /// `now` (RFC 3339 with the holder's offset, so "today" is theirs;
    /// the device's clock when empty). `expanded` shows a holding's
    /// rows past the first ones (Today never grows).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub fn news(&self, symbol: &str, now: &str, expanded: bool) -> Result<NewsView>;
    /// Hides a publisher's headlines everywhere the holder reads them
    /// (`invest_news_source_mutes`). Muting one already muted is fine.
    ///
    /// # Errors
    /// `Rejected("source_required")` for an empty name; another product;
    /// the online errors.
    pub fn mute_news_source(&self, source: &str) -> Result<()>;
    /// Shows a muted publisher's headlines again.
    ///
    /// # Errors
    /// Another product; the online errors.
    pub fn unmute_news_source(&self, source: &str) -> Result<()>;
    /// Shows or hides hard-paywalled sources, on this device only.
    ///
    /// # Errors
    /// Another product; a store failure.
    pub fn set_show_paywalled(&self, show: bool) -> Result<()>;
}

delegate_product! {
    /// Tally's tab in `lang` (`en` or `fr`): conversations and the review
    /// inbox.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another language or product; a
    /// store failure.
    pub fn tally(&self, lang: &str) -> Result<TallyView>;
    /// One conversation's messages, oldest first, in `lang`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another language or product; a
    /// store failure.
    pub fn tally_messages(&self, thread_id: &str, lang: &str) -> Result<Vec<MessageView>>;
    /// Sends a message to Tally, in `thread_id` or a new conversation,
    /// asked in `lang` (`en` or `fr`). The core's `crisis_signal` runs
    /// first: a crisis turn is never sent (`kind` `crisis`, no thread),
    /// and the app shows the fixed words and the 9-8-8 route. Otherwise
    /// the turn goes where Tally thinks ([`Core::assistant_brain`]): to
    /// `invest-ai` `chat`, whose thread is then read again, or to the
    /// holder's own model, kept on this device (ADR-0015). A thread kept
    /// on this device always stays there.
    ///
    /// # Errors
    /// `Rejected`: `empty_message`, `message_too_long`, `thread_not_found`,
    /// `rate_limited`, `no_provider` and the server's own; `device_brain`
    /// when a device model must answer (the app runs it:
    /// `assistant_turn`, `assistant_answer`); `no_own_model`,
    /// `needs_key`, `own_model_unreachable`, `own_model_missing` for the
    /// holder's own; the online errors. A failed turn is never sent again
    /// on its own.
    pub fn tally_send(&self, thread_id: Option<&str>, text: &str, lang: &str) -> Result<TallySent>;
    /// What the holder thinks of one of Tally's answers: `helpful`,
    /// `incorrect`, `unclear` or `risky`.
    ///
    /// # Errors
    /// `Rejected`: `unknown_reaction`, `message_not_found`; the online
    /// errors.
    pub fn tally_react(&self, thread_id: &str, message_id: &str, event: &str) -> Result<()>;
    /// Takes back the proposals one of Tally's answers filed
    /// (`undo-chat-action`).
    ///
    /// # Errors
    /// `Rejected`: `message_not_found`, `already_undone`; the online
    /// errors.
    pub fn tally_undo(&self, thread_id: &str, message_id: &str) -> Result<()>;
    /// Accepts a proposal from the review inbox (`accept-suggestion`):
    /// the server applies it, then the book is read again.
    ///
    /// # Errors
    /// `Rejected`: `suggestion_not_found` and the server's own refusals
    /// (a conflict, a Charter flag); the online errors.
    pub fn accept_suggestion(&self, id: &str) -> Result<()>;
    /// Dismisses a proposal: it leaves the inbox; nothing applies.
    ///
    /// # Errors
    /// The online errors.
    pub fn dismiss_suggestion(&self, id: &str) -> Result<()>;
    /// Whether Tally can answer now (`model-status`): false when no
    /// provider is serving or the holder's allowance is spent.
    ///
    /// # Errors
    /// The online errors.
    pub fn tally_available(&self) -> Result<bool>;

}

delegate! {
    /// The person's say on one proposal. Keeping a fact writes it as a
    /// memory they keep now (confirmed, synced, readable by the assistant,
    /// its provenance the conversation). Keeping a symbol only marks it:
    /// the app adds it through the watchlist, whose server checks it.
    /// Dismissing applies nothing.
    ///
    /// # Errors
    /// `Rejected`: `proposal_not_found`, `proposal_settled`; a memory's
    /// own refusals; a vault write.
    pub fn settle_assistant_proposal(
        &self,
        message_id: &str,
        index: u32,
        keep: bool,
    ) -> Result<()>;
    /// Forgets one conversation kept on this device.
    ///
    /// # Errors
    /// `Rejected` `thread_not_found` for a thread not kept here; a vault
    /// write.
    pub fn forget_assistant_thread(&self, thread_id: &str) -> Result<()>;
}

impl InvestCore {
    /// Words in a reason, as the server counts them.
    #[must_use]
    pub fn reason_words(&self, text: &str) -> u32 {
        crate::trades::reason_words(text)
    }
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
