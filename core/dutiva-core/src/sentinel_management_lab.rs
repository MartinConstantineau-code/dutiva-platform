//! ADR-0037: deterministic, test-only managed protection lifecycle.
//! No real commands, keys, devices, privileges, or external changes.

use super::{Capability, Outcome, Plan, Simulation, simulate};
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Phase {
    Prepared,
    Applying,
    AwaitingVerification,
    Verified,
    RecoveryRequired,
    Unknown,
    Recovered,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Refusal {
    Contract(Outcome),
    PlanReused,
    TargetBusy,
    Unsupported,
    MissingRecovery,
    ManagementPathAtRisk,
    WrongPhase,
    UnknownPlan,
    PlanMismatch,
}

#[derive(Clone, Copy, Debug)]
enum Preflight {
    Firewall {
        management_path_preserved: bool,
        recovery_tested: bool,
    },
    Encryption {
        recovery_verified: bool,
        backup_verified: bool,
        power_ready: bool,
    },
}

impl Preflight {
    fn check(self, capability: Capability) -> Result<(), Refusal> {
        match (capability, self) {
            (
                Capability::HostFirewall,
                Self::Firewall {
                    management_path_preserved,
                    recovery_tested,
                },
            ) => {
                if !management_path_preserved {
                    return Err(Refusal::ManagementPathAtRisk);
                }
                if !recovery_tested {
                    return Err(Refusal::MissingRecovery);
                }
                Ok(())
            }
            (
                Capability::DiskEncryption,
                Self::Encryption {
                    recovery_verified,
                    backup_verified,
                    power_ready,
                },
            ) => {
                if !(recovery_verified && backup_verified && power_ready) {
                    return Err(Refusal::MissingRecovery);
                }
                Ok(())
            }
            _ => Err(Refusal::Unsupported),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ApplyResult {
    ReportedSuccess,
    Partial,
    LostContact,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Evidence {
    DesiredStateObserved,
    Mismatch,
    Unavailable,
}

#[derive(Debug)]
struct Run {
    plan: Plan,
    phase: Phase,
}

#[derive(Default)]
struct Lab {
    runs: BTreeMap<String, Run>,
}

impl Lab {
    // Retain the original plan forever in this in-memory lab. A retry must
    // reconcile the existing run, never start a second application.
    fn prepare(&mut self, input: &Simulation<'_>, preflight: Preflight) -> Result<(), Refusal> {
        let decision = simulate(input);
        if decision != Outcome::MatchesPlanningContract {
            return Err(Refusal::Contract(decision));
        }
        if self.runs.contains_key(&input.plan.id) {
            return Err(Refusal::PlanReused);
        }
        if self.runs.values().any(|run| {
            run.plan.target.tenant == input.plan.target.tenant
                && run.plan.target.asset == input.plan.target.asset
                && !matches!(run.phase, Phase::Verified | Phase::Recovered)
        }) {
            return Err(Refusal::TargetBusy);
        }
        preflight.check(input.plan.capability)?;
        self.runs.insert(
            input.plan.id.clone(),
            Run {
                plan: input.plan.clone(),
                phase: Phase::Prepared,
            },
        );
        Ok(())
    }

    // Re-evaluate hypothetical authorization and preflight at application,
    // not just preparation. No trust is placed in the previous result.
    fn begin(&mut self, input: &Simulation<'_>, preflight: Preflight) -> Result<(), Refusal> {
        let decision = simulate(input);
        if decision != Outcome::MatchesPlanningContract {
            return Err(Refusal::Contract(decision));
        }
        preflight.check(input.plan.capability)?;
        let run = self
            .runs
            .get_mut(&input.plan.id)
            .ok_or(Refusal::UnknownPlan)?;
        if run.plan != *input.plan {
            return Err(Refusal::PlanMismatch);
        }
        if run.phase != Phase::Prepared {
            return Err(Refusal::WrongPhase);
        }
        run.phase = Phase::Applying;
        Ok(())
    }

    fn reported(&mut self, plan: &Plan, result: ApplyResult) -> Result<Phase, Refusal> {
        let run = self.exact_run(plan)?;
        if run.phase != Phase::Applying {
            return Err(Refusal::WrongPhase);
        }
        run.phase = match result {
            ApplyResult::ReportedSuccess => Phase::AwaitingVerification,
            ApplyResult::Partial => Phase::RecoveryRequired,
            ApplyResult::LostContact => Phase::Unknown,
        };
        Ok(run.phase)
    }

    fn observed(&mut self, plan: &Plan, evidence: Evidence) -> Result<Phase, Refusal> {
        let run = self.exact_run(plan)?;
        if !matches!(run.phase, Phase::AwaitingVerification | Phase::Unknown) {
            return Err(Refusal::WrongPhase);
        }
        run.phase = match evidence {
            Evidence::DesiredStateObserved => Phase::Verified,
            Evidence::Mismatch => Phase::RecoveryRequired,
            Evidence::Unavailable => Phase::Unknown,
        };
        Ok(run.phase)
    }

    // A simulated independent observation of restored prior state. Never
    // infer restoration from an attempted rollback or from lost contact.
    fn recovery_observed(&mut self, plan: &Plan, restored: bool) -> Result<Phase, Refusal> {
        let run = self.exact_run(plan)?;
        if run.phase != Phase::RecoveryRequired {
            return Err(Refusal::WrongPhase);
        }
        if restored {
            run.phase = Phase::Recovered;
        }
        Ok(run.phase)
    }

    fn exact_run(&mut self, plan: &Plan) -> Result<&mut Run, Refusal> {
        let run = self.runs.get_mut(&plan.id).ok_or(Refusal::UnknownPlan)?;
        if run.plan != *plan {
            return Err(Refusal::PlanMismatch);
        }
        Ok(run)
    }
}

struct Fixture {
    plan: Plan,
    enrollment: super::Enrollment,
    grant: super::Grant,
    approval: super::Approval,
}

impl Fixture {
    fn new(capability: Capability) -> Self {
        let target = super::Target {
            tenant: "tenant".into(),
            asset: "asset".into(),
            enrollment: "enrollment".into(),
        };
        let plan = Plan {
            id: "plan".into(),
            target: target.clone(),
            capability,
            policy_version: 1,
            parameters_revision: "revision".into(),
            expires_at: 200,
        };
        Self {
            enrollment: super::Enrollment {
                target: target.clone(),
                revoked: false,
                expires_at: 200,
            },
            grant: super::Grant {
                actor: "actor".into(),
                target,
                capability,
                policy_version: 1,
                expires_at: 200,
                revoked: false,
            },
            approval: super::Approval {
                plan: plan.clone(),
                actor: "actor".into(),
                expires_at: 200,
                inactive: false,
            },
            plan,
        }
    }

    fn input(&self) -> Simulation<'_> {
        Simulation {
            now: 100,
            actor: "actor",
            plan: &self.plan,
            enrollment: Some(&self.enrollment),
            grant: Some(&self.grant),
            approval: Some(&self.approval),
            paused: false,
        }
    }
}

const FIREWALL_READY: Preflight = Preflight::Firewall {
    management_path_preserved: true,
    recovery_tested: true,
};
const ENCRYPTION_READY: Preflight = Preflight::Encryption {
    recovery_verified: true,
    backup_verified: true,
    power_ready: true,
};

#[test]
fn firewall_preflight_refuses_lockout_and_unverified_recovery() {
    let f = Fixture::new(Capability::HostFirewall);
    let mut lab = Lab::default();
    assert_eq!(
        lab.prepare(
            &f.input(),
            Preflight::Firewall {
                management_path_preserved: false,
                recovery_tested: true,
            }
        ),
        Err(Refusal::ManagementPathAtRisk)
    );
    assert_eq!(
        lab.prepare(
            &f.input(),
            Preflight::Firewall {
                management_path_preserved: true,
                recovery_tested: false,
            }
        ),
        Err(Refusal::MissingRecovery)
    );
    assert!(lab.prepare(&f.input(), FIREWALL_READY).is_ok());
}

#[test]
fn encryption_requires_all_readiness_facts() {
    let f = Fixture::new(Capability::DiskEncryption);
    let mut lab = Lab::default();
    for (recovery_verified, backup_verified, power_ready) in [
        (false, true, true),
        (true, false, true),
        (true, true, false),
    ] {
        assert_eq!(
            lab.prepare(
                &f.input(),
                Preflight::Encryption {
                    recovery_verified,
                    backup_verified,
                    power_ready,
                }
            ),
            Err(Refusal::MissingRecovery)
        );
    }
    assert_eq!(
        lab.prepare(&f.input(), FIREWALL_READY),
        Err(Refusal::Unsupported)
    );
    assert!(lab.prepare(&f.input(), ENCRYPTION_READY).is_ok());
}

#[test]
fn apply_rechecks_revocation_pause_and_preflight() {
    let mut f = Fixture::new(Capability::HostFirewall);
    let mut lab = Lab::default();
    lab.prepare(&f.input(), FIREWALL_READY).unwrap();
    f.grant.revoked = true;
    assert_eq!(
        lab.begin(&f.input(), FIREWALL_READY),
        Err(Refusal::Contract(Outcome::GrantRefused))
    );
    f.grant.revoked = false;
    let mut input = f.input();
    input.paused = true;
    assert_eq!(
        lab.begin(&input, FIREWALL_READY),
        Err(Refusal::Contract(Outcome::Paused))
    );
    assert_eq!(
        lab.begin(
            &f.input(),
            Preflight::Firewall {
                management_path_preserved: false,
                recovery_tested: true,
            }
        ),
        Err(Refusal::ManagementPathAtRisk)
    );
    assert!(lab.begin(&f.input(), FIREWALL_READY).is_ok());
}

#[test]
fn reported_success_is_not_verified_and_replays_are_refused() {
    let f = Fixture::new(Capability::HostFirewall);
    let mut lab = Lab::default();
    lab.prepare(&f.input(), FIREWALL_READY).unwrap();
    assert_eq!(
        lab.prepare(&f.input(), FIREWALL_READY),
        Err(Refusal::PlanReused)
    );
    lab.begin(&f.input(), FIREWALL_READY).unwrap();
    assert_eq!(
        lab.begin(&f.input(), FIREWALL_READY),
        Err(Refusal::WrongPhase)
    );
    assert_eq!(
        lab.reported(&f.plan, ApplyResult::ReportedSuccess),
        Ok(Phase::AwaitingVerification)
    );
    assert_eq!(
        lab.observed(&f.plan, Evidence::DesiredStateObserved),
        Ok(Phase::Verified)
    );
    assert_eq!(
        lab.begin(&f.input(), FIREWALL_READY),
        Err(Refusal::WrongPhase)
    );
}

#[test]
fn lost_contact_and_partial_failure_require_reconciliation() {
    let mut f = Fixture::new(Capability::DiskEncryption);
    let mut lab = Lab::default();
    lab.prepare(&f.input(), ENCRYPTION_READY).unwrap();
    lab.begin(&f.input(), ENCRYPTION_READY).unwrap();
    assert_eq!(
        lab.reported(&f.plan, ApplyResult::LostContact),
        Ok(Phase::Unknown)
    );
    assert_eq!(
        lab.observed(&f.plan, Evidence::Unavailable),
        Ok(Phase::Unknown)
    );
    let prior = f.plan.clone();
    f.plan.id = "second".into();
    f.approval.plan = f.plan.clone();
    assert_eq!(
        lab.prepare(&f.input(), ENCRYPTION_READY),
        Err(Refusal::TargetBusy)
    );
    assert_eq!(
        lab.observed(&prior, Evidence::Mismatch),
        Ok(Phase::RecoveryRequired)
    );
    assert_eq!(
        lab.recovery_observed(&prior, false),
        Ok(Phase::RecoveryRequired)
    );
    assert_eq!(lab.recovery_observed(&prior, true), Ok(Phase::Recovered));
    lab.prepare(&f.input(), ENCRYPTION_READY).unwrap();
    lab.begin(&f.input(), ENCRYPTION_READY).unwrap();
    assert_eq!(
        lab.reported(&f.plan, ApplyResult::Partial),
        Ok(Phase::RecoveryRequired)
    );
}

#[test]
fn plan_mutation_cannot_rebind_prepared_run_or_evidence() {
    let mut f = Fixture::new(Capability::HostFirewall);
    let mut lab = Lab::default();
    lab.prepare(&f.input(), FIREWALL_READY).unwrap();
    let prior = f.plan.clone();
    f.plan.parameters_revision = "changed".into();
    f.approval.plan = f.plan.clone();
    assert_eq!(
        lab.begin(&f.input(), FIREWALL_READY),
        Err(Refusal::PlanMismatch)
    );
    f.plan = prior;
    f.approval.plan = f.plan.clone();
    lab.begin(&f.input(), FIREWALL_READY).unwrap();
    f.plan.target.tenant = "other".into();
    assert_eq!(
        lab.reported(&f.plan, ApplyResult::ReportedSuccess),
        Err(Refusal::PlanMismatch)
    );
}
