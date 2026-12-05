//! Shared memory records mirrored by the binding adapters.
//!
//! These types carry data only; memory rules stay in `dutiva-core`.

/// A memory the member writes, or carries in from another Dutiva app.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct NewMemory {
    /// The memory, 1 to 4,000 characters.
    pub text: String,
    /// One of `KINDS` in `dutiva-core`.
    pub kind: String,
    /// What it is about; set both or neither.
    pub subject_kind: Option<String>,
    /// The thing itself.
    pub subject_ref: Option<String>,
    /// Keep it on this device only.
    pub device_only: bool,
    /// Let the assistant read it. Ignored for a carried copy.
    pub assistant_may_read: bool,
    /// When to ask again (RFC 3339).
    pub review_at: Option<String>,
    /// When it lapses (RFC 3339).
    pub expires_at: Option<String>,
    /// Carried from another Dutiva app or an export (ADR-0002): stored as
    /// `imported`, with no provenance and no assistant consent.
    pub imported: bool,
}
