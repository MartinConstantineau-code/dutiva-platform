//! The member's days (Wellness), as Today shows them below the check-in:
//! the glance ("Your week, gently", the web's `GlanceCard` and
//! `lib/insights.ts`) and the day cards ("Your days", the web's
//! `StreamSection`), from what the device holds.
//!
//! The rules live here, not in the apps:
//! - only what was done is counted: check-ins, habits kept, never what
//!   was missed; a day without a check-in is just a day;
//! - averages are of the days that have a mood (or an energy), to one
//!   decimal, as tenths (34 is 3.4), never shown as a score;
//! - the low-battery line counts this month's low-battery days and how
//!   many had something kept, and only when the member has day modes;
//! - the device holds the last fortnight from the server and everything
//!   saved here, so older days appear only if this device saved them.

use time::{Date, Duration};

use crate::api::Core;
use crate::error::{CoreError, Result};

/// One day of the week strip.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GlanceDay {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// The day's mood, if a check-in gave one.
    pub mood: Option<u8>,
}

/// The last seven days, counting today.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Glance {
    /// Seven days, oldest first, ending today.
    pub week: Vec<GlanceDay>,
    /// Check-ins in the window.
    pub checkins: u32,
    /// The window's mood average in tenths (34 = 3.4), if any mood.
    pub mood_avg_tenths: Option<u32>,
    /// The window's energy average in tenths, if any energy.
    pub energy_avg_tenths: Option<u32>,
    /// Each habit kept in the window, with how many days.
    pub habit_keeps: Vec<(String, u32)>,
    /// Ticks in the window, all habits together.
    pub keeps: u32,
    /// Nothing in the window at all.
    pub empty: bool,
    /// This month's low-battery days, and how many had something kept.
    pub low_days: u32,
    /// Of [`Glance::low_days`], those with a habit kept.
    pub low_kept: u32,
}

/// One past day, for "Your days".
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DayCard {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// Its mood, if given.
    pub mood: Option<u8>,
    /// Its energy, if given.
    pub energy: Option<u8>,
    /// Its note, if written.
    pub note: Option<String>,
    /// Its day mode, if picked.
    pub day_mode: Option<String>,
    /// The habits kept that day, by name.
    pub kept: Vec<String>,
}

/// A check-in as the glance reads it: day, mood, energy, day mode.
type DayRow = (String, Option<u8>, Option<u8>, Option<String>);
/// A day card's check-in: mood, energy, note, day mode.
type CheckinParts = (Option<u8>, Option<u8>, Option<String>, Option<String>);

fn parse(day: &str) -> Result<Date> {
    Date::parse(
        day,
        time::macros::format_description!("[year]-[month]-[day]"),
    )
    .map_err(|_| CoreError::InvalidCheckin)
}

fn tenths(values: &[u8]) -> Option<u32> {
    if values.is_empty() {
        return None;
    }
    let sum: u32 = values.iter().map(|&v| u32::from(v)).sum();
    let n = u32::try_from(values.len()).unwrap_or(u32::MAX);
    // Rounded half up, as the web's round1.
    Some((sum * 10 * 2 + n) / (2 * n))
}

impl Core {
    /// The glance for the seven days ending `today` (the member's own day).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub fn glance(&self, today: &str) -> Result<Glance> {
        let end = parse(today)?;
        let start = (end - Duration::days(6)).to_string();
        let month = &today[..7];
        let db = self.db();
        let rows: Vec<DayRow> = db
            .conn
            .prepare(
                "SELECT day, mood, energy, day_mode FROM checkins
                 WHERE (day >= ?1 AND day <= ?2) OR day LIKE ?3 || '%'",
            )?
            .query_map(rusqlite::params![start, today, month], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        let ticks: Vec<(String, String)> = db
            .conn
            .prepare(
                "SELECT h.name, l.day FROM habit_logs l JOIN habits h ON h.id = l.habit_id
                 WHERE l.done = 1 AND ((l.day >= ?1 AND l.day <= ?2) OR l.day LIKE ?3 || '%')
                 ORDER BY h.sort_order, h.created_at",
            )?
            .query_map(rusqlite::params![start, today, month], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        drop(db);
        let in_week = |d: &str| d >= start.as_str() && d <= today;
        let week_rows: Vec<_> = rows.iter().filter(|r| in_week(&r.0)).collect();
        let week = (0..7)
            .map(|i| {
                let day = (end - Duration::days(6 - i)).to_string();
                let mood = week_rows.iter().find(|r| r.0 == day).and_then(|r| r.1);
                GlanceDay { day, mood }
            })
            .collect();
        let moods: Vec<u8> = week_rows.iter().filter_map(|r| r.1).collect();
        let energies: Vec<u8> = week_rows.iter().filter_map(|r| r.2).collect();
        let mut habit_keeps: Vec<(String, u32)> = Vec::new();
        let mut keeps = 0;
        for (name, day) in ticks.iter().filter(|t| in_week(&t.1)) {
            keeps += 1;
            match habit_keeps.iter_mut().find(|h| &h.0 == name) {
                Some(h) => h.1 += 1,
                None => habit_keeps.push((name.clone(), 1)),
            }
            let _ = day;
        }
        let low: Vec<&String> = rows
            .iter()
            .filter(|r| r.0.starts_with(month) && r.3.as_deref() == Some("low"))
            .map(|r| &r.0)
            .collect();
        let low_kept = low
            .iter()
            .filter(|d| ticks.iter().any(|t| &t.1 == **d))
            .count();
        let checkins = u32::try_from(week_rows.len()).unwrap_or(u32::MAX);
        Ok(Glance {
            week,
            checkins,
            mood_avg_tenths: tenths(&moods),
            energy_avg_tenths: tenths(&energies),
            habit_keeps,
            keeps,
            empty: checkins == 0 && keeps == 0,
            low_days: u32::try_from(low.len()).unwrap_or(u32::MAX),
            low_kept: u32::try_from(low_kept).unwrap_or(u32::MAX),
        })
    }

    /// The days before `today` that have a check-in or a habit kept, newest
    /// first, at most `count`.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub fn your_days(&self, today: &str, count: u32) -> Result<Vec<DayCard>> {
        parse(today)?;
        let db = self.db();
        let days: Vec<String> = db
            .conn
            .prepare(
                "SELECT day FROM (
                   SELECT day FROM checkins WHERE day < ?1
                   UNION SELECT day FROM habit_logs WHERE done = 1 AND day < ?1)
                 ORDER BY day DESC LIMIT ?2",
            )?
            .query_map(rusqlite::params![today, count], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        let mut cards = Vec::with_capacity(days.len());
        for day in days {
            let c: Option<CheckinParts> = db
                .conn
                .query_row(
                    "SELECT mood, energy, note, day_mode FROM checkins WHERE day = ?1",
                    [&day],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .ok();
            let kept: Vec<String> = db
                .conn
                .prepare(
                    "SELECT h.name FROM habit_logs l JOIN habits h ON h.id = l.habit_id
                     WHERE l.day = ?1 AND l.done = 1 ORDER BY h.sort_order, h.created_at",
                )?
                .query_map([&day], |r| r.get(0))?
                .collect::<std::result::Result<_, _>>()?;
            let (mood, energy, note, day_mode) = c.unwrap_or_default();
            cards.push(DayCard {
                day,
                mood,
                energy,
                note,
                day_mode,
                kept,
            });
        }
        Ok(cards)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn averages_are_tenths_rounded_half_up() {
        assert_eq!(tenths(&[]), None);
        assert_eq!(tenths(&[3, 4]), Some(35));
        assert_eq!(tenths(&[1, 2, 2]), Some(17));
        assert_eq!(tenths(&[5]), Some(50));
    }
}
