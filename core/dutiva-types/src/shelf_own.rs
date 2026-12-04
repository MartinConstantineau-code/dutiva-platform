//! Library own-storage facade records (ADR-0028/0031).

/// The person's own storage, as the settings screen shows it: everything
/// but the secret, which `has_key` reports.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnSite {
    /// The endpoint as typed (`https://…`, or `http://` a private address).
    pub url: String,
    /// The bucket.
    pub bucket: String,
    /// The key prefix the person chose, or the default.
    pub prefix: String,
    /// The signing region (`us-east-1` for `MinIO` and Garage).
    pub region: String,
    /// The access key id (the secret half is never read back).
    pub key_id: String,
    /// A secret is kept.
    pub has_key: bool,
    /// New items go to `own` by default.
    pub by_default: bool,
}

/// What an own-storage sync did.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OwnSync {
    /// Item or collection records written to the server.
    pub pushed: u32,
    /// Records pulled and applied.
    pub pulled: u32,
    /// Remote objects removed (forgets and swept chunks).
    pub removed: u32,
}
