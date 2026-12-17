//! The Advisor's proposed actions (ADR-0020, decision 7): the server's
//! `advisor-chat` may propose a change to the workspace ("add a task to
//! renew the first-aid kit"); the member confirms it on a card, and only
//! then does the core call the server's one-use proposal execution endpoint;
//! the server writes through the member's own RLS.
//!
//! The model proposes; this code disposes, as the web's agent layer does
//! (`src/features/app/agent`). A proposal is shown only when the server's
//! route allows actions, the turn is no crisis and not in support mode,
//! and its tool is one the core runs: HR's own modules (tasks, the
//! message log, documents). Running it checks again, in order: the tool
//! exists, its params are the declared ones and well formed, this member's
//! server proposal identity exists, then the server freshly checks role,
//! membership, module scope, consultant expiry, ceiling, expiry and exact
//! payload before it writes. Nothing runs on a proposal alone, a proposal is
//! never kept, offline execution has no local fallback, and what must not be
//! done by an agent (signing for someone, deleting, sending a message) has
//! no tool at all.

use serde_json::{Map, Value};

pub use dutiva_types::hr::{HrActionItem, HrActionOutcome, HrProposedAction};

use crate::error::Result;
use crate::hr_compliance::HrTask;
use crate::hr_documents::{HrSigner, hr_document_categories, hr_document_templates};
use crate::hr_more::{HrFieldValue, spec};
use crate::hr_work::HrCoreRef;
use crate::hr_work::{Kind, invalid};

/// At most this many proposals a turn, as the server's own cap.
const MOST: usize = 3;
/// A read names at most this many records; the count says the rest.
const SHOWN: usize = 5;

/// `execution_in_progress` is concurrent execution uncertainty, not a
/// domain refusal. Keeping it out of `Rejected` stops the generic agent
/// lifecycle from writing a false terminal failure while the server row
/// may still be executing.
fn advisor_execution_error(error: crate::error::CoreError) -> crate::error::CoreError {
    match error {
        crate::error::CoreError::Rejected(code) if code == "execution_in_progress" => {
            crate::error::CoreError::Server(code)
        }
        other => other,
    }
}

#[derive(Clone, Copy)]
enum Ty {
    Str(usize),
    Date,
    Pick(&'static [&'static str]),
}

struct Param {
    name: &'static str,
    ty: Ty,
    required: bool,
}

const fn p(name: &'static str, ty: Ty, required: bool) -> Param {
    Param { name, ty, required }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Area {
    Tasks,
    Messages,
    Documents,
}

struct Tool {
    id: &'static str,
    area: Area,
    writes: bool,
    params: &'static [Param],
}

const TASK_FILTER: &[&str] = &["open", "done", "all"];
const PRIORITIES: &[&str] = &["low", "medium", "high", "critical"];
const CHANNELS: &[&str] = &["email", "meeting", "intranet", "letter", "other"];
const MESSAGE_STATUSES: &[&str] = &["draft", "scheduled", "sent"];
const DOC_STATUSES: &[&str] = &[
    "draft",
    "in_review",
    "needs_revision",
    "approved",
    "sent_for_signature",
    "partially_signed",
    "signed",
    "exported",
    "archived",
    "voided",
    "deleted",
];
/// A signature still out: someone has yet to sign.
const SIGNING: &[&str] = &["sent", "viewed", "pending", "partially_signed"];

const TOOLS: &[Tool] = &[
    Tool {
        id: "tasks.list",
        area: Area::Tasks,
        writes: false,
        params: &[p("status", Ty::Pick(TASK_FILTER), false)],
    },
    Tool {
        id: "tasks.create",
        area: Area::Tasks,
        writes: true,
        params: &[
            p("title", Ty::Str(200), true),
            p("priority", Ty::Pick(PRIORITIES), false),
            p("dueDate", Ty::Date, false),
            p("details", Ty::Str(2000), false),
        ],
    },
    Tool {
        id: "tasks.complete",
        area: Area::Tasks,
        writes: true,
        params: &[p("title", Ty::Str(200), true)],
    },
    Tool {
        id: "communications.list",
        area: Area::Messages,
        writes: false,
        params: &[p("status", Ty::Pick(MESSAGE_STATUSES), false)],
    },
    Tool {
        id: "communications.log",
        area: Area::Messages,
        writes: true,
        params: &[
            p("title", Ty::Str(200), true),
            p("audience", Ty::Str(160), false),
            p("channel", Ty::Pick(CHANNELS), false),
            p("status", Ty::Pick(MESSAGE_STATUSES), false),
            p("scheduledFor", Ty::Date, false),
            p("note", Ty::Str(500), false),
        ],
    },
    Tool {
        id: "communications.mark_sent",
        area: Area::Messages,
        writes: true,
        params: &[p("title", Ty::Str(200), true)],
    },
    Tool {
        id: "documents.list",
        area: Area::Documents,
        writes: false,
        params: &[p("status", Ty::Pick(DOC_STATUSES), false)],
    },
    Tool {
        id: "documents.templates",
        area: Area::Documents,
        writes: false,
        params: &[p("match", Ty::Str(160), false)],
    },
    Tool {
        id: "documents.pending_signatures",
        area: Area::Documents,
        writes: false,
        params: &[],
    },
    Tool {
        id: "documents.approve",
        area: Area::Documents,
        writes: true,
        params: &[p("title", Ty::Str(200), true)],
    },
    Tool {
        id: "documents.send_for_signature",
        area: Area::Documents,
        writes: true,
        params: &[
            p("title", Ty::Str(200), true),
            p("email", Ty::Str(200), true),
            p("name", Ty::Str(160), false),
        ],
    },
];

fn tool(id: &str) -> Option<&'static Tool> {
    TOOLS.iter().find(|t| t.id == id)
}

fn is_day(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10
        && b.iter().enumerate().all(|(i, c)| match i {
            4 | 7 => *c == b'-',
            _ => c.is_ascii_digit(),
        })
}

/// The params, checked against the tool's: only declared keys, each well
/// formed, the required ones there (the web executor's rule).
fn checked(tool: &Tool, params: &str) -> Result<Map<String, Value>> {
    let raw: Value = serde_json::from_str(params).map_err(|_| invalid("bad_param"))?;
    let Value::Object(raw) = raw else {
        return Err(invalid("bad_param"));
    };
    if raw.keys().any(|k| !tool.params.iter().any(|p| p.name == k)) {
        return Err(invalid("bad_param"));
    }
    let mut clean = Map::new();
    for param in tool.params {
        let value = raw.get(param.name).filter(|v| !v.is_null());
        let Some(value) = value else {
            if param.required {
                return Err(invalid("bad_param"));
            }
            continue;
        };
        let s = value
            .as_str()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| invalid("bad_param"))?;
        let ok = match param.ty {
            Ty::Str(max) => s.chars().count() <= max,
            Ty::Date => is_day(s),
            Ty::Pick(list) => list.contains(&s),
        };
        if !ok {
            return Err(invalid("bad_param"));
        }
        clean.insert(param.name.into(), Value::String(s.to_owned()));
    }
    Ok(clean)
}

fn get<'a>(params: &'a Map<String, Value>, key: &str) -> Option<&'a str> {
    params.get(key).and_then(Value::as_str)
}

/// Case-blind: the exact name first, then one that contains it (the web's
/// `findByName`, deterministic, no fuzz).
fn find_by<'a, T>(items: &'a [T], needle: &str, name: impl Fn(&T) -> &str) -> Option<&'a T> {
    let needle = needle.trim().to_lowercase();
    if needle.is_empty() {
        return None;
    }
    items
        .iter()
        .find(|i| name(i).to_lowercase() == needle)
        .or_else(|| {
            items
                .iter()
                .find(|i| name(i).to_lowercase().contains(&needle))
        })
}

fn email_ok(s: &str) -> bool {
    let Some((local, domain)) = s.split_once('@') else {
        return false;
    };
    !local.is_empty()
        && !s.chars().any(char::is_whitespace)
        && !domain.contains('@')
        && domain
            .split_once('.')
            .is_some_and(|(a, b)| !a.is_empty() && !b.is_empty() && !b.ends_with('.'))
}

const SERVER_PROPOSAL: &str = "__serverProposalId";
const SERVER_ORGANIZATION: &str = "__serverOrganizationId";
const SERVER_TARGET: &str = "__serverTargetId";

/// The server-issued proposal identity travelling inside the wire params,
/// and the action params without those routing keys. They are not authority:
/// the edge function reloads the immutable row by id and uses its stored
/// payload. Keeping them inside `params` leaves the established confirm call
/// unchanged while making workspace switching unable to rebind the proposal.
fn server_identity(params: &str) -> (Option<(String, String)>, String) {
    let Ok(Value::Object(mut raw)) = serde_json::from_str::<Value>(params) else {
        return (None, params.to_owned());
    };
    let proposal = raw
        .remove(SERVER_PROPOSAL)
        .and_then(|v| v.as_str().map(str::to_owned));
    let organization = raw
        .remove(SERVER_ORGANIZATION)
        .and_then(|v| v.as_str().map(str::to_owned));
    raw.remove(SERVER_TARGET);
    let clean = Value::Object(raw).to_string();
    (proposal.zip(organization), clean)
}

fn server_target(params: &str) -> Option<String> {
    let Ok(Value::Object(raw)) = serde_json::from_str::<Value>(params) else {
        return None;
    };
    raw.get(SERVER_TARGET)
        .and_then(Value::as_str)
        .map(str::to_owned)
}

fn done(id: Option<String>, items: Vec<HrActionItem>) -> HrActionOutcome {
    HrActionOutcome {
        status: "done".into(),
        entity_id: id,
        count: 0,
        items,
    }
}

fn already(id: Option<String>, item: HrActionItem) -> HrActionOutcome {
    HrActionOutcome {
        status: "already".into(),
        entity_id: id,
        count: 0,
        items: vec![item],
    }
}

fn found(all: Vec<HrActionItem>) -> HrActionOutcome {
    let count = u32::try_from(all.len()).unwrap_or(u32::MAX);
    HrActionOutcome {
        status: if all.is_empty() { "none" } else { "done" }.into(),
        entity_id: None,
        count,
        items: all.into_iter().take(SHOWN).collect(),
    }
}

fn item(title: impl Into<String>, detail: Option<String>) -> HrActionItem {
    HrActionItem {
        title: title.into(),
        detail,
    }
}

/// A `{en, fr}` pair or a plain string, in the member's language.
fn said(v: &Value, lang: &str) -> Option<String> {
    match v {
        Value::String(s) if !s.trim().is_empty() => Some(s.trim().to_owned()),
        Value::Object(o) => o
            .get(lang)
            .or_else(|| o.get("en"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned),
        _ => None,
    }
}

/// A document's matching key with the leading noun dropped ("contract
/// remote work"): phrasing, not part of the title.
fn bare(needle: &str) -> Option<&str> {
    let lower = needle.to_lowercase();
    [
        "document ",
        "doc ",
        "letter ",
        "contract ",
        "agreement ",
        "offer ",
        "policy ",
        "lettre ",
        "contrat ",
        "politique ",
    ]
    .iter()
    .find(|n| lower.starts_with(*n))
    .map(|n| needle[n.len()..].trim())
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    fn area_kind(area: Area) -> Result<Kind> {
        Ok(match area {
            Area::Tasks => Kind::Task,
            Area::Messages => Kind::More(spec("communication")?.0),
            Area::Documents => Kind::Document,
        })
    }

    fn action_allowed(&self, tool: &Tool) -> Result<bool> {
        let kind = Self::area_kind(tool.area)?;
        Ok(if tool.writes {
            self.hr_writer(kind).is_ok()
        } else {
            self.hr_reader(kind)?.is_some()
        })
    }

    /// The proposals a server response carries that may be shown: none on
    /// a crisis turn, in support mode, or when the route withholds them;
    /// only tools the core runs; at most three.
    pub(crate) fn hr_proposals(&self, r: &Value, lang: &str) -> Result<Vec<HrProposedAction>> {
        if r["isCrisis"].as_bool() == Some(true)
            || r["route"]["responseMode"].as_str() == Some("supportive")
            || r["route"]["actionsAllowed"].as_bool() != Some(true)
        {
            return Ok(Vec::new());
        }
        let Some(list) = r["proposedActions"].as_array() else {
            return Ok(Vec::new());
        };
        let mut out = Vec::new();
        for a in list {
            if out.len() == MOST {
                break;
            }
            let Some(t) = a["toolId"].as_str().and_then(tool) else {
                continue;
            };
            let params = if a["params"].is_object() {
                a["params"].clone()
            } else {
                Value::Object(Map::new())
            };
            out.push(HrProposedAction {
                tool: t.id.into(),
                summary: said(&a["summary"], lang).unwrap_or_default(),
                params: params.to_string(),
                writes: t.writes,
                allowed: if t.writes && server_identity(&params.to_string()).0.is_some() {
                    true
                } else {
                    self.action_allowed(t)?
                },
            });
        }
        Ok(out)
    }

    /// Runs an action the member confirmed. Read tools still execute
    /// locally; write tools require the server-issued proposal identity in
    /// their wire params and execute through `advisor-agent-action`, never
    /// through a local/offline fallback. `today` is the member's day
    /// (`YYYY-MM-DD`), stamped on a message marked sent.
    ///
    /// # Errors
    /// `InvalidHr`: `unknown_tool`, `bad_param`, `not_allowed`,
    /// `not_found` (nothing by that name), `bad_status` (a document that
    /// cannot be approved, or sent before it is approved),
    /// `already_sent`, `bad_email`, `bad_language`, and the writes' own;
    /// `Offline` and the rest when sending a document.
    pub(crate) fn hr_run_action(
        &self,
        tool_id: &str,
        params: &str,
        lang: &str,
        today: &str,
    ) -> Result<HrActionOutcome> {
        if !matches!(lang, "en" | "fr") {
            return Err(invalid("bad_language"));
        }
        let raw = params;
        let tool = tool(tool_id).ok_or_else(|| invalid("unknown_tool"))?;
        let (server, client_params) = server_identity(params);
        let params = checked(tool, &client_params)?;
        let out = if tool.writes {
            let Some((proposal_id, organization_id)) = server else {
                return Err(invalid("server_proposal_required"));
            };
            self.hr_run_server_action(&proposal_id, &organization_id, lang, today)?
        } else {
            if !self.action_allowed(tool)? {
                return Err(invalid("not_allowed"));
            }
            self.hr_run_checked(tool, &params, lang, today)?
        };
        #[cfg(feature = "agent")]
        if tool.writes {
            self.hr_advisor_ran(tool_id, raw)?;
        }
        #[cfg(not(feature = "agent"))]
        let _ = raw;
        Ok(out)
    }

    /// Executes a write through the server-filed proposal. The endpoint
    /// rereads authority and owns the mutation; there is deliberately no
    /// offline/client fallback, because that fallback would be the bypass
    /// this boundary exists to close.
    fn hr_run_server_action(
        &self,
        proposal_id: &str,
        organization_id: &str,
        lang: &str,
        today: &str,
    ) -> Result<HrActionOutcome> {
        let mut session = self.fresh_session()?;
        let body = serde_json::json!({
            "organization_id": organization_id,
            "proposal_id": proposal_id,
            "lang": lang,
            "today": today,
        });
        let answer =
            match self
                .remote
                .call_function(&session.access_token, "advisor-agent-action", &body)
            {
                Err(crate::error::CoreError::SignedOut) => {
                    session = self.renew(&session)?;
                    self.remote
                        .call_function(&session.access_token, "advisor-agent-action", &body)
                }
                other => other,
            }
            .map_err(advisor_execution_error)?;
        // Reflect the server-written record in the local cache when the
        // network allows it. The mutation is already authoritative; a sync
        // failure must not turn its receipt into a failure.
        let _ = self.sync();
        let items = answer["items"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|row| HrActionItem {
                title: row["title"].as_str().unwrap_or_default().to_owned(),
                detail: row["detail"].as_str().map(str::to_owned),
            })
            .collect();
        Ok(HrActionOutcome {
            status: answer["status"].as_str().unwrap_or("done").to_owned(),
            entity_id: answer["entity_id"].as_str().map(str::to_owned),
            count: u32::try_from(answer["count"].as_u64().unwrap_or(0)).unwrap_or(0),
            items,
        })
    }

    fn hr_run_checked(
        &self,
        tool: &Tool,
        params: &Map<String, Value>,
        lang: &str,
        today: &str,
    ) -> Result<HrActionOutcome> {
        let params = params.clone();
        match tool.id {
            "tasks.list" => self.act_tasks(get(&params, "status").unwrap_or("open")),
            "tasks.create" => self.act_new_task(&params),
            "tasks.complete" => self.act_finish_task(get(&params, "title").unwrap_or_default()),
            "communications.list" => self.act_messages(get(&params, "status")),
            "communications.log" => self.act_log_message(&params),
            "communications.mark_sent" => {
                self.act_message_sent(get(&params, "title").unwrap_or_default(), today)
            }
            "documents.list" => self.act_documents(get(&params, "status"), lang),
            "documents.templates" => Ok(Self::act_templates(get(&params, "match"), lang)),
            "documents.pending_signatures" => self.act_signing(lang),
            "documents.approve" => {
                self.act_approve(get(&params, "title").unwrap_or_default(), lang)
            }
            _ => self.act_send(&params, lang),
        }
    }

    fn act_tasks(&self, filter: &str) -> Result<HrActionOutcome> {
        let all = self
            .hr_tasks()?
            .into_iter()
            .filter(|t| {
                let finished = matches!(t.status.as_str(), "completed" | "cancelled");
                match filter {
                    "done" => finished,
                    "all" => true,
                    _ => !finished,
                }
            })
            .map(|t| item(t.title, t.due_date))
            .collect();
        Ok(found(all))
    }

    fn act_new_task(&self, params: &Map<String, Value>) -> Result<HrActionOutcome> {
        let title = get(params, "title").unwrap_or_default().to_owned();
        let id = self.hr_save_task(HrTask {
            title: title.clone(),
            description: get(params, "details").map(str::to_owned),
            category: "general".into(),
            priority: get(params, "priority").unwrap_or("medium").into(),
            status: "open".into(),
            due_date: get(params, "dueDate").map(str::to_owned),
            ..HrTask::default()
        })?;
        Ok(done(Some(id), vec![item(title, None)]))
    }

    fn act_finish_task(&self, needle: &str) -> Result<HrActionOutcome> {
        let tasks = self.hr_tasks()?;
        let task = find_by(&tasks, needle, |t| &t.title).ok_or_else(|| invalid("not_found"))?;
        if task.status == "completed" {
            return Ok(already(Some(task.id.clone()), item(&task.title, None)));
        }
        let mut task = task.clone();
        task.status = "completed".into();
        let title = task.title.clone();
        let id = self.hr_save_task(task)?;
        Ok(done(Some(id), vec![item(title, None)]))
    }

    fn messages(&self) -> Result<Vec<(String, String, Vec<HrFieldValue>)>> {
        Ok(self
            .hr_records("communication", None)?
            .into_iter()
            .map(|r| {
                let title = r
                    .values
                    .iter()
                    .find(|v| v.key == "title")
                    .map_or_else(String::new, |v| v.value.clone());
                (r.id, title, r.values)
            })
            .collect())
    }

    fn act_messages(&self, status: Option<&str>) -> Result<HrActionOutcome> {
        let all = self
            .messages()?
            .into_iter()
            .filter_map(|(_, title, values)| {
                let st = values
                    .iter()
                    .find(|v| v.key == "status")
                    .map_or_else(|| "draft".to_owned(), |v| v.value.clone());
                (status.is_none_or(|s| s == st)).then(|| item(title, Some(st)))
            })
            .collect();
        Ok(found(all))
    }

    fn act_log_message(&self, params: &Map<String, Value>) -> Result<HrActionOutcome> {
        let title = get(params, "title").unwrap_or_default().to_owned();
        let status = get(params, "status").unwrap_or("draft");
        // `other` unless a channel was named: the log must not claim an
        // email that may not have happened.
        let pairs = [
            ("title", Some(title.as_str())),
            ("audience", get(params, "audience")),
            ("channel", Some(get(params, "channel").unwrap_or("other"))),
            ("status", Some(status)),
            ("scheduled_for", get(params, "scheduledFor")),
            ("note", get(params, "note")),
        ];
        let values: Vec<HrFieldValue> = pairs
            .into_iter()
            .filter_map(|(k, v)| {
                v.map(|v| HrFieldValue {
                    key: k.into(),
                    value: v.into(),
                })
            })
            .collect();
        let id = self.hr_save_record("communication", "", None, &values)?;
        Ok(done(Some(id), vec![item(title, Some(status.into()))]))
    }

    fn act_message_sent(&self, needle: &str, today: &str) -> Result<HrActionOutcome> {
        if !is_day(today) {
            return Err(invalid("bad_date"));
        }
        let all = self.messages()?;
        let (id, title, values) =
            find_by(&all, needle, |m| &m.1).ok_or_else(|| invalid("not_found"))?;
        let is = |k: &str, v: &str| values.iter().any(|x| x.key == k && x.value == v);
        if is("status", "sent") {
            return Ok(already(Some(id.clone()), item(title, None)));
        }
        let mut values: Vec<HrFieldValue> = values
            .iter()
            .filter(|v| v.key != "status" && v.key != "sent_on")
            .cloned()
            .collect();
        values.push(HrFieldValue {
            key: "status".into(),
            value: "sent".into(),
        });
        values.push(HrFieldValue {
            key: "sent_on".into(),
            value: today.into(),
        });
        let id = self.hr_save_record("communication", id, None, &values)?;
        Ok(done(Some(id), vec![item(title, None)]))
    }

    /// The documents, matched by title (in either language) or reference.
    fn find_document(&self, needle: &str, lang: &str) -> Result<crate::hr_documents::HrDocument> {
        let mut docs = self.hr_documents(lang)?;
        let other = if lang == "fr" { "en" } else { "fr" };
        let titles: Vec<_> = self.hr_documents(other)?;
        let look = |needle: &str| {
            find_by(&docs, needle, |d| &d.title)
                .or_else(|| {
                    find_by(&titles, needle, |d| &d.title)
                        .and_then(|o| docs.iter().find(|d| d.id == o.id))
                })
                .or_else(|| find_by(&docs, needle, |d| &d.reference))
                .map(|d| d.id.clone())
        };
        let id = look(needle)
            .or_else(|| bare(needle).and_then(look))
            .ok_or_else(|| invalid("not_found"))?;
        let at = docs
            .iter()
            .position(|d| d.id == id)
            .ok_or_else(|| invalid("not_found"))?;
        Ok(docs.swap_remove(at))
    }

    fn act_documents(&self, status: Option<&str>, lang: &str) -> Result<HrActionOutcome> {
        let all = self
            .hr_documents(lang)?
            .into_iter()
            .filter(|d| status.is_none_or(|s| s == d.status))
            .map(|d| item(format!("{} — {}", d.reference, d.title), Some(d.status)))
            .collect();
        Ok(found(all))
    }

    fn act_templates(needle: Option<&str>, lang: &str) -> HrActionOutcome {
        let needle = needle.unwrap_or_default().to_lowercase();
        let cats = hr_document_categories(lang);
        let all = hr_document_templates(lang, 0, false)
            .into_iter()
            .filter(|t| {
                needle.is_empty()
                    || t.name.to_lowercase().contains(&needle)
                    || t.key.to_lowercase().contains(&needle)
                    || t.category.to_lowercase().contains(&needle)
            })
            .map(|t| {
                let cat = cats
                    .iter()
                    .find(|c| c.id == t.category)
                    .map_or_else(|| t.category.clone(), |c| c.name.clone());
                item(t.name, Some(cat))
            })
            .collect();
        found(all)
    }

    fn act_signing(&self, lang: &str) -> Result<HrActionOutcome> {
        let mut all = Vec::new();
        for d in self.hr_documents(lang)? {
            if !SIGNING.contains(&d.signature_status.as_str()) {
                continue;
            }
            let waiting: Vec<String> = self
                .hr_document(&d.id, lang)?
                .signers
                .into_iter()
                .filter(|s| s.status != "signed")
                .map(|s| s.email)
                .collect();
            all.push(item(
                format!("{} — {}", d.reference, d.title),
                (!waiting.is_empty()).then(|| waiting.join(", ")),
            ));
        }
        Ok(found(all))
    }

    fn act_approve(&self, needle: &str, lang: &str) -> Result<HrActionOutcome> {
        let d = self.find_document(needle, lang)?;
        let name = item(format!("{} — {}", d.reference, d.title), None);
        if d.status == "approved" {
            return Ok(already(Some(d.id), name));
        }
        self.hr_approve_document(&d.id)?;
        Ok(done(Some(d.id), vec![name]))
    }

    fn act_send(&self, params: &Map<String, Value>, lang: &str) -> Result<HrActionOutcome> {
        let d = self.find_document(get(params, "title").unwrap_or_default(), lang)?;
        let email = get(params, "email").unwrap_or_default();
        if !email_ok(email) {
            return Err(invalid("bad_email"));
        }
        if d.signature_status != "not_sent" {
            return Err(invalid("already_sent"));
        }
        if d.status != "approved" {
            return Err(invalid("bad_status"));
        }
        let name = get(params, "name")
            .or_else(|| email.split('@').next())
            .unwrap_or(email)
            .to_owned();
        self.hr_send_for_signature(
            &d.id,
            &[HrSigner {
                name: name.clone(),
                email: email.into(),
                kind: "external".into(),
                order: 1,
                status: "pending".into(),
                signed_at: None,
            }],
            lang,
        )?;
        Ok(done(
            Some(d.id),
            vec![item(d.reference, Some(format!("{name} <{email}>")))],
        ))
    }
}

// ── The Advisor's proposed actions in the one queue (ADR-0034) ─────────

/// HR: an action the Advisor proposed in a conversation.
pub const HR_ADVISOR_ACTION: &str = "hr.advisor_action";
/// HR: two or more actions of one answer, approved once in order.
pub const HR_ADVISOR_PLAN: &str = "hr.advisor_plan";

/// The queue's key for one action: its tool and its params as sent, so the
/// same action proposed twice is one suggestion, and running it from its
/// card settles it in the queue too.
#[cfg(feature = "agent")]
fn advisor_hex(text: &str) -> String {
    use sha2::{Digest, Sha256};
    let digest = Sha256::digest(text.as_bytes());
    digest.iter().take(12).fold(String::new(), |mut out, b| {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
        out
    })
}

#[cfg(feature = "agent")]
fn advisor_key(tool: &str, params: &str) -> String {
    let params: Value = serde_json::from_str(params).unwrap_or(Value::Null);
    format!(
        "hr.advisor:{tool}:{}",
        advisor_hex(&format!("{tool}\n{params}"))
    )
}

#[cfg(feature = "agent")]
fn advisor_plan_key(actions: &[&HrProposedAction]) -> String {
    let text = actions
        .iter()
        .map(|a| format!("{}\n{}", a.tool, a.params))
        .collect::<Vec<_>>()
        .join("\n--\n");
    format!("hr.advisor_plan:{}", advisor_hex(&text))
}

#[cfg(feature = "agent")]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    /// Files each action the Advisor proposed that writes and that this
    /// member may run as a suggestion (`record`), once, unless their level
    /// is `off`; the card in the conversation stays as it is.
    pub(crate) fn hr_file_advisor_actions(
        &self,
        actions: &[HrProposedAction],
        lang: &str,
        today: &str,
    ) -> Result<()> {
        if self.agent_effective("record")? == crate::agent::Level::Off {
            return Ok(());
        }
        let writes: Vec<&HrProposedAction> =
            actions.iter().filter(|a| a.writes && a.allowed).collect();
        if writes.len() > 1 {
            let steps: Vec<Value> = writes
                .iter()
                .map(|a| {
                    serde_json::json!({
                        "action": HR_ADVISOR_ACTION,
                        "args": [a.summary],
                        "tool": a.tool,
                        "params": a.params,
                    })
                })
                .collect();
            self.agent_file(&crate::agent::Candidate {
                kind: "record",
                action: HR_ADVISOR_PLAN,
                dedupe: advisor_plan_key(&writes),
                subject: writes.iter().map(|a| a.tool.clone()).collect(),
                args: vec![writes.len().to_string()],
                payload: serde_json::json!({
                    "lang": lang, "today": today, "steps": steps,
                }),
                sources: Vec::new(),
            })?;
            return Ok(());
        }
        for a in writes {
            self.agent_file(&crate::agent::Candidate {
                kind: "record",
                action: HR_ADVISOR_ACTION,
                dedupe: advisor_key(&a.tool, &a.params),
                subject: vec![a.tool.clone()],
                args: vec![a.summary.clone()],
                payload: serde_json::json!({
                    "tool": a.tool, "params": a.params, "lang": lang, "today": today,
                }),
                sources: Vec::new(),
            })?;
        }
        Ok(())
    }

    pub(crate) fn hr_advisor_agent_do(&self, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        let out = self.hr_run_action(&s("tool"), &s("params"), &s("lang"), &s("today"))?;
        Ok(serde_json::json!({ "entity": out.entity_id }))
    }

    fn advisor_task_before(&self, tool: &str, params: &str) -> Result<Option<String>> {
        if tool != "tasks.complete" {
            return Ok(None);
        }
        let Ok(Value::Object(params)) = serde_json::from_str::<Value>(params) else {
            return Ok(None);
        };
        if let Some(target) = server_target(&serde_json::to_string(&params).unwrap_or_default()) {
            return Ok(self.hr_task_by_id(&target)?.map(|task| task.status.clone()));
        }
        let needle = params["title"].as_str().unwrap_or_default();
        let tasks = self.hr_tasks()?;
        Ok(find_by(&tasks, needle, |t| &t.title).map(|t| t.status.clone()))
    }

    /// Runs one answer's actions in order. A refusal stops the rest; what
    /// already ran is kept in the undo record, so a partial run is still
    /// honest and can be taken back where the write allows it.
    pub(crate) fn hr_advisor_plan_do(&self, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        let (lang, today) = (s("lang"), s("today"));
        let steps = payload["steps"].as_array().cloned().unwrap_or_default();
        if steps.len() < 2 {
            return Err(crate::error::CoreError::Rejected("bad_plan".into()));
        }
        let mut ran = Vec::new();
        let mut stopped = Value::Null;
        for (at, step) in steps.iter().enumerate() {
            let tool = step["tool"].as_str().unwrap_or_default();
            let params = step["params"].as_str().unwrap_or_default();
            let before = self.advisor_task_before(tool, params)?;
            match self.hr_run_action(tool, params, &lang, &today) {
                Ok(out) => ran.push(serde_json::json!({
                    "tool": tool,
                    "params": params,
                    "entity": out.entity_id,
                    "status": out.status,
                    "before": before,
                })),
                Err(
                    e @ (crate::error::CoreError::InvalidHr(_)
                    | crate::error::CoreError::Rejected(_)),
                ) => {
                    if ran.is_empty() {
                        return Err(e);
                    }
                    let (crate::error::CoreError::InvalidHr(code)
                    | crate::error::CoreError::Rejected(code)) = e
                    else {
                        unreachable!()
                    };
                    stopped = serde_json::json!({ "index": at, "code": code });
                    break;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(serde_json::json!({ "ran": ran, "stopped": stopped }))
    }

    fn advisor_undoable_row(&self, row: &Value) -> Result<bool> {
        if row["status"].as_str() != Some("done") {
            return Ok(false);
        }
        let entity = row["entity"].as_str().unwrap_or_default();
        let Some(t) = self.hr_task_by_id(entity)? else {
            return Ok(false);
        };
        Ok(match row["tool"].as_str().unwrap_or_default() {
            "tasks.create" => t.status == "open",
            "tasks.complete" => t.status == "completed",
            _ => false,
        })
    }

    pub(crate) fn hr_advisor_plan_can_undo(&self, undo: &Value) -> Result<bool> {
        for row in undo["ran"].as_array().into_iter().flatten() {
            if self.advisor_undoable_row(row)? {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// Takes back what still can be: a created task not yet touched is
    /// cancelled, and a task the plan completed goes back to the status it
    /// had. Messages, approvals and signature sends stay the record they are.
    pub(crate) fn hr_advisor_plan_undo(&self, undo: &Value) -> Result<()> {
        let mut rows: Vec<Value> = undo["ran"].as_array().cloned().unwrap_or_default();
        rows.reverse();
        for row in rows {
            if !self.advisor_undoable_row(&row)? {
                continue;
            }
            let entity = row["entity"].as_str().unwrap_or_default();
            let Some(mut t) = self.hr_task_by_id(entity)? else {
                continue;
            };
            match row["tool"].as_str().unwrap_or_default() {
                "tasks.create" => t.status = "cancelled".into(),
                "tasks.complete" => {
                    t.status = row["before"].as_str().unwrap_or("open").into();
                }
                _ => continue,
            }
            self.hr_save_task(t)?;
        }
        Ok(())
    }

    /// How far the organization lets its members' assistants go, kind by
    /// kind (ADR-0034): only the kinds it lowers. None outside an
    /// organization.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>> {
        let Some(m) = self.hr_active_membership()? else {
            return Ok(Vec::new());
        };
        let found = self
            .db()
            .records(Kind::Organization, &m.organization_id)?
            .into_iter()
            .next();
        Ok(found.map_or_else(
            || crate::agent::caps_from_synced(&Value::Null),
            |(v, _)| crate::agent::caps_from_synced(&v["agent_ceiling"]),
        ))
    }

    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before; synced with the organization's settings. What waits in a
    /// kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidHr`: `no_organization`, `not_allowed`; `Rejected`:
    /// `unknown_kind`, `unknown_level`.
    pub(crate) fn hr_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>> {
        let m = self.hr_writer(Kind::Organization)?;
        let value = crate::agent::caps_value(caps)?;
        self.hr_put(
            Kind::Organization,
            &m.organization_id,
            &m.organization_id,
            serde_json::json!({ "agent_ceiling": value }),
        )?;
        let now = self.hr_agent_ceiling()?;
        self.agent_withdraw_capped(&now)?;
        Ok(now)
    }

    /// Withdrawal of the server-filed row behind wire params. A missing or
    /// failed withdrawal is uncertainty the caller must not hide behind a
    /// local refusal.
    fn hr_withdraw_server_params(&self, params: &str) -> Result<()> {
        let (server, _) = server_identity(params);
        let Some((proposal_id, organization_id)) = server else {
            return Ok(());
        };
        let mut session = self.fresh_session()?;
        let body = serde_json::json!({
            "organization_id": organization_id,
            "proposal_id": proposal_id,
            "withdraw": true,
        });
        let mut answer =
            self.remote
                .call_function(&session.access_token, "advisor-agent-action", &body);
        if matches!(answer, Err(crate::error::CoreError::SignedOut)) {
            session = self.renew(&session)?;
            answer =
                self.remote
                    .call_function(&session.access_token, "advisor-agent-action", &body);
        }
        answer?;
        Ok(())
    }

    /// A declined Advisor suggestion withdraws its server-filed proposal
    /// before the local refusal stands. If the server is unreachable or says
    /// the row is no longer pending, the execution state is uncertain and the
    /// local proposal stays pending for recovery instead of being hidden as
    /// declined. A plan withdraws each step independently; the first failure
    /// stops the local decline.
    pub(crate) fn hr_agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        if action == HR_ADVISOR_ACTION {
            if let Some(params) = payload["params"].as_str() {
                self.hr_withdraw_server_params(params)?;
            }
        } else if action == HR_ADVISOR_PLAN {
            for step in payload["steps"].as_array().into_iter().flatten() {
                if let Some(params) = step["params"].as_str() {
                    self.hr_withdraw_server_params(params)?;
                }
            }
        }
        Ok(())
    }

    /// The action ran from its card: its suggestion is done too.
    fn hr_advisor_ran(&self, tool: &str, params: &str) -> Result<()> {
        self.agent_settle_by_key(&advisor_key(tool, params))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(id: &str) -> &'static Tool {
        tool(id).unwrap()
    }

    #[test]
    fn params_are_the_declared_ones_and_well_formed() {
        let create = t("tasks.create");
        assert!(
            checked(
                create,
                r#"{"title":"Renew the kit","dueDate":"2026-12-01"}"#
            )
            .is_ok()
        );
        for bad in [
            "{}",
            r#"{"title":"  "}"#,
            r#"{"title":"x","owner":"me"}"#,
            r#"{"title":"x","dueDate":"Dec 1"}"#,
            r#"{"title":"x","priority":"urgent"}"#,
            r#"{"title":3}"#,
            "[1]",
            "not json",
        ] {
            assert!(
                matches!(checked(create, bad), Err(crate::error::CoreError::InvalidHr(c)) if c == "bad_param"),
                "{bad}"
            );
        }
        let long = format!(r#"{{"title":"{}"}}"#, "x".repeat(201));
        assert!(checked(create, &long).is_err());
        // A null is the same as left out.
        assert!(checked(create, r#"{"title":"x","details":null}"#).is_ok());
    }

    #[test]
    fn names_match_exactly_first_then_by_part() {
        let names = ["Payroll review", "Review", "First-aid kit"];
        assert_eq!(find_by(&names, "review", |s| s), Some(&"Review"));
        assert_eq!(find_by(&names, "FIRST-AID", |s| s), Some(&"First-aid kit"));
        assert_eq!(find_by(&names, " ", |s| s), None);
        assert_eq!(bare("Contract remote work"), Some("remote work"));
        assert_eq!(bare("Remote work"), None);
    }

    #[test]
    fn an_email_is_checked_like_the_web() {
        assert!(email_ok("ada@maple.ca"));
        for bad in [
            "ada",
            "ada@maple",
            "@maple.ca",
            "ada @maple.ca",
            "a@b@c.ca",
            "ada@.ca",
        ] {
            assert!(!email_ok(bad), "{bad}");
        }
    }
}
