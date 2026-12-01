//! Where every assistant thinks, in one place ([ADR-0018](../../../docs/adr/0018-one-ai-pattern.md)):
//! the person's choice on this device (`dutiva`, `device` or `own`), their
//! own model and its key, and whether Dutiva's cloud AI answers at all.
//! Each assistant names its own slot ([`BrainSlot`]) and keeps its public
//! functions; the rule and the storage are this module's.

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::model_api::chat_base;

/// Where an assistant may think.
pub const BRAINS: &[&str] = &["dutiva", "device", "own"];

/// Whether Dutiva's cloud AI answers. Off since 2026-11-28 (the founder):
/// every assistant thinks on the device, or with the person's own model,
/// until it comes back on; turning it on again is this one line. The
/// core's own tests run with it on so the server paths stay covered;
/// [`pick_brain`] is tested both ways.
pub(crate) const CLOUD_AI: bool = cfg!(test);

/// Where an assistant thinks, from what this device kept: `device` or
/// `own` as chosen; `dutiva` only while the cloud answers; otherwise
/// `dutiva` with the cloud on and `device` with it off.
pub(crate) fn pick_brain(kept: Option<&str>, cloud_ai: bool) -> String {
    match kept {
        Some(b @ ("device" | "own")) => b.to_owned(),
        _ if cloud_ai => "dutiva".to_owned(),
        _ => "device".to_owned(),
    }
}

/// One assistant's place in the vault's meta: its choice, and its own
/// model's address, name and key.
pub(crate) struct BrainSlot {
    pub brain: &'static str,
    pub url: &'static str,
    pub model: &'static str,
    pub key: &'static str,
}

/// A person's own model as kept: each assistant hands it out in its own
/// public type.
pub(crate) struct KeptModel {
    pub url: String,
    pub model: String,
    pub has_key: bool,
    pub cloud: bool,
}

impl Core {
    /// Whether Dutiva's cloud AI answers on this build ([`CLOUD_AI`]):
    /// while it does not, every "where it thinks" page shows Dutiva's own
    /// choice off (the Advisor audit, 2026-11-30). No network; unlike
    /// `cloud_ai_access`, which asks one product's server about a member.
    #[must_use]
    pub fn cloud_ai_on(&self) -> bool {
        CLOUD_AI
    }

    /// The slot's choice, through [`pick_brain`].
    pub(crate) fn brain_of(&self, s: &BrainSlot) -> Result<String> {
        let kept = self.db().meta_get(s.brain)?;
        Ok(pick_brain(kept.as_deref(), CLOUD_AI))
    }

    /// Chooses where the slot's assistant thinks: one of [`BRAINS`]; `own`
    /// needs its model kept first.
    pub(crate) fn set_brain_of(&self, s: &BrainSlot, brain: &str) -> Result<()> {
        if !BRAINS.contains(&brain) {
            return Err(CoreError::Rejected("unknown_brain".into()));
        }
        if brain == "own" && self.own_model_of(s)?.is_none() {
            return Err(CoreError::Rejected("no_own_model".into()));
        }
        self.db().meta_set(s.brain, Some(brain))
    }

    /// The slot's own model, if one is kept.
    pub(crate) fn own_model_of(&self, s: &BrainSlot) -> Result<Option<KeptModel>> {
        let db = self.db();
        let (Some(url), Some(model)) = (db.meta_get(s.url)?, db.meta_get(s.model)?) else {
            return Ok(None);
        };
        Ok(Some(KeptModel {
            cloud: chat_base(&url).is_ok_and(|(_, c)| c),
            url,
            model,
            has_key: db.meta_get(s.key)?.is_some_and(|k| !k.is_empty()),
        }))
    }

    /// Keeps the slot's own model: its address ([`chat_base`]), its name,
    /// and the key (`Some("")` forgets it; `None` keeps the one kept for
    /// the same address). A new address forgets the old key. `blank` is
    /// the assistant's own refusal for an empty or overlong name.
    pub(crate) fn set_own_model_of(
        &self,
        s: &BrainSlot,
        url: &str,
        model: &str,
        key: Option<String>,
        blank: impl FnOnce() -> CoreError,
    ) -> Result<()> {
        let (base, _) = chat_base(url)?;
        let model = model.trim();
        if model.is_empty() || model.chars().count() > 200 {
            return Err(blank());
        }
        let db = self.db();
        let same = db.meta_get(s.url)?.as_deref() == Some(base.as_str());
        match key {
            Some(k) => {
                let k = k.trim().to_owned();
                db.meta_set(s.key, (!k.is_empty()).then_some(k.as_str()))?;
            }
            None if !same => db.meta_set(s.key, None)?,
            None => {}
        }
        db.meta_set(s.url, Some(&base))?;
        db.meta_set(s.model, Some(model))
    }

    /// Forgets the slot's own model and its key; an assistant that thought
    /// with it goes back to the default.
    pub(crate) fn clear_own_model_of(&self, s: &BrainSlot) -> Result<()> {
        let db = self.db();
        for k in [s.url, s.model, s.key] {
            db.meta_set(k, None)?;
        }
        if db.meta_get(s.brain)?.as_deref() == Some("own") {
            db.meta_set(s.brain, None)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::pick_brain;

    #[test]
    fn with_the_cloud_off_every_assistant_thinks_on_the_device() {
        assert_eq!(pick_brain(None, false), "device");
        assert_eq!(pick_brain(Some("dutiva"), false), "device");
        assert_eq!(pick_brain(Some("device"), false), "device");
        assert_eq!(pick_brain(Some("own"), false), "own");
    }

    #[test]
    fn with_the_cloud_on_dutiva_is_the_default_and_a_choice() {
        assert_eq!(pick_brain(None, true), "dutiva");
        assert_eq!(pick_brain(Some("dutiva"), true), "dutiva");
        assert_eq!(pick_brain(Some("own"), true), "own");
        assert_eq!(pick_brain(Some("unknown"), true), "dutiva");
    }
}
