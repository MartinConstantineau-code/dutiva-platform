//! Steadying (Invest, ADR-0013): how the holder feels about money today,
//! and the settings that change how Today looks on a hard day.
//!
//! The rules live here, not in the app:
//! - one answer per calendar day, the holder's own day as the device
//!   reads it: `settled`, `uneasy`, `anxious`, or `skipped` (one tap,
//!   and the question is not asked again that day). Answering again the
//!   same day replaces the answer;
//! - the question is asked only while the daily check-in is on and the
//!   day has no answer yet;
//! - amounts are hidden when the holder chose "Hide dollar amounts", or
//!   on a day they answered `anxious`, unless they chose to see the
//!   amounts anyway that day (the choice holds for the rest of the day);
//! - the answers are the holder's alone and stay on this device: they
//!   never sync, no other Dutiva product can write them (Invest only),
//!   and they can be deleted on their own. The device keeps the last
//!   [`KEPT`] days.
//!
//! It changes only how a screen looks. It never touches a rule, an alert,
//! an order or a verdict.

use rusqlite::{OptionalExtension, params};
use time::format_description::well_known::Rfc3339;
use time::{Date, Month, OffsetDateTime};

use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::store::Store;

/// Answers the device keeps (twelve weeks).
pub(crate) const KEPT: u32 = 84;

/// What a day's answer may be.
const FEELINGS: [&str; 4] = ["settled", "uneasy", "anxious", "skipped"];

const CHECKIN_ON: &str = "steady.checkin_on";
const HIDE_AMOUNTS: &str = "steady.hide_amounts";

/// Today, as the steadying rules see it.
#[derive(Debug, Clone, PartialEq, Eq)]
#[allow(clippy::struct_excessive_bools)] // independent facts about one day, each shown on its own
pub struct SteadyView {
    /// `YYYY-MM-DD`, the holder's own calendar day.
    pub day: String,
    /// `settled`, `uneasy`, `anxious` or `skipped`; none before an answer.
    pub feeling: Option<String>,
    /// Show the question on Today.
    pub ask: bool,
    /// Show states and percentages instead of amounts.
    pub amounts_hidden: bool,
    /// The holder chose to see amounts anyway, today only.
    pub amounts_shown_today: bool,
    /// The daily check-in is on (the default).
    pub checkin_on: bool,
    /// "Hide dollar amounts", every day.
    pub hide_amounts: bool,
}

fn valid_day(day: &str) -> bool {
    let b = day.as_bytes();
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return false;
    }
    let num = |r: std::ops::Range<usize>| {
        day.get(r)
            .filter(|s| s.bytes().all(|c| c.is_ascii_digit()))
            .and_then(|s| s.parse::<u16>().ok())
    };
    let (Some(y), Some(m), Some(d)) = (num(0..4), num(5..7), num(8..10)) else {
        return false;
    };
    let (Ok(m), Ok(d)) = (u8::try_from(m), u8::try_from(d)) else {
        return false;
    };
    Month::try_from(m)
        .ok()
        .and_then(|m| Date::from_calendar_date(i32::from(y), m, d).ok())
        .is_some()
}

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

impl Store {
    fn flag(&self, key: &str, default: bool) -> Result<bool> {
        Ok(self.meta_get(key)?.map_or(default, |v| v == "1"))
    }

    pub(crate) fn steady(&self, day: &str) -> Result<SteadyView> {
        let row: Option<(Option<String>, bool)> = self
            .conn
            .query_row(
                "SELECT feeling, amounts_shown FROM money_feelings WHERE day = ?1",
                [day],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let checkin_on = self.flag(CHECKIN_ON, true)?;
        let hide_amounts = self.flag(HIDE_AMOUNTS, false)?;
        let (feeling, shown) = match row {
            Some((f, s)) => (f, s),
            None => (None, false),
        };
        let anxious = feeling.as_deref() == Some("anxious");
        Ok(SteadyView {
            day: day.into(),
            ask: checkin_on && feeling.is_none(),
            amounts_hidden: (hide_amounts || anxious) && !shown,
            amounts_shown_today: shown,
            feeling,
            checkin_on,
            hide_amounts,
        })
    }

    fn set_money_feeling(&self, day: &str, feeling: &str) -> Result<()> {
        // A new answer keeps the day's "show amounts anyway".
        self.conn.execute(
            "INSERT INTO money_feelings (day, feeling, amounts_shown, updated_at)
             VALUES (?1, ?2, 0, ?3)
             ON CONFLICT (day) DO UPDATE SET
               feeling = excluded.feeling, updated_at = excluded.updated_at",
            params![day, feeling, now()],
        )?;
        self.conn.execute(
            "DELETE FROM money_feelings WHERE day NOT IN
               (SELECT day FROM money_feelings ORDER BY day DESC LIMIT ?1)",
            [KEPT],
        )?;
        Ok(())
    }

    fn show_amounts_today(&self, day: &str) -> Result<()> {
        // No answer yet (the holder hides amounts every day): the day gets
        // a row with no feeling given, so the question still asks.
        self.conn.execute(
            "INSERT INTO money_feelings (day, feeling, amounts_shown, updated_at)
             VALUES (?1, NULL, 1, ?2)
             ON CONFLICT (day) DO UPDATE SET amounts_shown = 1, updated_at = excluded.updated_at",
            params![day, now()],
        )?;
        Ok(())
    }

    fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<()> {
        let b = |v: bool| if v { "1" } else { "0" };
        self.meta_set(CHECKIN_ON, Some(b(checkin_on)))?;
        self.meta_set(HIDE_AMOUNTS, Some(b(hide_amounts)))?;
        Ok(())
    }

    fn forget_money_feelings(&self) -> Result<()> {
        self.conn.execute("DELETE FROM money_feelings", [])?;
        Ok(())
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl InvestCoreRef<'_> {
    fn steady_allowed(&self, day: &str) -> Result<()> {
        if self.remote.domain() != "invest" || !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        Ok(())
    }

    /// Today as the steadying rules see it: the day's answer, whether to
    /// ask, whether amounts are hidden, and the two settings.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product; a store
    /// failure.
    pub(crate) fn steady(&self, day: &str) -> Result<SteadyView> {
        self.steady_allowed(day)?;
        self.db().steady(day)
    }

    /// Records how the holder feels about money today (`settled`,
    /// `uneasy`, `anxious`) or that they skipped (`skipped`). Stays on
    /// this device.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day, an unknown feeling or another
    /// product; a store failure.
    pub(crate) fn set_money_feeling(&self, day: &str, feeling: &str) -> Result<SteadyView> {
        self.steady_allowed(day)?;
        if !FEELINGS.contains(&feeling) {
            return Err(CoreError::InvalidCheckin);
        }
        let db = self.db();
        db.set_money_feeling(day, feeling)?;
        db.steady(day)
    }

    /// "Show amounts anyway", for this day only.
    ///
    /// # Errors
    /// `InvalidCheckin` for a malformed day or another product; a store
    /// failure.
    pub(crate) fn show_amounts_today(&self, day: &str) -> Result<SteadyView> {
        self.steady_allowed(day)?;
        let db = self.db();
        db.show_amounts_today(day)?;
        db.steady(day)
    }

    /// The daily check-in on or off, and "Hide dollar amounts".
    ///
    /// # Errors
    /// `InvalidCheckin` for another product; a store failure.
    pub(crate) fn set_steady_settings(&self, checkin_on: bool, hide_amounts: bool) -> Result<()> {
        if self.remote.domain() != "invest" {
            return Err(CoreError::InvalidCheckin);
        }
        self.db().set_steady_settings(checkin_on, hide_amounts)
    }

    /// Deletes every answer on this device; the settings stay.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn forget_money_feelings(&self) -> Result<()> {
        self.db().forget_money_feelings()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store() -> Store {
        Store::open_in_memory(&[4; 32]).unwrap()
    }

    #[test]
    fn days_are_calendar_dates() {
        assert!(valid_day("2026-11-20"));
        assert!(valid_day("2028-02-29"));
        for bad in ["2026-02-30", "2026-1-1", "20/11/2026", "", "2026-13-01"] {
            assert!(!valid_day(bad), "{bad}");
        }
    }

    #[test]
    fn a_day_with_no_answer_asks_and_an_answer_or_a_skip_stops_it() {
        let s = store();
        let v = s.steady("2026-11-20").unwrap();
        assert!(v.ask && v.checkin_on && !v.amounts_hidden && v.feeling.is_none());
        s.set_money_feeling("2026-11-20", "skipped").unwrap();
        assert!(!s.steady("2026-11-20").unwrap().ask);
        // The next day asks again.
        assert!(s.steady("2026-11-21").unwrap().ask);
    }

    #[test]
    fn anxious_hides_amounts_until_shown_anyway_for_the_rest_of_the_day() {
        let s = store();
        s.set_money_feeling("2026-11-20", "anxious").unwrap();
        assert!(s.steady("2026-11-20").unwrap().amounts_hidden);
        s.show_amounts_today("2026-11-20").unwrap();
        let v = s.steady("2026-11-20").unwrap();
        assert!(!v.amounts_hidden && v.amounts_shown_today);
        // A changed answer keeps the day's choice.
        s.set_money_feeling("2026-11-20", "settled").unwrap();
        s.set_money_feeling("2026-11-20", "anxious").unwrap();
        let v = s.steady("2026-11-20").unwrap();
        assert!(!v.amounts_hidden && v.feeling.as_deref() == Some("anxious"));
        // The next anxious day hides them again.
        s.set_money_feeling("2026-11-21", "anxious").unwrap();
        assert!(s.steady("2026-11-21").unwrap().amounts_hidden);
    }

    #[test]
    fn the_settings_turn_the_question_off_and_hide_amounts_every_day() {
        let s = store();
        s.set_steady_settings(false, true).unwrap();
        let v = s.steady("2026-11-20").unwrap();
        assert!(!v.ask && v.amounts_hidden && !v.checkin_on && v.hide_amounts);
        // Shown anyway before answering: the question still asks.
        s.set_steady_settings(true, true).unwrap();
        s.show_amounts_today("2026-11-20").unwrap();
        let v = s.steady("2026-11-20").unwrap();
        assert!(v.ask && !v.amounts_hidden && v.feeling.is_none());
    }

    #[test]
    fn the_device_keeps_twelve_weeks_and_forgets_on_request() {
        let s = store();
        let start = Date::from_calendar_date(2026, Month::January, 1).unwrap();
        for i in 0..100 {
            let day = (start + time::Duration::days(i)).to_string();
            s.set_money_feeling(&day, "settled").unwrap();
        }
        let count: u32 = s
            .conn
            .query_row("SELECT count(*) FROM money_feelings", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, KEPT);
        assert!(s.steady("2026-01-01").unwrap().feeling.is_none());
        s.forget_money_feelings().unwrap();
        assert!(s.steady("2026-04-10").unwrap().feeling.is_none());
    }
}
