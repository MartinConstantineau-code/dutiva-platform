//! Dutiva HR facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. HR's rules stay in `dutiva-core`; the adapters
//! mirror these records with compile-checked remote-type support.

/// One month's value.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrMonthPoint {
    /// The month (`YYYY-MM-01`).
    pub month: String,
    /// The value that month.
    pub value: u32,
}

/// A count under a key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrCount {
    /// The key (a jurisdiction).
    pub key: String,
    /// How many.
    pub value: u32,
}

/// One dated expiry.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrExpiry {
    /// The record's id.
    pub id: String,
    /// What expires.
    pub name: String,
    /// Whose it is.
    pub person_id: Option<String>,
    /// Their name.
    pub person_name: Option<String>,
    /// Their jurisdiction.
    pub jurisdiction: Option<String>,
    /// When it expires (`YYYY-MM-DD`).
    pub expiry: String,
    /// Already expired.
    pub expired: bool,
}

/// Expiries in their buckets, soonest first.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrExpiries {
    /// Whether any record of the kind exists at all.
    pub has_records: bool,
    /// Expired.
    pub expired: u32,
    /// Within 30 days.
    pub within_30: u32,
    /// 31 to 60 days.
    pub within_60: u32,
    /// 61 to 90 days.
    pub within_90: u32,
    /// All of them, soonest first.
    pub rows: Vec<HrExpiry>,
}

/// Someone on leave now.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrLeaveNow {
    /// The leave's id; `None` for someone marked on leave with no record.
    pub id: Option<String>,
    /// The person.
    pub person_id: String,
    /// Their name.
    pub name: String,
    /// The leave's type, if there is a record.
    pub leave_type: Option<String>,
    /// A protected leave.
    pub protected: bool,
    /// When they are expected back (`YYYY-MM-DD`), if known.
    pub returns: Option<String>,
    /// Back within 14 days.
    pub imminent: bool,
}
