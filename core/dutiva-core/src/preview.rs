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

/// A backend with no network, for one product: every call is
/// [`CoreError::Offline`].
struct Offline(&'static str);

impl Remote for Offline {
    fn domain(&self) -> &'static str {
        self.0
    }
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
    #[cfg(feature = "portfolio")]
    fn fetch_portfolio(&self, _: &str, _: u32) -> Result<crate::portfolio::ServerPortfolio> {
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
    #[cfg(feature = "checkin")]
    fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<()> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "checkin")]
    fn fetch_checkins(&self, _: &str, _: u32) -> Result<Vec<crate::checkin::ServerCheckin>> {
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
        #[cfg(feature = "portfolio")]
        store.replace_portfolio(&preview_portfolio())?;
        Ok(Self::with_store(store, Box::new(Offline("invest"))))
    }

    /// Wellness's preview vault: no ledger, nobody signed in, no network,
    /// and a few sample memories that show every state the Memories list
    /// has: kept (one only on this device, one Mira may not read), a plan
    /// with its review date, one waiting for "still true?", and a draft
    /// Mira proposed.
    ///
    /// # Errors
    /// Any store failure.
    #[cfg(feature = "memory")]
    pub fn open_wellness_preview() -> Result<Self> {
        use crate::NewMemory;
        use crate::memory::ServerMemory;

        let mut store = Store::open_in_memory(&[0x5b; 32])?;
        let typed = |text: &str, kind: &str| NewMemory {
            text: text.into(),
            kind: kind.into(),
            assistant_may_read: true,
            ..NewMemory::default()
        };
        store.remember(
            "wellness",
            &typed("Mornings go better after a short walk.", "fact"),
        )?;
        store.remember(
            "wellness",
            &typed("Off screens by 22:00 on weeknights.", "plan"),
        )?;
        store.remember(
            "wellness",
            &NewMemory {
                device_only: true,
                ..typed("I sleep better with the window open.", "fact")
            },
        )?;
        store.remember(
            "wellness",
            &NewMemory {
                assistant_may_read: false,
                ..typed("Work feels heavier on Mondays.", "fact")
            },
        )?;
        store.remember(
            "wellness",
            &NewMemory {
                review_at: Some("2026-10-01T00:00:00Z".into()),
                ..typed("Sunday calls with my sister help me reset.", "preference")
            },
        )?;
        store.apply_memory_changes(
            "wellness",
            &[ServerMemory {
                id: "preview-draft".into(),
                kind: Some("fact".into()),
                subject_kind: None,
                subject_ref: None,
                text: Some("Evenings with friends leave you rested.".into()),
                source: "model_proposed".into(),
                provenance: serde_json::json!([]),
                assistant_consent_at: None,
                confirmed_at: None,
                review_at: None,
                expires_at: None,
                created_at: "2026-11-09T20:00:00Z".into(),
                updated_at: "2026-11-09T20:00:00Z".into(),
                deleted_at: None,
            }],
        )?;
        Ok(Self::with_store(store, Box::new(Offline("wellness"))))
    }
}

/// The preview's holdings: two ETFs in Canadian dollars and one in US
/// dollars (so a conversion shows), thirty daily values, the index over
/// the same days, and two overnight insights. All sample.
#[cfg(feature = "portfolio")]
fn preview_portfolio() -> crate::portfolio::ServerPortfolio {
    use crate::portfolio::{
        ServerBookMark, ServerFxRate, ServerIndexMark, ServerInsight, ServerPortfolio,
        ServerPosition, ServerPriceMark,
    };
    let held =
        |id: &str, acct: &str, symbol: &str, qty: &str, cost: &str, ccy: &str| ServerPosition {
            id: id.into(),
            account_id: acct.into(),
            asset_class: "etf".into(),
            symbol: symbol.into(),
            quantity: qty.into(),
            avg_cost: cost.into(),
            currency: ccy.into(),
            target_weight_pct: None,
            last_price: None,
        };
    let price = |symbol: &str, name: &str, price: &str, ccy: &str| ServerPriceMark {
        asset_class: "etf".into(),
        symbol: symbol.into(),
        source: "yahoo".into(),
        price: price.into(),
        currency: Some(ccy.into()),
        quote_name: Some(name.into()),
        as_of: "2026-11-20T07:45:00Z".into(),
    };
    let start =
        time::Date::from_calendar_date(2026, time::Month::October, 22).unwrap_or(time::Date::MIN);
    let days = (0..30_i64).map(|i| (i, (start + time::Duration::days(i)).to_string()));
    ServerPortfolio {
        positions: vec![
            held("preview-xeqt", "preview-tfsa", "XEQT.TO", "120", "28.50", "CAD"),
            held("preview-vti", "preview-tfsa", "VTI", "10", "240.00", "USD"),
            held("preview-zag", "preview-rrsp", "ZAG.TO", "200", "14.90", "CAD"),
        ],
        prices: vec![
            price("XEQT.TO", "iShares Core Equity ETF Portfolio", "31.20", "CAD"),
            price("VTI", "Vanguard Total Stock Market ETF", "265.00", "USD"),
            price("ZAG.TO", "BMO Aggregate Bond Index ETF", "14.62", "CAD"),
        ],
        fx: vec![ServerFxRate {
            from_ccy: "USD".into(),
            to_ccy: "CAD".into(),
            rate: "1.40".into(),
            as_of: "2026-11-20T07:45:00Z".into(),
        }],
        // Rising slowly to today's 11 628.00, with a dip every fourth day.
        book: days
            .clone()
            .map(|(i, day)| ServerBookMark {
                mark_date: day,
                value: format!("{}.00", 11_048 + 20 * i - if i % 4 == 2 { 35 } else { 0 }),
                currency: "CAD".into(),
            })
            .collect(),
        index: days
            .map(|(i, day)| ServerIndexMark {
                mark_date: day,
                close: format!("{}.{:02}", (3040 + 3 * i) / 100, (3040 + 3 * i) % 100),
            })
            .collect(),
        overnight: vec![
            ServerInsight {
                id: "preview-i1".into(),
                title: "XEQT.TO did most of the lifting this week (sample)".into(),
                body: Some("iShares Core Equity ETF Portfolio did most of the lifting this week, up 2.1% (sample).".into()),
                title_fr: None,
                body_fr: Some("iShares Core Equity ETF Portfolio a fait l'essentiel de la hausse cette semaine : +2,1 % (exemple).".into()),
                created_at: "2026-11-20T07:45:00Z".into(),
            },
            ServerInsight {
                id: "preview-i2".into(),
                title: "ZAG.TO slipped a little (sample)".into(),
                body: Some("BMO Aggregate Bond Index ETF slipped a little, as bonds do when rates move (sample).".into()),
                title_fr: None,
                body_fr: Some("BMO Aggregate Bond Index ETF a un peu reculé, comme les obligations quand les taux bougent (exemple).".into()),
                created_at: "2026-11-20T07:44:00Z".into(),
            },
        ],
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
        // The sample portfolio adds up to the last daily value.
        #[cfg(feature = "portfolio")]
        {
            let p = core.portfolio().unwrap();
            assert_eq!(p.total.as_deref(), Some("11628.00"));
            assert_eq!(p.holdings.len(), 3);
            let t = core.value_trend(30).unwrap();
            assert_eq!(t.latest.as_deref(), Some("11628.00"));
            assert_eq!(t.points.len(), 30);
            assert!(t.index.is_some());
            assert_eq!(core.overnight("fr").unwrap().len(), 2);
        }
        assert!(core.signed_in_email().unwrap().is_none());
        assert!(matches!(core.sync(), Err(CoreError::SignedOut)));
        assert!(matches!(
            core.request_code("m@example.ca"),
            Err(CoreError::Offline)
        ));
    }

    #[cfg(feature = "memory")]
    #[test]
    fn the_wellness_preview_has_memories_and_no_ledger() {
        let core = Core::open_wellness_preview().unwrap();
        assert_eq!(core.accounts().unwrap().len(), 0);
        assert_eq!(core.cash_totals().unwrap().len(), 0);
        let all = core.memories().unwrap();
        assert_eq!(all.len(), 6);
        assert_eq!(all.iter().filter(|m| !m.confirmed).count(), 1);
        assert_eq!(all.iter().filter(|m| m.device_only).count(), 1);
        assert_eq!(core.memories_due_for_review().unwrap().len(), 1);
        // The plan got its 90-day review; Mira reads only what she may.
        assert!(
            all.iter()
                .any(|m| m.kind == "plan" && m.review_at.is_some())
        );
        assert_eq!(core.assistant_context(40).unwrap().len(), 2);
        // A memory written here carries Wellness's domain, and stays offline.
        core.confirm_memory("preview-draft").unwrap();
        assert!(matches!(core.sync(), Err(CoreError::SignedOut)));
    }
}
