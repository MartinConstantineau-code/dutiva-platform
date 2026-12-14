//! Money is fixed-precision decimal, never floating point.
//!
//! Amounts cross every boundary (UI, database, server) as decimal strings.
//! Cash amounts carry at most two decimals; server balances are kept exactly
//! as the server sent them.

use std::str::FromStr;

use rust_decimal::Decimal;

use crate::error::{CoreError, Result};

/// The most a single cash entry may move, as a sanity bound on typing errors.
const MAX_CASH_ENTRY: Decimal = Decimal::from_parts(1_000_000_000, 0, 0, false, 0);

/// Parses a member-typed cash amount: positive, at most two decimals,
/// optional thousands separators (`,` or a space) and either `.` or `,` as
/// the decimal mark when it is the only one ("1 234,50" in French).
///
/// # Errors
/// [`CoreError::InvalidAmount`] for anything else.
pub fn parse_cash_amount(input: &str) -> Result<Decimal> {
    let input = input.trim();
    let input = input
        .strip_prefix('
    let value = Decimal::from_str(&cleaned).map_err(|_| CoreError::InvalidAmount)?;
    if value <= Decimal::ZERO || value.scale() > 2 || value > MAX_CASH_ENTRY {
        return Err(CoreError::InvalidAmount);
    }
    Ok(value.normalize())
}

/// Parses a decimal the server sent (`numeric` cast to text). Exact; any scale.
///
/// # Errors
/// [`CoreError::Server`] when the server sent something that is not a number.
pub fn parse_server_decimal(input: &str) -> Result<Decimal> {
    Decimal::from_str(input.trim()).map_err(|_| CoreError::Server("bad_decimal".into()))
}

/// Formats an amount for storage and the wire: plain decimal, two places.
#[must_use]
pub fn to_wire(value: Decimal) -> String {
    let mut v = value;
    v.rescale(2.max(v.scale()));
    v.to_string()
}

/// Validate grouped English/French digits before removing separators.
/// Trade fields reject a lone ambiguous comma (e.g. "1,234"); use
/// "1234", "1 234", or "1.234" instead. Cash has at most two decimals,
/// so a valid three-digit comma group can only be a thousands separator.
pub(crate) fn normalize_member_number(input: &str, fractional: bool) -> Option<String> {
    let s = input.trim().replace(['\u{a0}', '\u{202f}'], " ");
    let dots = s.matches('.').count();
    let commas = s.matches(',').count();
    let digits = |part: &str| !part.is_empty() && part.bytes().all(|b| b.is_ascii_digit());
    let grouping = |part: &str, separator: char| {
        let mut groups = part.split(separator);
        groups.next().is_some_and(|g| digits(g) && g.len() <= 3)
            && groups.all(|g| digits(g) && g.len() == 3)
    };
    let (whole, fraction) = match (dots, commas) {
        (0, 0) => (s.as_str(), None),
        (1, _) => {
            let (whole, fraction) = s.split_once('.')?;
            (whole, Some(fraction))
        }
        (0, 1) => {
            let (whole, fraction) = s.split_once(',')?;
            let ambiguous = digits(whole) && whole.len() <= 3 && fraction.len() == 3
                && !whole.starts_with('0');
            if ambiguous {
                if fractional {
                    return None;
                }
                (s.as_str(), None)
            } else {
                (whole, Some(fraction))
            }
        }
        (0, _) => (s.as_str(), None),
        _ => return None,
    };
    let normalized = if digits(whole) {
        whole.to_owned()
    } else if whole.contains(' ') && grouping(whole, ' ') {
        whole.replace(' ', "")
    } else if whole.contains(',') && grouping(whole, ',') {
        whole.replace(',', "")
    } else {
        return None;
    };
    if let Some(fraction) = fraction {
        if !digits(fraction) {
            return None;
        }
        Some(format!("{normalized}.{fraction}"))
    } else {
        Some(normalized)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(s: &str) -> String {
        to_wire(parse_cash_amount(s).unwrap())
    }

    #[test]
    fn accepts_plain_and_localized_amounts() {
        assert_eq!(ok("250"), "250.00");
        assert_eq!(ok("250.5"), "250.50");
        assert_eq!(ok("1,234.56"), "1234.56");
        assert_eq!(ok("1 234,56"), "1234.56");
        assert_eq!(ok("1234,5"), "1234.50");
        assert_eq!(ok("1,234"), "1234.00");
        assert_eq!(ok("$40"), "40.00");
    }

    #[test]
    fn refuses_what_a_ledger_cannot_hold() {
        for bad in [
            "", "0", "0.00", "-5", "+5", "1.234", "abc", "1.2.3", "1,23,4", "1e5", "1,2.50", "1$2", "1 2 3", "1,23,456.78", "$40",
        ] {
            assert!(parse_cash_amount(bad).is_err(), "accepted {bad:?}");
        }
        assert!(parse_cash_amount("1000000001").is_err());
    }

    #[test]
    fn server_decimals_stay_exact() {
        let d = parse_server_decimal("1234.567890123456789").unwrap();
        assert_eq!(d.to_string(), "1234.567890123456789");
        assert_eq!(to_wire(parse_server_decimal("10").unwrap()), "10.00");
    }
}
)
        .or_else(|| input.strip_suffix('
    let value = Decimal::from_str(&cleaned).map_err(|_| CoreError::InvalidAmount)?;
    if value <= Decimal::ZERO || value.scale() > 2 || value > MAX_CASH_ENTRY {
        return Err(CoreError::InvalidAmount);
    }
    Ok(value.normalize())
}

/// Parses a decimal the server sent (`numeric` cast to text). Exact; any scale.
///
/// # Errors
/// [`CoreError::Server`] when the server sent something that is not a number.
pub fn parse_server_decimal(input: &str) -> Result<Decimal> {
    Decimal::from_str(input.trim()).map_err(|_| CoreError::Server("bad_decimal".into()))
}

/// Formats an amount for storage and the wire: plain decimal, two places.
#[must_use]
pub fn to_wire(value: Decimal) -> String {
    let mut v = value;
    v.rescale(2.max(v.scale()));
    v.to_string()
}

fn normalize(input: &str) -> Option<String> {
    let s: String = input
        .trim()
        .chars()
        .filter(|c| !matches!(c, ' ' | '\u{a0}' | '\u{202f}' | '$'))
        .collect();
    if s.is_empty() || s.starts_with('-') || s.starts_with('+') {
        return None;
    }
    let dots = s.matches('.').count();
    let commas = s.matches(',').count();
    let out = match (dots, commas) {
        (0 | 1, 0) => s,
        // "1,234.50": commas are thousands separators.
        (1, _) if s.rfind(',') < s.rfind('.') => s.replace(',', ""),
        // "1234,50": a lone comma followed by 1–2 digits is the decimal mark.
        (0, 1)
            if s.rsplit(',')
                .next()
                .is_some_and(|t| (1..=2).contains(&t.len())) =>
        {
            s.replace(',', ".")
        }
        // "1,234" / "1,234,567": thousands only.
        (0, _) if s.split(',').skip(1).all(|g| g.len() == 3) => s.replace(',', ""),
        _ => return None,
    };
    out.chars()
        .all(|c| c.is_ascii_digit() || c == '.')
        .then_some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(s: &str) -> String {
        to_wire(parse_cash_amount(s).unwrap())
    }

    #[test]
    fn accepts_plain_and_localized_amounts() {
        assert_eq!(ok("250"), "250.00");
        assert_eq!(ok("250.5"), "250.50");
        assert_eq!(ok("1,234.56"), "1234.56");
        assert_eq!(ok("1 234,56"), "1234.56");
        assert_eq!(ok("1234,5"), "1234.50");
        assert_eq!(ok("1,234"), "1234.00");
        assert_eq!(ok("$40"), "40.00");
    }

    #[test]
    fn refuses_what_a_ledger_cannot_hold() {
        for bad in [
            "", "0", "0.00", "-5", "+5", "1.234", "abc", "1.2.3", "1,23,4", "1e5",
        ] {
            assert!(parse_cash_amount(bad).is_err(), "accepted {bad:?}");
        }
        assert!(parse_cash_amount("1000000001").is_err());
    }

    #[test]
    fn server_decimals_stay_exact() {
        let d = parse_server_decimal("1234.567890123456789").unwrap();
        assert_eq!(d.to_string(), "1234.567890123456789");
        assert_eq!(to_wire(parse_server_decimal("10").unwrap()), "10.00");
    }
}
))
        .unwrap_or(input)
        .trim();
    let cleaned = normalize_member_number(input, false).ok_or(CoreError::InvalidAmount)?;
    let value = Decimal::from_str(&cleaned).map_err(|_| CoreError::InvalidAmount)?;
    if value <= Decimal::ZERO || value.scale() > 2 || value > MAX_CASH_ENTRY {
        return Err(CoreError::InvalidAmount);
    }
    Ok(value.normalize())
}

/// Parses a decimal the server sent (`numeric` cast to text). Exact; any scale.
///
/// # Errors
/// [`CoreError::Server`] when the server sent something that is not a number.
pub fn parse_server_decimal(input: &str) -> Result<Decimal> {
    Decimal::from_str(input.trim()).map_err(|_| CoreError::Server("bad_decimal".into()))
}

/// Formats an amount for storage and the wire: plain decimal, two places.
#[must_use]
pub fn to_wire(value: Decimal) -> String {
    let mut v = value;
    v.rescale(2.max(v.scale()));
    v.to_string()
}

fn normalize(input: &str) -> Option<String> {
    let s: String = input
        .trim()
        .chars()
        .filter(|c| !matches!(c, ' ' | '\u{a0}' | '\u{202f}' | '$'))
        .collect();
    if s.is_empty() || s.starts_with('-') || s.starts_with('+') {
        return None;
    }
    let dots = s.matches('.').count();
    let commas = s.matches(',').count();
    let out = match (dots, commas) {
        (0 | 1, 0) => s,
        // "1,234.50": commas are thousands separators.
        (1, _) if s.rfind(',') < s.rfind('.') => s.replace(',', ""),
        // "1234,50": a lone comma followed by 1–2 digits is the decimal mark.
        (0, 1)
            if s.rsplit(',')
                .next()
                .is_some_and(|t| (1..=2).contains(&t.len())) =>
        {
            s.replace(',', ".")
        }
        // "1,234" / "1,234,567": thousands only.
        (0, _) if s.split(',').skip(1).all(|g| g.len() == 3) => s.replace(',', ""),
        _ => return None,
    };
    out.chars()
        .all(|c| c.is_ascii_digit() || c == '.')
        .then_some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ok(s: &str) -> String {
        to_wire(parse_cash_amount(s).unwrap())
    }

    #[test]
    fn accepts_plain_and_localized_amounts() {
        assert_eq!(ok("250"), "250.00");
        assert_eq!(ok("250.5"), "250.50");
        assert_eq!(ok("1,234.56"), "1234.56");
        assert_eq!(ok("1 234,56"), "1234.56");
        assert_eq!(ok("1234,5"), "1234.50");
        assert_eq!(ok("1,234"), "1234.00");
        assert_eq!(ok("$40"), "40.00");
    }

    #[test]
    fn refuses_what_a_ledger_cannot_hold() {
        for bad in [
            "", "0", "0.00", "-5", "+5", "1.234", "abc", "1.2.3", "1,23,4", "1e5",
        ] {
            assert!(parse_cash_amount(bad).is_err(), "accepted {bad:?}");
        }
        assert!(parse_cash_amount("1000000001").is_err());
    }

    #[test]
    fn server_decimals_stay_exact() {
        let d = parse_server_decimal("1234.567890123456789").unwrap();
        assert_eq!(d.to_string(), "1234.567890123456789");
        assert_eq!(to_wire(parse_server_decimal("10").unwrap()), "10.00");
    }
}
