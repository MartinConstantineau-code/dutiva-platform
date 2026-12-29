//! A backend with no network. The preview book runs on it, and so does
//! every product with no project yet (Library's testing build, ADR-0028).

use crate::error::{CoreError, Result};
use crate::ledger::{PendingCash, ServerAccount, ServerCashEvent};
use crate::remote::{Remote, Session};

/// A backend with no network, for one product: every call is
/// [`CoreError::Offline`].
#[allow(dead_code)] // only feature-dependent product surfaces construct this offline backend
pub(crate) struct Offline(pub(crate) &'static str);

impl Remote for Offline {
    fn domain(&self) -> &'static str {
        self.0
    }
    fn request_code(&self, _: &str) -> Result<()> {
        Err(CoreError::Offline)
    }
    fn verify_code(&self, _: &str, _: &str) -> Result<Session> {
        Err(CoreError::Offline)
    }
    fn get_user(&self, _: &str) -> Result<crate::remote::AuthUser> {
        Err(CoreError::Offline)
    }
    fn refresh(&self, _: &str) -> Result<Session> {
        Err(CoreError::Offline)
    }
    fn record_cash(&self, _: &str, _: &PendingCash) -> Result<()> {
        Err(CoreError::Offline)
    }
    fn fetch_accounts(&self, _: &str) -> Result<Vec<ServerAccount>> {
        Err(CoreError::Offline)
    }
    fn fetch_cash_events(&self, _: &str, _: u32) -> Result<Vec<ServerCashEvent>> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "portfolio")]
    fn fetch_portfolio(&self, _: &str, _: u32) -> Result<crate::portfolio::ServerPortfolio> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "memory")]
    fn push_memory(
        &self,
        _: &str,
        _: &crate::memory::MemoryOp,
    ) -> Result<Option<crate::memory::MemoryReceipt>> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "memory")]
    fn fetch_memory_changes(
        &self,
        _: &str,
        _since_seq: i64,
        _: u32,
    ) -> Result<crate::memory::MemoryPull> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "checkin")]
    fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
        Err(CoreError::Offline)
    }
    #[cfg(feature = "checkin")]
    fn fetch_checkins(
        &self,
        _: &str,
        _: u32,
        _: &[String],
    ) -> Result<(
        Vec<crate::checkin::ServerCheckin>,
        Vec<crate::checkin::ServerCheckinState>,
    )> {
        Err(CoreError::Offline)
    }
}
