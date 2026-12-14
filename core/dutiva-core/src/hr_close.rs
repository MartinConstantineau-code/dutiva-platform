//! An organization's own deletion (ADR-0020; self-serve, the founder's
//! direction of 2026-11-17): its owner deletes it without asking anyone at
//! Dutiva.
//!
//! The server decides (HR repo, migration 0249): an active owner asks,
//! typing the organization's name; the organization closes at once to every
//! member and is purged 30 days later, files and rows, unless an owner
//! cancels first. It refuses while a paid subscription is live
//! (`billing_active`: cancel it in Billing first) and while any record is
//! under legal hold (`legal_hold`). Payment records stay with the payment
//! processor, as the law requires; people's own accounts stay theirs.
//!
//! The core checks what it can first (the role, the name typed), then asks
//! the server, then reads the door again: a closed organization leaves the
//! member's list and its copy leaves this device. All of it is online.
//!
//! A member also leaves an organization here (ADR-0020, decision 9): their
//! own membership goes (`leave_organization`, HR repo migration 0251),
//! except the last owner's, who makes someone else an owner first or
//! deletes the organization.

use serde_json::{Value, json};

use crate::error::{CoreError, Result};
use crate::hr_access::HrRole;
use crate::hr_work::HrCoreRef;
use crate::hr_work::{HrDoor, invalid};

/// The codes the server answers with, passed on as `InvalidHr`.
const REFUSALS: &[&str] = &[
    "not_allowed",
    "wrong_name",
    "already_requested",
    "billing_active",
    "legal_hold",
    "not_requested",
    "too_late",
    "not_a_member",
    "last_owner",
];

pub use dutiva_types::hr::HrClosingOrganization;

/// Whether `typed` names the organization: case and the spaces around it
/// aside, as the server compares.
fn names(typed: &str, name: &str) -> bool {
    let typed = typed.trim();
    !typed.is_empty() && typed.to_lowercase() == name.trim().to_lowercase()
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    fn close_call(&self, name: &str, args: &Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        let out = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *out.borrow_mut() = self.remote.rpc(t, name, args)?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let out = out.into_inner();
        match out.get("error").and_then(Value::as_str) {
            Some(code) if REFUSALS.contains(&code) => Err(invalid(code)),
            Some(other) => Err(CoreError::Rejected(other.to_owned())),
            None => Ok(out),
        }
    }

    /// Asks to delete the active organization (online; its owner only),
    /// `confirm_name` being its name as typed. The organization closes to
    /// every member at once and is purged in 30 days unless an owner
    /// cancels; the door is read again, so the answer is where the member
    /// stands now.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed` (not its owner),
    /// `wrong_name`, `already_requested`, `billing_active`, `legal_hold`;
    /// `Offline`, `SignedOut`, `Rejected`.
    pub(crate) fn hr_close_organization(&self, confirm_name: &str) -> Result<HrDoor> {
        self.hr_product()?;
        let m = self.hr_active_pub()?;
        if m.role != HrRole::Owner {
            return Err(invalid("not_allowed"));
        }
        if !names(confirm_name, &m.organization_name) {
            return Err(invalid("wrong_name"));
        }
        self.close_call(
            "request_organization_deletion",
            &json!({
                "p_organization_id": m.organization_id,
                "p_confirm_name": confirm_name.trim(),
            }),
        )?;
        self.hr_door()
    }

    /// The organizations the signed-in person owns and has asked to delete,
    /// soonest purge first (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`.
    pub(crate) fn hr_closing_organizations(&self) -> Result<Vec<HrClosingOrganization>> {
        self.hr_product()?;
        let rows = self.close_call("my_organization_deletions", &json!({}))?;
        let text = |r: &Value, k: &str| r.get(k).and_then(Value::as_str).map(str::to_owned);
        Ok(rows.as_array().map_or_else(Vec::new, |rows| {
            rows.iter()
                .filter_map(|r| {
                    Some(HrClosingOrganization {
                        organization_id: text(r, "organization_id")?,
                        name: text(r, "name").unwrap_or_default(),
                        requested_at: text(r, "requested_at")?,
                        purge_after: text(r, "purge_after")?,
                    })
                })
                .collect()
        }))
    }

    /// Keeps an organization its owner asked to delete (online; before its
    /// purge): it opens again to its members, and becomes the active one.
    ///
    /// # Errors
    /// `InvalidHr`: `not_allowed`, `not_requested`, `too_late`; `Offline`,
    /// `SignedOut`, `Rejected`.
    pub(crate) fn hr_keep_organization(&self, organization_id: &str) -> Result<HrDoor> {
        self.hr_product()?;
        let id = uuid::Uuid::parse_str(organization_id).map_err(|_| invalid("not_allowed"))?;
        self.close_call(
            "cancel_organization_deletion",
            &json!({ "p_organization_id": id.to_string() }),
        )?;
        let door = self.hr_door()?;
        if matches!(&door, HrDoor::Member(all) if all.iter().any(|m| m.organization_id == id.to_string()))
        {
            self.set_hr_active_organization(&id.to_string())?;
        }
        Ok(door)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    /// Deletes the member's own HR/Careers account (online,
    /// `delete-personal-account`): their personal rows, files, memberships,
    /// candidate profile, support identity and auth user go; each
    /// organization's records stay with that organization and their actor
    /// references become historical nulls. Then this device forgets
    /// everything, as signing out does. Refused while they are the last
    /// active owner of an open organization.
    ///
    /// # Errors
    /// `InvalidHr` (`last_owner`); `InvalidHr("not_hr")` outside HR;
    /// `Offline`, `SignedOut`, `Rejected`; except for
    /// `Rejected("delete_incomplete")`, nothing here is forgotten. That
    /// code is post-commit: the account is already gone, server recovery
    /// owns the remaining storage, and this device is wiped before the
    /// error is returned.
    pub(crate) fn hr_delete_account(&self) -> Result<()> {
        self.hr_product()?;
        let operation = self.erasure_operation_id()?;
        let body = json!({ "operationId": operation });
        let erased = self.erasure_call(|t| {
            self.remote
                .call_function(t, "delete-personal-account", &body)
                .map(|_| ())
        });
        if let Err(e) = erased {
            let CoreError::Rejected(code) = e else {
                return Err(e);
            };
            if code == "last_owner" {
                return Err(invalid("last_owner"));
            }
            if code == "delete_incomplete" {
                self.sign_out()?;
            }
            return Err(CoreError::Rejected(code));
        }
        self.sign_out()
    }

    /// Leaves the active organization (online): the member's own
    /// membership goes, and its copy leaves this device; the door as it now
    /// stands.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_a_member`, `last_owner` (the
    /// only owner; another must be named first); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub(crate) fn hr_leave_organization(&self) -> Result<HrDoor> {
        self.hr_product()?;
        let m = self.hr_active_pub()?;
        self.close_call(
            "leave_organization",
            &json!({ "p_organization_id": m.organization_id }),
        )?;
        self.hr_door()
    }
}

#[cfg(test)]
mod tests {
    use super::names;

    #[test]
    fn the_name_is_typed_as_the_server_compares_it() {
        assert!(names("  acme inc. ", "Acme Inc."));
        assert!(names("ÉRABLE", "Érable"));
        assert!(!names("Acme", "Acme Inc."));
        assert!(!names("   ", ""));
    }
}
