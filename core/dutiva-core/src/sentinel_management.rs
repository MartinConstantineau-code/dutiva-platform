//! ADR-0037: inert managed-protection contracts and policy simulation.
//!
//! This module has no transport, OS mutation, credential or execution API.
//! A simulation match is not authority to execute: the future server must
//! establish fresh authenticated enrollment, grants and approval, and the
//! executor must independently enforce them.

/// A typed protection capability. Additional adapters require release evidence.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Capability {
    /// Preserve host connectivity while applying firewall policy.
    HostFirewall,
    /// Enable supported full-disk encryption.
    DiskEncryption,
    /// Install or update approved endpoint protection.
    EndpointProtection,
    /// Install approved security updates.
    SecurityPatch,
    /// Manage approved backup protection.
    BackupProtection,
    /// Manage approved certificate lifecycle.
    CertificateManagement,
    /// Manage approved DNS filtering.
    DnsFiltering,
    /// Contain a compromised managed endpoint.
    EndpointContainment,
}

/// The complete planning catalogue. Presence is not an availability claim.
pub const CATALOGUE: [Capability; 8] = [
    Capability::HostFirewall,
    Capability::DiskEncryption,
    Capability::EndpointProtection,
    Capability::SecurityPatch,
    Capability::BackupProtection,
    Capability::CertificateManagement,
    Capability::DnsFiltering,
    Capability::EndpointContainment,
];

/// Whether a capability has been released for execution.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Availability {
    /// Planning only; no verified production adapter.
    Planned,
}

impl Capability {
    /// No capability in this initial catalogue can execute.
    #[must_use]
    pub const fn availability(self) -> Availability {
        Availability::Planned
    }

    /// Initial conservative classification: never imply that rollback is
    /// possible before a specific operation and platform are verified.
    #[must_use]
    pub const fn requires_individual_approval(self) -> bool {
        true
    }
}

/// Immutable identity of an enrolled asset; names and IP addresses are not IDs.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Target {
    /// Tenant identifier.
    pub tenant: String,
    /// Asset identifier.
    pub asset: String,
    /// Enrollment identifier; changes on re-enrollment.
    pub enrollment: String,
}

impl Target {
    fn valid(&self) -> bool {
        [&self.tenant, &self.asset, &self.enrollment]
            .iter()
            .all(|value| !value.trim().is_empty())
    }
}

/// An inert plan. The revision identifies a complete immutable parameter
/// snapshot in the future server; it must never be a mutable display title.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Plan {
    /// Unique plan identity.
    pub id: String,
    /// Exact asset enrollment.
    pub target: Target,
    /// Requested operation.
    pub capability: Capability,
    /// Versioned policy.
    pub policy_version: u64,
    /// Immutable parameters revision.
    pub parameters_revision: String,
    /// Expiry, in Unix seconds.
    pub expires_at: u64,
}

/// Candidate enrollment state supplied to the simulator, not a trusted identity.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Enrollment {
    /// Identified enrollment.
    pub target: Target,
    /// Whether enrollment has been revoked.
    pub revoked: bool,
    /// Expiry, in Unix seconds.
    pub expires_at: u64,
}

/// Candidate grant supplied to the simulator, not an authenticated server grant.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Grant {
    /// Tenant-scoped grantee identity.
    pub actor: String,
    /// Exact asset enrollment.
    pub target: Target,
    /// Permitted capability.
    pub capability: Capability,
    /// Permitted policy version.
    pub policy_version: u64,
    /// Expiry, in Unix seconds.
    pub expires_at: u64,
    /// Whether the grant has been revoked.
    pub revoked: bool,
}

/// Candidate individual approval bound to the entire plan.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Approval {
    /// Exact approved plan, including revision and expiry.
    pub plan: Plan,
    /// Approved actor.
    pub actor: String,
    /// Expiry, in Unix seconds.
    pub expires_at: u64,
    /// Whether approval was withdrawn or already consumed.
    pub inactive: bool,
}

/// Simulator input. These facts are hypothetical, not independently verified.
pub struct Simulation<'a> {
    /// Simulated current time, in Unix seconds.
    pub now: u64,
    /// Simulated requesting actor.
    pub actor: &'a str,
    /// Candidate plan.
    pub plan: &'a Plan,
    /// Candidate enrollment.
    pub enrollment: Option<&'a Enrollment>,
    /// Candidate grant.
    pub grant: Option<&'a Grant>,
    /// Candidate approval.
    pub approval: Option<&'a Approval>,
    /// Simulated emergency stop.
    pub paused: bool,
}

/// Planning-only outcome. There is deliberately no execution-allowed result.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Outcome {
    /// Emergency stop.
    Paused,
    /// Missing or invalid plan fields.
    InvalidPlan,
    /// Plan expired.
    ExpiredPlan,
    /// Enrollment missing, expired, revoked or mismatched.
    EnrollmentRefused,
    /// Grant missing, expired, revoked or mismatched.
    GrantRefused,
    /// Individual approval missing, expired, inactive or mismatched.
    ApprovalRefused,
    /// Candidate facts match, but no production adapter exists.
    MatchesPlanningContract,
}

/// Simulate exact target, grant and approval matching without side effects.
/// This function cannot authenticate inputs, reserve a nonce, consume an
/// approval, or authorize a command. Do not wire it to an executor.
#[must_use]
pub fn simulate(input: &Simulation<'_>) -> Outcome {
    let plan = input.plan;
    if input.paused {
        return Outcome::Paused;
    }
    if !plan.target.valid()
        || plan.id.trim().is_empty()
        || plan.parameters_revision.trim().is_empty()
        || plan.policy_version == 0
        || input.actor.trim().is_empty()
    {
        return Outcome::InvalidPlan;
    }
    if input.now >= plan.expires_at {
        return Outcome::ExpiredPlan;
    }
    let Some(enrollment) = input.enrollment else {
        return Outcome::EnrollmentRefused;
    };
    if enrollment.revoked || input.now >= enrollment.expires_at || enrollment.target != plan.target
    {
        return Outcome::EnrollmentRefused;
    }
    let Some(grant) = input.grant else {
        return Outcome::GrantRefused;
    };
    if grant.revoked
        || input.now >= grant.expires_at
        || grant.actor != input.actor
        || grant.target != plan.target
        || grant.capability != plan.capability
        || grant.policy_version != plan.policy_version
    {
        return Outcome::GrantRefused;
    }
    let Some(approval) = input.approval else {
        return Outcome::ApprovalRefused;
    };
    if approval.inactive
        || input.now >= approval.expires_at
        || approval.actor != input.actor
        || approval.plan != *plan
    {
        return Outcome::ApprovalRefused;
    }
    Outcome::MatchesPlanningContract
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Fixture {
        plan: Plan,
        enrollment: Enrollment,
        grant: Grant,
        approval: Approval,
    }

    impl Fixture {
        fn new() -> Self {
            let target = Target {
                tenant: "tenant-a".into(),
                asset: "asset-a".into(),
                enrollment: "enrollment-a".into(),
            };
            let plan = Plan {
                id: "plan-a".into(),
                target: target.clone(),
                capability: Capability::HostFirewall,
                policy_version: 1,
                parameters_revision: "revision-a".into(),
                expires_at: 200,
            };
            Self {
                enrollment: Enrollment {
                    target: target.clone(),
                    revoked: false,
                    expires_at: 200,
                },
                grant: Grant {
                    actor: "actor-a".into(),
                    target,
                    capability: plan.capability,
                    policy_version: 1,
                    expires_at: 200,
                    revoked: false,
                },
                approval: Approval {
                    plan: plan.clone(),
                    actor: "actor-a".into(),
                    expires_at: 200,
                    inactive: false,
                },
                plan,
            }
        }

        fn input(&self) -> Simulation<'_> {
            Simulation {
                now: 100,
                actor: "actor-a",
                plan: &self.plan,
                enrollment: Some(&self.enrollment),
                grant: Some(&self.grant),
                approval: Some(&self.approval),
                paused: false,
            }
        }
    }

    #[test]
    fn catalogue_is_planning_only() {
        for capability in CATALOGUE {
            assert_eq!(capability.availability(), Availability::Planned);
            assert!(capability.requires_individual_approval());
        }
        assert_eq!(
            simulate(&Fixture::new().input()),
            Outcome::MatchesPlanningContract
        );
    }

    #[test]
    fn missing_and_revoked_authority_refused() {
        let mut f = Fixture::new();
        let mut input = f.input();
        input.enrollment = None;
        assert_eq!(simulate(&input), Outcome::EnrollmentRefused);
        let mut input = f.input();
        input.grant = None;
        assert_eq!(simulate(&input), Outcome::GrantRefused);
        let mut input = f.input();
        input.approval = None;
        assert_eq!(simulate(&input), Outcome::ApprovalRefused);
        f.enrollment.revoked = true;
        assert_eq!(simulate(&f.input()), Outcome::EnrollmentRefused);
        f.enrollment.revoked = false;
        f.grant.revoked = true;
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
        f.grant.revoked = false;
        f.approval.inactive = true;
        assert_eq!(simulate(&f.input()), Outcome::ApprovalRefused);
    }

    #[test]
    fn exact_identity_required() {
        let mut f = Fixture::new();
        f.grant.target.tenant = "tenant-b".into();
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
        f.grant.target = f.plan.target.clone();
        f.grant.target.asset = "asset-b".into();
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
        f.grant.target = f.plan.target.clone();
        f.enrollment.target.enrollment = "replacement".into();
        assert_eq!(simulate(&f.input()), Outcome::EnrollmentRefused);
        f.enrollment.target = f.plan.target.clone();
        let mut input = f.input();
        input.actor = "actor-b";
        assert_eq!(simulate(&input), Outcome::GrantRefused);
    }

    #[test]
    fn changed_plan_cannot_reuse_approval() {
        let mut f = Fixture::new();
        f.plan.parameters_revision = "revision-b".into();
        assert_eq!(simulate(&f.input()), Outcome::ApprovalRefused);
        f.plan = f.approval.plan.clone();
        f.plan.policy_version = 2;
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
        f.plan = f.approval.plan.clone();
        f.plan.capability = Capability::DiskEncryption;
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
    }

    #[test]
    fn time_and_stop_fail_closed() {
        let mut f = Fixture::new();
        let mut input = f.input();
        input.paused = true;
        assert_eq!(simulate(&input), Outcome::Paused);
        let mut input = f.input();
        input.now = 200;
        assert_eq!(simulate(&input), Outcome::ExpiredPlan);
        f.enrollment.expires_at = 100;
        assert_eq!(simulate(&f.input()), Outcome::EnrollmentRefused);
        f.enrollment.expires_at = 200;
        f.grant.expires_at = 100;
        assert_eq!(simulate(&f.input()), Outcome::GrantRefused);
        f.grant.expires_at = 200;
        f.approval.expires_at = 100;
        assert_eq!(simulate(&f.input()), Outcome::ApprovalRefused);
    }

    #[test]
    fn malformed_plan_refused() {
        let mut f = Fixture::new();
        f.plan.target.tenant.clear();
        assert_eq!(simulate(&f.input()), Outcome::InvalidPlan);
        f.plan = f.approval.plan.clone();
        f.plan.parameters_revision.clear();
        assert_eq!(simulate(&f.input()), Outcome::InvalidPlan);
        f.plan = f.approval.plan.clone();
        f.plan.policy_version = 0;
        assert_eq!(simulate(&f.input()), Outcome::InvalidPlan);
    }
}

// The lab lifecycle is compiled only in tests, not in production builds.
// It deliberately has no device, filesystem, network or provider interface.
#[cfg(test)]
#[path = "sentinel_management_lab.rs"]
mod lab;
