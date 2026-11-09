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
            "SELECT op_id, cash_kind, amount, note, created_at, state, error FROM outbox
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

    pub(crate) fn op_confirmed(&self, op_id: &str) -> Result<()> {
        self.conn
            .execute("DELETE FROM outbox WHERE op_id = ?1", [op_id])?;
        Ok(())
    }

    pub(crate) fn op_rejected(&self, op_id: &str, code: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE outbox SET state = 'rejected', error = ?2, attempts = attempts + 1
             WHERE op_id = ?1",
            params![op_id, code],
        )?;
        Ok(())
    }

    pub(crate) fn op_attempted(&self, op_id: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE outbox SET attempts = attempts + 1 WHERE op_id = ?1",
            [op_id],
        )?;
        Ok(())
    }

    /// Replaces the server copy in one transaction: a sync either lands
    /// whole or not at all.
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
