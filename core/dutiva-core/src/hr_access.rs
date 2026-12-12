//! Who may see and change what in an HR workspace (ADR-0020, decision 5):
//! the member's role and module scope, the client's mirror of the HR
//! project's row-level security. The server stays the authority on every
//! write; these rules decide what the app shows and offers.
//!
//! Mirrors `organization_members.role`, `is_org_admin` (owner and admin
//! write) and `org_member_has_module` (migration 0244: a consultant or a
//! viewer with a non-empty `granted_modules` list sees only those
//! modules; every other role sees every module).

use serde::{Deserialize, Serialize};

/// A member's role in an organization, lowest first.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HrRole {
    /// Reads; may be scoped to some modules.
    Viewer,
    /// An outside adviser; may be scoped to some modules.
    Consultant,
    /// Reads every module and collaborates on compliance tasks and findings.
    Member,
    /// Reads every module and collaborates on compliance tasks and findings.
    Professional,
    /// Reads every module and collaborates on compliance tasks and findings.
    Manager,
    /// Writes the organization's records.
    Admin,
    /// Writes, and owns the organization.
    Owner,
}

impl HrRole {
    /// The server's word for the role; `None` for one this client does not
    /// know (it is then treated as no membership).
    #[must_use]
    pub fn from_code(code: &str) -> Option<Self> {
        Some(match code {
            "viewer" => Self::Viewer,
            "consultant" => Self::Consultant,
            "member" => Self::Member,
            "professional" => Self::Professional,
            "manager" => Self::Manager,
            "admin" => Self::Admin,
            "owner" => Self::Owner,
            _ => return None,
        })
    }

    /// The server's word for the role.
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::Viewer => "viewer",
            Self::Consultant => "consultant",
            Self::Member => "member",
            Self::Professional => "professional",
            Self::Manager => "manager",
            Self::Admin => "admin",
            Self::Owner => "owner",
        }
    }

    /// Whether the role writes the organization's records (`is_org_admin`:
    /// owner or admin).
    #[must_use]
    pub fn writes(self) -> bool {
        self >= Self::Admin
    }

    /// Whether the role may write the two collaborative compliance records
    /// (`compliance_tasks` and `compliance_findings`). A viewer writes
    /// nothing; a consultant is read-only inside their scope.
    #[must_use]
    pub fn compliance_writes(self) -> bool {
        !matches!(self, Self::Consultant | Self::Viewer)
    }

    /// Whether the role's `granted_modules` list is honoured.
    #[must_use]
    pub fn module_scoped(self) -> bool {
        matches!(self, Self::Consultant | Self::Viewer)
    }
}

/// One HR module, as `granted_modules` names it (migration 0244). Only
/// HR's own modules (ADR-0020, decision 1).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HrModule {
    /// The Advisor.
    Advisor,
    /// Guided workflows.
    Workflows,
    /// Documents and signing.
    Documents,
    /// Knowledge and law changes.
    Knowledge,
    /// People.
    Employees,
    /// Cases.
    Cases,
    /// Hiring.
    Hiring,
    /// Wellbeing.
    Wellbeing,
    /// The communications log.
    Communications,
    /// Compensation.
    Compensation,
    /// Compliance and tasks.
    Compliance,
    /// Policies.
    Policies,
    /// Analytics.
    Analytics,
}

impl HrModule {
    /// Every HR module, in the navigation's order.
    pub const ALL: [Self; 13] = [
        Self::Advisor,
        Self::Workflows,
        Self::Documents,
        Self::Knowledge,
        Self::Employees,
        Self::Cases,
        Self::Hiring,
        Self::Wellbeing,
        Self::Communications,
        Self::Compensation,
        Self::Compliance,
        Self::Policies,
        Self::Analytics,
    ];

    /// The server's word for the module.
    #[must_use]
    pub fn code(self) -> &'static str {
        match self {
            Self::Advisor => "advisor",
            Self::Workflows => "workflows",
            Self::Documents => "documents",
            Self::Knowledge => "knowledge",
            Self::Employees => "employees",
            Self::Cases => "cases",
            Self::Hiring => "hiring",
            Self::Wellbeing => "wellbeing",
            Self::Communications => "communications",
            Self::Compensation => "compensation",
            Self::Compliance => "compliance",
            Self::Policies => "policies",
            Self::Analytics => "analytics",
        }
    }

    /// The module the server calls `code`, if it is one of HR's.
    #[must_use]
    pub fn from_code(code: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|m| m.code() == code)
    }
}

/// Whether a member with `role` and `granted` (the membership's
/// `granted_modules`) may open `module`.
#[must_use]
pub fn module_visible(role: HrRole, granted: &[String], module: HrModule) -> bool {
    !role.module_scoped() || granted.is_empty() || granted.iter().any(|g| g == module.code())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roles_rank_and_round_trip() {
        assert!(HrRole::Owner > HrRole::Admin && HrRole::Admin > HrRole::Viewer);
        for code in [
            "viewer",
            "consultant",
            "member",
            "professional",
            "manager",
            "admin",
            "owner",
        ] {
            assert_eq!(HrRole::from_code(code).unwrap().code(), code);
        }
        assert_eq!(HrRole::from_code("superuser"), None);
    }

    #[test]
    fn only_owners_and_admins_write() {
        assert!(HrRole::Owner.writes() && HrRole::Admin.writes());
        assert!(!HrRole::Manager.writes() && !HrRole::Viewer.writes());
    }

    #[test]
    fn a_scoped_consultant_sees_only_their_modules() {
        let granted = vec!["cases".to_owned()];
        assert!(module_visible(
            HrRole::Consultant,
            &granted,
            HrModule::Cases
        ));
        assert!(!module_visible(
            HrRole::Consultant,
            &granted,
            HrModule::Employees
        ));
        // An empty list is unscoped (the backward-compatible default).
        assert!(module_visible(HrRole::Viewer, &[], HrModule::Employees));
        // Other roles ignore the list.
        assert!(module_visible(
            HrRole::Member,
            &granted,
            HrModule::Employees
        ));
    }

    #[test]
    fn module_codes_round_trip() {
        for m in HrModule::ALL {
            assert_eq!(HrModule::from_code(m.code()), Some(m));
        }
        assert_eq!(HrModule::from_code("finance"), None);
    }
}
