//! Dutiva HR's statutory estimates (ADR-0019): the employment-standards
//! minimums an employer can check before a decision, in fixed-precision
//! decimal (AGENTS.md rule 6).
//!
//! Ported from the HR product's grounded table
//! (`src/features/app/advisor/safety/statutoryNotice.ts` in `dutiva-canada/hr`)
//! and its overtime widget, which the HR fact sheet (`docs/CANONICAL_FACTS.md`)
//! governs. Scope and safety, as there:
//!
//! - **Statutory floors only.** Never common-law reasonable notice, which is
//!   fact-dependent and may be far higher.
//! - **Ontario is encoded** (Employment Standards Act, 2000: s. 57 notice,
//!   s. 22 overtime). **Québec and Federal are not**: they stay `None`
//!   until a qualified reviewer signs the HR repo's notice-bands review, and
//!   the app hedges and names the statute instead of a figure.
//! - **Fail-safe.** An unencoded jurisdiction gives `None`, never a guessed
//!   number. Every result is an estimate to verify, and the app says so.
//!
//! Statute names and the hedge are words, so they live in `dutiva_l10n`;
//! the core returns codes and amounts only.

use rust_decimal::{Decimal, RoundingStrategy};

use crate::error::{CoreError, Result};
use crate::money::{parse_cash_amount, to_wire};

/// The jurisdictions Dutiva HR supports (its fact sheet: three, no more).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Jurisdiction {
    /// Ontario, Employment Standards Act, 2000.
    Ontario,
    /// Québec, Act respecting labour standards.
    Quebec,
    /// Federal, Canada Labour Code, Part III.
    Federal,
}

impl Jurisdiction {
    /// `ON`, `QC` or `FED`, the HR product's codes; `None` for any other,
    /// which the rules below treat as unencoded (no figure, a hedge).
    #[must_use]
    pub fn from_code(code: &str) -> Option<Self> {
        match code {
            "ON" => Some(Self::Ontario),
            "QC" => Some(Self::Quebec),
            "FED" => Some(Self::Federal),
            _ => None,
        }
    }
}

/// Ontario ESA, 2000 s. 57: (minimum completed months, weeks of notice).
const ONTARIO_NOTICE: [(u32, u32); 9] = [
    (0, 0),  // under 3 months: no statutory notice
    (3, 1),  // 3 months to under 1 year
    (12, 2), // 1 to under 3 years
    (36, 3),
    (48, 4),
    (60, 5),
    (72, 6),
    (84, 7),
    (96, 8), // 8 years and more: the statutory maximum
];

/// Ontario ESA, 2000 s. 22(1): hours beyond this in a work week are overtime.
const ONTARIO_OVERTIME_AFTER: Decimal = Decimal::from_parts(44, 0, 0, false, 0);

/// Ontario ESA, 2000 s. 22(1): overtime pays at least 1.5 times the regular rate.
const ONTARIO_OVERTIME_FACTOR: Decimal = Decimal::from_parts(15, 0, 0, false, 1);

/// Weeks in a year, for a weekly wage from an annual salary.
const WEEKS_PER_YEAR: Decimal = Decimal::from_parts(52, 0, 0, false, 0);

/// The most hours a week holds.
const HOURS_PER_WEEK: Decimal = Decimal::from_parts(168, 0, 0, false, 0);

/// Statutory minimum weeks of notice for `completed_months` of service, or
/// `None` where the jurisdiction's schedule is not encoded. `None` means
/// "no grounded figure: hedge", never zero.
#[must_use]
pub fn notice_weeks(jurisdiction: Jurisdiction, completed_months: u32) -> Option<u32> {
    match jurisdiction {
        Jurisdiction::Ontario => ONTARIO_NOTICE
            .iter()
            .rev()
            .find(|(min, _)| completed_months >= *min)
            .map(|(_, weeks)| *weeks),
        Jurisdiction::Quebec | Jurisdiction::Federal => None,
    }
}

/// An estimate of statutory termination pay in lieu of notice.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TerminationPay {
    /// Weeks of statutory notice.
    pub weeks: u32,
    /// The weekly wage the estimate uses (the annual salary over 52), as a
    /// wire decimal.
    pub weekly_wage: String,
    /// Weeks times the weekly wage, as a wire decimal.
    pub pay: String,
}

/// Statutory termination pay in lieu of notice for an `annual_salary` (a
/// typed amount, like any cash amount) after `completed_months`, or `None`
/// where the jurisdiction is not encoded. Severance (ESA s. 64) is separate
/// and not included.
///
/// # Errors
/// [`CoreError::InvalidAmount`] when the salary is not a positive amount
/// with at most two decimals.
pub fn termination_pay(
    jurisdiction: Jurisdiction,
    completed_months: u32,
    annual_salary: &str,
) -> Result<Option<TerminationPay>> {
    let salary = parse_cash_amount(annual_salary)?;
    let Some(weeks) = notice_weeks(jurisdiction, completed_months) else {
        return Ok(None);
    };
    let weekly = cents(salary / WEEKS_PER_YEAR);
    Ok(Some(TerminationPay {
        weeks,
        weekly_wage: to_wire(weekly),
        pay: to_wire(cents(weekly * Decimal::from(weeks))),
    }))
}

/// An estimate of one week's statutory overtime pay.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OvertimePay {
    /// Hours over the weekly threshold, as a decimal (`"6"`, `"2.5"`).
    pub hours: String,
    /// The weekly threshold the jurisdiction sets (`"44"` in Ontario).
    pub threshold: String,
    /// The overtime rate per hour, as a wire decimal.
    pub rate: String,
    /// Overtime hours times the overtime rate, as a wire decimal.
    pub pay: String,
}

/// One week's statutory overtime pay for `hours_worked` at a regular
/// `hourly_rate` (both typed amounts), or `None` where the jurisdiction is
/// not encoded.
///
/// # Errors
/// [`CoreError::InvalidAmount`] when either is not a positive amount with
/// at most two decimals, or the hours exceed a week's 168.
pub fn overtime_pay(
    jurisdiction: Jurisdiction,
    hours_worked: &str,
    hourly_rate: &str,
) -> Result<Option<OvertimePay>> {
    let hours = parse_cash_amount(hours_worked)?;
    let rate = parse_cash_amount(hourly_rate)?;
    if hours > HOURS_PER_WEEK {
        return Err(CoreError::InvalidAmount);
    }
    let (threshold, factor) = match jurisdiction {
        Jurisdiction::Ontario => (ONTARIO_OVERTIME_AFTER, ONTARIO_OVERTIME_FACTOR),
        Jurisdiction::Quebec | Jurisdiction::Federal => return Ok(None),
    };
    let over = (hours - threshold).max(Decimal::ZERO);
    let ot_rate = rate * factor;
    Ok(Some(OvertimePay {
        hours: over.normalize().to_string(),
        threshold: threshold.to_string(),
        rate: to_wire(cents(ot_rate)),
        pay: to_wire(cents(over * ot_rate)),
    }))
}

/// Rounded to the cent, half away from zero, as payroll rounds.
fn cents(value: Decimal) -> Decimal {
    value.round_dp_with_strategy(2, RoundingStrategy::MidpointAwayFromZero)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ontario_notice_follows_the_s57_bands() {
        let on = Jurisdiction::Ontario;
        for (months, weeks) in [
            (0, 0),
            (2, 0),
            (3, 1),
            (11, 1),
            (12, 2),
            (35, 2),
            (36, 3),
            (72, 6),
            (95, 7),
            (96, 8),
            (400, 8),
        ] {
            assert_eq!(notice_weeks(on, months), Some(weeks), "{months} months");
        }
    }

    #[test]
    fn unencoded_jurisdictions_give_no_figure() {
        for j in [Jurisdiction::Quebec, Jurisdiction::Federal] {
            assert_eq!(notice_weeks(j, 120), None);
            assert_eq!(termination_pay(j, 120, "62400").unwrap(), None);
            assert_eq!(overtime_pay(j, "50", "22").unwrap(), None);
        }
    }

    #[test]
    fn termination_pay_is_weeks_times_the_weekly_wage() {
        // The prototype's sample: six years at CA$62,400 a year.
        let pay = termination_pay(Jurisdiction::Ontario, 72, "62,400")
            .unwrap()
            .unwrap();
        assert_eq!(pay.weeks, 6);
        assert_eq!(pay.weekly_wage, "1200.00");
        assert_eq!(pay.pay, "7200.00");
        // Rounded to the cent: 50,000 / 52 = 961.538...
        let pay = termination_pay(Jurisdiction::Ontario, 12, "50000")
            .unwrap()
            .unwrap();
        assert_eq!(pay.weekly_wage, "961.54");
        assert_eq!(pay.pay, "1923.08");
        // Under three months: zero weeks, a figure, not a hedge.
        let pay = termination_pay(Jurisdiction::Ontario, 2, "50000")
            .unwrap()
            .unwrap();
        assert_eq!((pay.weeks, pay.pay.as_str()), (0, "0.00"));
    }

    #[test]
    fn overtime_is_hours_over_44_at_one_and_a_half() {
        let ot = overtime_pay(Jurisdiction::Ontario, "50", "22")
            .unwrap()
            .unwrap();
        assert_eq!(ot.hours, "6");
        assert_eq!(ot.threshold, "44");
        assert_eq!(ot.rate, "33.00");
        assert_eq!(ot.pay, "198.00");
        let ot = overtime_pay(Jurisdiction::Ontario, "46.5", "19.75")
            .unwrap()
            .unwrap();
        assert_eq!(
            (ot.hours.as_str(), ot.rate.as_str(), ot.pay.as_str()),
            ("2.5", "29.63", "74.06")
        );
        let ot = overtime_pay(Jurisdiction::Ontario, "40", "22")
            .unwrap()
            .unwrap();
        assert_eq!((ot.hours.as_str(), ot.pay.as_str()), ("0", "0.00"));
    }

    #[test]
    fn bad_input_is_refused() {
        let on = Jurisdiction::Ontario;
        assert!(matches!(
            termination_pay(on, 12, "-5"),
            Err(CoreError::InvalidAmount)
        ));
        assert!(matches!(
            termination_pay(on, 12, "abc"),
            Err(CoreError::InvalidAmount)
        ));
        assert!(matches!(
            overtime_pay(on, "169", "22"),
            Err(CoreError::InvalidAmount)
        ));
        assert!(matches!(
            overtime_pay(on, "50", "0"),
            Err(CoreError::InvalidAmount)
        ));
        assert_eq!(Jurisdiction::from_code("AB"), None);
        assert_eq!(Jurisdiction::from_code("QC"), Some(Jurisdiction::Quebec));
    }
}
