//! Économie's deterministic Activity intelligence.
//!
//! These queries are exact ledger reads, not advice. They never convert
//! currencies, infer missing facts or write state. Pace projections are clearly
//! separate arithmetic estimates: current net spending multiplied by the number
//! of days in the civil month and divided by elapsed days, rounded half away
//! from zero to the nearest minor unit for presentation only.

use jiff::ToSpan;
use rusqlite::{Connection, ToSql, params, params_from_iter};
use serde::Serialize;

use crate::economie::{economie_civil_date, invalid, parse_date, validate_currency, validate_now};
use crate::error::Result;
use crate::store::Store;

/// Inclusive civil-date range and exact currency for factual Activity totals.
#[derive(Debug, Clone, Serialize)]
pub struct ActivitySummaryInput {
    /// Optional inclusive civil-date lower bound.
    pub start_on: Option<String>,
    /// Optional inclusive civil-date upper bound.
    pub end_on: Option<String>,
    /// ISO 4217 currency. Mixed currencies are never summed or converted.
    pub currency: String,
}

/// Exact aggregate ledger facts for one bounded set of rows.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityTotalSummary {
    /// Gross expense amount in exact minor units.
    pub expense_minor: i64,
    /// Gross refund amount in exact minor units.
    pub refund_minor: i64,
    /// Expenses minus refunds in exact minor units.
    pub net_expense_minor: i64,
    /// Gross income amount in exact minor units.
    pub income_minor: i64,
    /// Rows in the bounded set, including transfers.
    pub transaction_count: i64,
}

/// Exact expense/refund facts for one bucket.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityBucketSummary {
    /// Category id; present for every ordinary expense/refund in the current schema.
    pub category_id: Option<String>,
    /// Gross expense amount in exact minor units.
    pub expense_minor: i64,
    /// Gross refund amount in exact minor units.
    pub refund_minor: i64,
    /// Expenses minus refunds in exact minor units.
    pub net_expense_minor: i64,
    /// Expense/refund rows in the group.
    pub transaction_count: i64,
}

/// Exact expense facts for one mood. Refunds do not carry moods in the ledger,
/// so this group is deliberately expense-only rather than inventing a mood.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityMoodSummary {
    /// Mood vocabulary string, or absent for an expense with no mood.
    pub mood_tag: Option<String>,
    /// Gross expense amount in exact minor units.
    pub expense_minor: i64,
    /// Expense rows in the group.
    pub transaction_count: i64,
}

/// Exact aggregate facts for one civil month.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityMonthSummary {
    /// Civil month in `YYYY-MM` form.
    pub month: String,
    /// Gross expense amount in exact minor units.
    pub expense_minor: i64,
    /// Gross refund amount in exact minor units.
    pub refund_minor: i64,
    /// Expenses minus refunds in exact minor units.
    pub net_expense_minor: i64,
    /// Gross income amount in exact minor units.
    pub income_minor: i64,
    /// Rows in the month, including transfers.
    pub transaction_count: i64,
}

/// Factual Activity totals grouped by bucket, mood and civil month.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivitySummaryReport {
    /// Echoed inclusive lower bound, when one was requested.
    pub start_on: Option<String>,
    /// Echoed inclusive upper bound, when one was requested.
    pub end_on: Option<String>,
    /// Exact currency covered by the report.
    pub currency: String,
    /// Whole-range exact facts.
    pub total: ActivityTotalSummary,
    /// Bucket groups ordered by descending net expense, then stable id.
    pub buckets: Vec<ActivityBucketSummary>,
    /// Mood groups ordered by descending expense, then stable mood key.
    pub moods: Vec<ActivityMoodSummary>,
    /// Month groups ordered newest first.
    pub months: Vec<ActivityMonthSummary>,
}

/// Explicit member-local instant and timezone for deterministic pace reads.
#[derive(Debug, Clone, Serialize)]
pub struct ActivityPaceInput {
    /// Current Unix milliseconds.
    pub now_ms: i64,
    /// IANA timezone used to choose the member's civil month.
    pub timezone: String,
    /// ISO 4217 currency. Mixed currencies are never summed or converted.
    pub currency: String,
}

/// Exact current/previous period facts plus a clearly labelled arithmetic
/// month-end pace projection. The projection is not ledger truth or advice.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityPaceMeasure {
    /// Gross expenses in the current month-to-date period.
    pub current_expense_minor: i64,
    /// Gross refunds in the current month-to-date period.
    pub current_refund_minor: i64,
    /// Current expenses minus refunds.
    pub current_net_expense_minor: i64,
    /// Expense/refund rows in the current period.
    pub current_transaction_count: i64,
    /// Gross expenses in the immediately preceding same-length period.
    pub previous_expense_minor: i64,
    /// Gross refunds in the immediately preceding same-length period.
    pub previous_refund_minor: i64,
    /// Previous expenses minus refunds.
    pub previous_net_expense_minor: i64,
    /// Expense/refund rows in the previous period.
    pub previous_transaction_count: i64,
    /// Current net minus previous net.
    pub net_change_minor: i64,
    /// Deterministic rounded pace projection for the whole civil month.
    pub projected_month_net_expense_minor: i64,
}

/// Pace facts for one bucket.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityBucketPace {
    /// Category id.
    pub category_id: Option<String>,
    /// Exact facts and projection for the bucket.
    pub measure: ActivityPaceMeasure,
}

/// Expense-only pace facts for one mood.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityMoodPace {
    /// Mood vocabulary string, or absent for expenses with no mood.
    pub mood_tag: Option<String>,
    /// Exact facts and projection for the mood.
    pub measure: ActivityPaceMeasure,
}

/// Deterministic month pace evidence. The comparison period is the same number
/// of civil days immediately before the current month; exact boundaries are
/// returned so a client can explain the evidence without reimplementing it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ActivityPaceReport {
    /// Current civil month in `YYYY-MM` form.
    pub month: String,
    /// Inclusive first day of the current month.
    pub current_start_on: String,
    /// Inclusive member-local current date.
    pub current_end_on: String,
    /// Inclusive first day of the comparison period.
    pub previous_start_on: String,
    /// Inclusive final day of the comparison period.
    pub previous_end_on: String,
    /// Elapsed days in the current month, including today.
    pub elapsed_days: i64,
    /// Total civil days in the current month.
    pub days_in_month: i64,
    /// Exact currency covered by the report.
    pub currency: String,
    /// Whole-ledger pace measure for this currency.
    pub total: ActivityPaceMeasure,
    /// Bucket pace rows ordered by descending current net expense, then stable id.
    pub buckets: Vec<ActivityBucketPace>,
    /// Mood pace rows ordered by descending current expense, then stable mood key.
    pub moods: Vec<ActivityMoodPace>,
}

#[derive(Debug, Clone, Copy)]
struct TotalParts {
    expense_minor: i64,
    refund_minor: i64,
    income_minor: i64,
    transaction_count: i64,
}

impl TotalParts {
    fn net_expense_minor(self) -> i64 {
        self.expense_minor - self.refund_minor
    }
}

fn validate_range(start_on: Option<&str>, end_on: Option<&str>) -> Result<()> {
    if let Some(start) = start_on {
        parse_date(start)?;
    }
    if let Some(end) = end_on {
        parse_date(end)?;
    }
    if let (Some(start), Some(end)) = (start_on, end_on)
        && start > end
    {
        return Err(invalid("date_range_inverted"));
    }
    Ok(())
}

fn range_where(
    start_on: Option<&str>,
    end_on: Option<&str>,
    currency: &str,
) -> (String, Vec<Box<dyn ToSql>>) {
    let mut filters = vec!["currency = ?".to_owned()];
    let mut values: Vec<Box<dyn ToSql>> = vec![Box::new(currency.to_owned())];
    if let Some(start) = start_on {
        filters.push("occurred_on >= ?".to_owned());
        values.push(Box::new(start.to_owned()));
    }
    if let Some(end) = end_on {
        filters.push("occurred_on <= ?".to_owned());
        values.push(Box::new(end.to_owned()));
    }
    (format!("WHERE {}", filters.join(" AND ")), values)
}

fn total_parts(
    conn: &Connection,
    where_sql: &str,
    values: Vec<Box<dyn ToSql>>,
) -> Result<TotalParts> {
    let sql = format!(
        "SELECT COALESCE(SUM(CASE WHEN entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='income' THEN amount_minor ELSE 0 END),0),
                COUNT(*)
         FROM economie_transactions
         {where_sql}"
    );
    let mut statement = conn.prepare(&sql)?;
    statement
        .query_row(params_from_iter(values), |row| {
            Ok(TotalParts {
                expense_minor: row.get(0)?,
                refund_minor: row.get(1)?,
                income_minor: row.get(2)?,
                transaction_count: row.get(3)?,
            })
        })
        .map_err(Into::into)
}

fn total_summary(parts: TotalParts) -> ActivityTotalSummary {
    ActivityTotalSummary {
        expense_minor: parts.expense_minor,
        refund_minor: parts.refund_minor,
        net_expense_minor: parts.net_expense_minor(),
        income_minor: parts.income_minor,
        transaction_count: parts.transaction_count,
    }
}

fn total_in_range(
    conn: &Connection,
    start_on: &str,
    end_on: &str,
    currency: &str,
) -> Result<TotalParts> {
    conn.query_row(
        "SELECT COALESCE(SUM(CASE WHEN entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='income' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type IN ('expense','refund') THEN 1 ELSE 0 END),0)
         FROM economie_transactions
         WHERE currency = ?1 AND occurred_on BETWEEN ?2 AND ?3",
        params![currency, start_on, end_on],
        |row| {
            Ok(TotalParts {
                expense_minor: row.get(0)?,
                refund_minor: row.get(1)?,
                income_minor: row.get(2)?,
                transaction_count: row.get(3)?,
            })
        },
    )
    .map_err(Into::into)
}

fn rounded_proportional_minor(
    value: i64,
    numerator_days: i64,
    denominator_days: i64,
) -> Result<i64> {
    let numerator = i128::from(value) * i128::from(numerator_days);
    let denominator = i128::from(denominator_days);
    let rounded = if numerator >= 0 {
        (numerator + denominator / 2) / denominator
    } else {
        -((-numerator + denominator / 2) / denominator)
    };
    i64::try_from(rounded).map_err(|_| invalid("amount_out_of_bounds"))
}

fn pace_measure(
    current: TotalParts,
    previous: TotalParts,
    elapsed_days: i64,
    days_in_month: i64,
) -> Result<ActivityPaceMeasure> {
    let current_net = current.net_expense_minor();
    let previous_net = previous.net_expense_minor();
    Ok(ActivityPaceMeasure {
        current_expense_minor: current.expense_minor,
        current_refund_minor: current.refund_minor,
        current_net_expense_minor: current_net,
        current_transaction_count: current.transaction_count,
        previous_expense_minor: previous.expense_minor,
        previous_refund_minor: previous.refund_minor,
        previous_net_expense_minor: previous_net,
        previous_transaction_count: previous.transaction_count,
        net_change_minor: current_net - previous_net,
        projected_month_net_expense_minor: rounded_proportional_minor(
            current_net,
            days_in_month,
            elapsed_days,
        )?,
    })
}

fn summary_buckets(
    conn: &Connection,
    start_on: Option<&str>,
    end_on: Option<&str>,
    currency: &str,
) -> Result<Vec<ActivityBucketSummary>> {
    let (where_sql, values) = range_where(start_on, end_on, currency);
    let sql = format!(
        "SELECT category_id,
                COALESCE(SUM(CASE WHEN entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COUNT(*)
         FROM economie_transactions
         {where_sql} AND entry_type IN ('expense','refund')
         GROUP BY category_id
         ORDER BY (COALESCE(SUM(CASE WHEN entry_type='expense' THEN amount_minor ELSE 0 END),0) -
                   COALESCE(SUM(CASE WHEN entry_type='refund' THEN amount_minor ELSE 0 END),0)) DESC,
                  category_id"
    );
    let mut statement = conn.prepare(&sql)?;
    statement
        .query_map(params_from_iter(values), |row| {
            let expense_minor: i64 = row.get(1)?;
            let refund_minor: i64 = row.get(2)?;
            Ok(ActivityBucketSummary {
                category_id: row.get(0)?,
                expense_minor,
                refund_minor,
                net_expense_minor: expense_minor - refund_minor,
                transaction_count: row.get(3)?,
            })
        })?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(Into::into)
}

fn summary_moods(
    conn: &Connection,
    start_on: Option<&str>,
    end_on: Option<&str>,
    currency: &str,
) -> Result<Vec<ActivityMoodSummary>> {
    let (where_sql, values) = range_where(start_on, end_on, currency);
    let sql = format!(
        "SELECT mood_tag,
                COALESCE(SUM(amount_minor),0),
                COUNT(*)
         FROM economie_transactions
         {where_sql} AND entry_type = 'expense'
         GROUP BY mood_tag
         ORDER BY COALESCE(SUM(amount_minor),0) DESC, mood_tag"
    );
    let mut statement = conn.prepare(&sql)?;
    statement
        .query_map(params_from_iter(values), |row| {
            Ok(ActivityMoodSummary {
                mood_tag: row.get(0)?,
                expense_minor: row.get(1)?,
                transaction_count: row.get(2)?,
            })
        })?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(Into::into)
}

fn summary_months(
    conn: &Connection,
    start_on: Option<&str>,
    end_on: Option<&str>,
    currency: &str,
) -> Result<Vec<ActivityMonthSummary>> {
    let (where_sql, values) = range_where(start_on, end_on, currency);
    let sql = format!(
        "SELECT substr(occurred_on,1,7),
                COALESCE(SUM(CASE WHEN entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN entry_type='income' THEN amount_minor ELSE 0 END),0),
                COUNT(*)
         FROM economie_transactions
         {where_sql}
         GROUP BY substr(occurred_on,1,7)
         ORDER BY substr(occurred_on,1,7) DESC"
    );
    let mut statement = conn.prepare(&sql)?;
    statement
        .query_map(params_from_iter(values), |row| {
            let expense_minor: i64 = row.get(1)?;
            let refund_minor: i64 = row.get(2)?;
            Ok(ActivityMonthSummary {
                month: row.get(0)?,
                expense_minor,
                refund_minor,
                net_expense_minor: expense_minor - refund_minor,
                income_minor: row.get(3)?,
                transaction_count: row.get(4)?,
            })
        })?
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(Into::into)
}

#[allow(clippy::too_many_arguments)]
fn pace_buckets(
    conn: &Connection,
    current_start_on: &str,
    current_end_on: &str,
    previous_start_on: &str,
    previous_end_on: &str,
    currency: &str,
    elapsed_days: i64,
    days_in_month: i64,
) -> Result<Vec<ActivityBucketPace>> {
    let mut statement = conn.prepare(
        "SELECT category_id,
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 AND entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 AND entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 THEN 1 ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?3 AND ?4 AND entry_type='expense' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?3 AND ?4 AND entry_type='refund' THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?3 AND ?4 THEN 1 ELSE 0 END),0)
         FROM economie_transactions
         WHERE currency = ?5
           AND entry_type IN ('expense','refund')
           AND occurred_on BETWEEN ?3 AND ?2
         GROUP BY category_id
         ORDER BY (COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 AND entry_type='expense' THEN amount_minor ELSE 0 END),0) -
                   COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 AND entry_type='refund' THEN amount_minor ELSE 0 END),0)) DESC,
                  category_id",
    )?;
    let rows = statement
        .query_map(
            params![
                current_start_on,
                current_end_on,
                previous_start_on,
                previous_end_on,
                currency
            ],
            |row| {
                Ok((
                    row.get::<_, Option<String>>(0)?,
                    TotalParts {
                        expense_minor: row.get(1)?,
                        refund_minor: row.get(2)?,
                        income_minor: 0,
                        transaction_count: row.get(3)?,
                    },
                    TotalParts {
                        expense_minor: row.get(4)?,
                        refund_minor: row.get(5)?,
                        income_minor: 0,
                        transaction_count: row.get(6)?,
                    },
                ))
            },
        )?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    rows.into_iter()
        .map(|(category_id, current, previous)| {
            Ok(ActivityBucketPace {
                category_id,
                measure: pace_measure(current, previous, elapsed_days, days_in_month)?,
            })
        })
        .collect()
}

#[allow(clippy::too_many_arguments)]
fn pace_moods(
    conn: &Connection,
    current_start_on: &str,
    current_end_on: &str,
    previous_start_on: &str,
    previous_end_on: &str,
    currency: &str,
    elapsed_days: i64,
    days_in_month: i64,
) -> Result<Vec<ActivityMoodPace>> {
    let mut statement = conn.prepare(
        "SELECT mood_tag,
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 THEN 1 ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?3 AND ?4 THEN amount_minor ELSE 0 END),0),
                COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?3 AND ?4 THEN 1 ELSE 0 END),0)
         FROM economie_transactions
         WHERE currency = ?5
           AND entry_type = 'expense'
           AND occurred_on BETWEEN ?3 AND ?2
         GROUP BY mood_tag
         ORDER BY COALESCE(SUM(CASE WHEN occurred_on BETWEEN ?1 AND ?2 THEN amount_minor ELSE 0 END),0) DESC,
                  mood_tag",
    )?;
    let rows = statement
        .query_map(
            params![
                current_start_on,
                current_end_on,
                previous_start_on,
                previous_end_on,
                currency
            ],
            |row| {
                Ok((
                    row.get::<_, Option<String>>(0)?,
                    TotalParts {
                        expense_minor: row.get(1)?,
                        refund_minor: 0,
                        income_minor: 0,
                        transaction_count: row.get(2)?,
                    },
                    TotalParts {
                        expense_minor: row.get(3)?,
                        refund_minor: 0,
                        income_minor: 0,
                        transaction_count: row.get(4)?,
                    },
                ))
            },
        )?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    rows.into_iter()
        .map(|(mood_tag, current, previous)| {
            Ok(ActivityMoodPace {
                mood_tag,
                measure: pace_measure(current, previous, elapsed_days, days_in_month)?,
            })
        })
        .collect()
}

impl Store {
    /// Reads exact factual Activity summaries grouped by bucket, mood and month.
    ///
    /// # Errors
    /// Validation or store failures.
    pub fn economie_activity_summary(
        &self,
        input: ActivitySummaryInput,
    ) -> Result<ActivitySummaryReport> {
        validate_currency(&input.currency)?;
        validate_range(input.start_on.as_deref(), input.end_on.as_deref())?;
        let (where_sql, values) = range_where(
            input.start_on.as_deref(),
            input.end_on.as_deref(),
            &input.currency,
        );
        let total = total_summary(total_parts(&self.conn, &where_sql, values)?);

        let buckets = summary_buckets(
            &self.conn,
            input.start_on.as_deref(),
            input.end_on.as_deref(),
            &input.currency,
        )?;
        let moods = summary_moods(
            &self.conn,
            input.start_on.as_deref(),
            input.end_on.as_deref(),
            &input.currency,
        )?;
        let months = summary_months(
            &self.conn,
            input.start_on.as_deref(),
            input.end_on.as_deref(),
            &input.currency,
        )?;

        Ok(ActivitySummaryReport {
            start_on: input.start_on,
            end_on: input.end_on,
            currency: input.currency,
            total,
            buckets,
            moods,
            months,
        })
    }

    /// Reads deterministic current-month pace facts with exact evidence dates.
    ///
    /// # Errors
    /// Validation, date arithmetic or store failures.
    pub fn economie_activity_pace(&self, input: ActivityPaceInput) -> Result<ActivityPaceReport> {
        validate_now(input.now_ms)?;
        validate_currency(&input.currency)?;
        let today = parse_date(&economie_civil_date(input.now_ms, &input.timezone)?)?;
        let first = jiff::civil::date(today.year(), today.month(), 1);
        let elapsed_days = i64::from(today.day());
        let days_in_month = i64::from(first.days_in_month());
        let previous_start = first
            .checked_sub(elapsed_days.days())
            .map_err(|_| invalid("bad_date"))?;
        let previous_end = first
            .checked_sub(1.days())
            .map_err(|_| invalid("bad_date"))?;
        let current_start_on = first.to_string();
        let current_end_on = today.to_string();
        let previous_start_on = previous_start.to_string();
        let previous_end_on = previous_end.to_string();

        let current = total_in_range(
            &self.conn,
            &current_start_on,
            &current_end_on,
            &input.currency,
        )?;
        let previous = total_in_range(
            &self.conn,
            &previous_start_on,
            &previous_end_on,
            &input.currency,
        )?;
        let total = pace_measure(current, previous, elapsed_days, days_in_month)?;

        let buckets = pace_buckets(
            &self.conn,
            &current_start_on,
            &current_end_on,
            &previous_start_on,
            &previous_end_on,
            &input.currency,
            elapsed_days,
            days_in_month,
        )?;
        let moods = pace_moods(
            &self.conn,
            &current_start_on,
            &current_end_on,
            &previous_start_on,
            &previous_end_on,
            &input.currency,
            elapsed_days,
            days_in_month,
        )?;

        Ok(ActivityPaceReport {
            month: format!("{:04}-{:02}", today.year(), today.month()),
            current_start_on,
            current_end_on,
            previous_start_on,
            previous_end_on,
            elapsed_days,
            days_in_month,
            currency: input.currency,
            total,
            buckets,
            moods,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::economie::{
        AccountType, EntryType, MoodTag, NewAccount, NewCategory, NewTransaction, TaxReviewFilter,
        TransactionPageInput,
    };
    use crate::error::CoreError;

    const CAD: &str = "CAD";
    const NOW_MS: i64 = 1_767_000_100_000;
    const ZONE: &str = "America/Toronto";

    fn store() -> Store {
        Store::open_economie_in_memory(&[7; 32]).unwrap()
    }

    fn account(store: &Store) -> String {
        store
            .economie_create_account(NewAccount {
                operation_id: "op-activity-account".to_owned(),
                name: "Chequing".to_owned(),
                account_type: AccountType::Chequing,
                currency: CAD.to_owned(),
                opening_balance_minor: 100_000,
                credit_limit_minor: 0,
                now_ms: NOW_MS,
                timezone: ZONE.to_owned(),
            })
            .unwrap()
    }

    fn category(store: &Store, operation: &str, name: &str) -> String {
        store
            .economie_create_category(NewCategory {
                operation_id: operation.to_owned(),
                name: name.to_owned(),
                icon_key: "groceries".to_owned(),
                color_key: "green".to_owned(),
                currency: CAD.to_owned(),
                now_ms: NOW_MS,
            })
            .unwrap()
    }

    #[allow(clippy::too_many_arguments)]
    fn transaction(
        store: &Store,
        operation: &str,
        account: &str,
        category: Option<&str>,
        title: &str,
        amount: i64,
        occurred_on: &str,
        entry_type: EntryType,
        mood: Option<MoodTag>,
        note: Option<&str>,
        tax: bool,
    ) -> String {
        store
            .economie_create_transaction(NewTransaction {
                operation_id: operation.to_owned(),
                title: title.to_owned(),
                amount_minor: amount,
                currency: CAD.to_owned(),
                entry_type,
                account_id: Some(account.to_owned()),
                category_id: category.map(str::to_owned),
                mood_tag: mood,
                note: note.map(str::to_owned),
                occurred_on: occurred_on.to_owned(),
                occurred_at_ms: None,
                transfer_to_account_id: None,
                transfer_to_amount_minor: None,
                reconciliation_account_id: None,
                is_pre_tax_income: false,
                is_tax_deductible: tax,
                tax_category: tax.then(|| "business".to_owned()),
                now_ms: NOW_MS,
                timezone: ZONE.to_owned(),
            })
            .unwrap()
    }

    struct Fixture {
        store: Store,
        groceries: String,
        fun: String,
    }

    fn fixture() -> Fixture {
        let store = store();
        let account = account(&store);
        let groceries = category(&store, "op-cat-groceries", "Groceries");
        let fun = category(&store, "op-cat-fun", "Fun");
        transaction(
            &store,
            "op-dec-grocery-essential",
            &account,
            Some(&groceries),
            "Milk market",
            3_100,
            "2025-12-02",
            EntryType::Expense,
            Some(MoodTag::Essential),
            Some("Milk and basics"),
            false,
        );
        transaction(
            &store,
            "op-dec-grocery-impulse",
            &account,
            Some(&groceries),
            "Snack run",
            1_000,
            "2025-12-03",
            EntryType::Expense,
            Some(MoodTag::Impulse),
            None,
            true,
        );
        transaction(
            &store,
            "op-dec-refund",
            &account,
            Some(&groceries),
            "Market refund",
            500,
            "2025-12-04",
            EntryType::Refund,
            None,
            None,
            false,
        );
        transaction(
            &store,
            "op-dec-fun",
            &account,
            Some(&fun),
            "Movie night",
            800,
            "2025-12-05",
            EntryType::Expense,
            Some(MoodTag::Treat),
            None,
            false,
        );
        transaction(
            &store,
            "op-dec-income",
            &account,
            None,
            "Paycheque",
            5_000,
            "2025-12-06",
            EntryType::Income,
            None,
            None,
            false,
        );
        transaction(
            &store,
            "op-nov-in-window",
            &account,
            Some(&groceries),
            "Previous groceries",
            1_550,
            "2025-11-20",
            EntryType::Expense,
            Some(MoodTag::Essential),
            None,
            false,
        );
        transaction(
            &store,
            "op-nov-outside-window",
            &account,
            Some(&groceries),
            "Older groceries",
            999,
            "2025-11-10",
            EntryType::Expense,
            Some(MoodTag::Essential),
            None,
            false,
        );
        Fixture {
            store,
            groceries,
            fun,
        }
    }

    fn page_input() -> TransactionPageInput {
        TransactionPageInput {
            page_size: 50,
            cursor: None,
            start_on: None,
            end_on: None,
            account_id: None,
            category_id: None,
            entry_type: None,
            mood_tag: None,
            tax_review: None,
            search_text: None,
        }
    }

    #[test]
    fn history_search_filters_title_note_mood_tax_and_wildcards_literally() {
        let fixture = fixture();
        let mut input = page_input();
        input.search_text = Some("MILK".to_owned());
        let rows = fixture
            .store
            .economie_transaction_page(input.clone())
            .unwrap()
            .rows;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].title, "Milk market");

        input.search_text = Some("%".to_owned());
        assert_eq!(
            fixture
                .store
                .economie_transaction_page(input.clone())
                .unwrap()
                .rows
                .len(),
            0
        );

        input.search_text = None;
        input.mood_tag = Some("impulse".to_owned());
        let rows = fixture
            .store
            .economie_transaction_page(input.clone())
            .unwrap()
            .rows;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].title, "Snack run");

        input.mood_tag = None;
        input.tax_review = Some(TaxReviewFilter::Flagged);
        let rows = fixture
            .store
            .economie_transaction_page(input.clone())
            .unwrap()
            .rows;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].title, "Snack run");

        input.tax_review = Some(TaxReviewFilter::Unflagged);
        let rows = fixture.store.economie_transaction_page(input).unwrap().rows;
        assert!(rows.len() > 1);
        assert!(rows.iter().all(|row| !row.is_tax_deductible));
    }

    #[test]
    fn activity_summary_groups_exact_bucket_mood_and_month_facts() {
        let fixture = fixture();
        let report = fixture
            .store
            .economie_activity_summary(ActivitySummaryInput {
                start_on: Some("2025-12-01".to_owned()),
                end_on: Some("2025-12-31".to_owned()),
                currency: CAD.to_owned(),
            })
            .unwrap();

        assert_eq!(report.total.expense_minor, 4_900);
        assert_eq!(report.total.refund_minor, 500);
        assert_eq!(report.total.net_expense_minor, 4_400);
        assert_eq!(report.total.income_minor, 5_000);
        assert_eq!(report.total.transaction_count, 5);

        let groceries = report
            .buckets
            .iter()
            .find(|row| row.category_id.as_deref() == Some(fixture.groceries.as_str()))
            .unwrap();
        assert_eq!(groceries.net_expense_minor, 3_600);
        assert_eq!(groceries.transaction_count, 3);
        let fun = report
            .buckets
            .iter()
            .find(|row| row.category_id.as_deref() == Some(fixture.fun.as_str()))
            .unwrap();
        assert_eq!(fun.net_expense_minor, 800);

        let essential = report
            .moods
            .iter()
            .find(|row| row.mood_tag.as_deref() == Some("essential"))
            .unwrap();
        assert_eq!(essential.expense_minor, 3_100);
        let impulse = report
            .moods
            .iter()
            .find(|row| row.mood_tag.as_deref() == Some("impulse"))
            .unwrap();
        assert_eq!(impulse.expense_minor, 1_000);

        assert_eq!(report.months.len(), 1);
        assert_eq!(report.months[0].month, "2025-12");
        assert_eq!(report.months[0].net_expense_minor, 4_400);
    }

    #[test]
    fn activity_pace_uses_month_to_date_and_previous_same_length_period() {
        let fixture = fixture();
        let report = fixture
            .store
            .economie_activity_pace(ActivityPaceInput {
                now_ms: 1_765_818_000_000,
                timezone: ZONE.to_owned(),
                currency: CAD.to_owned(),
            })
            .unwrap();

        assert_eq!(report.month, "2025-12");
        assert_eq!(report.current_start_on, "2025-12-01");
        assert_eq!(report.current_end_on, "2025-12-15");
        assert_eq!(report.previous_start_on, "2025-11-16");
        assert_eq!(report.previous_end_on, "2025-11-30");
        assert_eq!(report.elapsed_days, 15);
        assert_eq!(report.days_in_month, 31);

        assert_eq!(report.total.current_expense_minor, 4_900);
        assert_eq!(report.total.current_refund_minor, 500);
        assert_eq!(report.total.current_net_expense_minor, 4_400);
        assert_eq!(report.total.previous_net_expense_minor, 1_550);
        assert_eq!(report.total.net_change_minor, 2_850);
        assert_eq!(report.total.projected_month_net_expense_minor, 9_093);

        let groceries = report
            .buckets
            .iter()
            .find(|row| row.category_id.as_deref() == Some(fixture.groceries.as_str()))
            .unwrap();
        assert_eq!(groceries.measure.current_net_expense_minor, 3_600);
        assert_eq!(groceries.measure.previous_net_expense_minor, 1_550);
        assert_eq!(groceries.measure.projected_month_net_expense_minor, 7_440);

        let impulse = report
            .moods
            .iter()
            .find(|row| row.mood_tag.as_deref() == Some("impulse"))
            .unwrap();
        assert_eq!(impulse.measure.current_expense_minor, 1_000);
        assert_eq!(impulse.measure.previous_expense_minor, 0);
    }

    #[test]
    fn activity_inputs_validate_dates_currency_time_and_timezone() {
        let fixture = fixture();
        let error = fixture
            .store
            .economie_activity_summary(ActivitySummaryInput {
                start_on: Some("2025-12-31".to_owned()),
                end_on: Some("2025-12-01".to_owned()),
                currency: CAD.to_owned(),
            })
            .unwrap_err();
        assert!(matches!(error, CoreError::InvalidEconomie(code) if code == "date_range_inverted"));

        let error = fixture
            .store
            .economie_activity_pace(ActivityPaceInput {
                now_ms: 1_765_818_000_000,
                timezone: "not-a-zone".to_owned(),
                currency: CAD.to_owned(),
            })
            .unwrap_err();
        assert!(matches!(error, CoreError::InvalidEconomie(code) if code == "bad_timezone"));
    }
}
