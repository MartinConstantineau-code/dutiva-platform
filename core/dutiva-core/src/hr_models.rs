//! Where Dutiva's own Advisor runs (ADR-0020): the server's model route
//! table, as the web's Settings, AI models section edits it
//! (`aiModelsApi.ts`). Every `advisor-chat` turn resolves its route
//! (`ai_model_routes`, one row per `route_key`) to a provider
//! (`ai_model_providers`, an OpenAI-compatible endpoint), so registering a
//! provider and pointing a route at it is installing a model: the next
//! turn uses it, no deploy.
//!
//! The table is the whole platform's, not one organization's: only Dutiva
//! staff (`is_admin_user`, the web's platform admins) see this or change
//! it, and the server's rules say the same. The core asks the server
//! first before every change, because a refused change to these rows
//! comes back as success with nothing changed. All of it is online; none
//! of it is kept on the device.

use serde_json::{Map, Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::hr_work::invalid;

/// What a model may be given besides text.
pub const HR_MODALITIES: &[&str] = &["text", "image", "document"];

/// A model provider the Advisor's routes may use.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrModelProvider {
    /// Its id.
    pub id: String,
    /// Its name as shown.
    pub name: String,
    /// `local`, `openai`… as the server records it.
    pub kind: String,
    /// Its OpenAI-compatible address, if any.
    pub base_url: Option<String>,
    /// Its key is an edge-function secret (its name; never the key).
    pub secret_name: Option<String>,
    /// In use.
    pub active: bool,
    /// What it accepts: `text`, `image`, `document`.
    pub modalities: Vec<String>,
}

/// One of the server's model routes (`advisor_chat`…).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrModelRoute {
    /// Its id.
    pub id: String,
    /// Which call resolves it (`advisor_chat`).
    pub route_key: String,
    /// What it does (`chat`…).
    pub operation: String,
    /// The provider it points at.
    pub provider_id: Option<String>,
    /// The model it asks for.
    pub model_name: String,
    /// In use.
    pub active: bool,
    /// What it accepts.
    pub modalities: Vec<String>,
}

fn s(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(str::to_owned)
}

fn modalities_of(v: &Value) -> Vec<String> {
    let mut out: Vec<String> = v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .filter_map(Value::as_str)
            .filter(|m| HR_MODALITIES.contains(m))
            .map(str::to_owned)
            .collect()
    });
    if !out.iter().any(|m| m == "text") {
        out.insert(0, "text".into());
    }
    out
}

/// What a route or provider accepts, in a set order; text always.
fn modalities(list: &[String]) -> Result<Vec<String>> {
    if list.iter().any(|m| !HR_MODALITIES.contains(&m.as_str())) {
        return Err(invalid("bad_modality"));
    }
    Ok(HR_MODALITIES
        .iter()
        .filter(|m| **m == "text" || list.iter().any(|x| x == *m))
        .map(|m| (*m).to_owned())
        .collect())
}

/// An address Dutiva's servers can reach: `https`, a host, no trailing
/// slash kept. A private network's address needs a tunnel or a public name
/// first, so plain `http` is refused.
fn reachable(url: &str) -> Result<String> {
    let url = url.trim().trim_end_matches('/');
    let rest = url
        .strip_prefix("https://")
        .ok_or_else(|| invalid("bad_address"))?;
    let host = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if host.is_empty() || host.chars().any(char::is_whitespace) || url.len() > 500 {
        return Err(invalid("bad_address"));
    }
    Ok(url.to_owned())
}

/// The name of the edge-function secret that holds the key: capitals,
/// digits and underscores, as the server's environment names them.
fn secret_name(name: Option<&str>) -> Result<Option<String>> {
    let Some(n) = name.map(str::trim).filter(|n| !n.is_empty()) else {
        return Ok(None);
    };
    let ok = n.len() <= 64
        && n.starts_with(|c: char| c.is_ascii_uppercase())
        && n.chars()
            .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_');
    if ok {
        Ok(Some(n.to_owned()))
    } else {
        Err(invalid("bad_secret_name"))
    }
}

fn slug(name: &str) -> String {
    let mut out = String::new();
    for c in name.to_lowercase().chars() {
        if c.is_ascii_alphanumeric() {
            out.push(c);
        } else if !out.ends_with('-') {
            out.push('-');
        }
    }
    let out = out.trim_matches('-');
    if out.is_empty() {
        "provider".into()
    } else {
        out.chars().take(40).collect()
    }
}

fn uuid(id: &str) -> Result<Uuid> {
    Uuid::parse_str(id).map_err(|_| invalid("not_found"))
}

impl Core {
    fn staff_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        let mut session = self.fresh_session()?;
        let out = std::cell::RefCell::new(None);
        if let Some(code) = self.with_renewal(&mut session, |t| {
            *out.borrow_mut() = Some(call(t)?);
            Ok(())
        })? {
            return Err(CoreError::Rejected(code));
        }
        out.into_inner().ok_or(CoreError::Offline)
    }

    /// Whether the signed-in person is Dutiva staff, who manage where the
    /// Advisor runs (online).
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_is_staff(&self) -> Result<bool> {
        self.staff_call(|t| {
            Ok(self
                .remote
                .rpc(t, "is_admin_user", &json!({}))?
                .as_bool()
                .unwrap_or(false))
        })
    }

    fn staff_only(&self) -> Result<()> {
        if self.hr_is_staff()? {
            Ok(())
        } else {
            Err(invalid("not_allowed"))
        }
    }

    /// The model providers, by name (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr("not_allowed")`; `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_model_providers(&self) -> Result<Vec<HrModelProvider>> {
        self.staff_only()?;
        let rows = self.staff_call(|t| {
            self.remote.get_rows(
                t,
                "/rest/v1/ai_model_providers?select=id,provider_key,display_name,\
                 provider_type,base_url,secret_ref,status,metadata&order=display_name",
            )
        })?;
        Ok(rows.as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(|r| {
                    Some(HrModelProvider {
                        id: s(r, "id")?,
                        name: s(r, "display_name").unwrap_or_default(),
                        kind: s(r, "provider_type").unwrap_or_default(),
                        base_url: s(r, "base_url"),
                        secret_name: s(r, "secret_ref"),
                        active: s(r, "status").as_deref() == Some("active"),
                        modalities: modalities_of(&r["metadata"]["modalities"]),
                    })
                })
                .collect()
        }))
    }

    /// The model routes, by key (online; staff only).
    ///
    /// # Errors
    /// As [`Self::hr_model_providers`].
    pub fn hr_model_routes(&self) -> Result<Vec<HrModelRoute>> {
        self.staff_only()?;
        let rows = self.staff_call(|t| {
            self.remote.get_rows(
                t,
                "/rest/v1/ai_model_routes?select=id,route_key,operation,model_name,\
                 priority,status,provider_id,config&order=route_key",
            )
        })?;
        Ok(rows.as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(|r| {
                    Some(HrModelRoute {
                        id: s(r, "id")?,
                        route_key: s(r, "route_key").unwrap_or_default(),
                        operation: s(r, "operation").unwrap_or_default(),
                        provider_id: s(r, "provider_id"),
                        model_name: s(r, "model_name").unwrap_or_default(),
                        active: s(r, "status").as_deref() == Some("active"),
                        modalities: modalities_of(&r["config"]["modalities"]),
                    })
                })
                .collect()
        }))
    }

    /// Registers a provider the Advisor may use: an `https` address
    /// Dutiva's servers can reach (a self-hosted model on a network needs
    /// a tunnel or a public name), the name of the secret holding its key
    /// if it needs one (never the key itself), and what it accepts.
    /// Returns its id (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `bad_address`,
    /// `bad_secret_name`, `bad_modality`, `not_allowed`); `Offline`,
    /// `SignedOut`, `Rejected`.
    pub fn hr_register_model_provider(
        &self,
        name: &str,
        base_url: &str,
        secret: Option<&str>,
        accepts: &[String],
    ) -> Result<String> {
        let name = name.trim();
        if name.is_empty() {
            return Err(invalid("blank_name"));
        }
        if name.chars().count() > 120 {
            return Err(invalid("too_long"));
        }
        let url = reachable(base_url)?;
        let secret = secret_name(secret)?;
        let accepts = modalities(accepts)?;
        self.staff_only()?;
        let id = Uuid::new_v4().to_string();
        let row = json!({
            "id": id,
            "provider_key": format!("{}-{}", slug(name), &id[..8]),
            "display_name": name,
            "provider_type": "local",
            "status": "active",
            "base_url": url,
            "secret_ref": secret,
            "metadata": { "modalities": accepts },
        });
        self.staff_call(|t| self.remote.insert_member_row(t, "ai_model_providers", &row))?;
        Ok(id)
    }

    /// Points a route at a provider and model, active, with what it
    /// accepts; the rest of its configuration (a time limit) is kept. The
    /// next turn uses it (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`blank_model`, `too_long`, `bad_modality`, `not_found`
    /// for a route or provider that is not there, `not_allowed`);
    /// `Offline`, `SignedOut`, `Rejected`.
    pub fn hr_assign_model_route(
        &self,
        route_id: &str,
        provider_id: &str,
        model: &str,
        accepts: &[String],
    ) -> Result<()> {
        let route = uuid(route_id)?;
        let provider = uuid(provider_id)?;
        let model = model.trim();
        if model.is_empty() {
            return Err(invalid("blank_model"));
        }
        if model.chars().count() > 200 {
            return Err(invalid("too_long"));
        }
        let accepts = modalities(accepts)?;
        self.staff_only()?;
        if !self
            .hr_model_providers()?
            .iter()
            .any(|p| p.id == provider.to_string())
        {
            return Err(invalid("not_found"));
        }
        let rows = self.staff_call(|t| {
            self.remote.get_rows(
                t,
                &format!("/rest/v1/ai_model_routes?select=id,config&id=eq.{route}"),
            )
        })?;
        let Some(current) = rows.as_array().and_then(|a| a.first()) else {
            return Err(invalid("not_found"));
        };
        let mut config = current["config"]
            .as_object()
            .cloned()
            .unwrap_or_else(Map::new);
        config.insert("modalities".into(), json!(accepts));
        let fields = json!({
            "provider_id": provider.to_string(),
            "model_name": model,
            "status": "active",
            "config": config,
        });
        self.staff_call(|t| {
            self.remote.patch_rows(
                t,
                &format!("/rest/v1/ai_model_routes?id=eq.{route}"),
                &fields,
            )
        })
    }

    /// Turns a provider on or off (online; staff only).
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_allowed`); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub fn hr_set_model_provider_active(&self, provider_id: &str, active: bool) -> Result<()> {
        let id = uuid(provider_id)?;
        self.staff_only()?;
        let status = if active { "active" } else { "inactive" };
        self.staff_call(|t| {
            self.remote.patch_rows(
                t,
                &format!("/rest/v1/ai_model_providers?id=eq.{id}"),
                &json!({ "status": status }),
            )
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn code<T: std::fmt::Debug>(r: Result<T>) -> String {
        match r {
            Err(CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn an_address_dutiva_can_reach_and_a_secrets_name() {
        assert_eq!(
            reachable(" https://llm.maple.ca/v1/ ").unwrap(),
            "https://llm.maple.ca/v1"
        );
        for bad in [
            "http://192.168.1.4:11434/v1",
            "llm.maple.ca",
            "https://",
            "https:// x",
        ] {
            assert_eq!(code(reachable(bad)), "bad_address", "{bad}");
        }
        assert_eq!(
            secret_name(Some(" LOCAL_LLM_KEY ")).unwrap().as_deref(),
            Some("LOCAL_LLM_KEY")
        );
        assert_eq!(secret_name(Some("")).unwrap(), None);
        for bad in ["local_key", "1KEY", "MY-KEY", "sk-abc123"] {
            assert_eq!(code(secret_name(Some(bad))), "bad_secret_name", "{bad}");
        }
    }

    #[test]
    fn text_is_always_accepted_and_the_order_is_set() {
        let m = |l: &[&str]| modalities(&l.iter().map(|s| (*s).to_owned()).collect::<Vec<_>>());
        assert_eq!(
            m(&["document", "image"]).unwrap(),
            ["text", "image", "document"]
        );
        assert_eq!(m(&[]).unwrap(), ["text"]);
        assert_eq!(code(m(&["audio"])), "bad_modality");
        assert_eq!(modalities_of(&json!(["image", "video"])), ["text", "image"]);
        assert_eq!(slug("Office Ollama!"), "office-ollama");
    }
}
