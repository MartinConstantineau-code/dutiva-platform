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
//! - the device holds the last twelve weeks from the server and everything
//!   saved here, so older days appear only if this device saved them;
//!   journal entries are all on the device, so their days always appear.

#[cfg(feature = "journal")]
use jiff::tz::TimeZone;
use time::{Date, Duration};

use crate::error::{CoreError, Result};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::{DayCard, GlanceDay, JournalEntry};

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

impl crate::store::Store {
    /// The journal's live entries, newest first.
    pub(crate) fn journal_entries(&self) -> Result<Vec<JournalEntry>> {
        self.conn
            .prepare(
                "SELECT id, body, shared_at IS NOT NULL, created_at,
                        revision > sent OR error IS NOT NULL, error
                 FROM journal_entries WHERE deleted = 0 ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                Ok(JournalEntry {
                    id: r.get(0)?,
                    body: r.get(1)?,
                    shared_with_mira: r.get(2)?,
                    created_at: r.get(3)?,
                    pending_sync: r.get(4)?,
                    sync_error: r.get(5)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }
}

/// The fixed-offset portable fallback for the member's own day of a moment
/// (RFC 3339). A fixed offset is not a calendar rule; journal compositions
/// use the device's IANA zone before this fallback.
fn fixed_offset_local_day(at: &str, offset_minutes: i32) -> Option<String> {
    let t = time::OffsetDateTime::parse(at, &time::format_description::well_known::Rfc3339).ok()?;
    let local = t.to_offset(time::UtcOffset::from_whole_seconds(offset_minutes * 60).ok()?);
    Some(local.date().to_string())
}

/// The member's own day of a moment (RFC 3339). When the platform exposes
/// an IANA zone, that zone's historical rules decide the date; today's fixed
/// offset is not a rule and can move an old instant across midnight. The
/// supplied offset remains the portable fallback where no IANA zone exists.
#[cfg(feature = "journal")]
fn local_day(at: &str, offset_minutes: i32, zone: Option<&TimeZone>) -> Option<String> {
    if let Some(zone) = zone
        && let Some(day) = crate::member_zone::rfc3339_day_in_zone(at, zone)
    {
        return Some(day);
    }
    fixed_offset_local_day(at, offset_minutes)
}

/// The fixed-offset form used by compositions without the journal's IANA
/// calendar support.
#[cfg(not(feature = "journal"))]
fn local_day(at: &str, offset_minutes: i32, _zone: Option<&()>) -> Option<String> {
    fixed_offset_local_day(at, offset_minutes)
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

impl WellnessCoreRef<'_> {
    /// The glance for the seven days ending `today` (the member's own day).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub(crate) fn glance(&self, today: &str) -> Result<Glance> {
        let end = parse(today)?;
        let start = (end - Duration::days(6)).to_string();
        let month = &today[..7];
        let db = self.db();
        let rows: Vec<DayRow> = db
            .conn
            .prepare(
                "SELECT day, mood, energy, day_mode FROM checkins
                 WHERE day <= ?2 AND (day >= ?1 OR day LIKE ?3 || '%')",
            )?
            .query_map(rusqlite::params![start, today, month], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        let ticks: Vec<(String, String, String)> = db
            .conn
            .prepare(
                "SELECT h.id, h.name, l.day FROM habit_logs l JOIN habits h ON h.id = l.habit_id
                 WHERE l.done = 1 AND l.day <= ?2 AND (l.day >= ?1 OR l.day LIKE ?3 || '%')
                 ORDER BY h.sort_order, h.created_at",
            )?
            .query_map(rusqlite::params![start, today, month], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?))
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
        let mut by_habit: Vec<(&str, &str, u32)> = Vec::new();
        let mut keeps = 0;
        for (id, name, _) in ticks.iter().filter(|t| in_week(&t.2)) {
            keeps += 1;
            match by_habit.iter_mut().find(|h| h.0 == id.as_str()) {
                Some(h) => h.2 += 1,
                None => by_habit.push((id.as_str(), name.as_str(), 1)),
            }
        }
        let habit_keeps = by_habit
            .into_iter()
            .map(|(_, name, count)| (name.to_owned(), count))
            .collect();
        let low: Vec<&String> = rows
            .iter()
            .filter(|r| r.0.starts_with(month) && r.3.as_deref() == Some("low"))
            .map(|r| &r.0)
            .collect();
        let low_kept = low
            .iter()
            .filter(|d| ticks.iter().any(|t| &t.2 == **d))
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

    /// "Your days": the days before `today` that have a check-in, a habit
    /// kept or a journal entry, and today when it has an entry (today's
    /// check-in has its own card above), newest first, at most `count`.
    /// An entry's captured member-local day is immutable history. Only a
    /// legacy row without one is converted; the device's IANA rules decide
    /// that conversion where available, with `offset_minutes` east of UTC as
    /// the portable fallback.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or offset; any
    /// store failure.
    pub(crate) fn your_days(
        &self,
        today: &str,
        count: u32,
        offset_minutes: i32,
    ) -> Result<Vec<DayCard>> {
        parse(today)?;
        if offset_minutes.abs() > 18 * 60 {
            return Err(CoreError::InvalidCheckin);
        }
        let db = self.db();
        #[cfg(feature = "journal")]
        let zone = crate::member_zone::system_zone();
        #[cfg(not(feature = "journal"))]
        let zone: Option<()> = None;
        let mut entries: Vec<(String, JournalEntry)> = db
            .conn
            .prepare(
                "SELECT id, body, shared_at IS NOT NULL, created_at,
                        revision > sent OR error IS NOT NULL, local_day, error
                 FROM journal_entries WHERE deleted = 0 ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                let created_at: String = r.get(3)?;
                let captured: Option<String> = r.get(5)?;
                Ok((
                    captured.or_else(|| local_day(&created_at, offset_minutes, zone.as_ref())),
                    JournalEntry {
                        id: r.get(0)?,
                        body: r.get(1)?,
                        shared_with_mira: r.get(2)?,
                        created_at,
                        pending_sync: r.get(4)?,
                        sync_error: r.get(6)?,
                    },
                ))
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?
            .into_iter()
            .filter_map(|(day, e)| day.map(|d| (d, e)))
            .filter(|(d, _)| d.as_str() <= today)
            .collect();
        let mut days: Vec<String> = db
            .conn
            .prepare(
                "SELECT day FROM checkins WHERE day < ?1
                 UNION SELECT day FROM habit_logs WHERE done = 1 AND day < ?1",
            )?
            .query_map([today], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        days.extend(entries.iter().map(|(d, _)| d.clone()));
        days.sort_unstable_by(|a, b| b.cmp(a));
        days.dedup();
        days.truncate(usize::try_from(count).unwrap_or(usize::MAX));
        let mut cards = Vec::with_capacity(days.len());
        for day in days {
            // Today's check-in and habits have their own cards above.
            let past = day.as_str() < today;
            let c: Option<CheckinParts> = if past {
                db.conn
                    .query_row(
                        "SELECT mood, energy, note, day_mode FROM checkins WHERE day = ?1",
                        [&day],
                        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                    )
                    .ok()
            } else {
                None
            };
            let kept: Vec<String> = if past {
                db.conn
                    .prepare(
                        "SELECT h.name FROM habit_logs l JOIN habits h ON h.id = l.habit_id
                         WHERE l.day = ?1 AND l.done = 1 ORDER BY h.sort_order, h.created_at",
                    )?
                    .query_map([&day], |r| r.get(0))?
                    .collect::<std::result::Result<_, _>>()?
            } else {
                Vec::new()
            };
            let (mood, energy, note, day_mode) = c.unwrap_or_default();
            let (mine, rest): (Vec<_>, Vec<_>) = entries.into_iter().partition(|(d, _)| *d == day);
            entries = rest;
            cards.push(DayCard {
                day,
                mood,
                energy,
                note,
                day_mode,
                kept,
                entries: mine.into_iter().map(|(_, e)| e).collect(),
            });
        }
        Ok(cards)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "journal")]
    #[test]
    fn legacy_journal_days_follow_historical_iana_rules() {
        let toronto = TimeZone::get("America/Toronto").unwrap();
        // At 04:30Z on 1 June Toronto is in EDT (UTC-4), so the instant is
        // already 1 June there. Applying a winter fixed offset (UTC-5)
        // rewrites it to 31 May.
        assert_eq!(
            local_day("2026-06-01T04:30:00Z", -5 * 60, Some(&toronto)),
            Some("2026-06-01".to_owned())
        );
        assert_eq!(
            local_day("2026-06-01T04:30:00Z", -5 * 60, None),
            Some("2026-05-31".to_owned())
        );
        // Before the spring-forward transition the historical rule is EST;
        // applying a summer fixed offset would invent 8 March.
        assert_eq!(
            local_day("2026-03-08T04:30:00Z", -4 * 60, Some(&toronto)),
            Some("2026-03-07".to_owned())
        );
        assert_eq!(
            local_day("2026-03-08T04:30:00Z", -4 * 60, None),
            Some("2026-03-08".to_owned())
        );
    }

    #[cfg(feature = "journal")]
    #[test]
    fn legacy_journal_days_follow_date_line_zones() {
        let kiritimati = TimeZone::get("Pacific/Kiritimati").unwrap();
        let pago_pago = TimeZone::get("Pacific/Pago_Pago").unwrap();
        let at = "2026-01-01T12:30:00Z";
        assert_eq!(
            local_day(at, 0, Some(&kiritimati)),
            Some("2026-01-02".to_owned())
        );
        assert_eq!(
            local_day(at, 0, Some(&pago_pago)),
            Some("2026-01-01".to_owned())
        );
    }

    #[test]
    fn averages_are_tenths_rounded_half_up() {
        assert_eq!(tenths(&[]), None);
        assert_eq!(tenths(&[3, 4]), Some(35));
        assert_eq!(tenths(&[1, 2, 2]), Some(17));
        assert_eq!(tenths(&[5]), Some(50));
    }
}
