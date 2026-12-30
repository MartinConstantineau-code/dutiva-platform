//! Talking to a model of the member's own, shared by Wellness's Mira,
//! Invest's Tally and a member's own voice
//! ([ADR-0047](../../../docs/adr/0047-ai-speech-autonomy.md)):
//! which addresses are allowed, the crisis check of a turn, and reading an
//! `OpenAI`-style answer (its listing, its stream, a reasoning model's
//! working dropped).

use serde_json::Value;

use crate::error::{CoreError, Result};
use crate::host::private_host;
use crate::safety::{CrisisSignal, crisis_signal, crisis_window};

fn valid_port(port: &str) -> bool {
    !port.is_empty()
        && port.bytes().all(|b| b.is_ascii_digit())
        && port.parse::<u32>().is_ok_and(|p| (1..=65_535).contains(&p))
}

/// Whether an authority has a nonempty host, no userinfo, and at most one
/// valid numeric port. IPv6 hosts must use their bracketed form.
pub(crate) fn valid_authority(authority: &str) -> bool {
    if authority.is_empty()
        || authority.contains('@')
        || authority.contains(char::is_whitespace)
        || authority.contains('\\')
    {
        return false;
    }
    if let Some(v6) = authority.strip_prefix('[') {
        let Some((host, rest)) = v6.split_once(']') else {
            return false;
        };
        return !host.is_empty()
            && (rest.is_empty() || rest.strip_prefix(':').is_some_and(valid_port));
    }
    match authority.rsplit_once(':') {
        None => !authority.is_empty(),
        Some((host, port)) => !host.is_empty() && !host.contains(':') && valid_port(port),
    }
}

/// The host of an authority already accepted by [`valid_authority`].
pub(crate) fn authority_host(authority: &str) -> &str {
    if let Some(v6) = authority.strip_prefix('[') {
        return v6.split(']').next().unwrap_or("");
    }
    authority
        .rsplit_once(':')
        .map_or(authority, |(host, _)| host)
}

/// The base address of a model server, if it is private: `http` or
/// `https`, on localhost, a loopback or link-local address, a home
/// network's (10/8, 172.16/12, 192.168/16, `fc00::/7`) or a `.local` name.
/// A trailing `/` or `/v1` is dropped.
///
/// # Errors
/// [`CoreError::Rejected`] `not_private` for any other address, and
/// `bad_address` for one that isn't an address at all.
pub fn private_endpoint(url: &str) -> Result<String> {
    let url = url.trim();
    let (scheme, rest) = url
        .split_once("://")
        .ok_or_else(|| CoreError::Rejected("bad_address".into()))?;
    if !matches!(scheme.to_ascii_lowercase().as_str(), "http" | "https") {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if !valid_authority(authority) {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    let host = authority_host(authority).to_ascii_lowercase();
    if !private_host(&host) {
        return Err(CoreError::Rejected("not_private".into()));
    }
    let path = &rest[authority.len()..];
    let mut base = format!(
        "{}://{}{path}",
        scheme.to_ascii_lowercase(),
        authority.to_ascii_lowercase()
    );
    while base.ends_with('/') {
        base.pop();
    }
    if let Some(stripped) = base.strip_suffix("/v1") {
        base = stripped.to_owned();
    }
    Ok(base)
}

/// What a member's message and the thread's recent turns signal, as the
/// app's own check does: the words alone, or the window's merged flags.
#[allow(dead_code)] // Économie's bounded insight path has no conversational turn history
pub(crate) fn turn_signal(message: &str, recent: &[String]) -> CrisisSignal {
    let own = crisis_signal(message);
    if own.any() {
        return own;
    }
    let mut merged = CrisisSignal {
        self_harm: false,
        others: false,
    };
    for t in recent.iter().rev().take(crisis_window()) {
        let s = crisis_signal(t);
        merged.self_harm |= s.self_harm;
        merged.others |= s.others;
    }
    merged
}

/// Model names from an `OpenAI` listing (`data[].id`) or Ollama's
/// (`models[].name`), sorted, without duplicates.
#[allow(dead_code)] // selected products can configure a model without offering probe listing
pub(crate) fn model_names(v: &Value) -> Vec<String> {
    let mut names: Vec<String> = v["data"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|m| m["id"].as_str())
        .chain(
            v["models"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["name"].as_str().or_else(|| m["model"].as_str())),
        )
        .filter(|n| !n.is_empty() && !n.contains("embed"))
        .map(str::to_owned)
        .collect();
    names.sort();
    names.dedup();
    names
}

/// Reads an `OpenAI`-style stream (`data: {…}` lines, `data: [DONE]` at
/// the end), handing each piece of the reply to [`on_piece`] as it comes;
/// returns everything read. A reasoning model's `<think>…</think>` at the
/// start is held back from [`on_piece`] (it is its working, not its reply).
// Used by the streaming assistants; a build of one workspace product leaves
// it out.
#[allow(dead_code)]
pub(crate) fn read_stream(
    body: Box<dyn std::io::Read>,
    on_piece: &mut dyn FnMut(&str) -> bool,
) -> String {
    use std::io::BufRead;
    let mut all = String::new();
    let mut shown = 0usize;
    for line in std::io::BufReader::new(body).lines() {
        let Ok(line) = line else { break };
        let Some(data) = line.strip_prefix("data:") else {
            continue;
        };
        let data = data.trim();
        if data == "[DONE]" {
            break;
        }
        let Ok(v) = serde_json::from_str::<Value>(data) else {
            continue;
        };
        let piece = v["choices"][0]["delta"]["content"]
            .as_str()
            .or_else(|| v["message"]["content"].as_str())
            .unwrap_or_default();
        if piece.is_empty() {
            continue;
        }
        all.push_str(piece);
        // What may be shown: nothing while a leading <think> is open; after
        // it, everything past its close.
        let visible_from = if all.trim_start().starts_with("<think>") {
            match all.find("</think>") {
                Some(end) => end + "</think>".len(),
                None => continue,
            }
        } else if "<think>".starts_with(all.trim_start()) {
            // Could still become a <think>: wait for more.
            continue;
        } else {
            0
        };
        let start = shown.max(visible_from);
        if start < all.len() {
            // The reply's first words lose the blank lines a model leads with.
            let out = if shown == 0 {
                all[start..].trim_start()
            } else {
                &all[start..]
            };
            shown = all.len();
            if !out.is_empty() && !on_piece(out) {
                break;
            }
        }
    }
    all
}

/// A reasoning model's `<think>…</think>` is its working, not its reply.
pub(crate) fn strip_thinking(text: &str) -> String {
    let mut out = text.to_owned();
    while let (Some(a), Some(b)) = (out.find("<think>"), out.find("</think>")) {
        if b < a {
            break;
        }
        out.replace_range(a..b + "</think>".len(), "");
    }
    out.trim().to_owned()
}

/// The `OpenAI`-style base address of a person's own model (Tally's, the Advisor's), and whether it
/// is a cloud provider: `https` anywhere, `http` at a private address
/// only. An address with no path gets `/v1` (Ollama, LM Studio and
/// llama.cpp answer there); one with a path is kept as given
/// (`https://openrouter.ai/api/v1`).
///
/// # Errors
/// [`CoreError::Rejected`] `bad_address`, or `not_private` for `http` to
/// a public address.
// Every assistant's own model; not the voice engine's (`own_voice` reads
// `private_endpoint` only).
#[cfg(any(
    feature = "mira",
    feature = "tally",
    feature = "hr_workspace",
    feature = "press_workspace",
    feature = "ops_workspace",
    feature = "sentinel_workspace",
    feature = "careers_core",
    feature = "economie"
))]
pub fn chat_base(url: &str) -> Result<(String, bool)> {
    let u = url.trim().trim_end_matches('/');
    let lower = u.to_ascii_lowercase();
    let (scheme, rest) = lower
        .split_once("://")
        .ok_or_else(|| CoreError::Rejected("bad_address".into()))?;
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if !valid_authority(authority) || u.contains(['?', '#']) || !matches!(scheme, "http" | "https")
    {
        return Err(CoreError::Rejected("bad_address".into()));
    }
    // The private check alone: it reads the host, ignoring the path.
    let private = private_endpoint(u).is_ok();
    if scheme == "http" && !private {
        return Err(CoreError::Rejected("not_private".into()));
    }
    let host = authority_host(authority);
    let cloud = !private && !private_host(host);
    let has_path = rest.len() > authority.len();
    let base = format!(
        "{scheme}://{authority}{}",
        if has_path {
            &u[scheme.len() + 3 + authority.len()..]
        } else {
            "/v1"
        }
    );
    Ok((base, cloud))
}
