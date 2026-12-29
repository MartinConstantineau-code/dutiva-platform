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
        .strip_prefix('$')
        .or_else(|| input.strip_suffix('$'))
        .unwrap_or(input)
        .trim();
    let cleaned = normalize_member_number(input, false).ok_or(CoreError::InvalidAmount)?;
    let value = parse_decimal_exact(&cleaned).ok_or(CoreError::InvalidAmount)?;
    if value <= Decimal::ZERO || value.scale() > 2 || value > MAX_CASH_ENTRY {
        return Err(CoreError::InvalidAmount);
    }
    Ok(value.normalize())
}

fn canonical_decimal_input(input: &str) -> Option<String> {
    let (negative, unsigned) = input
        .strip_prefix('-')
        .or_else(|| input.strip_prefix('\u{2212}'))
        .map_or((false, input), |rest| (true, rest));
    let (whole, fraction) = unsigned
        .split_once('.')
        .map_or((unsigned, None), |(w, f)| (w, Some(f)));
    if whole.is_empty()
        || !whole.bytes().all(|b| b.is_ascii_digit())
        || fraction.is_some_and(|f| f.is_empty() || !f.bytes().all(|b| b.is_ascii_digit()))
        || unsigned.matches('.').count() > 1
    {
        return None;
    }
    let whole = whole.trim_start_matches('0');
    let whole = if whole.is_empty() { "0" } else { whole };
    let unsigned = fraction.map_or_else(|| whole.to_owned(), |f| format!("{whole}.{f}"));
    Some(if negative {
        format!("-{unsigned}")
    } else {
        unsigned
    })
}

/// Parses exact fixed-precision decimal text. `rust_decimal` carries a
/// 96-bit coefficient with at most 28 fractional places; text outside that
/// representation is malformed for Dutiva, never rounded into a nearby
/// number.
pub(crate) fn parse_decimal_exact(input: &str) -> Option<Decimal> {
    let input = input.trim();
    let canonical = canonical_decimal_input(input)?;
    let parsed = Decimal::from_str(input).ok()?;
    (parsed.to_string() == canonical).then_some(parsed)
}

/// Parses a decimal the server sent (`numeric` cast to text). Exact, within
/// the fixed-precision representation; anything else is rejected.
///
/// # Errors
/// [`CoreError::Server`] when the server sent something that is not a number
/// the fixed-precision contract can represent exactly.
pub fn parse_server_decimal(input: &str) -> Result<Decimal> {
    parse_decimal_exact(input).ok_or_else(|| CoreError::Server("bad_decimal".into()))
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
    let (negative, unsigned) =
        if let Some(rest) = s.strip_prefix('-').or_else(|| s.strip_prefix('\u{2212}')) {
            (true, rest)
        } else {
            (false, s.as_str())
        };
    if unsigned.is_empty() || unsigned.starts_with('+') {
        return None;
    }
    let dots = unsigned.matches('.').count();
    let commas = unsigned.matches(',').count();
    let digits = |part: &str| !part.is_empty() && part.bytes().all(|b| b.is_ascii_digit());
    let grouping = |part: &str, separator: char| {
        let mut groups = part.split(separator);
        groups.next().is_some_and(|g| digits(g) && g.len() <= 3)
            && groups.all(|g| digits(g) && g.len() == 3)
    };
    let (whole, fraction) = match (dots, commas) {
        (1, _) => {
            let (whole, fraction) = unsigned.split_once('.')?;
            (whole, Some(fraction))
        }
        (0, 1) => {
            let (whole, fraction) = unsigned.split_once(',')?;
            let ambiguous =
                digits(whole) && whole.len() <= 3 && fraction.len() == 3 && !whole.starts_with('0');
            if ambiguous {
                if fractional {
                    return None;
                }
                (unsigned, None)
            } else {
                (whole, Some(fraction))
            }
        }
        (0, _) => (unsigned, None),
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
    let unsigned = if let Some(fraction) = fraction {
        if !digits(fraction) {
            return None;
        }
        format!("{normalized}.{fraction}")
    } else {
        normalized
    };
    if negative {
        Some(format!("-{unsigned}"))
    } else {
        Some(unsigned)
    }
}

/// Parses a member-typed signed decimal after the shared grouping rules.
/// Affixes such as `$` and `%` are the caller's domain and must be removed
/// before this conversion.
#[cfg(any(
    feature = "checkups",
    feature = "economie",
    feature = "hr_workspace",
    feature = "ops_workspace",
    feature = "press_workspace"
))]
pub(crate) fn parse_member_decimal(input: &str) -> Option<Decimal> {
    parse_decimal_exact(&normalize_member_number(input, true)?)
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
            "",
            "0",
            "0.00",
            "-5",
            "+5",
            "1.234",
            "abc",
            "1.2.3",
            "1,23,4",
            "1e5",
            "1,2.50",
            "1$2",
            "1 2 3",
            "1,23,456.78",
            "$$40",
        ] {
            assert!(parse_cash_amount(bad).is_err(), "accepted {bad:?}");
        }
        assert!(parse_cash_amount("1000000001").is_err());
    }

    #[cfg(any(
        feature = "checkups",
        feature = "economie",
        feature = "hr_workspace",
        feature = "ops_workspace",
        feature = "press_workspace"
    ))]
    #[test]
    fn member_decimals_are_signed_grouped_and_never_guessed() {
        assert_eq!(
            parse_member_decimal("-1\u{202f}234,5").map(|d| d.to_string()),
            Some("-1234.5".into())
        );
        assert_eq!(
            parse_member_decimal("\u{2212}5").map(|d| d.to_string()),
            Some("-5".into())
        );
        for bad in ["1,234", "1,23,4", "1 2 3", "+5", "1e3", "1.2.3"] {
            assert_eq!(parse_member_decimal(bad), None, "accepted {bad:?}");
        }
    }

    #[test]
    fn server_decimals_stay_exact() {
        let d = parse_server_decimal("1234.567890123456789").unwrap();
        assert_eq!(d.to_string(), "1234.567890123456789");
        assert_eq!(to_wire(parse_server_decimal("10").unwrap()), "10.00");
        assert_eq!(
            parse_server_decimal("001234.5000").unwrap().to_string(),
            "1234.5000"
        );
        assert_eq!(
            parse_server_decimal("79228162514264337593543950335")
                .unwrap()
                .to_string(),
            "79228162514264337593543950335"
        );
    }

    #[test]
    fn decimals_beyond_fixed_precision_are_rejected_not_rounded() {
        for bad in [
            "150.123456789012345678901234567",
            "79228162514264337593543950336",
            "0.12345678901234567890123456789",
            "1e3",
            "1.",
            ".1",
        ] {
            assert!(parse_server_decimal(bad).is_err(), "accepted {bad:?}");
        }
    }
}
