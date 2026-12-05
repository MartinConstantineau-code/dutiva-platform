//! Sentinel's product surface (ADR-0031): the estate, verification, findings,
//! controls, review queue, team and Vigil, plus shared account/sync/assistant
//! services. It adapts the owned `dutiva_core::SentinelCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SentinelAddressProof,
    SentinelAsset, SentinelAttachment, SentinelAttestation, SentinelChallenge, SentinelCheck,
    SentinelControl, SentinelDoor, SentinelFinding, SentinelFindingEvent, SentinelGate,
    SentinelImport, SentinelIntelItem, SentinelInvite, SentinelMembership, SentinelMemory,
    SentinelOwnModel, SentinelPostureMark, SentinelProbeRun, SentinelRiskAccept,
    SentinelSuggestion, SentinelSweepRun, SentinelTeamMember, SentinelVerification,
    SentinelVerifyOutcome, SentinelVigilMessage, SentinelVigilReply, SentinelVigilThread,
    SentinelVigilTurn, SentinelWatchItem, SentinelWatchSummary, SyncResult, sentinel_asset_in,
    sentinel_asset_out, sentinel_attestation_in, sentinel_attestation_out, sentinel_check_in,
    sentinel_check_out, sentinel_control_out, sentinel_door_out, sentinel_finding_out,
    sentinel_membership_out, sentinel_memory_in, sentinel_memory_out, sentinel_risk_accept_out,
    sentinel_suggestion_out, sentinel_watch_item_in, sentinel_watch_item_out,
};
use flutter_rust_bridge::frb;
use std::path::Path;

/// The Sentinel product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct SentinelCore(dutiva_core::SentinelCore);

impl SentinelCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::SentinelCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Sentinel: the member's organizations and their estate.
    pub fn open_sentinel(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<SentinelCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::SentinelCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// The vault's bytes at rest, still encrypted, for the browser to keep.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// Starts a sign-in code for the candidate's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }
    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }
    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }
    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }
    /// Signs out and wipes this product's copy.
    pub fn sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.sign_out()?)
    }
    /// Sends queued changes and reads the candidate's records again.
    pub fn sync(&self) -> Result<SyncResult, Failure> {
        let r = self.0.sync()?;
        Ok(SyncResult {
            pushed: r.pushed,
            rejected: r.rejected,
            accounts: r.accounts,
            events: r.events,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets how far the assistant may go.
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses or resumes the assistant.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// Runs the assistant's due sweep.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now because the person asked.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// Proposals waiting for the person.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// The assistant's recent log.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Approves a proposal.
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a proposal.
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Undoes a settled proposal where Careers can.
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Brings a proposal back later.
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// Mutes the kind of act a proposal belongs to.
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Unmutes one kind of act.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// Sets the assistant's weekly review day, or clears it.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
    }

    /// The organizations this member belongs to, as last read (offline).
    pub fn sentinel_memberships(&self) -> Result<Vec<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_memberships()?
            .into_iter()
            .map(sentinel_membership_out)
            .collect())
    }
    /// The organization the member works in: the one chosen, else the first.
    pub fn sentinel_active_membership(&self) -> Result<Option<SentinelMembership>, Failure> {
        Ok(self
            .0
            .sentinel_active_membership()?
            .map(sentinel_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_sentinel_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_active_organization(&organization_id)?)
    }
    /// The door (online): claims any invitation waiting for this email, then reads the member's organizations.
    pub fn sentinel_door(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_door()?))
    }
    /// Creates the member's organization (self-serve); they are its owner and work in it.
    pub fn sentinel_create_organization(&self, name: String) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(
            self.0.sentinel_create_organization(&name)?,
        ))
    }
    /// Leaves the active organization (online); its estate leaves this device, with the member's own memories and conversations in it.
    pub fn sentinel_leave_organization(&self) -> Result<SentinelDoor, Failure> {
        Ok(sentinel_door_out(self.0.sentinel_leave_organization()?))
    }
    /// The register (offline): by kind, then identifier; archived assets only when asked for.
    pub fn sentinel_assets(&self, include_archived: bool) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_assets(include_archived)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// One asset (offline).
    pub fn sentinel_asset(&self, id: String) -> Result<SentinelAsset, Failure> {
        Ok(sentinel_asset_out(self.0.sentinel_asset(&id)?))
    }
    /// Registers or edits an asset (offline, queued). A new one arrives unverified; its identifier is put in canonical form and kept once per kind in the organization, then fixed. Widening the probe policy (a higher tier, a port added) or declaring an asset internal is an owner's or admin's; anyone narrows it. An internal asset is never probed, so its tier stays 0.
    pub fn sentinel_save_asset(&self, a: SentinelAsset) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_asset(&sentinel_asset_in(a))?)
    }
    /// Archives an asset (or brings it back), offline: an archived asset leaves the checks' scope.
    pub fn sentinel_archive_asset(&self, id: String, archived: bool) -> Result<(), Failure> {
        Ok(self.0.sentinel_archive_asset(&id, archived)?)
    }
    /// Deletes an asset and everything filed about it (offline, queued): an owner's or admin's.
    pub fn sentinel_delete_asset(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_asset(&id)?)
    }
    /// An asset's verification challenges, newest first (offline).
    pub fn sentinel_verifications(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelVerification>, Failure> {
        Ok(self
            .0
            .sentinel_verifications(&asset_id)?
            .into_iter()
            .collect())
    }
    /// An asset's address proofs (offline).
    pub fn sentinel_address_proofs(
        &self,
        asset_id: String,
    ) -> Result<Vec<SentinelAddressProof>, Failure> {
        Ok(self
            .0
            .sentinel_address_proofs(&asset_id)?
            .into_iter()
            .collect())
    }
    /// Starts proving an asset (online): the server mints the challenge and the asset is pending. `dns_txt` for a domain; `file_challenge` for a host, service or deploy (a host's proof is also its addresses').
    pub fn sentinel_start_verification(
        &self,
        asset_id: String,
        method: String,
    ) -> Result<SentinelChallenge, Failure> {
        Ok(self.0.sentinel_start_verification(&asset_id, &method)?)
    }
    /// Asks the server to look for the asset's challenge now (online: `sentinel-bot`'s `verify-asset`), then reads the asset again. Only the server writes `verified`.
    pub fn sentinel_check_verification(
        &self,
        asset_id: String,
    ) -> Result<SentinelVerifyOutcome, Failure> {
        Ok(self.0.sentinel_check_verification(&asset_id)?)
    }
    /// The checks (offline): by kind, then title.
    pub fn sentinel_checks(&self) -> Result<Vec<SentinelCheck>, Failure> {
        Ok(self
            .0
            .sentinel_checks()?
            .into_iter()
            .map(sentinel_check_out)
            .collect())
    }
    /// Writes a check (offline, queued), keeping only its kind's thresholds. Its kind is fixed once written. A probing check (`http_surface`, `port_surface`) is turned on only by an owner or admin; anyone turns one off.
    pub fn sentinel_save_check(&self, c: SentinelCheck) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_check(&sentinel_check_in(c))?)
    }
    /// Deletes a check (offline, queued): an owner's or admin's. Its findings stay, without it.
    pub fn sentinel_delete_check(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_check(&id)?)
    }
    /// The assets a check reaches now (offline).
    pub fn sentinel_check_targets(&self, check_id: String) -> Result<Vec<SentinelAsset>, Failure> {
        Ok(self
            .0
            .sentinel_check_targets(&check_id)?
            .into_iter()
            .map(sentinel_asset_out)
            .collect())
    }
    /// Whether a check of `check_kind` may probe an asset now, and why not (offline; the server decides at run time).
    pub fn sentinel_gate(
        &self,
        asset_id: String,
        check_kind: String,
    ) -> Result<SentinelGate, Failure> {
        Ok(self.0.sentinel_gate(&asset_id, &check_kind)?)
    }
    /// The findings in triage order (offline): reopened, new, acknowledged, dismissed, resolved; worst first within each.
    pub fn sentinel_findings(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_findings()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// One finding (offline).
    pub fn sentinel_finding(&self, id: String) -> Result<SentinelFinding, Failure> {
        Ok(sentinel_finding_out(self.0.sentinel_finding(&id)?))
    }
    /// A finding's history, oldest first (offline).
    pub fn sentinel_finding_events(
        &self,
        finding_id: String,
    ) -> Result<Vec<SentinelFindingEvent>, Failure> {
        Ok(self
            .0
            .sentinel_finding_events(&finding_id)?
            .into_iter()
            .collect())
    }
    /// Triages a finding (offline, queued): `acknowledged` or `dismissed`, with a note. Never `resolved`: that is a passing check's.
    pub fn sentinel_triage(&self, id: String, status: String, note: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_triage(&id, &status, &note)?)
    }
    /// Accepts a finding's risk until `expires_at` (offline, queued): an owner's or admin's, reasoned, within 365 days, on a finding not resolved. The server then dismisses the finding; when the accept lapses, a condition still true reopens.
    pub fn sentinel_accept_risk(
        &self,
        finding_id: String,
        reason: String,
        expires_at: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_accept_risk(&finding_id, &reason, &expires_at)?)
    }
    /// The organization's risk-accepts, newest first (offline).
    pub fn sentinel_risk_accepts(&self) -> Result<Vec<SentinelRiskAccept>, Failure> {
        Ok(self
            .0
            .sentinel_risk_accepts()?
            .into_iter()
            .map(sentinel_risk_accept_out)
            .collect())
    }
    /// Revokes a risk-accept (online): an owner's or admin's. The next sweep re-arms the finding if its condition still holds.
    pub fn sentinel_revoke_risk_accept(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_revoke_risk_accept(&id)?)
    }
    /// The watch list (offline): by kind, then value.
    pub fn sentinel_watch_items(&self) -> Result<Vec<SentinelWatchItem>, Failure> {
        Ok(self
            .0
            .sentinel_watch_items()?
            .into_iter()
            .map(sentinel_watch_item_out)
            .collect())
    }
    /// Adds or edits a watch item (offline, queued): a product, vendor or keyword, each value once per kind. A lookalike-domain watch waits for a source of newly seen names, so it is not offered yet (`bad_kind`).
    pub fn sentinel_save_watch_item(&self, w: SentinelWatchItem) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_watch_item(&sentinel_watch_item_in(w))?)
    }
    /// Removes a watch item (offline, queued).
    pub fn sentinel_delete_watch_item(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_watch_item(&id)?)
    }
    /// The intel stream (offline): items the estate's open findings cite first (with the assets), then exploited ones, then the newest.
    pub fn sentinel_intel(&self) -> Result<Vec<SentinelIntelItem>, Failure> {
        Ok(self.0.sentinel_intel()?.into_iter().collect())
    }
    /// A framework's controls with the organization's state (offline), in the catalogue's order.
    pub fn sentinel_controls(&self, framework: String) -> Result<Vec<SentinelControl>, Failure> {
        Ok(self
            .0
            .sentinel_controls(&framework)?
            .into_iter()
            .map(sentinel_control_out)
            .collect())
    }
    /// Assesses a control (offline, queued): an owner's or admin's. The sweep's roll folds it in; a gap the evidence shows outranks it.
    pub fn sentinel_assess_control(
        &self,
        control_id: String,
        status: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .sentinel_assess_control(&control_id, &status, &note)?)
    }
    /// The attestations (offline): soonest to lapse first.
    pub fn sentinel_attestations(&self) -> Result<Vec<SentinelAttestation>, Failure> {
        Ok(self
            .0
            .sentinel_attestations()?
            .into_iter()
            .map(sentinel_attestation_out)
            .collect())
    }
    /// Records or edits an attestation (offline, queued): about an asset or a named subject, holding at most 90 days (90 when no end is given).
    pub fn sentinel_save_attestation(&self, a: SentinelAttestation) -> Result<String, Failure> {
        Ok(self
            .0
            .sentinel_save_attestation(&sentinel_attestation_in(a))?)
    }
    /// Removes an attestation (offline, queued): its maker's or an admin's (the server decides).
    pub fn sentinel_delete_attestation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_attestation(&id)?)
    }
    /// The posture marks, newest first (offline): the Standing curve.
    pub fn sentinel_posture_marks(&self) -> Result<Vec<SentinelPostureMark>, Failure> {
        Ok(self.0.sentinel_posture_marks()?.into_iter().collect())
    }
    /// The sweep's runs, newest first (offline).
    pub fn sentinel_sweep_runs(&self) -> Result<Vec<SentinelSweepRun>, Failure> {
        Ok(self.0.sentinel_sweep_runs()?.into_iter().collect())
    }
    /// The probe log, newest first (offline): an asset's, or all.
    pub fn sentinel_probe_runs(
        &self,
        asset_id: Option<String>,
    ) -> Result<Vec<SentinelProbeRun>, Failure> {
        Ok(self
            .0
            .sentinel_probe_runs(asset_id.as_deref())?
            .into_iter()
            .collect())
    }
    /// The imported reports, newest first (offline).
    pub fn sentinel_imports(&self) -> Result<Vec<SentinelImport>, Failure> {
        Ok(self.0.sentinel_imports()?.into_iter().collect())
    }
    /// The review queue, newest first (offline): pending items only.
    pub fn sentinel_suggestions(&self) -> Result<Vec<SentinelSuggestion>, Failure> {
        Ok(self
            .0
            .sentinel_suggestions()?
            .into_iter()
            .map(sentinel_suggestion_out)
            .collect())
    }
    /// Dismisses a suggestion (offline, queued).
    pub fn sentinel_dismiss_suggestion(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_dismiss_suggestion(&id)?)
    }
    /// Accepts a suggestion (online, `sentinel-ai`'s `accept-suggestion`): the server writes what it proposed (a drafted check arrives disabled), then the estate is read again. The id of what it wrote.
    pub fn sentinel_accept_suggestion(&self, id: String) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_accept_suggestion(&id)?)
    }
    /// What Watch shows at `now` (RFC 3339), from the stored rows only.
    pub fn sentinel_watch_summary(&self, now: String) -> Result<SentinelWatchSummary, Failure> {
        Ok(self.0.sentinel_watch_summary(&now)?)
    }
    /// The triage queue Watch shows: open findings not yet acknowledged (reopened, then new), worst first (offline).
    pub fn sentinel_triage_queue(&self) -> Result<Vec<SentinelFinding>, Failure> {
        Ok(self
            .0
            .sentinel_triage_queue()?
            .into_iter()
            .map(sentinel_finding_out)
            .collect())
    }
    /// Runs the checks now (online, `sentinel-bot`'s `run`): a forced sweep of the organization, rate-limited per member, then the estate read again. The run's id.
    pub fn sentinel_run_checks(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.sentinel_run_checks()?)
    }
    /// Imports a scan report the organization ran itself (online, `sentinel-bot`'s `import-report`): nmap XML, at most 5 MB. Its rows fold into findings through the same dedupe; a malformed file applies nothing and says why. The import's record.
    pub fn sentinel_import_report(
        &self,
        file_name: String,
        content: String,
    ) -> Result<SentinelImport, Failure> {
        Ok(self.0.sentinel_import_report(&file_name, &content)?)
    }
    /// Sets the organization's scan ceiling, 0–2 (online): an owner's or admin's.
    pub fn sentinel_set_scan_ceiling(&self, tier: u32) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_scan_ceiling(tier)?)
    }
    /// The team (online): every member with their email and role.
    pub fn sentinel_team(&self) -> Result<Vec<SentinelTeamMember>, Failure> {
        Ok(self.0.sentinel_team()?.into_iter().collect())
    }
    /// The invitations waiting to be claimed (online): an owner's or admin's view.
    pub fn sentinel_invites(&self) -> Result<Vec<SentinelInvite>, Failure> {
        Ok(self.0.sentinel_invites()?.into_iter().collect())
    }
    /// Invites someone by email (online): an owner's or admin's; `admin` or `member`. Whoever signs in with that address joins.
    pub fn sentinel_invite(&self, email: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_invite(&email, &role)?)
    }
    /// Withdraws an invitation (online).
    pub fn sentinel_withdraw_invite(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_withdraw_invite(&id)?)
    }
    /// Changes a member's role (online). Only an owner names or demotes an owner; the last owner stays.
    pub fn sentinel_set_role(&self, user_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_set_role(&user_id, &role)?)
    }
    /// Removes a member (online).
    pub fn sentinel_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_remove_member(&user_id)?)
    }
    /// Asks to delete the organization (online): an owner's, typing its name; it goes 30 days on unless an owner takes it back.
    pub fn sentinel_request_deletion(&self, typed_name: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_request_deletion(&typed_name)?)
    }
    /// Takes back a deletion request (online).
    pub fn sentinel_cancel_deletion(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_cancel_deletion()?)
    }
    /// What the member asked Vigil to remember in this organization, newest first (offline). Only their own: no one else's is on this device.
    pub fn sentinel_memories(&self) -> Result<Vec<SentinelMemory>, Failure> {
        Ok(self
            .0
            .sentinel_memories()?
            .into_iter()
            .map(sentinel_memory_out)
            .collect())
    }
    /// Keeps something for Vigil to remember (offline, queued): a preference, context, decision or exception, about an asset or the whole estate. It shapes Vigil's words; it never suppresses a finding (that is a dismissal or a risk-accept).
    pub fn sentinel_save_memory(&self, m: SentinelMemory) -> Result<String, Failure> {
        Ok(self.0.sentinel_save_memory(&sentinel_memory_in(m))?)
    }
    /// Forgets a memory (offline, queued).
    pub fn sentinel_delete_memory(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_memory(&id)?)
    }
    /// Deletes the member's own account (online, `sentinel-bot`'s `delete-account`), then wipes this device. Their memberships and conversations go with it; each organization's estate stays with the organization. Refused while they are an organization's last owner.
    pub fn sentinel_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.sentinel_delete_account()?)
    }
    /// The organization's estate as this device holds it, as JSON (offline): assets, checks, findings and their history, risk-accepts, watch items, assessments, attestations, posture marks and the probe log. For export.
    pub fn sentinel_export_json(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_export_json()?)
    }
    /// Where Vigil thinks on this device: `dutiva` (the default), `device` or `own`.
    pub fn sentinel_vigil_brain(&self) -> Result<String, Failure> {
        Ok(self.0.sentinel_vigil_brain()?)
    }
    /// Chooses where Vigil thinks on this device; never synced. `own` needs the member's model first.
    pub fn set_sentinel_vigil_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_brain(&brain)?)
    }
    /// The member's own model, if set.
    pub fn sentinel_vigil_own_model(&self) -> Result<Option<SentinelOwnModel>, Failure> {
        Ok(self.0.sentinel_vigil_own_model()?)
    }
    /// Keeps the member's own model: a private address, or a cloud provider over `https` with their own key (ADR-0024, decision 5). A key typed here is kept in the vault and sent only to that address; changing the address forgets it.
    pub fn set_sentinel_vigil_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_sentinel_vigil_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key; Vigil goes back to `dutiva` if it was there.
    pub fn clear_sentinel_vigil_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_sentinel_vigil_own_model()?)
    }
    /// The models an own address offers (for "Find it for me").
    pub fn sentinel_vigil_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.sentinel_vigil_own_probe(&url, key)?)
    }
    /// The member's conversations with Vigil in the active organization, newest first (offline).
    pub fn sentinel_vigil_threads(&self) -> Result<Vec<SentinelVigilThread>, Failure> {
        Ok(self.0.sentinel_vigil_threads()?.into_iter().collect())
    }
    /// A conversation's messages (offline).
    pub fn sentinel_vigil_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<SentinelVigilMessage>, Failure> {
        Ok(self
            .0
            .sentinel_vigil_messages(&thread_id)?
            .into_iter()
            .collect())
    }
    /// Sends the member's words to Vigil where it thinks: `dutiva` (online, `sentinel-ai`) or `own` (their model, called here). On `device` the app runs the turn ([`Core::sentinel_vigil_local_turn`]). A crisis turn goes nowhere and gets the fixed reply.
    pub fn sentinel_vigil_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(self.0.sentinel_vigil_send(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// The turn for a model on this device: Vigil's rules, the conversation kept here and the member's words; or, for a crisis turn, the fixed reply and nothing to run.
    pub fn sentinel_vigil_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<SentinelAttachment>,
    ) -> Result<SentinelVigilTurn, Failure> {
        Ok(self.0.sentinel_vigil_local_turn(
            thread_id.as_deref(),
            &text,
            &lang,
            &files.into_iter().collect::<Vec<_>>(),
        )?)
    }
    /// Files a reply from this device's model (or the member's own) in the conversation kept here.
    pub fn sentinel_vigil_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<SentinelVigilReply, Failure> {
        Ok(self
            .0
            .sentinel_vigil_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// Forgets a conversation kept on this device only.
    pub fn forget_sentinel_vigil_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_sentinel_vigil_thread(&thread_id)?)
    }
    /// (only the kinds it lowers).
    pub fn sentinel_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.sentinel_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); `InvalidSentinel` (`admin_only`).
    pub fn sentinel_set_agent_ceiling(
        &self,
        caps: Vec<AgentCap>,
    ) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.sentinel_set_agent_ceiling(&caps)?)
    }
}
