//! Dutiva HR's documents (ADR-0020, decision 8): the authored template
//! library, the engine that fills a template (ported from the HR web app's
//! `documents/engine.ts`), the organization's generated documents with
//! their versions and audit trail, and sending one for signature.
//!
//! The 46 bilingual templates ship as data (`data/hr_templates.json`,
//! exported by `tool/hr_templates`). A block renders when its gate passes
//! (jurisdiction, headcount, a collective agreement, a wizard answer);
//! `{{snake_case}}` merge fields are filled from the answers (a select's
//! option label and a date in long form, in the document's language) and
//! the computed `org`, `today`, `jurisdiction` and `statute`. A generated
//! document freezes its blocks and values in its first version, as the web
//! app does, so the two read each other's documents.

use std::collections::BTreeMap;
use std::sync::LazyLock;

use serde::Deserialize;
use serde_json::{Map, Value, json};
use sha2::{Digest, Sha256};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::hr_work::{Kind, invalid, required};

/// One string in English and French.
#[derive(Debug, Clone, Default, Deserialize, PartialEq, Eq)]
pub(crate) struct Bi {
    #[serde(default)]
    en: String,
    #[serde(default)]
    fr: String,
}

impl Bi {
    fn pick(&self, lang: &str) -> String {
        if lang == "fr" && !self.fr.is_empty() {
            self.fr.clone()
        } else {
            self.en.clone()
        }
    }
}

#[derive(Debug, Clone, Default, Deserialize)]
struct Gate {
    #[serde(default)]
    juris: Option<String>,
    #[serde(default)]
    min_headcount: Option<u32>,
    #[serde(default)]
    union: Option<bool>,
    #[serde(default)]
    answer: Option<AnswerGate>,
}

#[derive(Debug, Clone, Default, Deserialize)]
struct AnswerGate {
    id: String,
    #[serde(default)]
    equals: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Block {
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    text: Option<Bi>,
    #[serde(default)]
    n: Option<u32>,
    #[serde(default)]
    heading: Option<Bi>,
    #[serde(default)]
    roles: Vec<Bi>,
    #[serde(default)]
    tone: Option<String>,
    #[serde(default)]
    lines: Option<u32>,
    #[serde(default)]
    align: Option<String>,
    #[serde(default)]
    date_text: Option<Bi>,
    #[serde(default)]
    when: Option<Gate>,
}

#[derive(Debug, Clone, Deserialize)]
struct QuestionOption {
    value: String,
    label: Bi,
}

#[derive(Debug, Clone, Deserialize)]
struct Question {
    id: String,
    section: Bi,
    label: Bi,
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    required: bool,
    #[serde(default)]
    placeholder: Option<Bi>,
    #[serde(default)]
    hint: Option<Bi>,
    #[serde(default)]
    options: Vec<QuestionOption>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Template {
    tid: String,
    key: String,
    category: String,
    name: Bi,
    desc: Bi,
    #[serde(default)]
    jurisdictions: Vec<String>,
    #[serde(default)]
    risk: String,
    #[serde(default)]
    review: String,
    #[serde(default)]
    requires_lawyer_review: bool,
    #[serde(default)]
    version: String,
    #[serde(default)]
    subject: Option<String>,
    #[serde(default)]
    est_minutes: Option<u32>,
    #[serde(default)]
    delivery: Option<String>,
    #[serde(default)]
    questions: Vec<Question>,
    #[serde(default)]
    preview: Vec<Block>,
}

#[derive(Debug, Clone, Deserialize)]
struct Category {
    id: String,
    order: u32,
    name: Bi,
    desc: Bi,
}

#[derive(Debug, Clone, Deserialize)]
struct JurisdictionInfo {
    code: String,
    name: Bi,
    statute: Bi,
}

#[derive(Debug, Clone, Deserialize)]
struct Threshold {
    at: u32,
    text: Bi,
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Library {
    #[serde(default)]
    templates: Vec<Template>,
    #[serde(default)]
    categories: Vec<Category>,
    #[serde(default)]
    jurisdictions: Vec<JurisdictionInfo>,
    #[serde(default)]
    size_thresholds: Vec<Threshold>,
    #[serde(default)]
    union_note: Bi,
}

/// The library as shipped (the frozen blocks of a new document are copied
/// from it as written, so the web app reads them).
static RAW: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("data/hr_templates.json")).unwrap_or(Value::Null)
});

static LIBRARY: LazyLock<Library> =
    LazyLock::new(|| serde_json::from_value(RAW.clone()).unwrap_or_default());

/// Whole-template size triggers (group termination at 50+).
const TEMPLATE_SIZE_TRIGGERS: [(&str, u32); 1] = [("T15", 50)];

// ------------------------------------------------------------------ views

/// One template, as the library lists it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateSummary {
    /// Its display id (`T01`…).
    pub tid: String,
    /// Its stable key.
    pub key: String,
    /// Its category's id.
    pub category: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it is for.
    pub description: String,
    /// The jurisdictions it covers (`ON`, `QC`, `FED`).
    pub jurisdictions: Vec<String>,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// A lawyer should review a document made from it.
    pub requires_lawyer_review: bool,
    /// About how long the questions take, in minutes.
    pub est_minutes: Option<u32>,
    /// Who it is about: `candidate`, `employee`, `org` or `external`.
    pub subject: Option<String>,
    /// It delivers English and French in one document.
    pub bilingual: bool,
    /// `required`, `applies`, `below` or `union`, for this organization.
    pub applicability: String,
    /// Why, in the member's language.
    pub applicability_reason: String,
}

/// A category of templates.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateCategory {
    /// Its id.
    pub id: String,
    /// Its name, in the member's language.
    pub name: String,
    /// What it holds.
    pub description: String,
}

/// One choice of a question.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrQuestionOption {
    /// What is stored.
    pub value: String,
    /// What the member reads.
    pub label: String,
}

/// One question the wizard asks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrTemplateQuestion {
    /// Its id (the merge field it fills).
    pub id: String,
    /// The section it sits in.
    pub section: String,
    /// The question.
    pub label: String,
    /// `text`, `textarea`, `date`, `number`, `select` or `radio`.
    pub kind: String,
    /// It must be answered.
    pub required: bool,
    /// A placeholder.
    pub placeholder: Option<String>,
    /// A hint under it.
    pub hint: Option<String>,
    /// The choices, for `select` and `radio`.
    pub options: Vec<HrQuestionOption>,
}

/// One answer to a question.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAnswer {
    /// The question's id.
    pub id: String,
    /// The answer (an option's value, a date as `YYYY-MM-DD`).
    pub value: String,
}

/// A run of a block's words: plain, a filled merge field, or one not yet
/// filled (its name, spaced).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSegment {
    /// `text`, `filled` or `unfilled`.
    pub kind: String,
    /// The words.
    pub text: String,
}

/// One block of a document, ready to draw.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocBlock {
    /// `title`, `meta`, `letterhead`, `address`, `para`, `clause`, `sig`,
    /// `ack`, `note` or `fill`.
    pub kind: String,
    /// The language it is in (`en` or `fr`).
    pub lang: String,
    /// A clause's number.
    pub n: Option<u32>,
    /// A clause's heading.
    pub heading: Option<String>,
    /// The words.
    pub segments: Vec<HrSegment>,
    /// The date line opposite a letterhead.
    pub date: Option<String>,
    /// The signature lines' roles.
    pub roles: Vec<String>,
    /// A note's tone: `info` or `risk`.
    pub tone: Option<String>,
    /// Ruled lines for a handwritten answer.
    pub lines: Option<u32>,
    /// `left` or `right`.
    pub align: Option<String>,
}

/// A filled template.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrRendered {
    /// The blocks, in order.
    pub blocks: Vec<HrDocBlock>,
    /// Merge fields filled.
    pub filled: u32,
    /// Merge fields in all.
    pub total: u32,
}

// ----------------------------------------------------------------- engine

fn template(tid: &str) -> Result<&'static Template> {
    LIBRARY
        .templates
        .iter()
        .find(|t| t.tid == tid)
        .ok_or_else(|| invalid("no_template"))
}

fn gate_passes(
    gate: Option<&Gate>,
    juris: &str,
    headcount: u32,
    union: bool,
    answers: Option<&BTreeMap<String, String>>,
) -> bool {
    let Some(g) = gate else {
        return true;
    };
    if g.juris.as_deref().is_some_and(|j| j != juris) {
        return false;
    }
    if g.min_headcount.is_some_and(|m| headcount < m) {
        return false;
    }
    if g.union.is_some_and(|u| u != union) {
        return false;
    }
    if let (Some(a), Some(answers)) = (&g.answer, answers)
        && let Some(v) = answers.get(&a.id)
        && !v.is_empty()
        && !a.equals.contains(v)
    {
        return false;
    }
    true
}

const MONTHS_EN: [&str; 12] = [
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
];
const MONTHS_FR: [&str; 12] = [
    "janvier",
    "février",
    "mars",
    "avril",
    "mai",
    "juin",
    "juillet",
    "août",
    "septembre",
    "octobre",
    "novembre",
    "décembre",
];

/// A date in long form, as `en-CA` and `fr-CA` write it ("August 27, 2026";
/// "27 août 2026"). Anything that is not `YYYY-MM-DD` is kept as written.
#[must_use]
pub fn hr_long_date(iso: &str, lang: &str) -> String {
    let fmt = time::macros::format_description!("[year]-[month]-[day]");
    let Ok(d) = time::Date::parse(iso.trim(), fmt) else {
        return iso.to_owned();
    };
    let m = usize::from(u8::from(d.month())) - 1;
    if lang == "fr" {
        format!("{} {} {}", d.day(), MONTHS_FR[m], d.year())
    } else {
        format!("{} {}, {}", MONTHS_EN[m], d.day(), d.year())
    }
}

fn merge_values(
    t: &Template,
    answers: &BTreeMap<String, String>,
    juris: &str,
    lang: &str,
    today: &str,
    org: &str,
) -> BTreeMap<String, String> {
    let info = LIBRARY.jurisdictions.iter().find(|j| j.code == juris);
    let mut v = BTreeMap::new();
    v.insert("org".to_owned(), org.to_owned());
    v.insert("today".to_owned(), hr_long_date(today, lang));
    v.insert(
        "jurisdiction".to_owned(),
        info.map_or_else(|| juris.to_owned(), |i| i.name.pick(lang)),
    );
    v.insert(
        "statute".to_owned(),
        info.map_or_else(String::new, |i| i.statute.pick(lang)),
    );
    for (k, a) in answers {
        v.insert(k.clone(), a.clone());
    }
    for q in &t.questions {
        let Some(a) = answers.get(&q.id).filter(|a| !a.is_empty()) else {
            continue;
        };
        if q.kind == "date" {
            v.insert(q.id.clone(), hr_long_date(a, lang));
        } else if let Some(o) = q.options.iter().find(|o| &o.value == a) {
            v.insert(q.id.clone(), o.label.pick(lang));
        }
    }
    v
}

fn segments(text: &str, values: &BTreeMap<String, String>) -> Vec<HrSegment> {
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(start) = rest.find("{{") {
        let Some(len) = rest[start + 2..].find("}}") else {
            break;
        };
        let token = &rest[start + 2..start + 2 + len];
        if token.is_empty()
            || !token
                .chars()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_')
        {
            out.push(HrSegment {
                kind: "text".into(),
                text: rest[..start + 2].to_owned(),
            });
            rest = &rest[start + 2..];
            continue;
        }
        if start > 0 {
            out.push(HrSegment {
                kind: "text".into(),
                text: rest[..start].to_owned(),
            });
        }
        match values.get(token).filter(|v| !v.trim().is_empty()) {
            Some(v) => out.push(HrSegment {
                kind: "filled".into(),
                text: v.clone(),
            }),
            None => out.push(HrSegment {
                kind: "unfilled".into(),
                text: token.replace('_', " "),
            }),
        }
        rest = &rest[start + 2 + len + 2..];
    }
    if !rest.is_empty() {
        out.push(HrSegment {
            kind: "text".into(),
            text: rest.to_owned(),
        });
    }
    out
}

fn draw(b: &Block, lang: &str, values: &BTreeMap<String, String>) -> HrDocBlock {
    let flat = |s: String| -> String { segments(&s, values).into_iter().map(|g| g.text).collect() };
    HrDocBlock {
        kind: b.kind.clone(),
        lang: lang.to_owned(),
        n: b.n,
        heading: b.heading.as_ref().map(|h| flat(h.pick(lang))),
        segments: b
            .text
            .as_ref()
            .map_or_else(Vec::new, |t| segments(&t.pick(lang), values)),
        date: b.date_text.as_ref().map(|d| flat(d.pick(lang))),
        roles: b.roles.iter().map(|r| r.pick(lang)).collect(),
        tone: b.tone.clone(),
        lines: b.lines,
        align: b.align.clone(),
    }
}

fn token_names(t: &Template) -> Vec<String> {
    let computed = ["org", "today", "jurisdiction", "statute"];
    let mut seen = Vec::new();
    for b in &t.preview {
        for text in b.text.iter().flat_map(|x| [&x.en, &x.fr]) {
            for g in segments(text, &BTreeMap::new()) {
                if g.kind == "unfilled" {
                    let id = g.text.replace(' ', "_");
                    if !computed.contains(&id.as_str()) && !seen.contains(&id) {
                        seen.push(id);
                    }
                }
            }
        }
    }
    seen
}

fn answers_map(answers: &[HrAnswer]) -> BTreeMap<String, String> {
    answers
        .iter()
        .map(|a| (a.id.clone(), a.value.trim().to_owned()))
        .collect()
}

fn applicability(t: &Template, headcount: u32, union: bool, lang: &str) -> (String, String) {
    let fr = lang == "fr";
    if union
        && t.preview
            .iter()
            .any(|b| b.when.as_ref().is_some_and(|w| w.union.is_some()))
    {
        return ("union".into(), LIBRARY.union_note.pick(lang));
    }
    if let Some((_, at)) = TEMPLATE_SIZE_TRIGGERS.iter().find(|(tid, _)| *tid == t.tid) {
        let reason = LIBRARY
            .size_thresholds
            .iter()
            .find(|s| s.at == *at)
            .map_or_else(String::new, |s| s.text.pick(lang));
        let kind = if headcount >= *at {
            "required"
        } else {
            "below"
        };
        return (kind.into(), reason);
    }
    if let Some(b) = t.preview.iter().find(|b| {
        b.when
            .as_ref()
            .and_then(|w| w.min_headcount)
            .is_some_and(|m| headcount >= m)
    }) {
        let gate = b
            .when
            .as_ref()
            .and_then(|w| w.min_headcount)
            .unwrap_or_default();
        let reason = match (&b.heading, fr) {
            (Some(h), true) => format!(
                "Votre effectif atteint une clause de {gate} employés ou plus dans ce modèle ({}).",
                h.fr
            ),
            (Some(h), false) => format!(
                "Your headcount meets a {gate}+ employee clause in this template ({}).",
                h.en
            ),
            (None, true) => format!(
                "Votre effectif atteint une clause de {gate} employés ou plus dans ce modèle."
            ),
            (None, false) => {
                format!("Your headcount meets a {gate}+ employee clause in this template.")
            }
        };
        return ("required".into(), reason);
    }
    (
        "applies".into(),
        if fr {
            "Obligations habituelles pour le profil de votre organisation."
        } else {
            "Standard obligations for your organization profile."
        }
        .into(),
    )
}

/// The template library, in the member's language, with how each one
/// applies to an organization of `headcount` people (`unionized`: under a
/// collective agreement).
#[must_use]
pub fn hr_document_templates(
    lang: &str,
    headcount: u32,
    unionized: bool,
) -> Vec<HrTemplateSummary> {
    LIBRARY
        .templates
        .iter()
        .map(|t| {
            let (applicability, applicability_reason) =
                applicability(t, headcount, unionized, lang);
            HrTemplateSummary {
                tid: t.tid.clone(),
                key: t.key.clone(),
                category: t.category.clone(),
                name: t.name.pick(lang),
                description: t.desc.pick(lang),
                jurisdictions: t.jurisdictions.clone(),
                risk: t.risk.clone(),
                requires_lawyer_review: t.requires_lawyer_review,
                est_minutes: t.est_minutes,
                subject: t.subject.clone(),
                bilingual: t.delivery.as_deref() == Some("bilingual"),
                applicability,
                applicability_reason,
            }
        })
        .collect()
}

/// The library's categories, in order.
#[must_use]
pub fn hr_document_categories(lang: &str) -> Vec<HrTemplateCategory> {
    let mut c: Vec<_> = LIBRARY.categories.iter().collect();
    c.sort_by_key(|x| x.order);
    c.into_iter()
        .map(|x| HrTemplateCategory {
            id: x.id.clone(),
            name: x.name.pick(lang),
            description: x.desc.pick(lang),
        })
        .collect()
}

/// A template's questions, in the member's language.
///
/// # Errors
/// `InvalidHr("no_template")`.
pub fn hr_document_questions(tid: &str, lang: &str) -> Result<Vec<HrTemplateQuestion>> {
    Ok(template(tid)?
        .questions
        .iter()
        .map(|q| HrTemplateQuestion {
            id: q.id.clone(),
            section: q.section.pick(lang),
            label: q.label.pick(lang),
            kind: q.kind.clone(),
            required: q.required,
            placeholder: q.placeholder.as_ref().map(|p| p.pick(lang)),
            hint: q.hint.as_ref().map(|h| h.pick(lang)),
            options: q
                .options
                .iter()
                .map(|o| HrQuestionOption {
                    value: o.value.clone(),
                    label: o.label.pick(lang),
                })
                .collect(),
        })
        .collect())
}

/// What a document context is: where, how big, unionized.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocContext {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The document's language, `en` or `fr`.
    pub lang: String,
    /// Today, `YYYY-MM-DD`.
    pub today: String,
    /// The organization's name (fills `{{org}}`).
    pub org_name: String,
    /// The organization's headcount.
    pub headcount: u32,
    /// Under a collective agreement.
    pub unionized: bool,
}

/// Fills a template for `ctx` with `answers`: the blocks whose gates pass,
/// their merge fields filled, and how many fields are filled. A bilingual
/// template gives its body in English then French, then its signature and
/// notes once.
///
/// # Errors
/// `InvalidHr` (`no_template`, `bad_jurisdiction`, `bad_language`).
pub fn hr_render_document(
    tid: &str,
    answers: &[HrAnswer],
    ctx: &HrDocContext,
) -> Result<HrRendered> {
    let t = template(tid)?;
    if !matches!(ctx.jurisdiction.as_str(), "ON" | "QC" | "FED") {
        return Err(invalid("bad_jurisdiction"));
    }
    if !matches!(ctx.lang.as_str(), "en" | "fr") {
        return Err(invalid("bad_language"));
    }
    let answers = answers_map(answers);
    let resolved: Vec<&Block> = t
        .preview
        .iter()
        .filter(|b| {
            gate_passes(
                b.when.as_ref(),
                &ctx.jurisdiction,
                ctx.headcount,
                ctx.unionized,
                Some(&answers),
            )
        })
        .collect();
    let values = |lang: &str| {
        merge_values(
            t,
            &answers,
            &ctx.jurisdiction,
            lang,
            &ctx.today,
            &ctx.org_name,
        )
    };
    let mut blocks = Vec::new();
    if t.delivery.as_deref() == Some("bilingual") {
        let tail = |b: &Block| matches!(b.kind.as_str(), "sig" | "note");
        for lang in ["en", "fr"] {
            let v = values(lang);
            blocks.extend(
                resolved
                    .iter()
                    .filter(|b| !tail(b))
                    .map(|b| draw(b, lang, &v)),
            );
        }
        let v = values(&ctx.lang);
        blocks.extend(
            resolved
                .iter()
                .filter(|b| tail(b))
                .map(|b| draw(b, &ctx.lang, &v)),
        );
    } else {
        let v = values(&ctx.lang);
        blocks.extend(resolved.iter().map(|b| draw(b, &ctx.lang, &v)));
    }
    let tokens = token_names(t);
    let filled = tokens
        .iter()
        .filter(|k| answers.get(*k).is_some_and(|v| !v.is_empty()))
        .count();
    Ok(HrRendered {
        blocks,
        filled: u32::try_from(filled).unwrap_or(u32::MAX),
        total: u32::try_from(tokens.len()).unwrap_or(u32::MAX),
    })
}

/// The questions a template marks required that are still blank.
fn missing_required(t: &Template, answers: &BTreeMap<String, String>) -> Vec<String> {
    t.questions
        .iter()
        .filter(|q| q.required && answers.get(&q.id).is_none_or(String::is_empty))
        .map(|q| q.id.clone())
        .collect()
}

// -------------------------------------------------------------- documents

/// A generated document (`hr_generated_documents`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocument {
    /// Its id.
    pub id: String,
    /// Its reference (`DOC-2026-1122-143005`).
    pub reference: String,
    /// Its title, in the member's language.
    pub title: String,
    /// The template it came from.
    pub template_tid: String,
    /// The person it is about, if any.
    pub employee_id: Option<String>,
    /// The case it belongs to, if any.
    pub case_id: Option<String>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// `draft`, `approved`, `sent_for_signature`, `partially_signed`,
    /// `signed`, `archived`…
    pub status: String,
    /// The signature's status (`not_sent`, `sent`, `signed`, `declined`…).
    pub signature_status: String,
    /// `low`, `medium` or `high`.
    pub risk: String,
    /// The review the template asks for.
    pub review_status: String,
    /// The current version's number.
    pub current_version: u32,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Changed here and not yet accepted by the server.
    pub pending_sync: bool,
    /// The server's refusal, if any.
    pub sync_error: Option<String>,
}

/// One entry of a document's audit trail.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocEvent {
    /// What happened (`document_created`, `review_approved`,
    /// `sent_for_signature`…).
    pub event: String,
    /// Who did it, as recorded.
    pub actor: String,
    /// More, as recorded.
    pub meta: Option<String>,
    /// When (RFC 3339).
    pub at: Option<String>,
}

/// One person asked to sign.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSigner {
    /// Their name.
    pub name: String,
    /// Their email.
    pub email: String,
    /// `employer`, `employee`, `manager`, `hr` or `external`.
    pub kind: String,
    /// Their place in the order (1 first).
    pub order: u32,
    /// `pending`, `sent`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// When they signed (RFC 3339).
    pub signed_at: Option<String>,
}

/// A document opened: its record, its current content drawn, its trail
/// and who signs.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrDocumentDetail {
    /// The document.
    pub document: HrDocument,
    /// Its current version, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// Its audit trail, oldest first.
    pub events: Vec<HrDocEvent>,
    /// Who signs, in order.
    pub signers: Vec<HrSigner>,
}

/// A new document from a template.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrNewDocument {
    /// The template.
    pub tid: String,
    /// The answers.
    pub answers: Vec<HrAnswer>,
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// `en` or `fr`.
    pub language: String,
    /// The person it is about.
    pub employee_id: Option<String>,
    /// The case it belongs to.
    pub case_id: Option<String>,
}

fn s(v: &Value, k: &str) -> Option<String> {
    v.get(k).and_then(Value::as_str).map(str::to_owned)
}

fn document_of(v: &Value, lang: &str, sync: &crate::hr_work::HrSyncState) -> Option<HrDocument> {
    Some(HrDocument {
        id: s(v, "id")?,
        reference: s(v, "ref").unwrap_or_default(),
        title: if lang == "fr" {
            s(v, "title_fr").or_else(|| s(v, "title_en"))
        } else {
            s(v, "title_en")
        }
        .unwrap_or_default(),
        template_tid: s(v, "template_tid").unwrap_or_default(),
        employee_id: s(v, "employee_id"),
        case_id: s(v, "case_id"),
        jurisdiction: s(v, "jurisdiction").unwrap_or_default(),
        language: s(v, "language").unwrap_or_else(|| "en".into()),
        status: s(v, "status").unwrap_or_else(|| "draft".into()),
        signature_status: s(v, "signature_status").unwrap_or_else(|| "not_sent".into()),
        risk: s(v, "risk").unwrap_or_else(|| "medium".into()),
        review_status: s(v, "review_status").unwrap_or_else(|| "not_reviewed".into()),
        current_version: v
            .get("current_version")
            .and_then(Value::as_u64)
            .and_then(|n| u32::try_from(n).ok())
            .unwrap_or(1),
        created_at: s(v, "created_at"),
        pending_sync: sync.pending,
        sync_error: sync.error.clone(),
    })
}

/// A stored block (the web's frozen `PreviewBlock`) drawn with the frozen
/// values.
pub(crate) fn draw_stored(
    b: &Value,
    lang: &str,
    values: &BTreeMap<String, String>,
) -> Option<HrDocBlock> {
    let block: Block = serde_json::from_value(b.clone()).ok()?;
    Some(draw(&block, lang, values))
}

/// The document's reference, as the web app makes it (UTC here).
fn reference(now: OffsetDateTime) -> String {
    format!(
        "DOC-{}-{:02}{:02}-{:02}{:02}{:02}",
        now.year(),
        u8::from(now.month()),
        now.day(),
        now.hour(),
        now.minute(),
        now.second()
    )
}

/// The SHA-256 of a version's content, hex: kept on its signature envelope.
fn content_hash(content: &Value) -> String {
    let digest = Sha256::digest(content.to_string().as_bytes());
    digest.iter().fold(String::with_capacity(64), |mut out, b| {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
        out
    })
}

impl Core {
    fn actor(&self) -> String {
        self.signed_in_email()
            .ok()
            .flatten()
            .unwrap_or_else(|| "Admin".into())
    }

    /// The organization's documents: open ones first, newest first;
    /// archived ones at the end (offline).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_documents(&self, lang: &str) -> Result<Vec<HrDocument>> {
        let Some(m) = self.hr_reader(Kind::Document)? else {
            return Ok(Vec::new());
        };
        let mut docs: Vec<HrDocument> = self
            .db()
            .records(Kind::Document, &m.organization_id)?
            .iter()
            .filter_map(|(v, st)| document_of(v, lang, st))
            .collect();
        docs.sort_by(|a, b| {
            u8::from(a.status == "archived")
                .cmp(&u8::from(b.status == "archived"))
                .then_with(|| b.created_at.cmp(&a.created_at))
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(docs)
    }

    /// One document: its record, its current version drawn (as frozen), its
    /// audit trail and who signs (offline).
    ///
    /// # Errors
    /// `InvalidHr("not_found")`; a store failure.
    pub fn hr_document(&self, id: &str, lang: &str) -> Result<HrDocumentDetail> {
        let m = self
            .hr_reader(Kind::Document)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let org = &m.organization_id;
        let db = self.db();
        let (doc_v, sync) = db
            .records(Kind::Document, org)?
            .into_iter()
            .find(|(v, _)| v.get("id").and_then(Value::as_str) == Some(id))
            .ok_or_else(|| invalid("not_found"))?;
        let document = document_of(&doc_v, lang, &sync).ok_or_else(|| invalid("not_found"))?;
        let version = db
            .records(Kind::DocVersion, org)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v.get("document_id").and_then(Value::as_str) == Some(id))
            .max_by_key(|v| v.get("version_number").and_then(Value::as_u64).unwrap_or(0));
        let doc_lang = document.language.clone();
        let blocks = version
            .as_ref()
            .and_then(|v| v.get("content_json"))
            .map_or_else(Vec::new, |c| {
                let values: BTreeMap<String, String> = c
                    .get("values")
                    .and_then(Value::as_object)
                    .map_or_else(BTreeMap::new, |o| {
                        o.iter()
                            .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_owned())))
                            .collect()
                    });
                c.get("blocks")
                    .and_then(Value::as_array)
                    .map_or_else(Vec::new, |bs| {
                        bs.iter()
                            .filter_map(|b| draw_stored(b, &doc_lang, &values))
                            .collect()
                    })
            });
        let mut events: Vec<HrDocEvent> = db
            .records(Kind::DocAudit, org)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v.get("document_id").and_then(Value::as_str) == Some(id))
            .map(|v| HrDocEvent {
                event: s(&v, "event_type").unwrap_or_default(),
                actor: s(&v, "actor_label").unwrap_or_default(),
                meta: s(&v, "meta"),
                at: s(&v, "created_at"),
            })
            .collect();
        events.sort_by(|a, b| a.at.cmp(&b.at));
        let mut signers: Vec<HrSigner> = db
            .records(Kind::DocRecipient, org)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v.get("document_id").and_then(Value::as_str) == Some(id))
            .map(|v| HrSigner {
                name: s(&v, "name").unwrap_or_default(),
                email: s(&v, "email").unwrap_or_default(),
                kind: s(&v, "recipient_type").unwrap_or_default(),
                order: v
                    .get("signing_order")
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                    .unwrap_or(1),
                status: s(&v, "status").unwrap_or_default(),
                signed_at: s(&v, "signed_at"),
            })
            .collect();
        signers.sort_by_key(|x| x.order);
        Ok(HrDocumentDetail {
            document,
            blocks,
            events,
            signers,
        })
    }

    /// Makes a document from a template: the record, its first version (the
    /// blocks and values frozen, as the web app freezes them) and its first
    /// audit entry, all queued. Returns its id.
    ///
    /// # Errors
    /// `InvalidHr` (`no_template`, `bad_jurisdiction`, `bad_language`,
    /// `missing_answers` when a required question is blank, `bad_person`,
    /// `not_allowed`); a store failure.
    // The web app's steps in its order, read best whole.
    #[allow(clippy::too_many_lines)]
    pub fn hr_create_document(&self, new: &HrNewDocument) -> Result<String> {
        let m = self.hr_writer(Kind::Document)?;
        let org = m.organization_id.clone();
        let t = template(&new.tid)?;
        let answers = answers_map(&new.answers);
        if !missing_required(t, &answers).is_empty() {
            return Err(invalid("missing_answers"));
        }
        let headcount = u32::try_from(
            self.hr_people()?
                .iter()
                .filter(|p| p.status != "terminated")
                .count(),
        )
        .unwrap_or(u32::MAX);
        let ctx = HrDocContext {
            jurisdiction: new.jurisdiction.clone(),
            lang: new.language.clone(),
            today: now_rfc3339().chars().take(10).collect(),
            org_name: m.organization_name.clone(),
            headcount,
            unionized: false,
        };
        // The same checks a render makes.
        hr_render_document(&new.tid, &new.answers, &ctx)?;
        for id in [&new.employee_id, &new.case_id].into_iter().flatten() {
            Uuid::parse_str(id).map_err(|_| invalid("bad_person"))?;
        }
        let resolved: Vec<Value> = {
            RAW["templates"]
                .as_array()
                .and_then(|ts| ts.iter().find(|x| x["tid"] == json!(new.tid)))
                .and_then(|x| x["preview"].as_array())
                .map_or_else(Vec::new, |bs| {
                    bs.iter()
                        .filter(|b| {
                            let gate: Option<Gate> = b
                                .get("when")
                                .and_then(|w| serde_json::from_value(w.clone()).ok());
                            gate_passes(
                                gate.as_ref(),
                                &ctx.jurisdiction,
                                headcount,
                                false,
                                Some(&answers),
                            )
                        })
                        .cloned()
                        .collect()
                })
        };
        let values: Map<String, Value> = merge_values(
            t,
            &answers,
            &ctx.jurisdiction,
            &ctx.lang,
            &ctx.today,
            &ctx.org_name,
        )
        .into_iter()
        .map(|(k, v)| (k, Value::String(v)))
        .collect();
        let id = Uuid::new_v4().to_string();
        let now = now_rfc3339();
        let answers_json: Map<String, Value> = answers
            .iter()
            .map(|(k, v)| (k.clone(), Value::String(v.clone())))
            .collect();
        let review = if t.requires_lawyer_review {
            "lawyer_review_recommended".to_owned()
        } else if t.review.is_empty() {
            "not_reviewed".to_owned()
        } else {
            t.review.clone()
        };
        self.hr_put(
            Kind::Document,
            &org,
            &id,
            json!({
                "ref": reference(OffsetDateTime::now_utc()),
                "title_en": t.name.en,
                "title_fr": t.name.fr,
                "template_tid": t.tid,
                "template_key": t.key,
                "template_version": t.version,
                "employee_id": new.employee_id,
                "case_id": new.case_id,
                "jurisdiction": new.jurisdiction,
                "language": new.language,
                "status": "draft",
                "signature_status": "not_sent",
                "review_status": review,
                "risk": if t.risk.is_empty() { "medium" } else { &t.risk },
                "answers_json": answers_json,
                "current_version": 1,
                "created_at": now,
            }),
        )?;
        let version_id = Uuid::new_v4().to_string();
        self.hr_put(
            Kind::DocVersion,
            &org,
            &version_id,
            json!({
                "document_id": id,
                "version_number": 1,
                "change_summary_en": "Initial version",
                "change_summary_fr": "Version initiale",
                "content_json": { "blocks": resolved, "values": values },
                "answers_json": answers_json,
            }),
        )?;
        self.audit(&org, &id, "document_created", Some(&t.tid))?;
        Ok(id)
    }

    fn audit(&self, org: &str, document: &str, event: &str, meta: Option<&str>) -> Result<()> {
        self.hr_put(
            Kind::DocAudit,
            org,
            &Uuid::new_v4().to_string(),
            json!({
                "document_id": document,
                "event_type": event,
                "actor_label": self.actor(),
                "meta": meta,
            }),
        )
    }

    fn doc_body(&self, org: &str, id: &str) -> Result<Value> {
        self.db()
            .record(Kind::Document, org, id)?
            .ok_or_else(|| invalid("not_found"))
    }

    /// Approves a draft (queued), as the web's review does.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_status` for one that is not a draft,
    /// `not_allowed`).
    pub fn hr_approve_document(&self, id: &str) -> Result<()> {
        let m = self.hr_writer(Kind::Document)?;
        let org = &m.organization_id;
        if s(&self.doc_body(org, id)?, "status").as_deref() != Some("draft") {
            return Err(invalid("bad_status"));
        }
        self.hr_put(
            Kind::Document,
            org,
            id,
            json!({ "status": "approved", "updated_at": now_rfc3339() }),
        )?;
        self.audit(org, id, "review_approved", None)
    }

    /// Archives a document (queued). A document out for signature is voided
    /// first, through [`Self::hr_void_signature`].
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_status` while it is out for
    /// signature, `not_allowed`).
    pub fn hr_archive_document(&self, id: &str) -> Result<()> {
        let m = self.hr_writer(Kind::Document)?;
        let org = &m.organization_id;
        let body = self.doc_body(org, id)?;
        if matches!(
            s(&body, "status").as_deref(),
            Some("sent_for_signature" | "partially_signed")
        ) {
            return Err(invalid("bad_status"));
        }
        let now = now_rfc3339();
        self.hr_put(
            Kind::Document,
            org,
            id,
            json!({ "status": "archived", "archived_at": now, "updated_at": now }),
        )?;
        self.audit(org, id, "document_archived", None)
    }

    /// Sends an approved document for signature (online), the web app's
    /// way: the envelope with the current version's content hash, the
    /// signers in order, the document's status, the audit entry; any
    /// failure takes back what was written. Then emails the first signer
    /// (`send-signing-invite`); a refused email leaves the envelope out
    /// and says so (`Rejected("invite_failed")`).
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_status` unless approved and never
    /// sent, `pending_sync` until the document is on the server,
    /// `no_signers`, `bad_email`, `blank_name`, `not_allowed`); `Offline`,
    /// `SignedOut`, `Rejected`, `Server`.
    // The web app's sequence with its undo, read best whole.
    #[allow(clippy::too_many_lines)]
    pub fn hr_send_for_signature(&self, id: &str, signers: &[HrSigner], lang: &str) -> Result<()> {
        let m = self.hr_writer(Kind::Document)?;
        let org = m.organization_id.clone();
        let (body, sync) = self
            .db()
            .records(Kind::Document, &org)?
            .into_iter()
            .find(|(v, _)| v.get("id").and_then(Value::as_str) == Some(id))
            .ok_or_else(|| invalid("not_found"))?;
        if sync.pending || sync.error.is_some() {
            return Err(invalid("pending_sync"));
        }
        if s(&body, "status").as_deref() != Some("approved")
            || s(&body, "signature_status").as_deref() != Some("not_sent")
        {
            return Err(invalid("bad_status"));
        }
        if signers.is_empty() {
            return Err(invalid("no_signers"));
        }
        let mut ordered: Vec<&HrSigner> = signers.iter().collect();
        ordered.sort_by_key(|x| x.order);
        let mut rows = Vec::new();
        for (i, x) in ordered.iter().enumerate() {
            let email = x.email.trim();
            if !email
                .split_once('@')
                .is_some_and(|(a, b)| !a.is_empty() && b.contains('.'))
            {
                return Err(invalid("bad_email"));
            }
            rows.push((
                required(&x.name, 200, "blank_name")?,
                email.to_owned(),
                if matches!(
                    x.kind.as_str(),
                    "employer" | "employee" | "manager" | "hr" | "external"
                ) {
                    x.kind.clone()
                } else {
                    "employee".to_owned()
                },
                u32::try_from(i + 1).unwrap_or(u32::MAX),
            ));
        }
        let current = s(&body, "current_version")
            .and_then(|v| v.parse::<u64>().ok())
            .or_else(|| body.get("current_version").and_then(Value::as_u64))
            .unwrap_or(1);
        let content = self
            .db()
            .records(Kind::DocVersion, &org)?
            .into_iter()
            .map(|(v, _)| v)
            .find(|v| {
                v.get("document_id").and_then(Value::as_str) == Some(id)
                    && v.get("version_number").and_then(Value::as_u64) == Some(current)
            })
            .and_then(|v| v.get("content_json").cloned())
            .ok_or_else(|| invalid("not_found"))?;
        let hash = content_hash(&content);
        let envelope = format!(
            "ENV-{}",
            Uuid::new_v4().simple().to_string()[..8].to_ascii_uppercase()
        );
        let signature_id = Uuid::new_v4().to_string();
        let now = now_rfc3339();
        let mut session = self.fresh_session()?;
        let write = |session: &mut crate::remote::Session, table: &str, row: Value| -> Result<()> {
            match self.with_renewal(session, |t| self.remote.insert_member_row(t, table, &row))? {
                None => Ok(()),
                Some(code) => Err(CoreError::Rejected(code)),
            }
        };
        let undo = |session: &mut crate::remote::Session| {
            let _ = self.with_renewal(session, |t| {
                self.remote.delete_rows(
                    t,
                    &format!("/rest/v1/hr_document_recipients?signature_id=eq.{signature_id}&organization_id=eq.{org}"),
                )
            });
            let _ = self.with_renewal(session, |t| {
                self.remote.delete_rows(
                    t,
                    &format!("/rest/v1/hr_document_signatures?id=eq.{signature_id}&organization_id=eq.{org}"),
                )
            });
        };
        write(
            &mut session,
            "hr_document_signatures",
            json!({
                "id": signature_id, "organization_id": org, "document_id": id,
                "provider": "dutiva_embedded", "external_envelope_id": envelope,
                "status": "sent", "sent_at": now, "content_hash": hash,
            }),
        )?;
        let rest = (|| -> Result<()> {
            for (name, email, kind, order) in &rows {
                write(
                    &mut session,
                    "hr_document_recipients",
                    json!({
                        "organization_id": org, "document_id": id, "signature_id": signature_id,
                        "recipient_type": kind, "name": name, "email": email,
                        "signing_order": order, "status": "pending",
                    }),
                )?;
            }
            let path =
                format!("/rest/v1/hr_generated_documents?id=eq.{id}&organization_id=eq.{org}");
            let fields = json!({ "status": "sent_for_signature", "signature_status": "sent", "updated_at": now });
            if let Some(code) =
                self.with_renewal(&mut session, |t| self.remote.patch_rows(t, &path, &fields))?
            {
                return Err(CoreError::Rejected(code));
            }
            write(
                &mut session,
                "hr_document_audit_events",
                json!({
                    "organization_id": org, "document_id": id, "event_type": "sent_for_signature",
                    "actor_label": self.actor(),
                    "meta": format!("{envelope} · hash {}", &hash[..12]),
                }),
            )
        })();
        if let Err(e) = rest {
            undo(&mut session);
            return Err(e);
        }
        // The device's copy follows at once; the next sync brings the rest.
        let mut kept = body;
        kept["status"] = json!("sent_for_signature");
        kept["signature_status"] = json!("sent");
        self.db().put_quiet(Kind::Document, &org, id, &kept)?;
        let invite = json!({
            "organization_id": org, "document_id": id, "recipient_id": Value::Null,
            "actor_label": self.actor(), "language": if lang == "fr" { "fr" } else { "en" },
        });
        match self.with_renewal(&mut session, |t| {
            self.remote
                .call_function(t, "send-signing-invite", &invite)
                .map(|_| ())
        })? {
            None => Ok(()),
            Some(_) => Err(CoreError::Rejected("invite_failed".into())),
        }
    }

    /// Takes a document back from its signers (online): the server voids
    /// the envelope.
    ///
    /// # Errors
    /// `Offline`, `SignedOut`, `Rejected`; `InvalidHr("not_allowed")`.
    pub fn hr_void_signature(&self, id: &str) -> Result<()> {
        let m = self.hr_writer(Kind::Document)?;
        Uuid::parse_str(id).map_err(|_| invalid("not_found"))?;
        let mut session = self.fresh_session()?;
        if let Some(code) = self.with_renewal(&mut session, |t| {
            self.remote
                .rpc(
                    t,
                    "void_hr_document_signature",
                    &json!({ "p_document_id": id }),
                )
                .map(|_| ())
        })? {
            return Err(CoreError::Rejected(code));
        }
        let mut body = self.doc_body(&m.organization_id, id)?;
        body["signature_status"] = json!("voided");
        body["status"] = json!("approved");
        self.db()
            .put_quiet(Kind::Document, &m.organization_id, id, &body)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ctx(j: &str, lang: &str) -> HrDocContext {
        HrDocContext {
            jurisdiction: j.into(),
            lang: lang.into(),
            today: "2026-08-27".into(),
            org_name: "Maple Bakery".into(),
            headcount: 10,
            unionized: false,
        }
    }

    #[test]
    fn the_library_ships_every_template() {
        assert_eq!(LIBRARY.templates.len(), 46);
        assert_eq!(hr_document_categories("en").len(), 10);
        assert!(LIBRARY.templates.iter().all(|t| !t.preview.is_empty()));
    }

    #[test]
    fn dates_read_long_in_both_languages() {
        assert_eq!(hr_long_date("2026-08-27", "en"), "August 27, 2026");
        assert_eq!(hr_long_date("2026-08-01", "fr"), "1 août 2026");
        assert_eq!(hr_long_date("soon", "fr"), "soon");
    }

    #[test]
    fn merge_fields_fill_and_unfilled_ones_say_their_name() {
        let v: BTreeMap<String, String> = [("org".to_owned(), "Maple".to_owned())].into();
        let s = segments("Dear {{employee_first_name}}, welcome to {{org}}.", &v);
        assert_eq!(s.len(), 5);
        assert_eq!(
            (s[1].kind.as_str(), s[1].text.as_str()),
            ("unfilled", "employee first name")
        );
        assert_eq!(
            (s[3].kind.as_str(), s[3].text.as_str()),
            ("filled", "Maple")
        );
    }

    #[test]
    fn an_offer_letter_renders_in_french_with_the_orgs_name() {
        let answers = vec![HrAnswer {
            id: "start_date".into(),
            value: "2026-09-15".into(),
        }];
        let r = hr_render_document("T01", &answers, &ctx("ON", "fr")).unwrap();
        assert!(r.total > 0 && r.filled == 1);
        let text: String = r
            .blocks
            .iter()
            .flat_map(|b| b.segments.iter().map(|s| s.text.clone()))
            .collect();
        assert!(text.contains("Maple Bakery"));
        assert!(text.contains("15 septembre 2026"));
        assert!(!text.contains("Northgate"));
    }

    #[test]
    fn gates_follow_jurisdiction_size_and_union() {
        let union_gated = LIBRARY.templates.iter().find(|t| {
            t.preview
                .iter()
                .any(|b| b.when.as_ref().is_some_and(|w| w.union.is_some()))
        });
        if let Some(t) = union_gated {
            assert_eq!(applicability(t, 10, true, "en").0, "union");
        }
        let t15 = template("T15").unwrap();
        assert_eq!(applicability(t15, 10, false, "en").0, "below");
        assert_eq!(applicability(t15, 60, false, "en").0, "required");
        let g = Gate {
            juris: Some("QC".into()),
            ..Gate::default()
        };
        assert!(!gate_passes(Some(&g), "ON", 1, false, None));
        let g = Gate {
            answer: Some(AnswerGate {
                id: "fresh".into(),
                equals: vec!["yes".into()],
            }),
            ..Gate::default()
        };
        let no: BTreeMap<String, String> = [("fresh".to_owned(), "no".to_owned())].into();
        assert!(!gate_passes(Some(&g), "ON", 1, false, Some(&no)));
        assert!(gate_passes(Some(&g), "ON", 1, false, None));
    }

    #[test]
    fn references_and_hashes_are_stable() {
        let at = time::macros::datetime!(2026-11-22 14:30:05 UTC);
        assert_eq!(reference(at), "DOC-2026-1122-143005");
        assert_eq!(content_hash(&json!({"a": 1})).len(), 64);
    }
}
