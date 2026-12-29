//! The cash ledger as the device sees it: the last synced server state plus
//! the member's own entries that have not reached the server yet.
//!
//! The device never computes a server balance. It shows the synced balance
//! and, separately, what is pending; the projected figure is labelled as
//! such in the UI until the server confirms it.

use rusqlite::{OptionalExtension, params};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::money::{parse_cash_amount, parse_server_decimal, to_wire};
use crate::store::Store;

/// The two moves a member can record by hand. Dividends attach to a
/// position and go through their own flow.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CashKind {
    /// Money in.
    Deposit,
    /// Money out.
    Withdrawal,
}

impl CashKind {
    /// The server's name for the kind.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Deposit => "deposit",
            Self::Withdrawal => "withdrawal",
        }
    }

    fn signed(self, amount: Decimal) -> Decimal {
        match self {
            Self::Deposit => amount,
            Self::Withdrawal => -amount,
        }
    }
}

/// One account as the ledger screen shows it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct AccountView {
    /// Server id.
    pub id: String,
    /// Member-given name.
    pub name: String,
    /// `paper`, `live` or `external`.
    pub kind: String,
    /// ISO currency code.
    pub currency: String,
    /// The balance the server last confirmed.
    pub synced_balance: String,
    /// Synced balance plus pending (not rejected) entries.
    pub projected_balance: String,
    /// How many entries are waiting for the server.
    pub pending_count: u32,
}

/// One line of an account's ledger.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct EntryView {
    /// Server id, or the op id for an entry not yet confirmed.
    pub id: String,
    /// `deposit`, `withdrawal` or `dividend`.
    pub kind: String,
    /// Always positive; the kind says which way it moved.
    pub amount: String,
    /// ISO currency code.
    pub currency: String,
    /// Balance after the move, once the server has posted it.
    pub balance_after: Option<String>,
    /// Member's note.
    pub note: Option<String>,
    /// RFC 3339.
    pub created_at: String,
    /// `synced`, `pending` or `rejected`.
    pub state: String,
    /// The server's reason, for a rejected entry.
    pub error: Option<String>,
    /// Pending and never tried: the member can still take it back.
    pub cancellable: bool,
}

/// Cash across every account in one currency. Currencies are never added
/// together: there is no conversion on the device.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct CashTotal {
    /// ISO currency code.
    pub currency: String,
    /// Sum of the synced balances.
    pub synced: String,
    /// Sum of the projected balances.
    pub projected: String,
    /// Pending entries across these accounts.
    pub pending_count: u32,
    /// How many accounts are in this total.
    pub accounts: u32,
}

/// A queued write, as the sync engine sends it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PendingCash {
    /// Idempotency key: the server applies each op id once.
    pub op_id: String,
    /// Target account.
    pub account_id: String,
    /// Direction.
    pub kind: CashKind,
    /// Wire-format amount.
    pub amount: String,
    /// Member's note.
    pub note: Option<String>,
}

impl Store {
    /// Every active account with its synced and projected balances.
    ///
    /// # Errors
    /// Any SQLite failure, or a corrupt stored amount.
    pub fn accounts(&self) -> Result<Vec<AccountView>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, name, kind, base_currency, cash_balance FROM accounts
             WHERE status = 'active' ORDER BY name COLLATE NOCASE",
        )?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get(1)?,
                    r.get(2)?,
                    r.get(3)?,
                    r.get::<_, String>(4)?,
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        rows.into_iter()
            .map(|(id, name, kind, currency, balance)| {
                let synced = parse_server_decimal(&balance)?;
                let (delta, count) = self.pending_delta(&id)?;
                Ok(AccountView {
                    id,
                    name,
                    kind,
                    currency,
                    synced_balance: to_wire(synced),
                    projected_balance: to_wire(synced + delta),
                    pending_count: count,
                })
            })
            .collect()
    }

    /// An account's ledger, newest first: unconfirmed entries on top.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn entries(&self, account_id: &str, limit: u32) -> Result<Vec<EntryView>> {
        let currency = self.account_currency(account_id)?;
        let mut out = Vec::new();
        let mut stmt = self.conn.prepare(
            "SELECT op_id, cash_kind, amount, note, created_at, state, error, attempts FROM outbox
             WHERE account_id = ?1 ORDER BY created_at DESC",
        )?;
        for row in stmt.query_map([account_id], |r| {
            Ok(EntryView {
                id: r.get(0)?,
                kind: r.get(1)?,
                amount: r.get(2)?,
                currency: currency.clone(),
                balance_after: None,
                note: r.get(3)?,
                created_at: r.get(4)?,
                state: r.get(5)?,
                error: r.get(6)?,
                cancellable: r.get::<_, String>(5)? == "pending" && r.get::<_, i64>(7)? == 0,
            })
        })? {
            out.push(row?);
        }
        let mut stmt = self.conn.prepare(
            "SELECT id, kind, amount, currency, balance_after, note, created_at FROM cash_events
             WHERE account_id = ?1 ORDER BY created_at DESC LIMIT ?2",
        )?;
        for row in stmt.query_map(params![account_id, limit], |r| {
            Ok(EntryView {
                id: r.get(0)?,
                kind: r.get(1)?,
                amount: r.get(2)?,
                currency: r.get(3)?,
                balance_after: Some(r.get(4)?),
                note: r.get(5)?,
                created_at: r.get(6)?,
                state: "synced".into(),
                error: None,
                cancellable: false,
            })
        })? {
            out.push(row?);
        }
        Ok(out)
    }

    /// Records a deposit or withdrawal on this device. It shows at once as
    /// pending and reaches the server on the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`], [`CoreError::AccountNotFound`], or
    /// [`CoreError::Overdraft`] when a withdrawal exceeds the projected balance.
    pub fn record_cash(
        &self,
        account_id: &str,
        kind: CashKind,
        amount: &str,
        note: Option<&str>,
    ) -> Result<String> {
        let amount = parse_cash_amount(amount)?;
        let account = self
            .accounts()?
            .into_iter()
            .find(|a| a.id == account_id)
            .ok_or(CoreError::AccountNotFound)?;
        if kind == CashKind::Withdrawal
            && parse_server_decimal(&account.projected_balance)? < amount
        {
            return Err(CoreError::Overdraft);
        }
        let note = note
            .map(str::trim)
            .filter(|n| !n.is_empty())
            .map(|n| truncate(n, 200));
        let op_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO outbox (op_id, op, account_id, cash_kind, amount, note, created_at)
             VALUES (?1, 'record_cash', ?2, ?3, ?4, ?5, ?6)",
            params![
                op_id,
                account_id,
                kind.as_str(),
                to_wire(amount),
                note,
                now_rfc3339()
            ],
        )?;
        Ok(op_id)
    }

    /// Cash per currency across every active account, CAD first, then by
    /// currency code.
    ///
    /// # Errors
    /// Any SQLite failure, or a corrupt stored amount.
    pub fn cash_totals(&self) -> Result<Vec<CashTotal>> {
        let mut by_currency: Vec<(String, Decimal, Decimal, u32, u32)> = Vec::new();
        for a in self.accounts()? {
            let synced = parse_server_decimal(&a.synced_balance)?;
            let projected = parse_server_decimal(&a.projected_balance)?;
            if let Some(t) = by_currency.iter_mut().find(|t| t.0 == a.currency) {
                t.1 += synced;
                t.2 += projected;
                t.3 += a.pending_count;
                t.4 += 1;
            } else {
                by_currency.push((a.currency, synced, projected, a.pending_count, 1));
            }
        }
        by_currency.sort_by(|x, y| (x.0 != "CAD", &x.0).cmp(&(y.0 != "CAD", &y.0)));
        Ok(by_currency
            .into_iter()
            .map(
                |(currency, synced, projected, pending_count, accounts)| CashTotal {
                    currency,
                    synced: to_wire(synced),
                    projected: to_wire(projected),
                    pending_count,
                    accounts,
                },
            )
            .collect())
    }

    /// Takes back an entry that has never left the device. Once a send has
    /// been tried, the server may hold it, so the device refuses.
    ///
    /// # Errors
    /// [`CoreError::AlreadySent`] when the entry is not pending or a send was
    /// tried; any SQLite failure.
    pub fn cancel_pending(&self, op_id: &str) -> Result<()> {
        let removed = self.conn.execute(
            "DELETE FROM outbox WHERE op_id = ?1 AND state = 'pending' AND attempts = 0",
            [op_id],
        )?;
        if removed == 0 {
            return Err(CoreError::AlreadySent);
        }
        Ok(())
    }

    /// Whether an op is still waiting to be sent.
    #[cfg(feature = "sync")]
    pub(crate) fn is_pending(&self, op_id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row(
                "SELECT 1 FROM outbox WHERE op_id = ?1 AND state = 'pending'",
                [op_id],
                |_| Ok(()),
            )
            .optional()?
            .is_some())
    }

    /// Clears a rejected entry once the member has seen why.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn dismiss_rejected(&self, op_id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM outbox WHERE op_id = ?1 AND state = 'rejected'",
            [op_id],
        )?;
        Ok(())
    }

    /// Queued writes in the order the member made them.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub fn pending_ops(&self) -> Result<Vec<PendingCash>> {
        let mut stmt = self.conn.prepare(
            "SELECT op_id, account_id, cash_kind, amount, note FROM outbox
             WHERE state = 'pending' ORDER BY created_at, rowid",
        )?;
        stmt.query_map([], |r| {
            let kind: String = r.get(2)?;
            Ok(PendingCash {
                op_id: r.get(0)?,
                account_id: r.get(1)?,
                kind: if kind == "withdrawal" {
                    CashKind::Withdrawal
                } else {
                    CashKind::Deposit
                },
                amount: r.get(3)?,
                note: r.get(4)?,
            })
        })?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(Into::into)
    }

    #[cfg(feature = "sync")]
    pub(crate) fn op_confirmed(&self, op_id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM outbox WHERE op_id = ?1", [op_id])?;
        Ok(())
    }

    #[cfg(any(test, feature = "sync"))]
    pub(crate) fn op_rejected(&self, op_id: &str, code: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE outbox SET state = 'rejected', error = ?2, attempts = attempts + 1
             WHERE op_id = ?1",
            params![op_id, code],
        )?;
        Ok(())
    }

    #[cfg(any(test, feature = "sync"))]
    pub(crate) fn op_attempted(&self, op_id: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE outbox SET attempts = attempts + 1 WHERE op_id = ?1",
            [op_id],
        )?;
        Ok(())
    }

    /// Replaces the server copy in one transaction: a sync either lands
    /// whole or not at all.
    #[cfg(any(test, feature = "sync", feature = "preview"))]
    pub(crate) fn replace_server_rows(
        &mut self,
        accounts: &[ServerAccount],
        events: &[ServerCashEvent],
    ) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute("DELETE FROM accounts", [])?;
        tx.execute("DELETE FROM cash_events", [])?;
        {
            let mut ins = tx.prepare(
                "INSERT INTO accounts (id, name, kind, base_currency, cash_balance, status)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            )?;
            for a in accounts {
                parse_server_decimal(&a.cash_balance)?;
                ins.execute(params![
                    a.id,
                    a.name,
                    a.kind,
                    a.base_currency,
                    a.cash_balance,
                    a.status
                ])?;
            }
            let mut ins = tx.prepare(
                "INSERT INTO cash_events
                 (id, account_id, kind, amount, currency, balance_after, note, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            )?;
            for e in events {
                ins.execute(params![
                    e.id,
                    e.account_id,
                    e.kind,
                    to_wire(parse_server_decimal(&e.amount)?),
                    e.currency,
                    to_wire(parse_server_decimal(&e.balance_after)?),
                    e.note,
                    e.created_at
                ])?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    fn pending_delta(&self, account_id: &str) -> Result<(Decimal, u32)> {
        let mut stmt = self.conn.prepare(
            "SELECT cash_kind, amount FROM outbox WHERE account_id = ?1 AND state = 'pending'",
        )?;
        let mut delta = Decimal::ZERO;
        let mut count = 0u32;
        for row in stmt.query_map([account_id], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
        })? {
            let (kind, amount) = row?;
            let kind = if kind == "withdrawal" {
                CashKind::Withdrawal
            } else {
                CashKind::Deposit
            };
            delta += kind.signed(parse_server_decimal(&amount)?);
            count += 1;
        }
        Ok((delta, count))
    }

    fn account_currency(&self, account_id: &str) -> Result<String> {
        self.conn
            .query_row(
                "SELECT base_currency FROM accounts WHERE id = ?1",
                [account_id],
                |r| r.get(0),
            )
            .optional()?
            .ok_or(CoreError::AccountNotFound)
    }
}

/// An account row as `PostgREST` returns it (`cash_balance` cast to text).
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct ServerAccount {
    /// Server id.
    pub id: String,
    /// Name.
    pub name: String,
    /// Kind.
    pub kind: String,
    /// Currency.
    pub base_currency: String,
    /// Exact decimal text.
    pub cash_balance: String,
    /// `active` / `archived`.
    pub status: String,
}

/// A cash event row as `PostgREST` returns it (numerics cast to text).
#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
pub struct ServerCashEvent {
    /// Server id.
    pub id: String,
    /// Account.
    pub account_id: String,
    /// `deposit` / `withdrawal` / `dividend`.
    pub kind: String,
    /// Exact decimal text.
    pub amount: String,
    /// Currency.
    pub currency: String,
    /// Exact decimal text.
    pub balance_after: String,
    /// Note.
    pub note: Option<String>,
    /// RFC 3339.
    pub created_at: String,
}

/// The columns a written account comes back with (`cash_balance` as
/// text, so no digit is lost).
#[cfg(feature = "portfolio")]
pub(crate) const ACCOUNT_ROW_SELECT: &str =
    "select=id,name,kind,base_currency,cash_balance::text,status";

/// The longest account name the app keeps.
#[cfg(feature = "portfolio")]
pub const ACCOUNT_NAME_MAX: usize = 80;

/// The kinds an account added on the device can be: one kept at a broker
/// (`external`), whose moves the holder records here, or a practice one
/// (`paper`). A `live` one is a broker link, never made here: Dutiva
/// doesn't move money.
#[cfg(feature = "portfolio")]
const ACCOUNT_KINDS: &[&str] = &["external", "paper"];

/// The currencies an account can keep: those the book converts between.
#[cfg(feature = "portfolio")]
const ACCOUNT_CURRENCIES: &[&str] = &["CAD", "USD"];

#[cfg(feature = "portfolio")]
fn checked_account_name(name: &str) -> Result<String> {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > ACCOUNT_NAME_MAX {
        return Err(CoreError::Rejected("account_name".into()));
    }
    Ok(name.to_owned())
}

#[cfg(feature = "portfolio")]
impl Store {
    /// An account the server just wrote, kept as it answered.
    fn put_account(&self, a: &ServerAccount) -> Result<()> {
        parse_server_decimal(&a.cash_balance)?;
        self.conn.execute(
            "INSERT INTO accounts (id, name, kind, base_currency, cash_balance, status)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT (id) DO UPDATE SET name = excluded.name, kind = excluded.kind,
               base_currency = excluded.base_currency, cash_balance = excluded.cash_balance,
               status = excluded.status",
            params![
                a.id,
                a.name,
                a.kind,
                a.base_currency,
                a.cash_balance,
                a.status
            ],
        )?;
        Ok(())
    }

    fn has_account(&self, id: &str) -> Result<bool> {
        Ok(self
            .conn
            .query_row("SELECT 1 FROM accounts WHERE id = ?1", [id], |_| Ok(()))
            .optional()?
            .is_some())
    }
}

/// Invest's product implementation context (ADR-0031). It borrows the
/// shared core but exposes only shared store/session/sync services and
/// Invest's remote; it never dereferences to the whole crate-private core.
#[cfg(any(feature = "steady", feature = "portfolio"))]
pub(crate) struct InvestCoreRef<'a> {
    core: &'a crate::api::Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

#[cfg(any(feature = "steady", feature = "portfolio"))]
impl<'a> InvestCoreRef<'a> {
    pub(crate) fn new(core: &'a crate::api::Core) -> Self {
        Self {
            core,
            remote: &*core.remote,
        }
    }

    pub(crate) fn db(&self) -> std::sync::MutexGuard<'_, Store> {
        self.core.db()
    }

    pub(crate) fn fresh_session(&self) -> Result<crate::remote::Session> {
        self.core.fresh_session()
    }

    pub(crate) fn renew(&self, session: &crate::remote::Session) -> Result<crate::remote::Session> {
        self.core.renew(session)
    }

    pub(crate) fn sync(&self) -> Result<crate::api::SyncReport> {
        self.core.sync()
    }

    pub(crate) fn sending_now(&self) -> Option<String> {
        self.core.sending_now()
    }

    #[cfg(feature = "tally")]
    pub(crate) fn assistant_brain(&self) -> Result<String> {
        self.core.assistant_brain()
    }

    #[cfg(feature = "tally")]
    pub(crate) fn own_turn(
        &self,
        thread_id: Option<&str>,
        text: &str,
        lang: &str,
    ) -> Result<(
        crate::assistant::AssistantTurn,
        Option<crate::assistant::AssistantReply>,
    )> {
        self.core.own_turn(thread_id, text, lang)
    }
}

#[cfg(any(feature = "steady", feature = "portfolio"))]
impl crate::api::Core {
    pub(crate) fn invest(&self) -> InvestCoreRef<'_> {
        InvestCoreRef::new(self)
    }
}

#[cfg(feature = "portfolio")]
impl InvestCoreRef<'_> {
    fn accounts_online<T>(&self, call: impl Fn(&str, &str) -> Result<T>) -> Result<T> {
        if self.remote.domain() != "invest" {
            return Err(CoreError::InvalidMessage);
        }
        let session = self.fresh_session()?;
        match call(&session.access_token, &session.user_id) {
            Err(CoreError::SignedOut) => {
                let s = self.renew(&session)?;
                call(&s.access_token, &s.user_id)
            }
            other => other,
        }
    }

    /// Accounts with synced and projected balances.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn accounts(&self) -> Result<Vec<AccountView>> {
        self.db().accounts()
    }

    /// One account's ledger, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn entries(&self, account_id: &str) -> Result<Vec<EntryView>> {
        self.db().entries(account_id, crate::api::EVENTS_KEPT)
    }

    /// Records a deposit or withdrawal; it is pending until the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidAmount`], [`CoreError::Overdraft`], [`CoreError::AccountNotFound`].
    pub(crate) fn record_cash(
        &self,
        account_id: &str,
        kind: CashKind,
        amount: &str,
        note: Option<&str>,
    ) -> Result<String> {
        self.db().record_cash(account_id, kind, amount, note)
    }

    /// Cash per currency across every account; currencies never mix.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn cash_totals(&self) -> Result<Vec<CashTotal>> {
        self.db().cash_totals()
    }

    /// Takes back an entry that has never left the device.
    ///
    /// # Errors
    /// [`CoreError::AlreadySent`] while a sync is sending it, or once a
    /// send has been tried: the server may already hold it.
    pub(crate) fn cancel_pending(&self, op_id: &str) -> Result<()> {
        let db = self.db();
        if self.sending_now().as_deref() == Some(op_id) {
            return Err(CoreError::AlreadySent);
        }
        db.cancel_pending(op_id)
    }

    /// Clears a refused entry after the member has seen why.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn dismiss_rejected(&self, op_id: &str) -> Result<()> {
        self.db().dismiss_rejected(op_id)
    }

    /// Adds an account (Invest): one kept at a broker (`external`), whose
    /// moves the holder records here, or a practice one (`paper`), in
    /// `CAD` or `USD`. It starts with no cash: the server keeps every
    /// balance. Needs a connection; its id comes back.
    ///
    /// # Errors
    /// `Rejected`: `account_name` (blank or over 80 characters),
    /// `invalid_kind`, `invalid_currency`; the online errors.
    pub fn add_account(&self, name: &str, kind: &str, currency: &str) -> Result<String> {
        let name = checked_account_name(name)?;
        if !ACCOUNT_KINDS.contains(&kind) {
            return Err(CoreError::Rejected("invalid_kind".into()));
        }
        let currency = currency.trim().to_uppercase();
        if !ACCOUNT_CURRENCIES.contains(&currency.as_str()) {
            return Err(CoreError::Rejected("invalid_currency".into()));
        }
        let row = self.accounts_online(|token, user| {
            self.remote.put_invest_row(
                token,
                "invest_accounts",
                ACCOUNT_ROW_SELECT,
                &serde_json::json!({
                    "user_id": user,
                    "name": name,
                    "kind": kind,
                    "base_currency": currency,
                }),
            )
        })?;
        let a: ServerAccount =
            serde_json::from_value(row).map_err(|_| CoreError::Server("bad_answer".into()))?;
        self.db().put_account(&a)?;
        Ok(a.id)
    }

    /// Renames an account.
    ///
    /// # Errors
    /// `Rejected`: `account_name`; [`CoreError::AccountNotFound`]; the
    /// online errors.
    pub fn rename_account(&self, id: &str, name: &str) -> Result<()> {
        let name = checked_account_name(name)?;
        if !self.db().has_account(id)? {
            return Err(CoreError::AccountNotFound);
        }
        let row = self.accounts_online(|token, _| {
            self.remote.put_invest_row(
                token,
                "invest_accounts",
                ACCOUNT_ROW_SELECT,
                &serde_json::json!({ "id": id, "name": name }),
            )
        })?;
        let a: ServerAccount =
            serde_json::from_value(row).map_err(|_| CoreError::Server("bad_answer".into()))?;
        self.db().put_account(&a)
    }
}

fn now_rfc3339() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

fn truncate(s: &str, max_chars: usize) -> String {
    s.chars().take(max_chars).collect()
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub(crate) fn book() -> Store {
        let mut s = Store::open_in_memory(&[3; 32]).unwrap();
        s.replace_server_rows(
            &[ServerAccount {
                id: "a1".into(),
                name: "TFSA".into(),
                kind: "external".into(),
                base_currency: "CAD".into(),
                cash_balance: "100.00".into(),
                status: "active".into(),
            }],
            &[ServerCashEvent {
                id: "e1".into(),
                account_id: "a1".into(),
                kind: "deposit".into(),
                amount: "100".into(),
                currency: "CAD".into(),
                balance_after: "100".into(),
                note: None,
                created_at: "2026-11-01T12:00:00Z".into(),
            }],
        )
        .unwrap();
        s
    }

    #[test]
    fn pending_entries_project_without_touching_the_synced_balance() {
        let s = book();
        s.record_cash("a1", CashKind::Deposit, "50", Some("  payday "))
            .unwrap();
        s.record_cash("a1", CashKind::Withdrawal, "20.5", None)
            .unwrap();
        let a = &s.accounts().unwrap()[0];
        assert_eq!(a.synced_balance, "100.00");
        assert_eq!(a.projected_balance, "129.50");
        assert_eq!(a.pending_count, 2);
        let e = s.entries("a1", 50).unwrap();
        assert_eq!(e.len(), 3);
        assert_eq!(e.iter().filter(|x| x.state == "pending").count(), 2);
        assert!(e.iter().any(|x| x.note.as_deref() == Some("payday")));
    }

    #[test]
    fn a_withdrawal_cannot_overdraw_the_projected_balance() {
        let s = book();
        assert!(matches!(
            s.record_cash("a1", CashKind::Withdrawal, "100.01", None),
            Err(CoreError::Overdraft)
        ));
        s.record_cash("a1", CashKind::Withdrawal, "100", None)
            .unwrap();
        assert!(matches!(
            s.record_cash("a1", CashKind::Withdrawal, "0.01", None),
            Err(CoreError::Overdraft)
        ));
    }

    #[test]
    fn unknown_accounts_and_bad_amounts_are_refused() {
        let s = book();
        assert!(matches!(
            s.record_cash("nope", CashKind::Deposit, "5", None),
            Err(CoreError::AccountNotFound)
        ));
        assert!(matches!(
            s.record_cash("a1", CashKind::Deposit, "5.001", None),
            Err(CoreError::InvalidAmount)
        ));
    }

    #[test]
    fn totals_add_up_per_currency_and_never_across() {
        let mut s = Store::open_in_memory(&[3; 32]).unwrap();
        let acct = |id: &str, cur: &str, bal: &str| ServerAccount {
            id: id.into(),
            name: id.into(),
            kind: "external".into(),
            base_currency: cur.into(),
            cash_balance: bal.into(),
            status: "active".into(),
        };
        s.replace_server_rows(
            &[
                acct("u1", "USD", "10.10"),
                acct("c1", "CAD", "0.1"),
                acct("c2", "CAD", "0.2"),
            ],
            &[],
        )
        .unwrap();
        s.record_cash("c2", CashKind::Deposit, "5", None).unwrap();
        let t = s.cash_totals().unwrap();
        assert_eq!(t.len(), 2);
        assert_eq!(
            (
                t[0].currency.as_str(),
                t[0].synced.as_str(),
                t[0].projected.as_str()
            ),
            ("CAD", "0.30", "5.30")
        );
        assert_eq!((t[0].pending_count, t[0].accounts), (1, 2));
        assert_eq!(
            (t[1].currency.as_str(), t[1].synced.as_str()),
            ("USD", "10.10")
        );
    }

    #[test]
    fn only_an_untried_pending_entry_can_be_cancelled() {
        let s = book();
        let op = s.record_cash("a1", CashKind::Deposit, "10", None).unwrap();
        s.cancel_pending(&op).unwrap();
        assert_eq!(s.accounts().unwrap()[0].pending_count, 0);
        assert!(matches!(s.cancel_pending(&op), Err(CoreError::AlreadySent)));

        let tried = s.record_cash("a1", CashKind::Deposit, "10", None).unwrap();
        let fresh = |id: &str| {
            s.entries("a1", 50)
                .unwrap()
                .into_iter()
                .find(|e| e.id == id)
                .unwrap()
                .cancellable
        };
        assert!(fresh(&tried));
        s.op_attempted(&tried).unwrap();
        assert!(!fresh(&tried));
        assert!(!fresh("e1"));
        assert!(matches!(
            s.cancel_pending(&tried),
            Err(CoreError::AlreadySent)
        ));

        let refused = s.record_cash("a1", CashKind::Deposit, "10", None).unwrap();
        s.op_rejected(&refused, "overdraft").unwrap();
        assert!(matches!(
            s.cancel_pending(&refused),
            Err(CoreError::AlreadySent)
        ));
        assert!(matches!(
            s.cancel_pending("e1"),
            Err(CoreError::AlreadySent)
        ));
    }

    #[test]
    fn rejected_entries_stop_counting_and_can_be_dismissed() {
        let s = book();
        let op = s.record_cash("a1", CashKind::Deposit, "10", None).unwrap();
        s.op_rejected(&op, "account_not_found").unwrap();
        assert_eq!(s.accounts().unwrap()[0].pending_count, 0);
        assert_eq!(s.pending_ops().unwrap(), vec![]);
        s.dismiss_rejected(&op).unwrap();
        assert_eq!(s.entries("a1", 50).unwrap().len(), 1);
    }
}
