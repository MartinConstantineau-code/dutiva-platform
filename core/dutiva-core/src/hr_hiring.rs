//! Dutiva HR's candidate assessments (ADR-0020, decision 1): a candidate's
//! evidence screening, work sample, defense interview and five authenticity
//! scores, as the web's candidate page shows them.
//!
//! Each is the server's assessment of a person, so the device only reads it
//! (AGENTS.md rule 3): nothing here drafts, changes or computes one. Only
//! owners and admins read them (`is_org_admin`, migration 0189); a sync
//! asks for nobody else. The tables carry no organization column, so a
//! sync reads them through their candidate's.
//!
//! The free-form parts (a work sample's evaluation, an interview's
//! conversation and assessment, the scores' explanations) come as lines of
//! `key: value`, keys dotted for nesting, as the web prints them.

use serde_json::Value;

use crate::api::Core;
use crate::error::Result;
use crate::hr_work::Kind;

/// One `key: value` line of a free-form part.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HrDataLine {
    /// The key, dotted for nesting (`criteria.0.score`).
    pub key: String,
    /// The value, as text.
    pub value: String,
}

/// A claim the screening weighed.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrClaim {
    /// What the candidate claims.
    pub claim: String,
    /// What backs it.
    pub evidence: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// An experience's specificity (`specific`, `moderate`, `generic`) or an
    /// outcome's contribution clarity (`clear`, `unclear`, `mixed`).
    pub quality: String,
    /// The figures an outcome names.
    pub metrics: Vec<String>,
    /// What is missing, if the screening says.
    pub missing: Option<String>,
}

/// A skill the screening looked for.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrSkill {
    /// The skill.
    pub skill: String,
    /// Shown in the evidence.
    pub demonstrated: bool,
    /// What shows it.
    pub evidence: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub proficiency: String,
}

/// A candidate's evidence screening.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrScreening {
    /// `high`, `medium`, `low` or `generic`.
    pub evidence_quality: String,
    /// `high`, `medium` or `low`.
    pub confidence: String,
    /// What the screening could not find.
    pub missing_info: Vec<String>,
    /// Relevant experience.
    pub experience: Vec<HrClaim>,
    /// Outcomes.
    pub outcomes: Vec<HrClaim>,
    /// Skills.
    pub skills: Vec<HrSkill>,
    /// The scope: team size.
    pub team_size: String,
    /// The scope: scale.
    pub scale: String,
    /// The scope: complexity.
    pub complexity: String,
    /// The scope's confidence.
    pub scope_confidence: String,
    /// `strong`, `moderate`, `flat` or `declining`.
    pub progression: String,
    /// What shows the trajectory.
    pub trajectory_evidence: String,
    /// What the candidate learned along it.
    pub learning: String,
    /// The trajectory's confidence.
    pub trajectory_confidence: String,
    /// The domain.
    pub domain: String,
    /// `expert`, `advanced`, `intermediate` or `beginner`.
    pub domain_level: String,
    /// What shows it.
    pub domain_evidence: String,
    /// The domain's confidence.
    pub domain_confidence: String,
}

/// A candidate's work sample.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrWorkSample {
    /// `product_manager`, `sales`, `engineer`, `marketer` or `general`.
    pub assessment_type: String,
    /// The scenario set.
    pub scenario: String,
    /// What the candidate handed in.
    pub submission: String,
    /// AI help was allowed.
    pub ai_allowed: bool,
    /// AI use was detected.
    pub ai_detected: bool,
    /// How long it took, as written.
    pub time_taken: Option<String>,
    /// `pending`, `in_progress`, `completed` or `skipped`.
    pub status: String,
    /// Who evaluated it.
    pub evaluator: Option<String>,
    /// The evaluation, line by line.
    pub evaluation: Vec<HrDataLine>,
    /// When it was assigned (RFC 3339).
    pub assigned: Option<String>,
    /// When it was completed (RFC 3339).
    pub completed: Option<String>,
}

/// A candidate's defense interview (the latest).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrInterview {
    /// `defend_work`, `technical_deep_dive` or `behavioral`.
    pub format: String,
    /// When (RFC 3339).
    pub scheduled: String,
    /// Who interviews.
    pub interviewers: Vec<String>,
    /// `scheduled`, `completed` or `cancelled`.
    pub status: String,
    /// The conversation, line by line.
    pub conversation: Vec<HrDataLine>,
    /// The assessment, line by line.
    pub assessment: Vec<HrDataLine>,
}

/// A candidate's five authenticity scores.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrAuthenticity {
    /// `high`, `medium`, `low` or `insufficient`.
    pub qualification: String,
    /// The same scale.
    pub evidence: String,
    /// The same scale.
    pub capability: String,
    /// The same scale.
    pub reasoning: String,
    /// The same scale.
    pub motivation: String,
    /// `high`, `medium` or `low`.
    pub overall: String,
    /// Why, line by line.
    pub explanations: Vec<HrDataLine>,
    /// When the scores last changed (RFC 3339).
    pub updated: Option<String>,
}

/// Everything assessed about one candidate; each part `None` until the
/// server has it.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct HrAssessment {
    /// The evidence screening.
    pub screening: Option<HrScreening>,
    /// The work sample.
    pub work_sample: Option<HrWorkSample>,
    /// The defense interview.
    pub interview: Option<HrInterview>,
    /// The authenticity scores.
    pub scores: Option<HrAuthenticity>,
}

fn s(v: &Value, key: &str) -> String {
    v.get(key)
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_owned()
}

fn opt(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .filter(|x| !x.is_empty())
        .map(str::to_owned)
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .filter_map(|x| x.as_str().map(str::to_owned))
            .collect()
    })
}

/// Free-form JSON as `key: value` lines, keys dotted for nesting.
fn lines(v: &Value) -> Vec<HrDataLine> {
    fn walk(prefix: &str, v: &Value, out: &mut Vec<HrDataLine>) {
        let key = |k: &str| {
            if prefix.is_empty() {
                k.to_owned()
            } else {
                format!("{prefix}.{k}")
            }
        };
        match v {
            Value::Object(m) => m.iter().for_each(|(k, x)| walk(&key(k), x, out)),
            Value::Array(a) => a
                .iter()
                .enumerate()
                .for_each(|(i, x)| walk(&key(&i.to_string()), x, out)),
            Value::Null => {}
            Value::String(x) => out.push(HrDataLine {
                key: prefix.to_owned(),
                value: x.clone(),
            }),
            other => out.push(HrDataLine {
                key: prefix.to_owned(),
                value: other.to_string(),
            }),
        }
    }
    let mut out = Vec::new();
    walk("", v, &mut out);
    out
}

fn claims(v: &Value, quality: &str) -> Vec<HrClaim> {
    v.as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .map(|c| HrClaim {
                claim: s(c, "claim"),
                evidence: s(c, "evidence"),
                confidence: s(c, "confidence"),
                quality: s(c, quality),
                metrics: strings(&c["metrics"]),
                missing: opt(c, "missing_info"),
            })
            .collect()
    })
}

fn screening(v: &Value) -> HrScreening {
    let (scope, path, domain) = (&v["scope"], &v["career_trajectory"], &v["domain_knowledge"]);
    HrScreening {
        evidence_quality: s(v, "evidence_quality"),
        confidence: s(v, "confidence"),
        missing_info: strings(&v["missing_info"]),
        experience: claims(&v["relevant_experience"], "specificity"),
        outcomes: claims(&v["outcomes"], "contribution_clarity"),
        skills: v["skills"].as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .map(|k| HrSkill {
                    skill: s(k, "skill"),
                    demonstrated: k["demonstrated"].as_bool().unwrap_or(false),
                    evidence: s(k, "evidence"),
                    proficiency: s(k, "proficiency"),
                })
                .collect()
        }),
        team_size: s(scope, "team_size"),
        scale: s(scope, "scale"),
        complexity: s(scope, "complexity"),
        scope_confidence: s(scope, "confidence"),
        progression: s(path, "progression"),
        trajectory_evidence: s(path, "evidence"),
        learning: s(path, "learning"),
        trajectory_confidence: s(path, "confidence"),
        domain: s(domain, "domain"),
        domain_level: s(domain, "level"),
        domain_evidence: s(domain, "evidence"),
        domain_confidence: s(domain, "confidence"),
    }
}

fn work_sample(v: &Value) -> HrWorkSample {
    HrWorkSample {
        assessment_type: s(v, "assessment_type"),
        scenario: s(v, "scenario"),
        submission: s(v, "submission"),
        ai_allowed: v["ai_allowed"].as_bool().unwrap_or(true),
        ai_detected: v["ai_detected"].as_bool().unwrap_or(false),
        time_taken: opt(v, "time_taken"),
        status: s(v, "status"),
        evaluator: opt(v, "evaluator"),
        evaluation: lines(&v["evaluation"]),
        assigned: opt(v, "assigned_date"),
        completed: opt(v, "completed_date"),
    }
}

fn interview(v: &Value) -> HrInterview {
    HrInterview {
        format: s(v, "format"),
        scheduled: s(v, "scheduled_date"),
        interviewers: strings(&v["interviewers"]),
        status: s(v, "status"),
        conversation: lines(&v["conversation"]),
        assessment: lines(&v["assessment"]),
    }
}

fn scores(v: &Value) -> HrAuthenticity {
    HrAuthenticity {
        qualification: s(v, "qualification"),
        evidence: s(v, "evidence"),
        capability: s(v, "capability"),
        reasoning: s(v, "reasoning"),
        motivation: s(v, "motivation"),
        overall: s(v, "overall"),
        explanations: lines(&v["explanations"]),
        updated: opt(v, "last_updated"),
    }
}

impl Core {
    /// Everything assessed about a candidate, from the device's copy
    /// (offline). Empty for a member who is not an owner or admin, or who
    /// may not open Hiring.
    ///
    /// # Errors
    /// A store failure.
    pub fn hr_candidate_assessment(&self, candidate_id: &str) -> Result<HrAssessment> {
        let mut out = HrAssessment::default();
        let Some(m) = self.hr_reader(Kind::Screening)? else {
            return Ok(out);
        };
        if !m.writes() {
            return Ok(out);
        }
        let of = |kind: Kind| -> Result<Vec<Value>> {
            let mut rows: Vec<Value> = self
                .db()
                .records(kind, &m.organization_id)?
                .into_iter()
                .map(|(v, _)| v)
                .filter(|v| v["candidate_id"].as_str() == Some(candidate_id))
                .collect();
            // The latest first (an interview may be held more than once).
            rows.sort_by(|a, b| {
                let at = |v: &Value| s(v, "scheduled_date") + &s(v, "created_at");
                at(b).cmp(&at(a))
            });
            Ok(rows)
        };
        out.screening = of(Kind::Screening)?.first().map(screening);
        out.work_sample = of(Kind::WorkSample)?.first().map(work_sample);
        out.interview = of(Kind::Interview)?.first().map(interview);
        out.scores = of(Kind::Authenticity)?.first().map(scores);
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn free_form_parts_read_as_dotted_lines() {
        let l = lines(
            &json!({"summary": "Clear", "criteria": [{"name": "Depth", "score": 4}], "n": null}),
        );
        let pairs: Vec<_> = l
            .iter()
            .map(|x| (x.key.as_str(), x.value.as_str()))
            .collect();
        assert_eq!(
            pairs,
            [
                ("criteria.0.name", "Depth"),
                ("criteria.0.score", "4"),
                ("summary", "Clear")
            ]
        );
        assert_eq!(lines(&Value::Null).len(), 0);
    }

    #[test]
    fn a_screening_reads_every_part() {
        let v = json!({
            "evidence_quality": "high", "confidence": "medium", "missing_info": ["References"],
            "relevant_experience": [{"claim": "Led a team", "evidence": "CV", "confidence": "high",
                "specificity": "specific"}],
            "outcomes": [{"claim": "Grew sales", "evidence": "Cover letter", "confidence": "low",
                "contribution_clarity": "mixed", "metrics": ["+20%"]}],
            "skills": [{"skill": "SQL", "demonstrated": true, "evidence": "Portfolio",
                "proficiency": "advanced"}],
            "scope": {"team_size": "8", "scale": "Regional", "complexity": "High", "confidence": "medium"},
            "career_trajectory": {"progression": "strong", "evidence": "Promotions",
                "learning": "Courses", "confidence": "high"},
            "domain_knowledge": {"domain": "Retail", "level": "expert", "evidence": "10 years",
                "confidence": "high"}
        });
        let s = screening(&v);
        assert_eq!(s.experience[0].quality, "specific");
        assert_eq!(s.outcomes[0].metrics, ["+20%"]);
        assert_eq!(s.outcomes[0].quality, "mixed");
        assert!(s.skills[0].demonstrated);
        assert_eq!(
            (s.team_size.as_str(), s.progression.as_str()),
            ("8", "strong")
        );
        assert_eq!(s.domain_level, "expert");
        assert_eq!(s.missing_info, ["References"]);
    }
}
