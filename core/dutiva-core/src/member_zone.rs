//! Member-local calendar rules, through the device's IANA time zone.
//!
//! A fixed current offset is not a calendar rule: it cannot represent a
//! daylight-saving transition, and applying today's offset to an old instant
//! rewrites the day the member saw then. The zone is resolved by the platform
//! on devices and by `Intl` in the browser.

#[cfg(any(feature = "journal", feature = "trades"))]
use jiff::Timestamp;
#[cfg(feature = "trades")]
use jiff::civil::date;
use jiff::tz::TimeZone;

/// The device's IANA time zone, when the platform can identify it.
pub(crate) fn system_zone() -> Option<TimeZone> {
    TimeZone::try_system().ok()
}

/// The device zone's IANA name, when the platform exposes one.
#[cfg(any(feature = "mira", feature = "economie"))]
pub(crate) fn system_zone_name() -> Option<String> {
    system_zone()?.iana_name().map(str::to_owned)
}

/// Today's member-local calendar date in the device's zone.
#[cfg(feature = "journal")]
pub(crate) fn local_day_now() -> Option<String> {
    Some(
        Timestamp::now()
            .to_zoned_datetime(system_zone()?)
            .date()
            .to_string(),
    )
}

/// The member-local calendar date of an RFC 3339 instant in `zone`.
///
/// This is deliberately zone-based rather than offset-based: the zone's
/// historical daylight-saving and date-line rules decide the instant's date.
#[cfg(feature = "journal")]
pub(crate) fn rfc3339_day_in_zone(at: &str, zone: &TimeZone) -> Option<String> {
    let t = time::OffsetDateTime::parse(at, &time::format_description::well_known::Rfc3339).ok()?;
    let at = Timestamp::from_nanosecond(t.unix_timestamp_nanos()).ok()?;
    Some(at.to_zoned_datetime(zone.clone()).date().to_string())
}

/// Midnight at the start of `year` and of the next year, in `zone`, as
/// RFC 3339 timestamps. The zone's own rules decide the UTC instant; DST
/// gaps do not occur at midnight in current IANA data, and compatible
/// disambiguation is the documented behaviour if one ever does.
#[cfg(feature = "trades")]
pub(crate) fn year_bounds(year: i32, zone: &TimeZone) -> Option<(String, String)> {
    let y = i16::try_from(year).ok()?;
    let next = y.checked_add(1)?;
    let start = zone
        .to_zoned_datetime(date(y, 1, 1).at(0, 0, 0, 0))
        .ok()?
        .timestamp();
    let end = zone
        .to_zoned_datetime(date(next, 1, 1).at(0, 0, 0, 0))
        .ok()?
        .timestamp();
    Some((start.to_string(), end.to_string()))
}

/// The member-local calendar year of a Unix timestamp in `zone`.
#[cfg(feature = "trades")]
pub(crate) fn year_at_unix_nanos(unix_nanos: i128, zone: &TimeZone) -> Option<i32> {
    let zoned = Timestamp::from_nanosecond(unix_nanos)
        .ok()?
        .to_zoned_datetime(zone.clone());
    Some(i32::from(zoned.year()))
}

#[cfg(test)]
mod tests {
    #[cfg(feature = "trades")]
    use super::*;

    #[cfg(feature = "trades")]
    #[test]
    fn year_bounds_follow_southern_dst() {
        let zone = TimeZone::get("Australia/Sydney").unwrap();
        let (start, end) = year_bounds(2026, &zone).unwrap();
        assert_eq!(start, "2025-12-31T13:00:00Z");
        assert_eq!(end, "2026-12-31T13:00:00Z");
    }

    #[cfg(feature = "trades")]
    #[test]
    fn year_bounds_follow_date_line_zones() {
        let kiritimati = TimeZone::get("Pacific/Kiritimati").unwrap();
        assert_eq!(
            year_bounds(2026, &kiritimati).unwrap(),
            (
                "2025-12-31T10:00:00Z".to_owned(),
                "2026-12-31T10:00:00Z".to_owned()
            )
        );
        let pago_pago = TimeZone::get("Pacific/Pago_Pago").unwrap();
        assert_eq!(
            year_bounds(2026, &pago_pago).unwrap(),
            (
                "2026-01-01T11:00:00Z".to_owned(),
                "2027-01-01T11:00:00Z".to_owned()
            )
        );
    }

    #[cfg(feature = "trades")]
    #[test]
    fn year_at_unix_uses_the_date_in_the_zone() {
        let zone = TimeZone::get("America/Toronto").unwrap();
        // 2026-01-01T01:00Z is still New Year's Eve in Toronto.
        let at = time::OffsetDateTime::parse(
            "2026-01-01T01:00:00Z",
            &time::format_description::well_known::Rfc3339,
        )
        .unwrap();
        assert_eq!(
            year_at_unix_nanos(at.unix_timestamp_nanos(), &zone),
            Some(2025)
        );
    }
}
