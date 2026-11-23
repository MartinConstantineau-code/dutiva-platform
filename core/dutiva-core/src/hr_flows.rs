//! Dutiva HR's guided workflows and knowledge (ADR-0020): the 12 flows,
//! the 8 reference guides and the 8 knowledge articles as data
//! (`data/hr_flows.json`, `data/hr_guides.json`, exported from the HR web
//! app by `tool/hr_templates`), the flow engine ported from its
//! `flowEngine.ts`, runs kept on the device, and the law-change feed.
//!
//! A flow is a graph of steps: a `choice` branches (or, rated, scores), a
//! `task` instructs and has one exit, an `input` takes a number and routes
//! by a named rule, and an `outcome`, `formula` or `result` ends the run.
//! The web app's `resolve` and `evaluate` are code; the export names each
//! one and the rules are here (`resolve`, `formula`), in decimal. A run is
//! the path taken; nothing about it leaves the device (the web keeps none
//! on its server either).

use std::sync::LazyLock;

use rust_decimal::{Decimal, RoundingStrategy};
use serde::Deserialize;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::Result;
use crate::hr::{Jurisdiction, notice_weeks};
use crate::hr_work::{Kind, invalid};

#[derive(Debug, Clone, Default, Deserialize)]
struct Bi {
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

#[derive(Debug, Clone, Deserialize)]
struct FlowOption {
    id: String,
    label: Bi,
    #[serde(default)]
    detail: Option<Bi>,
    to: Option<String>,
    #[serde(default)]
    value: Option<u32>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Band {
    min_percent: u32,
    tone: String,
    title: Bi,
    body: Bi,
    #[serde(default)]
    documents: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Step {
    id: String,
    kind: String,
    title: Bi,
    body: Bi,
    #[serde(default)]
    caution: Option<Bi>,
    #[serde(default)]
    options: Vec<FlowOption>,
    #[serde(default)]
    domain: Option<Bi>,
    #[serde(default)]
    points: Vec<Bi>,
    #[serde(default)]
    to: Option<String>,
    #[serde(default)]
    label: Option<Bi>,
    #[serde(default)]
    unit: Option<Bi>,
    #[serde(default)]
    number_kind: Option<String>,
    #[serde(default)]
    destinations: Vec<String>,
    #[serde(default)]
    resolver: Option<String>,
    #[serde(default)]
    tone: Option<String>,
    #[serde(default)]
    documents: Vec<String>,
    #[serde(default)]
    no_document: Option<Bi>,
    #[serde(default)]
    formula: Option<String>,
    #[serde(default)]
    bands: Vec<Band>,
}

impl Step {
    fn terminal(&self) -> bool {
        matches!(self.kind.as_str(), "outcome" | "formula" | "result")
    }

    fn scored(&self) -> bool {
        self.kind == "choice"
            && !self.options.is_empty()
            && self.options.iter().all(|o| o.value.is_some())
    }

    fn outgoing(&self) -> Vec<Option<String>> {
        match self.kind.as_str() {
            "choice" => self.options.iter().map(|o| o.to.clone()).collect(),
            "task" => vec![self.to.clone()],
            "input" => self.destinations.iter().cloned().map(Some).collect(),
            _ => Vec::new(),
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Flow {
    slug: String,
    title: Bi,
    summary: Bi,
    #[serde(default)]
    jurisdictions: Vec<String>,
    #[serde(default)]
    est_minutes: u32,
    start: String,
    steps: Vec<Step>,
}

impl Flow {
    fn step(&self, id: &str) -> Result<&Step> {
        self.steps
            .iter()
            .find(|s| s.id == id)
            .ok_or_else(|| invalid("no_step"))
    }

    fn longest_path(&self) -> usize {
        fn walk<'a>(f: &'a Flow, id: &'a str, seen: &mut Vec<&'a str>) -> usize {
            if seen.contains(&id) {
                return 0;
            }
            let Ok(step) = f.step(id) else {
                return 0;
            };
            seen.push(id);
            let mut next: Vec<String> = step.outgoing().into_iter().flatten().collect();
            next.sort();
            next.dedup();
            let deepest = next
                .iter()
                .map(|n| {
                    let n: &'a str = f
                        .steps
                        .iter()
                        .find(|s| &s.id == n)
                        .map_or("", |s| s.id.as_str());
                    walk(f, n, seen)
                })
                .max()
                .unwrap_or(0);
            seen.pop();
            1 + deepest
        }
        walk(self, &self.start, &mut Vec::new())
    }
}

#[derive(Debug, Clone, Default, Deserialize)]
struct Flows {
    flows: Vec<Flow>,
}

static FLOWS: LazyLock<Flows> =
    LazyLock::new(|| serde_json::from_str(include_str!("data/hr_flows.json")).unwrap_or_default());

fn flow(slug: &str) -> Result<&'static Flow> {
    FLOWS
        .flows
        .iter()
        .find(|f| f.slug == slug)
        .ok_or_else(|| invalid("no_flow"))
}

// ------------------------------------------------------------ the rules

/// Where an `input` step's number leads, by its named rule.
fn resolve(rule: &str, value: Decimal) -> Option<String> {
    let mut parts = rule.split(':');
    match parts.next()? {
        "goto" => parts.next().map(str::to_owned),
        "months_0_11" => {
            let (ok, bad) = (parts.next()?, parts.next()?);
            Some(if value <= Decimal::from(11) { ok } else { bad }.to_owned())
        }
        // Ontario ESA s. 57: the floor's weeks for the completed months.
        "on_notice_floor" => {
            let months = u32::try_from(value.trunc().mantissa()).ok()?;
            let weeks = notice_weeks(Jurisdiction::Ontario, months).unwrap_or(0);
            Some(format!("floor_{weeks}"))
        }
        _ => None,
    }
}

/// One figure a formula ending shows.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFormulaLine {
    /// What it is, in the member's language.
    pub label: String,
    /// The figure in words (weeks), or empty for an amount.
    pub value: String,
    /// An amount in dollars (decimal), for the app to format as money.
    pub amount: Option<String>,
}

fn weeks_words(weeks: Decimal, lang: &str) -> String {
    let n = weeks.round_dp(2).normalize();
    let shown = if lang == "fr" {
        n.to_string().replace('.', ",")
    } else {
        n.to_string()
    };
    let one = n == Decimal::ONE;
    match (lang == "fr", one) {
        (true, true) => format!("{shown} semaine"),
        (true, false) => format!("{shown} semaines"),
        (false, true) => format!("{shown} week"),
        (false, false) => format!("{shown} weeks"),
    }
}

/// A formula ending's figures from the run's inputs.
fn formula(
    rule: &str,
    input: impl Fn(&str) -> Option<Decimal>,
    lang: &str,
) -> Option<Vec<HrFormulaLine>> {
    match rule {
        // Ontario ESA s. 64: regular weekly wages × (years + months / 12),
        // capped at 26 weeks, to the cent.
        "on_esa_severance" => {
            let (years, months, wages) = (input("years")?, input("months")?, input("wages")?);
            if years.is_sign_negative() || months.is_sign_negative() || months > Decimal::from(11) {
                return None;
            }
            if years.fract() != Decimal::ZERO
                || months.fract() != Decimal::ZERO
                || wages.is_sign_negative()
            {
                return None;
            }
            let weeks = (years + months / Decimal::from(12)).min(Decimal::from(26));
            let mut amount =
                (wages * weeks).round_dp_with_strategy(2, RoundingStrategy::MidpointAwayFromZero);
            // Always to the cent: 26 weeks of a whole wage still reads 26000.00.
            amount.rescale(2);
            let fr = lang == "fr";
            Some(vec![
                HrFormulaLine {
                    label: if fr {
                        "Semaines d’indemnité LNE (plafond de 26)"
                    } else {
                        "ESA severance weeks (capped at 26)"
                    }
                    .into(),
                    value: weeks_words(weeks, lang),
                    amount: None,
                },
                HrFormulaLine {
                    label: if fr {
                        "Montant estimé (salaire hebdomadaire régulier × semaines)"
                    } else {
                        "Estimated amount (regular weekly wages × weeks)"
                    }
                    .into(),
                    value: String::new(),
                    amount: Some(amount.to_string()),
                },
            ])
        }
        _ => None,
    }
}

// ------------------------------------------------------------------ views

/// A workflow, as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowSummary {
    /// Its stable slug.
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub summary: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// About how long a run takes, in minutes.
    pub est_minutes: u32,
    /// It computes a figure (it takes numbers).
    pub calculator: bool,
}

/// One choice at a step.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowOption {
    /// Its id.
    pub id: String,
    /// What it says.
    pub label: String,
    /// Why one would pick it.
    pub detail: Option<String>,
}

/// One part of a score.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowDomain {
    /// What it measures.
    pub domain: String,
    /// Points.
    pub total: u32,
    /// Points available.
    pub max: u32,
}

/// The step a run is at, ready to draw.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowStep {
    /// Its id.
    pub id: String,
    /// `choice`, `task`, `input`, `outcome`, `formula` or `result`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// What it is for.
    pub body: String,
    /// What goes wrong here.
    pub caution: Option<String>,
    /// The choices (`choice`).
    pub options: Vec<HrFlowOption>,
    /// What to do (`task`).
    pub points: Vec<String>,
    /// The field's label (`input`).
    pub label: Option<String>,
    /// The field's unit (`input`).
    pub unit: Option<String>,
    /// The field takes decimals (`input`).
    pub decimal: bool,
    /// `ok`, `caution` or `risk` (an ending).
    pub tone: Option<String>,
    /// The templates to make it official, in order (an ending).
    pub documents: Vec<String>,
    /// Why no document (an ending).
    pub no_document: Option<String>,
    /// The figures (`formula`).
    pub lines: Vec<HrFormulaLine>,
    /// The score, out of 100 (`result`).
    pub percent: Option<u32>,
    /// The score's parts (`result`).
    pub domains: Vec<HrFlowDomain>,
}

/// One answered step of a run.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowAnswered {
    /// The step's title.
    pub step: String,
    /// What was chosen or typed.
    pub answer: Option<String>,
}

/// A run, where it stands.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrFlowRun {
    /// The run's id (on this device).
    pub id: String,
    /// The flow's slug.
    pub slug: String,
    /// The flow's title.
    pub title: String,
    /// The step it is at.
    pub step: HrFlowStep,
    /// How far, 0 to 100.
    pub progress: u32,
    /// There is a step to go back to.
    pub can_back: bool,
    /// It has ended.
    pub complete: bool,
    /// The path so far.
    pub answered: Vec<HrFlowAnswered>,
    /// When it last changed (RFC 3339).
    pub updated_at: Option<String>,
}

#[derive(Debug, Clone, serde::Serialize, Deserialize)]
struct PathStep {
    step: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    option: Option<String>,
}

fn path_of(body: &Value) -> Vec<PathStep> {
    body.get("path")
        .and_then(|p| serde_json::from_value(p.clone()).ok())
        .unwrap_or_default()
}

/// Every workflow, in the member's language.
#[must_use]
pub fn hr_flows(lang: &str) -> Vec<HrFlowSummary> {
    FLOWS
        .flows
        .iter()
        .map(|f| HrFlowSummary {
            slug: f.slug.clone(),
            title: f.title.pick(lang),
            summary: f.summary.pick(lang),
            jurisdictions: f.jurisdictions.clone(),
            est_minutes: f.est_minutes,
            calculator: f
                .steps
                .iter()
                .any(|s| matches!(s.kind.as_str(), "input" | "formula")),
        })
        .collect()
}

fn number(answer: &str) -> Option<Decimal> {
    answer.trim().replace(',', ".").parse::<Decimal>().ok()
}

fn view_step(f: &Flow, step: &Step, path: &[PathStep], lang: &str) -> HrFlowStep {
    let input = |id: &str| {
        path.iter()
            .find(|p| p.step == id)
            .and_then(|p| p.option.as_deref())
            .and_then(number)
    };
    let mut percent = None;
    let mut domains: Vec<HrFlowDomain> = Vec::new();
    let mut tone = step.tone.clone();
    let mut title = step.title.pick(lang);
    let mut body = step.body.pick(lang);
    let mut documents = step.documents.clone();
    if step.kind == "result" {
        let (mut total, mut max) = (0u32, 0u32);
        for p in path {
            let Ok(s) = f.step(&p.step) else { continue };
            if !s.scored() {
                continue;
            }
            let Some(chosen) = s.options.iter().find(|o| Some(&o.id) == p.option.as_ref()) else {
                continue;
            };
            let got = chosen.value.unwrap_or(0);
            let avail = s.options.iter().filter_map(|o| o.value).max().unwrap_or(0);
            total += got;
            max += avail;
            if let Some(d) = &s.domain {
                let name = d.pick(lang);
                match domains.iter_mut().find(|x| x.domain == name) {
                    Some(x) => {
                        x.total += got;
                        x.max += avail;
                    }
                    None => domains.push(HrFlowDomain {
                        domain: name,
                        total: got,
                        max: avail,
                    }),
                }
            }
        }
        let pct = if max == 0 {
            0
        } else {
            (200 * total + max) / (2 * max)
        };
        percent = Some(pct);
        let mut bands: Vec<&Band> = step.bands.iter().filter(|b| pct >= b.min_percent).collect();
        bands.sort_by_key(|b| std::cmp::Reverse(b.min_percent));
        if let Some(b) = bands.first() {
            tone = Some(b.tone.clone());
            title = b.title.pick(lang);
            body = b.body.pick(lang);
            documents.clone_from(&b.documents);
        }
    }
    HrFlowStep {
        id: step.id.clone(),
        kind: step.kind.clone(),
        title,
        body,
        caution: step.caution.as_ref().map(|c| c.pick(lang)),
        options: step
            .options
            .iter()
            .map(|o| HrFlowOption {
                id: o.id.clone(),
                label: o.label.pick(lang),
                detail: o.detail.as_ref().map(|d| d.pick(lang)),
            })
            .collect(),
        points: step.points.iter().map(|p| p.pick(lang)).collect(),
        label: step.label.as_ref().map(|l| l.pick(lang)),
        unit: step.unit.as_ref().map(|u| u.pick(lang)),
        decimal: step.number_kind.as_deref() == Some("decimal"),
        tone,
        documents,
        no_document: step.no_document.as_ref().map(|n| n.pick(lang)),
        lines: step
            .formula
            .as_deref()
            .and_then(|r| formula(r, input, lang))
            .unwrap_or_default(),
        percent,
        domains,
    }
}

fn run_view(
    id: &str,
    f: &Flow,
    path: &[PathStep],
    updated_at: Option<String>,
    lang: &str,
) -> Result<HrFlowRun> {
    let last = path.last().ok_or_else(|| invalid("no_step"))?;
    let step = f.step(&last.step)?;
    let longest = f.longest_path();
    let complete = step.terminal();
    let progress = if complete || longest <= 1 {
        100
    } else {
        let done = path.len() - 1;
        u32::try_from((done * 100 / (longest - 1)).min(100)).unwrap_or(100)
    };
    let answered = path
        .iter()
        .filter_map(|p| {
            let s = f.step(&p.step).ok()?;
            let answer = match (s.kind.as_str(), &p.option) {
                ("input", Some(v)) => Some(format!(
                    "{v} {}",
                    s.unit.as_ref().map_or_else(String::new, |u| u.pick(lang))
                )),
                ("choice", Some(o)) => s
                    .options
                    .iter()
                    .find(|x| &x.id == o)
                    .map(|x| x.label.pick(lang)),
                _ => None,
            };
            Some(HrFlowAnswered {
                step: s.title.pick(lang),
                answer,
            })
        })
        .collect();
    Ok(HrFlowRun {
        id: id.to_owned(),
        slug: f.slug.clone(),
        title: f.title.pick(lang),
        step: view_step(f, step, path, lang),
        progress,
        can_back: path.len() > 1,
        complete,
        answered,
        updated_at,
    })
}

impl Core {
    fn flow_run(&self, id: &str) -> Result<(String, Value)> {
        let m = self
            .hr_reader(Kind::FlowRun)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let body = self
            .db()
            .record(Kind::FlowRun, &m.organization_id, id)?
            .ok_or_else(|| invalid("not_found"))?;
        Ok((m.organization_id, body))
    }

    fn save_run(&self, org: &str, id: &str, slug: &str, path: &[PathStep]) -> Result<()> {
        self.db().put_quiet(
            Kind::FlowRun,
            org,
            id,
            &json!({ "id": id, "slug": slug, "path": path, "updated_at": now_rfc3339() }),
        )
    }

    /// Starts a run of a workflow, kept on this device. Returns it.
    ///
    /// # Errors
    /// `InvalidHr` (`no_flow`, `not_allowed`, `no_organization`).
    pub fn hr_flow_start(&self, slug: &str, lang: &str) -> Result<HrFlowRun> {
        let m = self
            .hr_reader(Kind::FlowRun)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let f = flow(slug)?;
        let id = Uuid::new_v4().to_string();
        let path = vec![PathStep {
            step: f.start.clone(),
            option: None,
        }];
        self.save_run(&m.organization_id, &id, slug, &path)?;
        run_view(&id, f, &path, Some(now_rfc3339()), lang)
    }

    /// A run, where it stands.
    ///
    /// # Errors
    /// `InvalidHr("not_found")`.
    pub fn hr_flow_run(&self, id: &str, lang: &str) -> Result<HrFlowRun> {
        let (_, body) = self.flow_run(id)?;
        let f = flow(body["slug"].as_str().unwrap_or_default())?;
        run_view(
            id,
            f,
            &path_of(&body),
            body["updated_at"].as_str().map(str::to_owned),
            lang,
        )
    }

    /// The runs on this device, newest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_flow_runs(&self, lang: &str) -> Result<Vec<HrFlowRun>> {
        let Some(m) = self.hr_reader(Kind::FlowRun)? else {
            return Ok(Vec::new());
        };
        let mut runs: Vec<HrFlowRun> = self
            .db()
            .records(Kind::FlowRun, &m.organization_id)?
            .into_iter()
            .filter_map(|(body, _)| {
                let f = flow(body["slug"].as_str()?).ok()?;
                run_view(
                    body["id"].as_str()?,
                    f,
                    &path_of(&body),
                    body["updated_at"].as_str().map(str::to_owned),
                    lang,
                )
                .ok()
            })
            .collect();
        runs.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        Ok(runs)
    }

    /// Answers the step a run is at: a choice's id, a number for an input
    /// (as typed), or nothing to continue past a task. An answer that does
    /// not fit leaves the run where it is.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_answer` for a number that is not
    /// one, negative, or fractional where whole ones are asked).
    pub fn hr_flow_answer(
        &self,
        id: &str,
        answer: Option<String>,
        lang: &str,
    ) -> Result<HrFlowRun> {
        let (org, body) = self.flow_run(id)?;
        let slug = body["slug"].as_str().unwrap_or_default().to_owned();
        let f = flow(&slug)?;
        let mut path = path_of(&body);
        let step = f.step(&path.last().ok_or_else(|| invalid("no_step"))?.step)?;
        if step.terminal() {
            return self.hr_flow_run(id, lang);
        }
        let next = match step.kind.as_str() {
            "task" => step.to.clone(),
            "input" => {
                let raw = answer.clone().unwrap_or_default();
                let v = number(&raw).ok_or_else(|| invalid("bad_answer"))?;
                if v.is_sign_negative()
                    || (step.number_kind.as_deref() != Some("decimal")
                        && v.fract() != Decimal::ZERO)
                {
                    return Err(invalid("bad_answer"));
                }
                step.resolver.as_deref().and_then(|r| resolve(r, v))
            }
            _ => step
                .options
                .iter()
                .find(|o| Some(&o.id) == answer.as_ref())
                .and_then(|o| o.to.clone()),
        };
        let Some(next) = next else {
            return self.hr_flow_run(id, lang);
        };
        f.step(&next)?;
        if let Some(last) = path.last_mut() {
            last.option = if step.kind == "input" {
                answer.map(|a| a.trim().replace(',', "."))
            } else {
                answer
            };
        }
        path.push(PathStep {
            step: next,
            option: None,
        });
        self.save_run(&org, id, &slug, &path)?;
        self.hr_flow_run(id, lang)
    }

    /// Goes back one step, dropping the answer that led on.
    ///
    /// # Errors
    /// `InvalidHr("not_found")`.
    pub fn hr_flow_back(&self, id: &str, lang: &str) -> Result<HrFlowRun> {
        let (org, body) = self.flow_run(id)?;
        let slug = body["slug"].as_str().unwrap_or_default().to_owned();
        let mut path = path_of(&body);
        if path.len() > 1 {
            path.pop();
            if let Some(last) = path.last_mut() {
                last.option = None;
            }
            self.save_run(&org, id, &slug, &path)?;
        }
        self.hr_flow_run(id, lang)
    }

    /// Forgets a run.
    ///
    /// # Errors
    /// A store failure.
    pub fn forget_hr_flow_run(&self, id: &str) -> Result<()> {
        self.db().forget_record(Kind::FlowRun, id)
    }
}

// --------------------------------------------------------------- knowledge

#[derive(Debug, Clone, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
enum GuideBlock {
    #[serde(rename = "p")]
    P { text: Bi },
    #[serde(rename = "li")]
    Li { text: Bi },
    #[serde(rename = "contrast")]
    Contrast {
        instead: Bi,
        #[serde(rename = "notThis")]
        not_this: Bi,
    },
}

#[derive(Debug, Clone, Deserialize)]
struct Section {
    heading: Bi,
    blocks: Vec<GuideBlock>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Guide {
    slug: String,
    title: Bi,
    summary: Bi,
    tag: Bi,
    #[serde(default)]
    jurisdictions: Vec<String>,
    #[serde(default)]
    reading_minutes: u32,
    sections: Vec<Section>,
    #[serde(default)]
    jurisdiction_notes: std::collections::BTreeMap<String, Bi>,
    #[serde(default)]
    related_templates: Vec<String>,
    #[serde(default)]
    related_flows: Vec<String>,
}

#[derive(Debug, Clone, Deserialize)]
struct Article {
    id: String,
    title: Bi,
    tag: Bi,
    summary: Bi,
}

#[derive(Debug, Clone, Default, Deserialize)]
struct Guides {
    guides: Vec<Guide>,
    articles: Vec<Article>,
}

static GUIDES: LazyLock<Guides> =
    LazyLock::new(|| serde_json::from_str(include_str!("data/hr_guides.json")).unwrap_or_default());

/// A reference guide or knowledge article, as the list shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideSummary {
    /// Its slug (a guide) or id (an article).
    pub slug: String,
    /// Its title.
    pub title: String,
    /// What it covers.
    pub summary: String,
    /// Its tag.
    pub tag: String,
    /// The jurisdictions it covers.
    pub jurisdictions: Vec<String>,
    /// Minutes to read; none for a short article.
    pub reading_minutes: Option<u32>,
    /// A full guide (else a short article: its summary is all of it).
    pub guide: bool,
}

/// One paragraph, list, or "instead of this, say that" of a guide.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideBlock {
    /// `p`, `list` or `contrast`.
    pub kind: String,
    /// A paragraph's words.
    pub text: Option<String>,
    /// A list's items.
    pub items: Vec<String>,
    /// What to do instead (`contrast`).
    pub instead: Option<String>,
    /// What not to do (`contrast`).
    pub not_this: Option<String>,
}

/// A section of a guide.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideSection {
    /// Its heading.
    pub heading: String,
    /// Its blocks, lists grouped.
    pub blocks: Vec<HrGuideBlock>,
}

/// A note for one jurisdiction.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuideNote {
    /// `ON`, `QC` or `FED`.
    pub jurisdiction: String,
    /// The note.
    pub text: String,
}

/// A guide opened.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrGuide {
    /// Its summary.
    pub summary: HrGuideSummary,
    /// Its sections.
    pub sections: Vec<HrGuideSection>,
    /// Per-jurisdiction notes.
    pub notes: Vec<HrGuideNote>,
    /// Templates to use with it.
    pub related_templates: Vec<String>,
    /// Workflows to run with it.
    pub related_flows: Vec<String>,
}

/// The guides, then the short articles, in the member's language.
#[must_use]
pub fn hr_guides(lang: &str) -> Vec<HrGuideSummary> {
    let guides = GUIDES.guides.iter().map(|g| HrGuideSummary {
        slug: g.slug.clone(),
        title: g.title.pick(lang),
        summary: g.summary.pick(lang),
        tag: g.tag.pick(lang),
        jurisdictions: g.jurisdictions.clone(),
        reading_minutes: Some(g.reading_minutes),
        guide: true,
    });
    let articles = GUIDES.articles.iter().map(|a| HrGuideSummary {
        slug: a.id.clone(),
        title: a.title.pick(lang),
        summary: a.summary.pick(lang),
        tag: a.tag.pick(lang),
        jurisdictions: Vec::new(),
        reading_minutes: None,
        guide: false,
    });
    guides.chain(articles).collect()
}

/// One guide, its lists grouped as the web groups them.
///
/// # Errors
/// `InvalidHr("not_found")`.
pub fn hr_guide(slug: &str, lang: &str) -> Result<HrGuide> {
    let g = GUIDES
        .guides
        .iter()
        .find(|g| g.slug == slug)
        .ok_or_else(|| invalid("not_found"))?;
    let summary = hr_guides(lang)
        .into_iter()
        .find(|s| s.slug == slug && s.guide)
        .ok_or_else(|| invalid("not_found"))?;
    let sections = g
        .sections
        .iter()
        .map(|s| {
            let mut blocks: Vec<HrGuideBlock> = Vec::new();
            for b in &s.blocks {
                match b {
                    GuideBlock::Li { text } => match blocks.last_mut() {
                        Some(last) if last.kind == "list" => last.items.push(text.pick(lang)),
                        _ => blocks.push(HrGuideBlock {
                            kind: "list".into(),
                            text: None,
                            items: vec![text.pick(lang)],
                            instead: None,
                            not_this: None,
                        }),
                    },
                    GuideBlock::P { text } => blocks.push(HrGuideBlock {
                        kind: "p".into(),
                        text: Some(text.pick(lang)),
                        items: Vec::new(),
                        instead: None,
                        not_this: None,
                    }),
                    GuideBlock::Contrast { instead, not_this } => blocks.push(HrGuideBlock {
                        kind: "contrast".into(),
                        text: None,
                        items: Vec::new(),
                        instead: Some(instead.pick(lang)),
                        not_this: Some(not_this.pick(lang)),
                    }),
                }
            }
            HrGuideSection {
                heading: s.heading.pick(lang),
                blocks,
            }
        })
        .collect();
    Ok(HrGuide {
        summary,
        sections,
        notes: g
            .jurisdiction_notes
            .iter()
            .map(|(j, t)| HrGuideNote {
                jurisdiction: j.clone(),
                text: t.pick(lang),
            })
            .collect(),
        related_templates: g.related_templates.clone(),
        related_flows: g.related_flows.clone(),
    })
}

/// A change in a law Dutiva watches (`law_updates`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrLawUpdate {
    /// Its id.
    pub id: String,
    /// `Ontario`, `Quebec` or `Federal`.
    pub jurisdiction: String,
    /// The law.
    pub law_name: String,
    /// Where it is published.
    pub url: String,
    /// What changed, in the member's language where Dutiva wrote it.
    pub summary: Option<String>,
    /// The analysis was a machine's, not yet reviewed by a person.
    pub machine: bool,
    /// When Dutiva noticed it (RFC 3339).
    pub detected_at: Option<String>,
}

impl Core {
    /// The law changes Dutiva noticed, newest first (as last synced).
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_law_updates(&self, lang: &str) -> Result<Vec<HrLawUpdate>> {
        let Some(m) = self.hr_reader(Kind::LawUpdate)? else {
            return Ok(Vec::new());
        };
        let s = |v: &Value, k: &str| v.get(k).and_then(Value::as_str).map(str::to_owned);
        let mut all: Vec<HrLawUpdate> = self
            .db()
            .records(Kind::LawUpdate, &m.organization_id)?
            .into_iter()
            .filter_map(|(v, _)| {
                Some(HrLawUpdate {
                    id: s(&v, "id")?,
                    jurisdiction: s(&v, "jurisdiction").unwrap_or_default(),
                    law_name: s(&v, "law_name").unwrap_or_default(),
                    url: s(&v, "reference_url")
                        .or_else(|| s(&v, "url"))
                        .unwrap_or_default(),
                    summary: if lang == "fr" {
                        s(&v, "ai_analysis_fr")
                    } else {
                        s(&v, "ai_analysis_en")
                    }
                    .or_else(|| s(&v, "change_summary")),
                    machine: s(&v, "review_status").as_deref() != Some("reviewed"),
                    detected_at: s(&v, "detected_at"),
                })
            })
            .collect();
        all.sort_by(|a, b| b.detected_at.cmp(&a.detected_at));
        Ok(all)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_flow_and_guide_ships_and_every_step_is_reachable_or_known() {
        assert_eq!(FLOWS.flows.len(), 12);
        assert_eq!(GUIDES.guides.len(), 8);
        assert_eq!(GUIDES.articles.len(), 8);
        for f in &FLOWS.flows {
            assert!(f.step(&f.start).is_ok(), "{}", f.slug);
            for s in &f.steps {
                for next in s.outgoing().into_iter().flatten() {
                    assert!(f.step(&next).is_ok(), "{} {} → {next}", f.slug, s.id);
                }
                if s.kind == "input" {
                    assert!(s.resolver.is_some(), "{} {}", f.slug, s.id);
                }
            }
        }
    }

    #[test]
    fn the_notice_floor_routes_by_completed_months() {
        assert_eq!(
            resolve("on_notice_floor", Decimal::from(2)).as_deref(),
            Some("floor_0")
        );
        assert_eq!(
            resolve("on_notice_floor", Decimal::from(72)).as_deref(),
            Some("floor_6")
        );
        assert_eq!(
            resolve("on_notice_floor", Decimal::from(500)).as_deref(),
            Some("floor_8")
        );
        assert_eq!(
            resolve("months_0_11:wages:bad", Decimal::from(12)).as_deref(),
            Some("bad")
        );
        assert_eq!(
            resolve("goto:amount", Decimal::ZERO).as_deref(),
            Some("amount")
        );
    }

    #[test]
    fn severance_is_weeks_times_wages_capped_and_to_the_cent() {
        let input = |vals: [(&'static str, i64); 3]| {
            move |k: &str| {
                vals.iter()
                    .find(|(n, _)| *n == k)
                    .map(|(_, v)| Decimal::from(*v))
            }
        };
        let lines = formula(
            "on_esa_severance",
            input([("years", 8), ("months", 6), ("wages", 1000)]),
            "en",
        )
        .unwrap();
        assert_eq!(lines[0].value, "8.5 weeks");
        assert_eq!(lines[1].amount.as_deref(), Some("8500.00"));
        let lines = formula(
            "on_esa_severance",
            input([("years", 40), ("months", 0), ("wages", 1000)]),
            "fr",
        )
        .unwrap();
        assert_eq!(lines[0].value, "26 semaines");
        assert_eq!(lines[1].amount.as_deref(), Some("26000.00"));
        // A third of a week, to the cent.
        let lines = formula(
            "on_esa_severance",
            input([("years", 5), ("months", 4), ("wages", 1000)]),
            "en",
        )
        .unwrap();
        assert_eq!(lines[1].amount.as_deref(), Some("5333.33"));
        assert!(
            formula(
                "on_esa_severance",
                input([("years", 5), ("months", 12), ("wages", 1)]),
                "en"
            )
            .is_none()
        );
    }

    #[test]
    fn guide_lists_group_as_the_web_groups_them() {
        let g = hr_guide(&GUIDES.guides[0].slug, "fr").unwrap();
        assert_ne!(g.sections.len(), 0);
        for s in &g.sections {
            for w in s.blocks.windows(2) {
                assert!(!(w[0].kind == "list" && w[1].kind == "list"));
            }
        }
        assert_eq!(hr_guides("en").len(), 16);
    }
}
