//! Press's product surface (ADR-0031): the desk, newsroom, review queue,
//! Paige, and the shared account/sync/assistant services. It adapts the owned
//! `dutiva_core::PressCore`; no rule lives here.

use crate::api::core::{
    AgentCap, AgentProposal, AgentRun, AgentSettings, Failure, FailureKind, SyncResult,
};
use flutter_rust_bridge::frb;
use std::path::Path;

// ------------------------------------------------- Press (ADR-0022)

/// One of the member's organizations.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// Its address-safe name.
    pub slug: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// Whether this member manages the team.
    pub manages: bool,
    /// Whether the organization is closed, waiting for its purge day.
    pub closing: bool,
    /// After when the server purges it unless an owner takes the closing back.
    pub purge_after: Option<String>,
}

/// Where the door leaves the member.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressDoor {
    /// Signed in, in no organization yet.
    pub needs_organization: bool,
    /// The organizations they belong to.
    pub memberships: Vec<PressMembership>,
}

/// A campaign.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressCampaign {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `mixed`, `social`, `search`, `display`, `email`, `press`, `events`, `other`.
    pub channel: String,
    /// `draft`, `active`, `paused`, `done`.
    pub status: String,
    /// What it is for.
    pub objective: String,
    /// Its budget in Canadian dollars, exact (`1500.50`).
    pub budget_cad: Option<String>,
    /// First day (`YYYY-MM-DD`).
    pub starts_on: Option<String>,
    /// Last day.
    pub ends_on: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_campaign_out(x: dutiva_core::press::PressCampaign) -> PressCampaign {
    PressCampaign {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        channel: x.channel,
        status: x.status,
        objective: x.objective,
        budget_cad: x.budget_cad,
        starts_on: x.starts_on,
        ends_on: x.ends_on,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_campaign_in(x: PressCampaign) -> dutiva_core::press::PressCampaign {
    dutiva_core::press::PressCampaign {
        id: x.id,
        name: x.name,
        channel: x.channel,
        status: x.status,
        objective: x.objective,
        budget_cad: x.budget_cad,
        starts_on: x.starts_on,
        ends_on: x.ends_on,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A piece of content, EN and FR side by side.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressContent {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// `post`, `ad`, `article`, `brief`.
    pub kind: String,
    /// Title in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// Where it goes.
    pub channel: String,
    /// `draft`, `scheduled`, `published`.
    pub status: String,
    /// When it is meant to go out (intent).
    pub scheduled_for: Option<String>,
    /// Where a human says it went out.
    pub published_url: String,
    /// When a human marked it published.
    pub published_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_content_out(x: dutiva_core::press::PressContent) -> PressContent {
    PressContent {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        campaign_id: x.campaign_id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        channel: x.channel,
        status: x.status,
        scheduled_for: x.scheduled_for,
        published_url: x.published_url,
        published_at: x.published_at,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_content_in(x: PressContent) -> dutiva_core::press::PressContent {
    dutiva_core::press::PressContent {
        id: x.id,
        campaign_id: x.campaign_id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        channel: x.channel,
        status: x.status,
        scheduled_for: x.scheduled_for,
        published_url: x.published_url,
        published_at: x.published_at,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A press release, bilingual.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressRelease {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Its newsroom address, unique per organization.
    pub slug: String,
    /// Headline in English.
    pub title_en: String,
    /// Headline in French.
    pub title_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `draft`, `scheduled`, `newsroom`.
    pub state: String,
    /// When it is meant to go out (intent).
    pub scheduled_for: Option<String>,
    /// When a human published it to the newsroom.
    pub published_at: Option<String>,
    /// `internal` or `published`.
    pub newsroom_state: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_release_out(x: dutiva_core::press::PressRelease) -> PressRelease {
    PressRelease {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        campaign_id: x.campaign_id,
        slug: x.slug,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        state: x.state,
        scheduled_for: x.scheduled_for,
        published_at: x.published_at,
        newsroom_state: x.newsroom_state,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_release_in(x: PressRelease) -> dutiva_core::press::PressRelease {
    dutiva_core::press::PressRelease {
        id: x.id,
        campaign_id: x.campaign_id,
        slug: x.slug,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        state: x.state,
        scheduled_for: x.scheduled_for,
        published_at: x.published_at,
        newsroom_state: x.newsroom_state,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// An outlet.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressOutlet {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `print`, `broadcast`, `online`, `podcast`, `newsletter`, `other`.
    pub kind: String,
    /// `national`, `regional`, `local`.
    pub market: String,
    /// `en`, `fr`, `bilingual`.
    pub language: String,
    /// Its website.
    pub website: String,
    /// A note.
    pub note: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_outlet_out(x: dutiva_core::press::PressOutlet) -> PressOutlet {
    PressOutlet {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        kind: x.kind,
        market: x.market,
        language: x.language,
        website: x.website,
        note: x.note,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_outlet_in(x: PressOutlet) -> dutiva_core::press::PressOutlet {
    dutiva_core::press::PressOutlet {
        id: x.id,
        name: x.name,
        kind: x.kind,
        market: x.market,
        language: x.language,
        website: x.website,
        note: x.note,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A media contact.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressContact {
    /// Its id (empty for a new one).
    pub id: String,
    /// Their outlet.
    pub outlet_id: Option<String>,
    /// Their name.
    pub name: String,
    /// What they cover.
    pub beat: String,
    /// Their email.
    pub email: String,
    /// A note.
    pub note: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_contact_out(x: dutiva_core::press::PressContact) -> PressContact {
    PressContact {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        outlet_id: x.outlet_id,
        name: x.name,
        beat: x.beat,
        email: x.email,
        note: x.note,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_contact_in(x: PressContact) -> dutiva_core::press::PressContact {
    dutiva_core::press::PressContact {
        id: x.id,
        outlet_id: x.outlet_id,
        name: x.name,
        beat: x.beat,
        email: x.email,
        note: x.note,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A pitch, drafted here and sent by a human.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressPitch {
    /// Its id (empty for a new one).
    pub id: String,
    /// Who it is for.
    pub contact_id: Option<String>,
    /// Their outlet.
    pub outlet_id: Option<String>,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Subject in English.
    pub subject_en: String,
    /// Subject in French.
    pub subject_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `drafted`, `sent`, `replied`, `coverage`, `declined`, `none`.
    pub status: String,
    /// When a human said they sent it.
    pub sent_at: Option<String>,
    /// What came of it.
    pub outcome_note: String,
    /// When to follow up (`YYYY-MM-DD`).
    pub follow_up_on: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_pitch_out(x: dutiva_core::press::PressPitch) -> PressPitch {
    PressPitch {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        contact_id: x.contact_id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        subject_en: x.subject_en,
        subject_fr: x.subject_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        status: x.status,
        sent_at: x.sent_at,
        outcome_note: x.outcome_note,
        follow_up_on: x.follow_up_on,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_pitch_in(x: PressPitch) -> dutiva_core::press::PressPitch {
    dutiva_core::press::PressPitch {
        id: x.id,
        contact_id: x.contact_id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        subject_en: x.subject_en,
        subject_fr: x.subject_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        status: x.status,
        sent_at: x.sent_at,
        outcome_note: x.outcome_note,
        follow_up_on: x.follow_up_on,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// Coverage the desk logged.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressMention {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its outlet.
    pub outlet_id: Option<String>,
    /// Its campaign.
    pub campaign_id: Option<String>,
    /// Where it appeared.
    pub source: String,
    /// Its headline.
    pub title: String,
    /// Its address, unwrapped.
    pub url: String,
    /// The human's mark: `positive`, `neutral`, `negative`.
    pub sentiment: String,
    /// The machine's suggestion, never blended.
    pub sentiment_auto: Option<String>,
    /// When it was published.
    pub published_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_mention_out(x: dutiva_core::press::PressMention) -> PressMention {
    PressMention {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        source: x.source,
        title: x.title,
        url: x.url,
        sentiment: x.sentiment,
        sentiment_auto: x.sentiment_auto,
        published_at: x.published_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_mention_in(x: PressMention) -> dutiva_core::press::PressMention {
    dutiva_core::press::PressMention {
        id: x.id,
        outlet_id: x.outlet_id,
        campaign_id: x.campaign_id,
        source: x.source,
        title: x.title,
        url: x.url,
        sentiment: x.sentiment,
        sentiment_auto: x.sentiment_auto,
        published_at: x.published_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_membership_out(m: dutiva_core::press::PressMembership) -> PressMembership {
    PressMembership {
        manages: m.manages(),
        organization_id: m.organization_id,
        name: m.name,
        slug: m.slug,
        role: m.role,
        closing: m.closing,
        purge_after: m.purge_after,
    }
}

/// Someone on the active organization's team.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressTeamMember {
    /// Their auth user id.
    pub user_id: String,
    /// Their sign-in email.
    pub email: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// When they joined.
    pub joined_at: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_team_member_out(x: dutiva_core::press::PressTeamMember) -> PressTeamMember {
    PressTeamMember {
        user_id: x.user_id,
        email: x.email,
        role: x.role,
        joined_at: x.joined_at,
    }
}

/// An invitation waiting to be claimed.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressInvitation {
    /// Its id.
    pub id: String,
    /// The address invited.
    pub email: String,
    /// `admin` or `member`.
    pub role: String,
    /// When it was sent.
    pub created_at: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_invitation_out(x: dutiva_core::press::PressInvitation) -> PressInvitation {
    PressInvitation {
        id: x.id,
        email: x.email,
        role: x.role,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_door_out(d: dutiva_core::press::PressDoor) -> PressDoor {
    match d {
        dutiva_core::press::PressDoor::Member(m) => PressDoor {
            needs_organization: false,
            memberships: m.into_iter().map(press_membership_out).collect(),
        },
        dutiva_core::press::PressDoor::NeedsOrganization => PressDoor {
            needs_organization: true,
            memberships: Vec::new(),
        },
    }
}

// ----------------------------------- the rest of the desk (press_desk.rs)

/// A media list: a named segment of contacts.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressList {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// What it is for.
    pub note: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_list_out(x: dutiva_core::press_desk::PressList) -> PressList {
    PressList {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        name: x.name,
        note: x.note,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_list_in(x: PressList) -> dutiva_core::press_desk::PressList {
    dutiva_core::press_desk::PressList {
        id: x.id,
        name: x.name,
        note: x.note,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A contact on a list.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressListMember {
    /// Its id.
    pub id: String,
    /// The list.
    pub list_id: String,
    /// The contact.
    pub contact_id: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_list_member_out(
    x: dutiva_core::press_desk::PressListMember,
) -> PressListMember {
    PressListMember {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        list_id: x.list_id,
        contact_id: x.contact_id,
    }
}

/// A tracked search keyword.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressKeyword {
    /// Its id (empty for a new one).
    pub id: String,
    /// The words searched.
    pub keyword: String,
    /// The page meant to rank, if any.
    pub target_url: String,
    /// Its rank at the last check (1 to 100).
    pub position: Option<u8>,
    /// Its rank at the check before.
    pub previous_position: Option<u8>,
    /// When a human last checked it.
    pub checked_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_keyword_out(x: dutiva_core::press_desk::PressKeyword) -> PressKeyword {
    PressKeyword {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        keyword: x.keyword,
        target_url: x.target_url,
        position: x.position,
        previous_position: x.previous_position,
        checked_at: x.checked_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_keyword_in(x: PressKeyword) -> dutiva_core::press_desk::PressKeyword {
    dutiva_core::press_desk::PressKeyword {
        id: x.id,
        keyword: x.keyword,
        target_url: x.target_url,
        position: x.position,
        previous_position: x.previous_position,
        checked_at: x.checked_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A prompt tracked in AI answers.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressGeoPrompt {
    /// Its id (empty for a new one).
    pub id: String,
    /// What a person would ask.
    pub prompt: String,
    /// `chatgpt`, `perplexity`, `gemini`, `copilot`, `other`.
    pub engine: String,
    /// `unchecked`, `cited`, `mentioned`, `absent`.
    pub result: String,
    /// The note on the last check.
    pub note: String,
    /// `manual` or `auto`.
    pub note_source: String,
    /// When it was last checked.
    pub checked_at: Option<String>,
    /// `manual` or `auto`.
    pub checked_via: String,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_geo_prompt_out(x: dutiva_core::press_desk::PressGeoPrompt) -> PressGeoPrompt {
    PressGeoPrompt {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        prompt: x.prompt,
        engine: x.engine,
        result: x.result,
        note: x.note,
        note_source: x.note_source,
        checked_at: x.checked_at,
        checked_via: x.checked_via,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_geo_prompt_in(x: PressGeoPrompt) -> dutiva_core::press_desk::PressGeoPrompt {
    dutiva_core::press_desk::PressGeoPrompt {
        id: x.id,
        prompt: x.prompt,
        engine: x.engine,
        result: x.result,
        note: x.note,
        note_source: x.note_source,
        checked_at: x.checked_at,
        checked_via: x.checked_via,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A news feed the sweep reads.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressFeed {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its public address.
    pub url: String,
    /// What to call it.
    pub label: String,
    /// When the sweep last read it.
    pub last_synced_at: Option<String>,
    /// How many items it had then.
    pub last_item_count: Option<i64>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_feed_out(x: dutiva_core::press_desk::PressFeed) -> PressFeed {
    PressFeed {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        url: x.url,
        label: x.label,
        last_synced_at: x.last_synced_at,
        last_item_count: x.last_item_count,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_feed_in(x: PressFeed) -> dutiva_core::press_desk::PressFeed {
    dutiva_core::press_desk::PressFeed {
        id: x.id,
        url: x.url,
        label: x.label,
        last_synced_at: x.last_synced_at,
        last_item_count: x.last_item_count,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A brief: interview prep, crisis language or a coverage summary.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressBrief {
    /// Its id (empty for a new one).
    pub id: String,
    /// `interview_prep`, `crisis`, `coverage_summary`.
    pub kind: String,
    /// Title in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_brief_out(x: dutiva_core::press_desk::PressBrief) -> PressBrief {
    PressBrief {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        created_at: x.created_at,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_brief_in(x: PressBrief) -> dutiva_core::press_desk::PressBrief {
    dutiva_core::press_desk::PressBrief {
        id: x.id,
        kind: x.kind,
        title_en: x.title_en,
        title_fr: x.title_fr,
        body_en: x.body_en,
        body_fr: x.body_fr,
        created_at: x.created_at,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

/// A press-kit asset.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PressAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `logo`, `boilerplate`, `photo`, `fact_sheet`, `other`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// Its text in English.
    pub body_en: String,
    /// Its text in French.
    pub body_fr: String,
    /// Where its file is kept.
    pub storage_key: Option<String>,
    /// Shown in the public newsroom.
    pub newsroom_visible: bool,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal code, if any.
    pub sync_error: Option<String>,
}

#[cfg(feature = "press")]
pub(crate) fn press_asset_out(x: dutiva_core::press_desk::PressAsset) -> PressAsset {
    PressAsset {
        pending_sync: x.sync.pending,
        sync_error: x.sync.error,
        id: x.id,
        kind: x.kind,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        storage_key: x.storage_key,
        newsroom_visible: x.newsroom_visible,
    }
}

#[cfg(feature = "press")]
pub(crate) fn press_asset_in(x: PressAsset) -> dutiva_core::press_desk::PressAsset {
    dutiva_core::press_desk::PressAsset {
        id: x.id,
        kind: x.kind,
        title: x.title,
        body_en: x.body_en,
        body_fr: x.body_fr,
        storage_key: x.storage_key,
        newsroom_visible: x.newsroom_visible,
        sync: dutiva_core::press::PressSyncState::default(),
    }
}

// ---------------------------------------------- Paige (press_paige.rs)

// ------------------------------------------------ Paige's ops (press_ops.rs)

pub use dutiva_types::press::{
    PressAttachment, PressCalendarItem, PressChatLine, PressDeskCounts, PressDeskRun, PressDraft,
    PressLinkMeta, PressOwnModel, PressPaigeAction, PressPaigeMessage, PressPaigeReply,
    PressPaigeThread, PressPaigeTurn, PressReport, PressReportOutlet, PressSuggestion,
};

// flutter_rust_bridge's mirrors compile-check these shared Press records
// and let the monolithic surface pass the core's own types.

/// A file the member attaches to a message for Paige.
#[frb(mirror(PressAttachment))]
pub struct _PressAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// One dated item on the editorial calendar.
#[frb(mirror(PressCalendarItem))]
pub struct _PressCalendarItem {
    /// `campaign`, `content`, `release`, `pitch`.
    pub kind: String,
    /// The record's id.
    pub id: String,
    /// What it says (its title or name, in the member's language).
    pub title: String,
    /// Its first day (`YYYY-MM-DD`).
    pub start: String,
    /// Its last day, for a campaign's span.
    pub end: Option<String>,
}

/// One line of a turn for a model on this device or the member's own.
#[frb(mirror(PressChatLine))]
pub struct _PressChatLine {
    /// `system`, `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
}

/// The Desk's counts, from stored rows only.
#[frb(mirror(PressDeskCounts))]
pub struct _PressDeskCounts {
    /// Campaigns now `active`.
    pub active_campaigns: u32,
    /// Content and releases scheduled within the next seven days.
    pub scheduled_this_week: u32,
    /// Mentions published in the last 30 days.
    pub coverage_last_30_days: u32,
    /// Pitches sent and waiting on an outcome.
    pub pitches_waiting: u32,
    /// AI-answer prompts whose last check found the organization cited.
    pub prompts_cited: u32,
}

/// One run of the sweep (`press_desk_runs`).
#[frb(mirror(PressDeskRun))]
pub struct _PressDeskRun {
    /// `feeds`, `prompts`, `daily`, `manual`.
    pub kind: String,
    /// `ok`, `partial`, `failed`.
    pub status: String,
    /// Feeds read.
    pub feeds_polled: i64,
    /// Coverage added.
    pub items_added: i64,
    /// Prompts checked.
    pub prompts_checked: i64,
    /// When.
    pub created_at: String,
}

/// A draft for a form, in both languages; written nowhere.
#[frb(mirror(PressDraft))]
pub struct _PressDraft {
    /// Title (or headline) in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
}

/// What a pasted link says about itself.
#[frb(mirror(PressLinkMeta))]
pub struct _PressLinkMeta {
    /// Its headline.
    pub title: String,
    /// Where it appeared.
    pub source: String,
    /// When it was published, if it says.
    pub published_at: Option<String>,
    /// Its address, unwrapped.
    pub url: String,
}

/// The member's own model, as kept (the key never leaves the vault through
/// this view).
#[frb(mirror(PressOwnModel))]
pub struct _PressOwnModel {
    /// The `OpenAI`-style base address.
    pub url: String,
    /// The model's name there.
    pub model: String,
    /// Whether a key is kept for it.
    pub has_key: bool,
    /// A cloud provider: what the member types goes to it, under its terms.
    pub cloud: bool,
}

/// What Paige did on the desk in a turn, with an undo while it can be.
#[frb(mirror(PressPaigeAction))]
pub struct _PressPaigeAction {
    /// What she did (`add_mention`, `draft_pitch`, …).
    pub kind: String,
    /// What it says, as she said it.
    pub detail: String,
    /// Whether it went through.
    pub ok: bool,
    /// The record she made, if any.
    pub ref_id: Option<String>,
    /// Undone since.
    pub undone: bool,
}

/// One message in a conversation.
#[frb(mirror(PressPaigeMessage))]
pub struct _PressPaigeMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// The words.
    pub content: String,
    /// When (RFC 3339), if known.
    pub at: Option<String>,
    /// The server's id for an assistant turn (for its undo).
    pub message_id: Option<String>,
    /// What she did on the desk in this turn.
    pub action: Option<PressPaigeAction>,
}

/// What a send gave back.
#[frb(mirror(PressPaigeReply))]
pub struct _PressPaigeReply {
    /// `reply`, or `crisis` (show the fixed reply and the 988 card; nothing
    /// was sent or kept).
    pub kind: String,
    /// The conversation it went into (none for a crisis turn).
    pub thread_id: Option<String>,
    /// Paige's words (the fixed reply for a crisis turn).
    pub reply: String,
    /// The crisis is about someone else (911 first).
    pub others: bool,
    /// What she did on the desk, if anything.
    pub action: Option<PressPaigeAction>,
    /// The desk records her answer stood on, as titled.
    pub sources: Vec<String>,
    /// Next things to ask, as she offers them (not kept).
    pub suggests: Vec<String>,
}

/// One conversation with Paige.
#[frb(mirror(PressPaigeThread))]
pub struct _PressPaigeThread {
    /// Its id (`local-…` for one kept on this device only).
    pub id: String,
    /// Its first words, as a title.
    pub title: String,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
    /// Kept on this device only (a `device` or `own` conversation).
    pub local: bool,
}

/// A turn to run on this device's model.
#[frb(mirror(PressPaigeTurn))]
pub struct _PressPaigeTurn {
    /// `turn` (run `lines` on the device's model) or `crisis` (show the
    /// fixed reply; run nothing).
    pub kind: String,
    /// The crisis is about someone else.
    pub others: bool,
    /// The fixed reply for a crisis turn.
    pub crisis_reply: Option<String>,
    /// What the model reads.
    pub lines: Vec<PressChatLine>,
}

/// A month's report, from stored rows only (the specs' `pressReport`).
#[frb(mirror(PressReport))]
pub struct _PressReport {
    /// The month, `YYYY-MM`.
    pub month: String,
    /// Months with any desk data, and the current one, newest first.
    pub months: Vec<String>,
    /// Coverage in the month.
    pub coverage: u32,
    /// Of which positive, neutral, negative (the human's mark).
    pub positive: u32,
    /// Neutral.
    pub neutral: u32,
    /// Negative.
    pub negative: u32,
    /// Up to three outlets with the most coverage.
    pub top_outlets: Vec<PressReportOutlet>,
    /// Content marked published in the month.
    pub content_published: u32,
    /// Campaigns now `draft`, `active`, `paused`, `done` (point in time).
    pub campaigns_draft: u32,
    /// Active.
    pub campaigns_active: u32,
    /// Paused.
    pub campaigns_paused: u32,
    /// Done.
    pub campaigns_done: u32,
    /// Keywords checked in the month.
    pub keywords_checked: u32,
    /// Of which ranking better than before (a smaller number), worse, the same.
    pub keywords_up: u32,
    /// Worse.
    pub keywords_down: u32,
    /// The same, or first checked.
    pub keywords_flat: u32,
    /// AI-answer prompts checked in the month.
    pub prompts_checked: u32,
    /// Cited, mentioned, absent.
    pub prompts_cited: u32,
    /// Mentioned.
    pub prompts_mentioned: u32,
    /// Absent.
    pub prompts_absent: u32,
    /// Of the checks, by the sweep and by a person.
    pub prompts_auto: u32,
    /// By a person.
    pub prompts_manual: u32,
}

/// One outlet's share of a month's coverage.
#[frb(mirror(PressReportOutlet))]
pub struct _PressReportOutlet {
    /// As shown (the outlet's name, or where it appeared).
    pub name: String,
    /// Items.
    pub count: u32,
}

/// A proposal waiting in the review queue (`press_suggestions`).
#[frb(mirror(PressSuggestion))]
pub struct _PressSuggestion {
    /// Its id.
    pub id: String,
    /// What it would make: `media_list`, `brief`, `prompt`, `memory`, …
    pub kind: String,
    /// What it says, in English.
    pub title_en: String,
    /// What it says, in French.
    pub title_fr: String,
    /// What accepting it would write, as JSON text.
    pub payload: String,
    /// Who proposed it: `model`, `cron` or `rule`.
    pub source: String,
    /// When.
    pub created_at: Option<String>,
}

/// The Press product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct PressCore(dutiva_core::PressCore);

impl PressCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        dutiva_core::PressCore::restore_vault_snapshot(Path::new(&db_path), &bytes)
            .map_err(Into::into)
    }

    /// Opens Dutiva Press: the member's organizations and their desks.
    pub fn open_press(
        db_path: String,
        key: Vec<u8>,
        supabase_url: String,
        anon_key: String,
    ) -> Result<PressCore, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(FailureKind::StoreLocked))?;
        dutiva_core::PressCore::open(Path::new(&db_path), &key, &supabase_url, &anon_key)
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

    /// member's organizations. Run after sign-in.
    pub fn press_door(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_door()?))
    }
    /// Creates the member's organization's desk (self-serve); they own it.
    pub fn press_create_organization(&self, name: String) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_create_organization(&name)?))
    }
    /// Leaves the active organization (online); `last_owner` for its only owner.
    pub fn press_leave_organization(&self) -> Result<PressDoor, Failure> {
        Ok(press_door_out(self.0.press_leave_organization()?))
    }
    /// Closes the active organization (online; its owner, with its exact name typed).
    pub fn press_close_organization(&self, confirm_name: String) -> Result<String, Failure> {
        Ok(self.0.press_close_organization(&confirm_name)?)
    }
    /// Takes back an organization's closing before its purge day (online; an owner).
    pub fn press_cancel_organization_close(
        &self,
        organization_id: String,
    ) -> Result<PressDoor, Failure> {
        Ok(press_door_out(
            self.0.press_cancel_organization_close(&organization_id)?,
        ))
    }
    /// The active organization's team (online).
    pub fn press_team(&self) -> Result<Vec<PressTeamMember>, Failure> {
        Ok(self
            .0
            .press_team()?
            .into_iter()
            .map(press_team_member_out)
            .collect())
    }
    /// The invitations waiting to be claimed (online; owners and admins).
    pub fn press_invitations(&self) -> Result<Vec<PressInvitation>, Failure> {
        Ok(self
            .0
            .press_invitations()?
            .into_iter()
            .map(press_invitation_out)
            .collect())
    }
    /// Invites someone by email (online; owners and admins).
    pub fn press_invite(&self, email: String, role: String) -> Result<(), Failure> {
        Ok(self.0.press_invite(&email, &role)?)
    }
    /// Withdraws an invitation still waiting (online; owners and admins).
    pub fn press_withdraw_invitation(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_withdraw_invitation(&id)?)
    }
    /// Changes a team member's role (online).
    pub fn press_set_role(&self, user_id: String, role: String) -> Result<(), Failure> {
        Ok(self.0.press_set_role(&user_id, &role)?)
    }
    /// Removes a team member (online).
    pub fn press_remove_member(&self, user_id: String) -> Result<(), Failure> {
        Ok(self.0.press_remove_member(&user_id)?)
    }
    /// The organization's own website, as last read.
    pub fn press_organization_website(&self) -> Result<String, Failure> {
        Ok(self.0.press_organization_website()?)
    }
    /// Sets the organization's own website (online; owners and admins).
    pub fn press_set_organization_website(&self, website: String) -> Result<(), Failure> {
        Ok(self.0.press_set_organization_website(&website)?)
    }
    /// Everything the member may read in the active organization, as JSON (offline).
    pub fn press_export(&self) -> Result<String, Failure> {
        Ok(self.0.press_export()?)
    }
    /// Deletes the member's Press account (online), then wipes this device.
    pub fn press_delete_account(&self) -> Result<(), Failure> {
        Ok(self.0.press_delete_account()?)
    }
    /// The member's organizations, as last read.
    pub fn press_memberships(&self) -> Result<Vec<PressMembership>, Failure> {
        Ok(self
            .0
            .press_memberships()?
            .into_iter()
            .map(press_membership_out)
            .collect())
    }
    /// The organization the member works in.
    pub fn press_active_membership(&self) -> Result<Option<PressMembership>, Failure> {
        Ok(self.0.press_active_membership()?.map(press_membership_out))
    }
    /// Works in another of the member's organizations.
    pub fn set_press_active_organization(&self, organization_id: String) -> Result<(), Failure> {
        Ok(self.0.set_press_active_organization(&organization_id)?)
    }
    /// The desk's campaigns (offline).
    pub fn press_campaigns(&self) -> Result<Vec<PressCampaign>, Failure> {
        Ok(self
            .0
            .press_campaigns()?
            .into_iter()
            .map(press_campaign_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_campaign(&self, campaign: PressCampaign) -> Result<String, Failure> {
        Ok(self.0.press_save_campaign(&press_campaign_in(campaign))?)
    }
    /// The desk's content (offline).
    pub fn press_content(&self) -> Result<Vec<PressContent>, Failure> {
        Ok(self
            .0
            .press_content()?
            .into_iter()
            .map(press_content_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_content(&self, content: PressContent) -> Result<String, Failure> {
        Ok(self.0.press_save_content(&press_content_in(content))?)
    }
    /// The desk's releases (offline).
    pub fn press_releases(&self) -> Result<Vec<PressRelease>, Failure> {
        Ok(self
            .0
            .press_releases()?
            .into_iter()
            .map(press_release_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_release(&self, release: PressRelease) -> Result<String, Failure> {
        Ok(self.0.press_save_release(&press_release_in(release))?)
    }
    /// The desk's outlets (offline).
    pub fn press_outlets(&self) -> Result<Vec<PressOutlet>, Failure> {
        Ok(self
            .0
            .press_outlets()?
            .into_iter()
            .map(press_outlet_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_outlet(&self, outlet: PressOutlet) -> Result<String, Failure> {
        Ok(self.0.press_save_outlet(&press_outlet_in(outlet))?)
    }
    /// The desk's contacts (offline).
    pub fn press_contacts(&self) -> Result<Vec<PressContact>, Failure> {
        Ok(self
            .0
            .press_contacts()?
            .into_iter()
            .map(press_contact_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_contact(&self, contact: PressContact) -> Result<String, Failure> {
        Ok(self.0.press_save_contact(&press_contact_in(contact))?)
    }
    /// The desk's pitches (offline).
    pub fn press_pitches(&self) -> Result<Vec<PressPitch>, Failure> {
        Ok(self
            .0
            .press_pitches()?
            .into_iter()
            .map(press_pitch_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_pitch(&self, pitch: PressPitch) -> Result<String, Failure> {
        Ok(self.0.press_save_pitch(&press_pitch_in(pitch))?)
    }
    /// The desk's mentions (offline).
    pub fn press_mentions(&self) -> Result<Vec<PressMention>, Failure> {
        Ok(self
            .0
            .press_mentions()?
            .into_iter()
            .map(press_mention_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_mention(&self, mention: PressMention) -> Result<String, Failure> {
        Ok(self.0.press_save_mention(&press_mention_in(mention))?)
    }
    /// Publishes a release to the newsroom: the human act.
    pub fn press_publish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_publish_release(&id)?)
    }
    /// Takes a release back out of the newsroom.
    pub fn press_unpublish_release(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.press_unpublish_release(&id)?)
    }
    /// The `mailto:` that hands a pitch to the member's own mail.
    pub fn press_pitch_mailto(&self, id: String, lang: String) -> Result<String, Failure> {
        Ok(self.0.press_pitch_mailto(&id, &lang)?)
    }
    /// Marks a pitch sent, as the human says it was.
    pub fn press_mark_pitch_sent(&self, id: String, at: Option<String>) -> Result<(), Failure> {
        Ok(self.0.press_mark_pitch_sent(&id, at)?)
    }
    /// Records what came of a sent pitch.
    pub fn press_pitch_outcome(
        &self,
        id: String,
        outcome: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_pitch_outcome(&id, &outcome, &note)?)
    }
    /// The editorial calendar between two days (offline).
    pub fn press_calendar(
        &self,
        from: String,
        to: String,
        lang: String,
    ) -> Result<Vec<PressCalendarItem>, Failure> {
        Ok(self.0.press_calendar(&from, &to, &lang)?)
    }
    /// The Desk's counts as of `today` (offline).
    pub fn press_desk_counts(&self, today: String) -> Result<PressDeskCounts, Failure> {
        Ok(self.0.press_desk_counts(&today)?)
    }
    /// The desk's lists (offline).
    pub fn press_lists(&self) -> Result<Vec<PressList>, Failure> {
        Ok(self
            .0
            .press_lists()?
            .into_iter()
            .map(press_list_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_list(&self, list: PressList) -> Result<String, Failure> {
        Ok(self.0.press_save_list(&press_list_in(list))?)
    }
    /// The desk's keywords (offline).
    pub fn press_keywords(&self) -> Result<Vec<PressKeyword>, Failure> {
        Ok(self
            .0
            .press_keywords()?
            .into_iter()
            .map(press_keyword_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_keyword(&self, keyword: PressKeyword) -> Result<String, Failure> {
        Ok(self.0.press_save_keyword(&press_keyword_in(keyword))?)
    }
    /// The desk's geo prompts (offline).
    pub fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>, Failure> {
        Ok(self
            .0
            .press_geo_prompts()?
            .into_iter()
            .map(press_geo_prompt_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_geo_prompt(&self, geo_prompt: PressGeoPrompt) -> Result<String, Failure> {
        Ok(self
            .0
            .press_save_geo_prompt(&press_geo_prompt_in(geo_prompt))?)
    }
    /// The desk's feeds (offline).
    pub fn press_feeds(&self) -> Result<Vec<PressFeed>, Failure> {
        Ok(self
            .0
            .press_feeds()?
            .into_iter()
            .map(press_feed_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_feed(&self, feed: PressFeed) -> Result<String, Failure> {
        Ok(self.0.press_save_feed(&press_feed_in(feed))?)
    }
    /// The desk's briefs (offline).
    pub fn press_briefs(&self) -> Result<Vec<PressBrief>, Failure> {
        Ok(self
            .0
            .press_briefs()?
            .into_iter()
            .map(press_brief_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_brief(&self, brief: PressBrief) -> Result<String, Failure> {
        Ok(self.0.press_save_brief(&press_brief_in(brief))?)
    }
    /// The desk's assets (offline).
    pub fn press_assets(&self) -> Result<Vec<PressAsset>, Failure> {
        Ok(self
            .0
            .press_assets()?
            .into_iter()
            .map(press_asset_out)
            .collect())
    }
    /// Saves one (offline, queued); its id.
    pub fn press_save_asset(&self, asset: PressAsset) -> Result<String, Failure> {
        Ok(self.0.press_save_asset(&press_asset_in(asset))?)
    }
    /// Uploads a press-kit asset's checked file (online); its storage key.
    pub fn press_upload_asset_file(&self, id: String, bytes: Vec<u8>) -> Result<String, Failure> {
        Ok(self.0.press_upload_asset_file(&id, &bytes)?)
    }
    /// Who is on a list (offline).
    pub fn press_list_members(&self, list_id: String) -> Result<Vec<PressListMember>, Failure> {
        Ok(self
            .0
            .press_list_members(&list_id)?
            .into_iter()
            .map(press_list_member_out)
            .collect())
    }
    /// Puts a contact on a list, once (offline, queued).
    pub fn press_add_to_list(
        &self,
        list_id: String,
        contact_id: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_add_to_list(&list_id, &contact_id)?)
    }
    /// Records a human's check of a keyword's rank (none: not in the first hundred).
    pub fn press_check_keyword(&self, id: String, position: Option<u8>) -> Result<(), Failure> {
        Ok(self.0.press_check_keyword(&id, position)?)
    }
    /// Records a person's spot-check of an AI-answer prompt.
    pub fn press_check_geo_prompt(
        &self,
        id: String,
        result: String,
        note: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_check_geo_prompt(&id, &result, &note)?)
    }
    /// Shows a press-kit asset in the public newsroom, or takes it out: the human act.
    pub fn press_set_asset_visible(&self, id: String, visible: bool) -> Result<(), Failure> {
        Ok(self.0.press_set_asset_visible(&id, visible)?)
    }
    /// Deletes a record (offline, queued); what went out is kept.
    pub fn press_delete_record(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.press_delete_record(&kind, &id)?)
    }

    pub fn press_use_server_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.press_use_server_row(&kind, &id)?)
    }

    pub fn press_keep_local_row(&self, kind: String, id: String) -> Result<(), Failure> {
        Ok(self.0.press_keep_local_row(&kind, &id)?)
    }
    /// The review queue's pending proposals, as last synced (offline).
    pub fn press_suggestions(&self) -> Result<Vec<PressSuggestion>, Failure> {
        Ok(self.0.press_suggestions()?)
    }
    /// The sweep's latest runs, as last synced (offline).
    pub fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>, Failure> {
        Ok(self.0.press_desk_runs()?)
    }
    /// The month's report (`YYYY-MM`), from stored rows, as of the reader's `today`.
    pub fn press_report(&self, month: String, today: String) -> Result<PressReport, Failure> {
        Ok(self.0.press_report(&month, &today)?)
    }
    /// for a release not in the newsroom).
    pub fn press_newsroom_url(
        &self,
        lang: String,
        release_id: Option<String>,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_newsroom_url(&lang, release_id.as_deref())?)
    }
    /// The newsroom's contact email, as last read; empty when none.
    pub fn press_newsroom_email(&self) -> Result<String, Failure> {
        Ok(self.0.press_newsroom_email()?)
    }
    /// Sets the newsroom's contact email (online; owners and admins).
    pub fn press_set_newsroom_email(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.press_set_newsroom_email(&email)?)
    }
    /// Where Paige thinks on this device: `dutiva`, `device` or `own`.
    pub fn press_paige_brain(&self) -> Result<String, Failure> {
        Ok(self.0.press_paige_brain()?)
    }
    /// Chooses where Paige thinks on this device; never synced.
    pub fn set_press_paige_brain(&self, brain: String) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_brain(&brain)?)
    }
    /// The member's own model for Paige, if set.
    pub fn press_paige_own_model(&self) -> Result<Option<PressOwnModel>, Failure> {
        Ok(self.0.press_paige_own_model()?)
    }
    /// Keeps the member's own model (its key, if typed, stays in the vault).
    pub fn set_press_paige_own_model(
        &self,
        url: String,
        model: String,
        key: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self.0.set_press_paige_own_model(&url, &model, key)?)
    }
    /// Forgets the member's own model and its key.
    pub fn clear_press_paige_own_model(&self) -> Result<(), Failure> {
        Ok(self.0.clear_press_paige_own_model()?)
    }
    /// The models an own address offers ("Find it for me").
    pub fn press_paige_own_probe(
        &self,
        url: String,
        key: Option<String>,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.press_paige_own_probe(&url, key)?)
    }
    /// The member's conversations with Paige, newest first (offline).
    pub fn press_paige_threads(&self) -> Result<Vec<PressPaigeThread>, Failure> {
        Ok(self.0.press_paige_threads()?)
    }
    /// A conversation's messages (offline).
    pub fn press_paige_messages(
        &self,
        thread_id: String,
    ) -> Result<Vec<PressPaigeMessage>, Failure> {
        Ok(self.0.press_paige_messages(&thread_id)?)
    }
    /// Sends the member's words to Paige where she thinks (`dutiva` or `own`).
    pub fn press_paige_send(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(self
            .0
            .press_paige_send(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// The turn for a model on this device (or the fixed reply for a crisis turn).
    pub fn press_paige_local_turn(
        &self,
        thread_id: Option<String>,
        text: String,
        lang: String,
        files: Vec<PressAttachment>,
    ) -> Result<PressPaigeTurn, Failure> {
        Ok(self
            .0
            .press_paige_local_turn(thread_id.as_deref(), &text, &lang, &files)?)
    }
    /// Files a reply from this device's model in the conversation kept here.
    pub fn press_paige_local_answer(
        &self,
        thread_id: Option<String>,
        text: String,
        reply: String,
        file_names: Vec<String>,
    ) -> Result<PressPaigeReply, Failure> {
        Ok(self
            .0
            .press_paige_local_answer(thread_id.as_deref(), &text, &reply, &file_names)?)
    }
    /// Forgets a conversation kept on this device only.
    pub fn forget_press_paige_thread(&self, thread_id: String) -> Result<(), Failure> {
        Ok(self.0.forget_press_paige_thread(&thread_id)?)
    }
    /// Undoes what Paige did in an assistant turn, while the server can (online).
    pub fn press_paige_undo(&self, thread_id: String, message_id: String) -> Result<(), Failure> {
        Ok(self.0.press_paige_undo(&thread_id, &message_id)?)
    }
    /// newsroom comes back by id, for the person's own publish.
    pub fn press_resolve_suggestion(
        &self,
        id: String,
        accept: bool,
    ) -> Result<Option<String>, Failure> {
        Ok(self.0.press_resolve_suggestion(&id, accept)?)
    }
    /// Asks the sweep to run now: `sync-feeds` or `check-prompts` (online).
    pub fn press_run_sweep(&self, what: String) -> Result<(), Failure> {
        Ok(self.0.press_run_sweep(&what)?)
    }
    /// What a pasted link says about itself (online; no model).
    pub fn press_fetch_meta(&self, url: String) -> Result<PressLinkMeta, Failure> {
        Ok(self.0.press_fetch_meta(&url)?)
    }
    /// A content draft in both languages (online); it fills the form only.
    pub fn press_draft_content(
        &self,
        kind: String,
        channel: String,
        title: String,
        notes: String,
    ) -> Result<PressDraft, Failure> {
        Ok(self
            .0
            .press_draft_content(&kind, &channel, &title, &notes)?)
    }
    /// A release draft in both languages (online); it fills the form only.
    pub fn press_write_release(&self, angle: String, facts: String) -> Result<PressDraft, Failure> {
        Ok(self.0.press_write_release(&angle, &facts)?)
    }
    /// The machine's tone for a headline: a suggestion, never the person's mark.
    pub fn press_suggest_tone(
        &self,
        title: String,
        source: String,
        mention_id: Option<String>,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .press_suggest_tone(&title, &source, mention_id.as_deref())?)
    }
    /// The month's opening paragraph over the core's own numbers (online).
    pub fn press_month_summary(
        &self,
        month: String,
        today: String,
        lang: String,
    ) -> Result<String, Failure> {
        Ok(self.0.press_month_summary(&month, &today, &lang)?)
    }
    /// Asks Paige for a pitch to a contact, for the review queue (online).
    pub fn press_propose_pitch(
        &self,
        contact_id: String,
        angle: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self.0.press_propose_pitch(&contact_id, &angle, &lang)?)
    }
    /// Asks Paige which contacts suit a story, for the review queue (online).
    pub fn press_propose_media_list(
        &self,
        story: String,
        list_id: Option<String>,
        list_name: String,
        lang: String,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_media_list(&story, list_id.as_deref(), &list_name, &lang)?)
    }
    /// Asks Paige for a brief (`interview_prep` or `crisis`), for the review queue (online).
    pub fn press_propose_brief(
        &self,
        kind: String,
        subject: String,
        contact_id: Option<String>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .press_propose_brief(&kind, &subject, contact_id.as_deref())?)
    }
    /// Asks Paige for prompts worth tracking, for the review queue (online).
    pub fn press_propose_prompts(&self, lang: String) -> Result<(), Failure> {
        Ok(self.0.press_propose_prompts(&lang)?)
    }
    /// (only the kinds it lowers).
    pub fn press_agent_ceiling(&self) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.press_agent_ceiling()?)
    }
    /// (`unknown_kind`, `unknown_level`); the product's `not_allowed`.
    pub fn press_set_agent_ceiling(&self, caps: Vec<AgentCap>) -> Result<Vec<AgentCap>, Failure> {
        Ok(self.0.press_set_agent_ceiling(&caps)?)
    }
}
