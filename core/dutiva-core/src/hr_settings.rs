//! Dutiva HR's settings (ADR-0020): the organization's profile and
//! modules (cached and synced like every record, changed by owners and
//! admins), the team and its invitations, and billing.
//!
//! The team is the server's, read online through `org_member_directory`
//! and changed online, as the web app changes it: an invitation is a row
//! the server emails (`send-org-invite`), a role or scope a change on the
//! membership. Two rules keep an organization from locking itself out: a
//! member never changes their own role or removes themselves here, and
//! only an owner makes, changes or removes an owner. Billing opens Stripe
//! (`create-checkout-session`, `create-portal-session`) in the browser;
//! the plan the organization is on is the server's, never set here.

use serde_json::{Map, Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::hr_access::{HrModule, HrRole};
use crate::hr_work::{HR_JURISDICTIONS, Kind, invalid, one_of, required, text};

/// The organization's settings.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct HrOrganization {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its legal name.
    pub legal_name: Option<String>,
    /// Its website.
    pub website: Option<String>,
    /// Its industry, in words.
    pub industry: Option<String>,
    /// The jurisdiction it mostly works under.
    pub default_jurisdiction: String,
    /// `EN`, `FR` or `BOTH`.
    pub default_language: String,
    /// Every jurisdiction it has people in.
    pub jurisdictions: Vec<String>,
    /// The HR modules it uses (a module not listed is on).
    pub modules_off: Vec<String>,
    /// Days between policy reviews (30 to 365).
    pub policy_review_days: u32,
    /// Days between signing reminders (1 to 14).
    pub signing_reminder_days: u32,
    /// `free`, `starter`, `growth` or `pro`: the server's.
    pub plan: String,
    /// The subscription's status: the server's.
    pub subscription_status: String,
    /// `monthly` or `annual`: the server's.
    pub billing_period: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One member of the team.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTeamMember {
    /// The membership's id.
    pub member_id: String,
    /// Their account's id.
    pub user_id: String,
    /// Their email.
    pub email: String,
    /// Their name, if they gave one.
    pub display_name: String,
    /// Their role.
    pub role: String,
    /// `active`, `invited`, `suspended`…
    pub status: String,
    /// The modules a consultant or viewer may open (empty: all).
    pub granted_modules: Vec<String>,
    /// When their access ends (RFC 3339), if it does.
    pub access_expires_at: Option<String>,
    /// This is the signed-in member.
    pub me: bool,
}

/// An invitation not yet accepted.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrInvitation {
    /// Its id.
    pub id: String,
    /// Who it is for.
    pub email: String,
    /// The role it gives.
    pub role: String,
    /// When it expires (RFC 3339).
    pub expires_at: Option<String>,
}

fn s(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(str::to_owned)
}

fn n(v: &Value, k: &str, default: u32) -> u32 {
    v.get(k)
        .and_then(Value::as_u64)
        .and_then(|x| u32::try_from(x).ok())
        .unwrap_or(default)
}

fn role(code: &str) -> Result<HrRole> {
    HrRole::from_code(code).ok_or_else(|| invalid("bad_role"))
}

fn modules(granted: &[String]) -> Result<Vec<String>> {
    granted
        .iter()
        .map(|m| {
            HrModule::from_code(m)
                .map(|x| x.code().to_owned())
                .ok_or_else(|| invalid("bad_module"))
        })
        .collect()
}

impl Core {
    /// The organization's settings, as last synced (offline).
    ///
    /// # Errors
    /// `InvalidHr("no_organization")`; a store failure.
    pub fn hr_organization(&self) -> Result<HrOrganization> {
        let m = self
            .hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))?;
        let found = self
            .db()
            .records(Kind::Organization, &m.organization_id)?
            .into_iter()
            .next();
        let Some((v, sync)) = found else {
            return Ok(HrOrganization {
                id: m.organization_id,
                name: m.organization_name,
                default_jurisdiction: "Ontario".into(),
                default_language: "EN".into(),
                policy_review_days: 90,
                signing_reminder_days: 3,
                plan: "free".into(),
                subscription_status: "inactive".into(),
                billing_period: "monthly".into(),
                ..HrOrganization::default()
            });
        };
        let list = |k: &str| -> Vec<String> {
            v.get(k)
                .and_then(Value::as_array)
                .map_or_else(Vec::new, |a| {
                    a.iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect()
                })
        };
        let off = v
            .get("enabled_modules")
            .and_then(Value::as_object)
            .map_or_else(Vec::new, |o| {
                o.iter()
                    .filter(|(k, on)| {
                        on.as_bool() == Some(false) && HrModule::from_code(k).is_some()
                    })
                    .map(|(k, _)| k.clone())
                    .collect()
            });
        Ok(HrOrganization {
            id: s(&v, "id").unwrap_or(m.organization_id),
            name: s(&v, "name").unwrap_or(m.organization_name),
            legal_name: s(&v, "legal_name"),
            website: s(&v, "website"),
            industry: s(&v, "industry"),
            default_jurisdiction: s(&v, "default_jurisdiction").unwrap_or_else(|| "Ontario".into()),
            default_language: s(&v, "default_language").unwrap_or_else(|| "EN".into()),
            jurisdictions: list("jurisdictions"),
            modules_off: off,
            policy_review_days: n(&v, "policy_review_days", 90),
            signing_reminder_days: n(&v, "signing_reminder_days", 3),
            plan: s(&v, "plan").unwrap_or_else(|| "free".into()),
            subscription_status: s(&v, "subscription_status").unwrap_or_else(|| "inactive".into()),
            billing_period: s(&v, "billing_period").unwrap_or_else(|| "monthly".into()),
            pending_sync: sync.pending,
            sync_error: sync.error,
        })
    }

    /// Changes the organization's settings (queued). Billing stays the
    /// server's: plan, status and period are never sent.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `bad_jurisdiction`,
    /// `bad_language`, `bad_module`, `bad_number`, `not_allowed`).
    pub fn hr_save_organization(&self, o: HrOrganization) -> Result<()> {
        let m = self.hr_writer(Kind::Organization)?;
        let days = |x: u32, lo: u32, hi: u32| {
            if (lo..=hi).contains(&x) {
                Ok(x)
            } else {
                Err(invalid("bad_number"))
            }
        };
        let mut enabled = Map::new();
        for code in modules(&o.modules_off)? {
            enabled.insert(code, Value::Bool(false));
        }
        for x in HrModule::ALL {
            enabled.entry(x.code()).or_insert(Value::Bool(true));
        }
        let jurisdictions: Vec<String> = o
            .jurisdictions
            .iter()
            .map(|j| one_of(j, &HR_JURISDICTIONS, "bad_jurisdiction"))
            .collect::<Result<_>>()?;
        let fields = json!({
            "name": required(&o.name, 200, "blank_name")?,
            "legal_name": text(o.legal_name, 200, "too_long")?,
            "website": text(o.website, 300, "too_long")?,
            "industry": text(o.industry, 120, "too_long")?,
            "default_jurisdiction": one_of(&o.default_jurisdiction, &HR_JURISDICTIONS, "bad_jurisdiction")?,
            "default_language": one_of(&o.default_language, &["EN", "FR", "BOTH"], "bad_language")?,
            "jurisdictions": jurisdictions,
            "enabled_modules": enabled,
            "policy_review_days": days(o.policy_review_days, 30, 365)?,
            "signing_reminder_days": days(o.signing_reminder_days, 1, 14)?,
        });
        self.hr_put(
            Kind::Organization,
            &m.organization_id,
            &m.organization_id,
            fields,
        )
    }

    fn team_admin(&self) -> Result<(crate::hr_work::HrMembership, crate::remote::Session)> {
        let m = self
            .hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))?;
        if !m.writes() {
            return Err(invalid("not_allowed"));
        }
        Ok((m, self.fresh_session()?))
    }

    /// The team, as the server lists it (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`; `InvalidHr("no_organization")`.
    pub fn hr_team(&self) -> Result<Vec<HrTeamMember>> {
        let m = self
            .hr_active_membership()?
            .ok_or_else(|| invalid("no_organization"))?;
        let mut session = self.fresh_session()?;
        let me = session.user_id.clone();
        let rows = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *rows.borrow_mut() = self.remote.rpc(
                t,
                "org_member_directory",
                &json!({ "p_org": m.organization_id }),
            )?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        Ok(rows.into_inner().as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(|r| {
                    let user = s(r, "user_id")?;
                    Some(HrTeamMember {
                        member_id: s(r, "member_id")?,
                        me: user == me,
                        user_id: user,
                        email: s(r, "email").unwrap_or_default(),
                        display_name: s(r, "display_name").unwrap_or_default(),
                        role: s(r, "role").unwrap_or_default(),
                        status: s(r, "status").unwrap_or_default(),
                        granted_modules: r
                            .get("granted_modules")
                            .and_then(Value::as_array)
                            .map_or_else(Vec::new, |g| {
                                g.iter()
                                    .filter_map(Value::as_str)
                                    .map(str::to_owned)
                                    .collect()
                            }),
                        access_expires_at: s(r, "access_expires_at"),
                    })
                })
                .collect()
        }))
    }

    /// Invitations not yet accepted (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`; `InvalidHr("not_allowed")`.
    pub fn hr_invitations(&self) -> Result<Vec<HrInvitation>> {
        let (m, session) = self.team_admin()?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("no_organization"))?;
        let rows = self.remote.get_rows(
            &session.access_token,
            &format!(
                "/rest/v1/organization_invitations?select=id,email,role,expires_at\
                 &organization_id=eq.{org}&status=eq.pending&order=created_at.desc"
            ),
        )?;
        Ok(rows.as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(|r| {
                    Some(HrInvitation {
                        id: s(r, "id")?,
                        email: s(r, "email").unwrap_or_default(),
                        role: s(r, "role").unwrap_or_default(),
                        expires_at: s(r, "expires_at"),
                    })
                })
                .collect()
        }))
    }

    /// Invites someone (online): the invitation, then its email. Returns
    /// whether the email went (the invitation stands either way; they can
    /// also sign in with that address and be let in).
    ///
    /// # Errors
    /// `InvalidHr` (`bad_email`, `bad_role`, `bad_module`, `not_allowed`
    /// for an owner invited by a non-owner); `Offline`, `Rejected`.
    pub fn hr_invite(
        &self,
        email: &str,
        role_code: &str,
        granted_modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<bool> {
        let (m, mut session) = self.team_admin()?;
        let email = email.trim().to_lowercase();
        if !email
            .split_once('@')
            .is_some_and(|(a, b)| !a.is_empty() && b.contains('.'))
        {
            return Err(invalid("bad_email"));
        }
        let r = role(role_code)?;
        if r == HrRole::Owner && m.role != HrRole::Owner {
            return Err(invalid("not_allowed"));
        }
        let id = Uuid::new_v4().to_string();
        let row = json!({
            "id": id, "organization_id": m.organization_id, "email": email,
            "role": r.code(), "status": "pending",
            "granted_modules": modules(granted_modules)?,
            "access_expires_at": access_expires_at,
        });
        if let Some(code) = self.with_renewal(&mut session, |t| {
            self.remote
                .insert_member_row(t, "organization_invitations", &row)
        })? {
            return Err(CoreError::Rejected(code));
        }
        let emailed = std::cell::Cell::new(false);
        let _ = self.with_renewal(&mut session, |t| {
            let a =
                self.remote
                    .call_function(t, "send-org-invite", &json!({ "invitationId": id }))?;
            emailed.set(a.get("emailed").and_then(Value::as_bool) == Some(true));
            Ok(())
        });
        Ok(emailed.get())
    }

    /// Withdraws an invitation (online).
    ///
    /// # Errors
    /// `Offline`, `Rejected`; `InvalidHr` (`not_found`, `not_allowed`).
    pub fn hr_revoke_invitation(&self, id: &str) -> Result<()> {
        let (m, mut session) = self.team_admin()?;
        let id = Uuid::parse_str(id).map_err(|_| invalid("not_found"))?;
        let path = format!(
            "/rest/v1/organization_invitations?id=eq.{id}&organization_id=eq.{}",
            m.organization_id
        );
        match self.with_renewal(&mut session, |t| self.remote.delete_rows(t, &path))? {
            None => Ok(()),
            Some(code) => Err(CoreError::Rejected(code)),
        }
    }

    fn change_member(&self, member_id: &str, change: Option<&Value>) -> Result<()> {
        let (m, mut session) = self.team_admin()?;
        let team = self.hr_team()?;
        let target = team
            .iter()
            .find(|x| x.member_id == member_id)
            .ok_or_else(|| invalid("not_found"))?;
        if target.me {
            return Err(invalid("not_yourself"));
        }
        let new_role = change
            .and_then(|c| c.get("role"))
            .and_then(Value::as_str)
            .map(role)
            .transpose()?;
        let touches_owner = target.role == "owner" || new_role == Some(HrRole::Owner);
        if touches_owner && m.role != HrRole::Owner {
            return Err(invalid("not_allowed"));
        }
        let id = Uuid::parse_str(member_id).map_err(|_| invalid("not_found"))?;
        let path = format!(
            "/rest/v1/organization_members?id=eq.{id}&organization_id=eq.{}",
            m.organization_id
        );
        let refused = self.with_renewal(&mut session, |t| match change {
            Some(fields) => self.remote.patch_rows(t, &path, fields),
            None => self.remote.delete_rows(t, &path),
        })?;
        match refused {
            None => Ok(()),
            Some(code) => Err(CoreError::Rejected(code)),
        }
    }

    /// Changes a member's role (online).
    ///
    /// # Errors
    /// `InvalidHr` (`bad_role`, `not_yourself`, `not_allowed` for an
    /// owner's change by a non-owner, `not_found`); `Offline`, `Rejected`.
    pub fn hr_set_member_role(&self, member_id: &str, role_code: &str) -> Result<()> {
        let r = role(role_code)?;
        self.change_member(member_id, Some(&json!({ "role": r.code() })))
    }

    /// Changes which modules a consultant or viewer may open, and until
    /// when (online).
    ///
    /// # Errors
    /// As [`Self::hr_set_member_role`]; `bad_module`.
    pub fn hr_set_member_scope(
        &self,
        member_id: &str,
        granted_modules: &[String],
        access_expires_at: Option<&str>,
    ) -> Result<()> {
        self.change_member(
            member_id,
            Some(&json!({
                "granted_modules": modules(granted_modules)?,
                "access_expires_at": access_expires_at,
            })),
        )
    }

    /// Removes a member from the organization (online).
    ///
    /// # Errors
    /// As [`Self::hr_set_member_role`].
    pub fn hr_remove_member(&self, member_id: &str) -> Result<()> {
        self.change_member(member_id, None)
    }

    fn billing_url(&self, function: &str, body: &Value) -> Result<String> {
        let (_, mut session) = self.team_admin()?;
        let answer = std::cell::RefCell::new(Value::Null);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *answer.borrow_mut() = self.remote.call_function(t, function, body)?;
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        answer
            .into_inner()
            .get("url")
            .and_then(Value::as_str)
            .filter(|u| u.starts_with("https://"))
            .map(str::to_owned)
            .ok_or_else(|| CoreError::Server("billing_no_url".into()))
    }

    /// Where to pay for a plan (online): Stripe's checkout, opened in the
    /// browser. The plan changes when Stripe tells the server.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_plan`, `not_allowed`); `Offline`, `Rejected`,
    /// `Server`.
    pub fn hr_billing_checkout(&self, plan: &str, period: &str) -> Result<String> {
        let plan = one_of(plan, &["starter", "growth", "pro"], "bad_plan")?;
        let period = one_of(period, &["monthly", "annual"], "bad_plan")?;
        self.billing_url(
            "create-checkout-session",
            &json!({ "plan": plan, "billingPeriod": period }),
        )
    }

    /// Where to manage billing (online): Stripe's portal, in the browser.
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")`; `Offline`, `Rejected`, `Server`.
    pub fn hr_billing_portal(&self) -> Result<String> {
        self.billing_url("create-portal-session", &json!({}))
    }
}
