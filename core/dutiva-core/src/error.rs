//! One error type for every caller of the core. Each variant is something a
//! UI can act on; none of them carries a secret, a token or a row's content.

/// Everything the core can fail with.
#[derive(Debug, thiserror::Error)]
pub enum CoreError {
    /// The amount is not a positive number with at most two decimals.
    #[error("invalid_amount")]
    InvalidAmount,
    /// A withdrawal larger than the account's balance (including pending moves).
    #[error("overdraft")]
    Overdraft,
    /// The entry may already have reached the server (it is being sent, a
    /// send was tried, or it synced), so the device can no longer cancel it.
    #[error("already_sent")]
    AlreadySent,
    /// The account is not in this device's copy of the book.
    #[error("account_not_found")]
    AccountNotFound,
    /// A memory that breaks the record's rules: blank or too long, an
    /// unknown kind, half a subject, a bad date, or a change its state
    /// does not allow (consent on a draft, say).
    #[error("invalid_memory")]
    InvalidMemory,
    /// The memory is not on this device, or it was deleted.
    #[error("memory_not_found")]
    MemoryNotFound,
    /// A check-in that breaks its rules: a malformed day, a mood or energy
    /// outside 1 to 5, nothing said at all, or a product without check-ins.
    #[error("invalid_checkin")]
    InvalidCheckin,
    /// A message to Mira that cannot be sent: empty, over 4,000
    /// characters, an unknown language, a malformed conversation cursor, a
    /// proposal that is not pending, or a product without Mira.
    #[error("invalid_message")]
    InvalidMessage,
    /// A field-guide change that breaks its rules: an unknown section, a
    /// kind the section does not take, blank or long words, a mode outside
    /// the day-modes section, sharing the hard-day card, a line that is
    /// gone, or a product without a guide.
    #[error("invalid_guide")]
    InvalidGuide,
    /// An exercise or path change its rules do not allow: a second active
    /// path, a step the path does not have, a path that is not active, or
    /// a product without them.
    #[error("invalid_practice")]
    InvalidPractice,
    /// A community post or report the rules refuse before sending: empty
    /// or over 1,200 characters, an unknown report reason, a long note, a
    /// post that is not there, a malformed note cursor, or a product without
    /// a community.
    #[error("invalid_post")]
    InvalidPost,
    /// A topic key outside the fixed list, or a source that is not
    /// `member` or `mira`.
    #[error("invalid_topic")]
    InvalidTopic,
    /// A photo refused before it leaves the device: `type` (not a JPEG,
    /// PNG or WebP) or `size` (over 5 MiB).
    #[error("invalid_photo: {0}")]
    InvalidPhoto(String),
    /// Speech from an exact source refused: `wav` (not a WAV file, cut
    /// short, no samples, or over a minute), `encoding` (not 16-bit PCM
    /// mono), `rate` (outside 8 to 48 kHz), `base64`, `part` (a stream line
    /// that is not a speech part), `order` (a part out of order), `voice` (not
    /// a voice id, or a part in another voice than the call's), `truncated`
    /// (a stream without its end), or `recipe` (not a voice recipe).
    #[error("invalid_speech: {0}")]
    InvalidSpeech(String),
    /// An HR change its rules refuse (ADR-0020): the code names the rule —
    /// `blank_name`, `blank_title`, `blank_note`, `bad_email`, `bad_date`,
    /// `ends_before_start`, `bad_jurisdiction`, `bad_status`,
    /// `bad_case_type`, `bad_employment_type`, `bad_person`, `bad_manager`,
    /// `bad_category`, `bad_priority`, `bad_severity`, `no_template`,
    /// `missing_answers`, `bad_language`, `pending_sync`, `no_signers`,
    /// `no_flow`, `no_step`, `bad_answer`, `no_kind`, `bad_number`,
    /// `bad_role`, `bad_module`, `bad_plan`, `not_yourself`, `legal_hold`,
    /// `not_signed`, `export_limit`, `bad_link`, `sign_limit`, `already_done`,
    /// `no_signature`, `unknown_tool`, `bad_param`, `already_sent`,
    /// `too_many_files`, `unsupported_file`, `file_too_large`, `empty_file`,
    /// `unreadable_file`, `too_much_text`, `image_dutiva_only`, `bad_address`,
    /// `bad_secret_name`, `bad_modality`, `blank_model`, `not_requested`, `too_late`,
    /// `wrong_name`, `already_requested`, `billing_active`, `last_owner`, `too_long`, `not_found`, `no_case`, `no_organization`,
    /// `not_a_member`, `not_allowed` (the member's role or scope does not
    /// write it), or `not_hr` (another product).
    #[error("invalid_hr: {0}")]
    InvalidHr(String),
    /// A candidate's change the Careers rules refuse (`careers.rs`,
    /// ADR-0026): `blank_name`, `bad_email`, `bad_url`, `bad_work_authorization`,
    /// `too_long`, `no_profile`, `no_posting`, `posting_closed`,
    /// `already_applied`, `blank_resume`, `blank_job`, `not_found`, `application_closed`,
    /// `unsupported_file`, `file_too_large`, `unreadable_file`, `last_owner`,
    /// or `not_careers` (another product).
    #[error("invalid_careers: {0}")]
    InvalidCareers(String),
    /// A Library change its rules refuse (`shelf.rs`, ADR-0028):
    /// `too_large`, `empty_file`, `no_import`, `out_of_order`,
    /// `incomplete`, `not_found`, `unreadable`, `wrong_key`, `blank_title`,
    /// `too_long`, `too_many_tags`, `bad_kind`, `bad_sort`, `blank_name`,
    /// `name_taken`, `not_deleted`, `not_streamable`, `no_stream`,
    /// `large_upload_waits`, or `not_library` (another product).
    #[error("invalid_shelf: {0}")]
    InvalidShelf(String),
    /// A Press change its rules refuse (`press.rs`, ADR-0022): `blank_name`,
    /// `blank_title`, `blank_subject`, `too_long`, `bad_channel`,
    /// `bad_status`, `bad_kind`, `bad_market`, `bad_language`,
    /// `bad_sentiment`, `bad_amount`, `bad_date`, `ends_before_start`,
    /// `no_time`, `no_address`, `bad_url`, `bad_email`, `bad_slug`,
    /// `slug_taken`, `duplicate`, `published`, `not_published`,
    /// `not_bilingual`, `no_contact`, `no_email`, `already_sent`,
    /// `not_sent`, `not_found`, `no_organization`, `bad_organization`,
    /// `not_a_member`, `last_owner`, `not_signed_in`, or `not_press`
    /// (another product).
    #[error("invalid_press: {0}")]
    InvalidPress(String),
    /// A Sentinel change its rules refuse (`sentinel.rs`,
    /// `sentinel_book.rs`, ADR-0024): `bad_kind`, `bad_identifier`,
    /// `identifier_fixed`, `kind_fixed`, `duplicate`, `bad_criticality`,
    /// `bad_stack`, `bad_policy`, `bad_port`, `too_many_ports`, `bad_tag`,
    /// `bad_cadence`, `bad_severity`, `bad_scope`, `bad_params`,
    /// `blank_title`, `blank_value`, `blank_reason`, `blank_name`,
    /// `too_long`, `bad_status`, `resolved`, `revoked`, `bad_expiry`,
    /// `bad_claim`, `no_subject`, `bad_framework`, `bad_method`,
    /// `verified`, `archived`, `no_challenge`, `empty_file`,
    /// `file_too_large`, `bad_format`, `bad_email`, `bad_role`,
    /// `bad_date`, `admin_only` (an owner's or admin's), `not_allowed`,
    /// `name_mismatch`, `not_requested`, `last_owner`, `not_found`,
    /// `no_organization`, `bad_organization`, `not_a_member`,
    /// `not_signed_in`, or `not_sentinel` (another product).
    #[error("invalid_sentinel: {0}")]
    InvalidSentinel(String),
    /// An Ops change its rules refuse (`ops.rs` and its modules, ADR-0023):
    /// the code names the rule — `blank_name`, `blank_title`, `too_long`,
    /// `bad_kind`, `bad_type`, `bad_status`, `bad_stage`, `terminal_stage`,
    /// `bad_reason`, `bad_channel`, `bad_direction`, `bad_priority`,
    /// `bad_source`, `bad_recurrence`, `bad_position`, `bad_offset`,
    /// `no_steps`, `bad_subject`, `approval_needs_manager`, `approval_not_own`,
    /// `approval_decided`, `bad_folder`, `bad_tag`, `no_version`, `bad_entity`,
    /// `immutable`, `duplicate`, `bad_merge`, `bad_email`, `bad_member`,
    /// `bad_date`, `bad_amount`, `bad_currency`, `wrong_currency`,
    /// `currency_fixed`, `over_committed`, `bad_percent`, `bad_number`,
    /// `entity_cycle`, `already_filed`, `bad_role`, `bad_modules`,
    /// `bad_expiry`, `no_company`, `no_plan`, `no_entity`, `no_party`,
    /// `no_account`, `no_commitment`, `not_allowed`, `not_found`,
    /// `no_organization`, `bad_organization`, `not_a_member`, `last_owner`,
    /// `not_signed_in`, or `not_ops` (another product).
    #[error("invalid_ops: {0}")]
    InvalidOps(String),
    /// An Économie change its rules refuse (`economie.rs`): the stable
    /// `snake_case` code names the exact validation, idempotency, calendar,
    /// recurrence, budget, backup or ledger rule that failed. The variant is
    /// feature-gated because only Économie builds can produce it.
    #[cfg(feature = "economie")]
    #[error("invalid_economie: {0}")]
    InvalidEconomie(String),
    /// The database key is wrong, or the file is not a Dutiva database.
    #[error("store_locked")]
    StoreLocked,
    /// Any other local database failure.
    #[error("store: {0}")]
    Store(String),
    /// No signed-in session, or it expired and could not be refreshed.
    #[error("signed_out")]
    SignedOut,
    /// The server could not be reached; queued work stays queued.
    #[error("offline")]
    Offline,
    /// The server refused the request with a stable error code.
    #[error("rejected: {0}")]
    Rejected(String),
    /// The server answered with something the core does not understand.
    #[error("server: {0}")]
    Server(String),
}

impl From<serde_json::Error> for CoreError {
    fn from(e: serde_json::Error) -> Self {
        Self::Store(format!("json: {e}"))
    }
}

/// Shorthand for core results.
pub type Result<T> = std::result::Result<T, CoreError>;

#[cfg(feature = "store")]
impl From<rusqlite::Error> for CoreError {
    fn from(e: rusqlite::Error) -> Self {
        if let rusqlite::Error::SqliteFailure(f, _) = &e
            && f.code == rusqlite::ErrorCode::NotADatabase
        {
            return Self::StoreLocked;
        }
        Self::Store(e.to_string())
    }
}
