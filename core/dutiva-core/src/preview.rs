//! A self-contained book for previews, demos and binding checks: an
//! encrypted in-memory store seeded with two sample accounts, and a backend
//! that is always offline. Every local rule (recording, overdraft, pending,
//! cancelling, totals) runs for real; nothing reaches a network.
//!
//! Native clients use it for design previews (`SwiftUI`, Compose) and the
//! binding tests use it to call the real core with no server.

use crate::api::Core;
use crate::error::Result;
use crate::ledger::{ServerAccount, ServerCashEvent};
use crate::offline::Offline;

use crate::store::Store;

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    /// The preview book: two CAD accounts (RRSP 250.00, TFSA 1 000.00) with
    /// a short history, nobody signed in, no network.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn open_preview() -> Result<Self> {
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
        #[cfg(feature = "checkups")]
        store.replace_checkups(&preview_checkups())?;
        #[cfg(feature = "trades")]
        {
            store.replace_trades(&preview_trades())?;
            store.meta_set("invest.preview", Some("1"))?;
        }
        #[cfg(feature = "tally")]
        store.replace_tally(&preview_tally())?;
        #[cfg(feature = "charter")]
        store.replace_charters(&preview_charter())?;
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
    pub(crate) fn open_wellness_preview() -> Result<Self> {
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
                consent_revision: 0,
                change_seq: 1,
            }],
            0,
        )?;
        Ok(Self::with_store(store, Box::new(Offline("wellness"))))
    }
}

/// A signed Charter the server reads as in policy, two drop lines in the
/// holder's words, and one decision asking how it went.
#[cfg(feature = "charter")]
fn preview_charter() -> crate::charter::ServerCharters {
    use crate::charter::{ServerCharter, ServerCharters, ServerDecision};
    ServerCharters {
        charters: vec![ServerCharter {
            id: "preview-charter".into(),
            version: 1,
            status: "signed".into(),
            body: serde_json::json!({
                "behaviour": {
                    "coolingOffHours": 48,
                    "precommitments": [
                        { "id": "p1", "drawdownPct": 15, "myWords": "I read my check-ups before I sell anything (sample)." },
                        { "id": "p2", "drawdownPct": 30, "myWords": "I keep my monthly contribution going (sample)." },
                    ],
                },
                "governance": { "annualReview": "2027-01-10" },
            }),
            change_reason: None,
            signed_at: Some("2026-01-10T15:00:00Z".into()),
            signed_name: Some("Sample".into()),
            stress_edit: false,
            effective_at: None,
            confirmed_at: None,
            eval_state: Some("in_policy".into()),
            eval_detail: Some(serde_json::json!({
                "state": "in_policy",
                "drawdownPct": 2.1,
                "monitors": [
                    { "key": "drawdown", "status": "on_track", "op": "above", "limit": 15, "now": 2.1 },
                    { "key": "position", "ref": "XEQT.TO", "status": "on_track", "op": "above", "limit": 40, "now": 32.2 },
                ],
            })),
            last_evaluated_at: Some("2026-11-20T06:00:00Z".into()),
            sync_revision: Some(1),
        }],
        decisions: vec![ServerDecision {
            id: "preview-dec".into(),
            kind: "override".into(),
            what: "buy 5 VTI".into(),
            why: "Adding to the US fund ahead of plan (sample).".into(),
            expected: Some("It holds its share (sample).".into()),
            check_at: Some("2026-11-01".into()),
            outcome: None,
            outcome_note: None,
            created_at: "2026-08-03T15:00:00Z".into(),
        }],
    }
}

/// One conversation with Tally and one proposal in the review inbox.
#[cfg(feature = "tally")]
fn preview_tally() -> crate::tally::ServerTally {
    use crate::tally::{ServerMessage, ServerSuggestion, ServerTally, ServerThread};
    let message =
        |id: &str, role: &str, content: &str, action: Option<serde_json::Value>| ServerMessage {
            id: id.into(),
            thread_id: "preview-chat".into(),
            role: role.into(),
            content: content.into(),
            action,
            action_undone: false,
            sources: None,
            feedback: None,
            created_at: format!("2026-11-20T15:0{}:00Z", i32::from(role != "user")),
        };
    ServerTally {
        threads: vec![ServerThread {
            id: "preview-chat".into(),
            title: Some("How much of my portfolio is XEQT?".into()),
            closed_at: None,
            updated_at: "2026-11-20T15:01:00Z".into(),
        }],
        messages: vec![
            message(
                "preview-m1",
                "user",
                "How much of my portfolio is XEQT?",
                None,
            ),
            message(
                "preview-m2",
                "assistant",
                "XEQT is about 32% of your portfolio (sample). You set a 40% target, so it is \
                 below it. I drafted a goal to keep it near 40%; it waits in your review inbox.",
                Some(serde_json::json!({
                    "fr": "XEQT représente environ 32 % de votre portefeuille (exemple). Votre \
                           cible est de 40 %, il est donc en dessous. J'ai préparé un objectif \
                           pour le garder près de 40 %; il attend dans votre boîte de révision.",
                    "actions": [{ "kind": "draft_goal" }],
                    "warnings": [],
                })),
            ),
        ],
        suggestions: vec![ServerSuggestion {
            id: "preview-s1".into(),
            kind: "goal".into(),
            title: "Keep XEQT near 40% of the portfolio".into(),
            title_fr: Some("Garder XEQT près de 40 % du portefeuille".into()),
            payload: serde_json::json!({}),
            created_at: "2026-11-20T15:01:00Z".into(),
        }],
    }
}

/// A draft from an alert, one approved, one done with its fill, a
/// watched fund and a monthly contribution.
#[cfg(feature = "trades")]
fn preview_trades() -> crate::trades::ServerTrades {
    use crate::trades::{ServerFill, ServerOrder, ServerRecurring, ServerTrades, ServerWatch};
    let order =
        |id: &str, symbol: &str, side: &str, qty: &str, status: &str, at: &str| ServerOrder {
            id: id.into(),
            account_id: "preview-tfsa".into(),
            asset_class: "etf".into(),
            symbol: symbol.into(),
            side: side.into(),
            quantity: qty.into(),
            mode: "live".into(),
            order_type: "market".into(),
            limit_price: None,
            status: status.into(),
            signal_id: None,
            strategy_id: None,
            requested_price: None,
            executed_price: None,
            executed_at: None,
            note: None,
            error: None,
            cooling_until: None,
            override_reason: None,
            created_at: at.into(),
        };
    let mut alert = order(
        "preview-o1",
        "XEQT.TO",
        "buy",
        "10",
        "draft",
        "2026-11-19T14:00:00Z",
    );
    alert.strategy_id = Some("preview-r1".into());
    alert.requested_price = Some("31.20".into());
    let mut queued = order(
        "preview-o2",
        "ZAG.TO",
        "sell",
        "20",
        "queued",
        "2026-11-18T14:00:00Z",
    );
    queued.account_id = "preview-rrsp".into();
    queued.note = Some("rebalance → 30%".into());
    let mut done = order(
        "preview-o3",
        "VTI",
        "sell",
        "2",
        "executed",
        "2026-12-30T14:00:00Z",
    );
    done.executed_price = Some("255.10".into());
    done.executed_at = Some("2026-12-31T10:30:00Z".into());
    ServerTrades {
        orders: vec![alert, queued, done],
        fills: vec![ServerFill {
            id: "preview-f1".into(),
            order_id: Some("preview-o3".into()),
            account_id: Some("preview-tfsa".into()),
            asset_class: Some("etf".into()),
            symbol: Some("VTI".into()),
            side: Some("sell".into()),
            quantity: "2".into(),
            price: "255.10".into(),
            currency: Some("USD".into()),
            avg_cost_at_fill: Some("240.00".into()),
            filled_at: "2026-12-31T10:30:00Z".into(),
        }],
        watchlist: vec![ServerWatch {
            id: "preview-w1".into(),
            asset_class: "etf".into(),
            symbol: "VFV.TO".into(),
            created_at: "2026-11-01T12:00:00Z".into(),
        }],
        recurring: vec![ServerRecurring {
            id: "preview-rc1".into(),
            account_id: "preview-tfsa".into(),
            amount: "250.00".into(),
            cadence: "monthly".into(),
            next_run_on: "2026-12-15".into(),
            enabled: true,
        }],
        scenarios: Vec::new(),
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

/// The preview's check-ups: one on track, one waiting for its first
/// answer, and the bond fund without one; a goal, a topic, a rule and an
/// alert. All sample.
#[cfg(feature = "checkups")]
#[allow(clippy::too_many_lines)]
fn preview_checkups() -> crate::checkups::ServerCheckups {
    use crate::checkups::{
        ServerAlert, ServerCheckAnswer, ServerCheckup, ServerCheckups, ServerGoal, ServerRun,
        ServerThesisEvent, ServerTopic,
    };
    use serde_json::json;
    let checkup = |id: &str, symbol: &str, thesis: &str, checks| ServerCheckup {
        id: id.into(),
        asset_class: "etf".into(),
        symbol: symbol.into(),
        thesis: thesis.into(),
        thesis_fr: None,
        intent: "core".into(),
        checks,
        status: "unscanned".into(),
        eval_detail: None,
        last_evaluated_at: None,
        reaffirmed_at: None,
        broken_since: None,
        next_review: None,
        archetype: None,
        drivers: serde_json::Value::Null,
        expected_drawdown: None,
        not_betting_on: None,
        break_rules: serde_json::Value::Null,
        drift_rules: serde_json::Value::Null,
    };
    let mut xeqt = checkup(
        "preview-t1",
        "XEQT.TO",
        "I own it to hold the whole world's companies in one fund, for decades (sample).",
        json!([{
            "id": "preview-c1", "bucket": "break", "addedAt": "2026-01-10T00:00:00Z",
            "question": "Does it still hold thousands of companies across the world? (sample)",
            "questionFr": "Détient-il encore des milliers d'entreprises partout dans le monde? (exemple)",
        }]),
    );
    xeqt.status = "healthy".into();
    xeqt.last_evaluated_at = Some("2026-11-20T07:45:00Z".into());
    // Finished as the thesis principles ask (D17): its kind, what must go
    // right, each question tied to one, a normal drop and the next review.
    xeqt.archetype = Some("index".into());
    xeqt.drivers = json!([
        { "id": "preview-d1", "category": "durability",
          "text": "It keeps holding thousands of companies in every region (sample)",
          "textFr": "Il garde des milliers d'entreprises dans toutes les régions (exemple)" },
        { "id": "preview-d2", "category": "quality",
          "text": "Its fee stays among the lowest (sample)",
          "textFr": "Ses frais restent parmi les plus bas (exemple)" },
    ]);
    xeqt.checks = json!([
        { "id": "preview-c1", "bucket": "break", "addedAt": "2026-01-10T00:00:00Z",
          "question": "Does it still hold thousands of companies across the world? (sample)",
          "questionFr": "Détient-il encore des milliers d'entreprises partout dans le monde? (exemple)",
          "driverId": "preview-d1", "metric": "Companies held", "operator": "<",
          "threshold": 5000, "source": "filing", "checkOn": "earnings" },
        { "id": "preview-c3", "bucket": "drift", "addedAt": "2026-01-10T00:00:00Z",
          "question": "Is its fee still under 0.25%? (sample)",
          "questionFr": "Ses frais sont-ils encore sous 0,25 %? (exemple)",
          "driverId": "preview-d2", "metric": "Management fee", "operator": ">",
          "threshold": 0.25, "unit": "%", "source": "filing", "checkOn": "earnings" },
        { "id": "preview-c4", "bucket": "drift", "addedAt": "2026-01-10T00:00:00Z",
          "question": "Is any one region still under half the fund? (sample)",
          "questionFr": "Chaque région reste-t-elle sous la moitié du fonds? (exemple)",
          "driverId": "preview-d1", "metric": "Largest region's share", "operator": ">",
          "threshold": 50, "unit": "%", "source": "filing", "checkOn": "earnings" },
    ]);
    xeqt.expected_drawdown = Some(json!({ "minPct": 20, "maxPct": 35 }));
    xeqt.next_review = Some(json!({ "kind": "earnings" }));
    let mut vti = checkup(
        "preview-t2",
        "VTI",
        "I own it for the whole US market at a very low fee (sample).",
        json!([{
            "id": "preview-c2", "bucket": "drift", "addedAt": "2026-11-15T00:00:00Z",
            "question": "Is its fee still under 0.1%? (sample)",
            "questionFr": "Ses frais sont-ils encore sous 0,1 %? (exemple)",
        }]),
    );
    vti.thesis_fr =
        Some("Je le détiens pour tout le marché américain à très faibles frais (exemple).".into());
    xeqt.thesis_fr = Some(
        "Je le détiens pour avoir toutes les entreprises du monde dans un seul fonds, pour des décennies (exemple)."
            .into(),
    );
    ServerCheckups {
        checkups: vec![xeqt, vti],
        answers: vec![ServerCheckAnswer {
            id: "preview-a1".into(),
            thesis_id: "preview-t1".into(),
            check_id: "preview-c1".into(),
            answer: "yes".into(),
            created_at: "2026-11-01T12:00:00Z".into(),
        }],
        goals: vec![ServerGoal {
            id: "preview-g1".into(),
            title: "Keep cash at 10% of the portfolio (sample)".into(),
            metric: "cash_pct".into(),
            op: "gte".into(),
            target: "10".into(),
            deadline: None,
            status: "on_track".into(),
            observed: Some("10.7".into()),
            last_evaluated_at: Some("2026-11-20T07:45:00Z".into()),
        }],
        topics: vec![ServerTopic {
            id: "preview-s1".into(),
            theme: "currency".into(),
            direction: "headwind".into(),
            symbols: json!(["VTI"]),
            note: Some("The Canadian dollar (sample)".into()),
            last_reviewed_at: Some("2026-11-10T12:00:00Z".into()),
        }],
        alerts: vec![ServerAlert {
            id: "preview-al1".into(),
            symbol: Some("VTI".into()),
            title: "VTI is above your weight limit (sample)".into(),
            body: None,
            title_fr: Some("VTI dépasse votre limite de poids (exemple)".into()),
            body_fr: None,
            status: "new".into(),
            created_at: "2026-11-20T07:45:00Z".into(),
        }],
        rules: vec![preview_rule()],
        runs: vec![ServerRun {
            id: "preview-run1".into(),
            strategy_id: Some("preview-r1".into()),
            status: "ok".into(),
            created_at: "2026-11-20T07:45:00Z".into(),
        }],
        events: vec![
            ServerThesisEvent {
                id: "preview-e2".into(),
                thesis_id: "preview-t1".into(),
                kind: "answered".into(),
                detail: json!({ "checkId": "preview-c1", "answer": "yes",
                    "question": "Does it still hold thousands of companies across the world? (sample)" }),
                created_at: "2026-11-01T12:00:00Z".into(),
            },
            ServerThesisEvent {
                id: "preview-e1".into(),
                thesis_id: "preview-t1".into(),
                kind: "filed".into(),
                detail: json!({ "intent": "core", "archetype": "index" }),
                created_at: "2026-01-10T12:00:00Z".into(),
            },
        ],
    }
}

/// The sample alert rule: a weight limit the holder can change.
#[cfg(feature = "checkups")]
fn preview_rule() -> crate::checkups::ServerRule {
    crate::checkups::ServerRule {
        id: "preview-r1".into(),
        name: "Weight limit (sample)".into(),
        enabled: true,
        cadence: "daily".into(),
        rules: serde_json::json!([{
            "id": "preview-r1-c1", "type": "signal", "severity": "alert",
            "metric": "weight_pct", "op": "gt", "value": 40,
            "title": "Over 40% of the portfolio",
        }]),
        scope: serde_json::json!({ "watchlist": true, "symbols": [] }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CashKind;
    use crate::CoreError;

    #[test]
    fn the_preview_book_runs_every_local_rule_and_stays_offline() {
        let core = Core::open_preview().unwrap();
        let totals = core.invest().cash_totals().unwrap();
        assert_eq!(
            (totals[0].synced.as_str(), totals[0].accounts),
            ("1250.00", 2)
        );
        let op = core
            .invest()
            .record_cash("preview-tfsa", CashKind::Withdrawal, "100", None)
            .unwrap();
        assert_eq!(core.invest().cash_totals().unwrap()[0].projected, "1150.00");
        assert!(matches!(
            core.invest()
                .record_cash("preview-rrsp", CashKind::Withdrawal, "250.01", None),
            Err(CoreError::Overdraft)
        ));
        core.invest().cancel_pending(&op).unwrap();
        // The sample portfolio adds up to the last daily value.
        #[cfg(feature = "portfolio")]
        {
            let p = core.invest().portfolio().unwrap();
            assert_eq!(p.total.as_deref(), Some("11628.00"));
            assert_eq!(p.holdings.len(), 3);
            let t = core.invest().value_trend(30).unwrap();
            assert_eq!(t.latest.as_deref(), Some("11628.00"));
            assert_eq!(t.points.len(), 30);
            assert!(t.index.is_some());
            assert_eq!(core.invest().overnight("fr").unwrap().len(), 2);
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
        assert_eq!(core.invest().accounts().unwrap().len(), 0);
        assert_eq!(core.invest().cash_totals().unwrap().len(), 0);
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
