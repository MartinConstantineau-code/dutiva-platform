//! Dutiva Invest's owned product facade (ADR-0031).
//!
//! `InvestCore` is the object product adapters hold. The estate's rules stay in
//! the `invest*` modules; this facade exposes Ops plus the shared account,
//! sync, vault and assistant services without exposing another product's core
//! surface.

use std::path::Path;

use crate::api::{Core, SyncReport};
use crate::charter::CharterView;
use crate::charter_draft::CharterDraftView;
use crate::checkups::{CheckupInput, CheckupsView, GoalInput, HistoryEntry, RuleInput, TopicInput};
use crate::error::Result;
use crate::ledger::{AccountView, CashKind, CashTotal, EntryView};
use crate::news::NewsView;
use crate::portfolio::{OvernightItem, PortfolioView, ValueTrend};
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

impl InvestCore {
    /// Opens Dutiva Invest against its Supabase project: the member's
    /// organizations and their estate in a vault of its own.
    ///
    /// # Errors
    /// As [`Core::open`].
    pub fn open(db_path: &Path, key: &[u8; 32], url: &str, anon_key: &str) -> Result<Self> {
        Core::open_supabase(db_path, key, url, anon_key).map(|core| Self { core })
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
    /// `realized-pnl-<year>.csv`), in the holder's calendar year: `now`
    /// with its offset (the device's clock, UTC, when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time; a store failure.
    pub fn realized_csv(&self, now: &str) -> Result<String>;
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
