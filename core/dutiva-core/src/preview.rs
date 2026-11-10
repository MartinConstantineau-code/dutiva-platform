//! A self-contained book for previews, demos and binding checks: an
//! encrypted in-memory store seeded with two sample accounts, and a backend
//! that is always offline. Every local rule (recording, overdraft, pending,
//! cancelling, totals) runs for real; nothing reaches a network.
//!
//! Native clients use it for design previews (`SwiftUI`, Compose) and the
//! binding tests use it to call the real core with no server.

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
use crate::remote::{Remote, Session};
use crate::store::Store;

/// A backend with no network: every call is [`CoreError::Offline`].
struct Offline;

impl Remote for Offline {
    fn request_code(&self, _: &str) -> Result<()> {
        Err(CoreError::Offline)
    }
    fn verify_code(&self, _: &str, _: &str) -> Result<Session> {
        Err(CoreError::Offline)
    }
    fn refresh(&self, _: &str) -> Result<Session> {
        Err(CoreError::Offline)
    }
    fn record_cash(&self, _: &str, _: &PendingCash) -> Result<()> {
        Err(CoreError::Offline)
    }
    fn fetch_accounts(&self, _: &str) -> Result<Vec<ServerAccount>> {
        Err(CoreError::Offline)
    }
    fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<ServerCashEvent>> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "memory")]
    fn push_memory(&self, _: &str, _: &crate::memory::MemoryOp) -> Result<()> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        _: &str,
        _: Option<&str>,
        _: Option<&str>,
        _: u32,
    ) -> Result<Vec<crate::memory::ServerMemory>> {
        Err(CoreError::Offline)
    }
}

impl Core {
    /// The preview book: two CAD accounts (RRSP 250.00, TFSA 1 000.00) with
    /// a short history, nobody signed in, no network.
    ///
    /// # Errors
    /// Any store failure.
    pub fn open_preview() -> Result<Self> {
        let mut store = Store::open_in_memory(&[0x5a; 32])?;
        let account = |id: &str, name: &str, balance: &str| ServerAccount {
            id: id.into(),
            name: name.into(),
            kind: "external".into(),
            base_currency: "CAD".into(),
            cash_balance: balance.into(),
            status: "active".into(),
        };
        let event = |id: &str, acct: &str, amount: &str, after: &str, at: &str| ServerCashEvent {
            id: id.into(),
            account_id: acct.into(),
            kind: "deposit".into(),
            amount: amount.into(),
            currency: "CAD".into(),
            balance_after: after.into(),
            note: None,
            created_at: at.into(),
        };
        store.replace_server_rows(
            &[
                account("preview-rrsp", "RRSP", "250.00"),
                account("preview-tfsa", "TFSA", "1000.00"),
            ],
            &[
                event(
                    "preview-e2",
                    "preview-tfsa",
                    "400.00",
                    "1000.00",
                    "2026-10-15T15:00:00Z",
                ),
                event(
                    "preview-e1",
                    "preview-tfsa",
                    "600.00",
                    "600.00",
                    "2026-09-15T15:00:00Z",
                ),
                event(
                    "preview-e3",
                    "preview-rrsp",
                    "250.00",
                    "250.00",
                    "2026-09-01T15:00:00Z",
                ),
            ],
        )?;
        Ok(Self::with_store(store, Box::new(Offline)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CashKind;

    #[test]
    fn the_preview_book_runs_every_local_rule_and_stays_offline() {
        let core = Core::open_preview().unwrap();
        let totals = core.cash_totals().unwrap();
        assert_eq!(
            (totals[0].synced.as_str(), totals[0].accounts),
            ("1250.00", 2)
        );
        let op = core
            .record_cash("preview-tfsa", CashKind::Withdrawal, "100", None)
            .unwrap();
        assert_eq!(core.cash_totals().unwrap()[0].projected, "1150.00");
        assert!(matches!(
            core.record_cash("preview-rrsp", CashKind::Withdrawal, "250.01", None),
            Err(CoreError::Overdraft)
        ));
        core.cancel_pending(&op).unwrap();
        assert!(core.signed_in_email().unwrap().is_none());
        assert!(matches!(core.sync(), Err(CoreError::SignedOut)));
        assert!(matches!(
            core.request_code("m@example.ca"),
            Err(CoreError::Offline)
        ));
    }
}
