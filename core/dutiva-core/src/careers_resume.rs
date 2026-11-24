//! A candidate's résumé, read on the device (ADR-0026, decision 4): a
//! PDF's or Word file's words (`doc_text`), plain text as it is, and the
//! web portal's rules (`resumeParser.ts`) that prefill the profile from
//! them. Conservative, as the web's: a field is set only when the evidence
//! is strong, and merged only into a field the candidate left empty, so
//! nothing they typed is lost. The résumé's text always comes from the
//! file. Nothing leaves the device here.

use regex::Regex;

use crate::careers::{CareersProfile, MAX_RESUME, clamp_years, invalid};
use crate::doc_text::{docx, pdf, plain};
use crate::error::Result;

/// A résumé file, at most.
pub const MAX_RESUME_FILE: usize = 10 * 1024 * 1024;

/// What a résumé says, as far as the rules can tell; `None` where they
/// cannot.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CareersResumeFields {
    /// The résumé's words, cut to the profile's limit.
    pub text: String,
    /// The name at the top.
    pub name: Option<String>,
    /// An email address.
    pub email: Option<String>,
    /// A phone number.
    pub phone: Option<String>,
    /// A `LinkedIn` address.
    pub linkedin: Option<String>,
    /// Another web address.
    pub website: Option<String>,
    /// "City, ON" or "City, Canada" near the top.
    pub location: Option<String>,
    /// The line under the name.
    pub headline: Option<String>,
    /// The summary section.
    pub summary: Option<String>,
    /// The current role.
    pub current_role: Option<String>,
    /// "10+ years of experience".
    pub years_experience: Option<u32>,
}

fn re(src: &str) -> Regex {
    Regex::new(src).expect("a fixed pattern")
}

fn first(src: &str, text: &str) -> Option<String> {
    re(src).find(text).map(|m| m.as_str().to_owned())
}

const SECTIONS: [&str; 12] = [
    "summary",
    "profile",
    "objective",
    "experience",
    "work experience",
    "education",
    "skills",
    "contact",
    "references",
    "projects",
    "certifications",
    "languages",
];

const SUMMARY_HEADERS: [&str; 6] = [
    "summary",
    "professional summary",
    "profile",
    "about me",
    "objective",
    "career objective",
];

const SECTION_BREAKERS: [&str; 12] = [
    "experience",
    "work experience",
    "employment",
    "education",
    "skills",
    "technical skills",
    "certifications",
    "projects",
    "references",
    "awards",
    "languages",
    "contact",
];

const ROLE_WORDS: [&str; 31] = [
    "engineer",
    "manager",
    "director",
    "developer",
    "designer",
    "analyst",
    "consultant",
    "specialist",
    "coordinator",
    "administrator",
    "lead",
    "head",
    "vp",
    "president",
    "ceo",
    "cto",
    "cfo",
    "product manager",
    "project manager",
    "operations manager",
    "hr manager",
    "recruiter",
    "sales",
    "marketing",
    "accountant",
    "lawyer",
    "nurse",
    "teacher",
    "supervisor",
    "assistant",
    "intern",
];

fn header(line: &str) -> String {
    line.to_lowercase()
        .trim_end_matches([':', '-'])
        .trim()
        .to_owned()
}

fn name(lines: &[&str]) -> Option<String> {
    let shape =
        re(r"^[A-Z][a-zA-Z]+(?:[-'][A-Za-z]+)?(?:\s+[A-Z][a-zA-Z]+(?:[-'][A-Za-z]+)?){1,2}$");
    let year = re(r"\d{4}");
    lines.iter().take(8).find_map(|l| {
        (l.chars().count() <= 40
            && !SECTIONS.contains(&l.to_lowercase().as_str())
            && !l.contains('@')
            && !l.contains("http")
            && !year.is_match(l)
            && shape.is_match(l))
        .then(|| (*l).to_owned())
    })
}

fn contact(line: &str) -> bool {
    line.contains('@')
        || line.contains('|')
        || re(r"(?i)https?://|www\.|linkedin\.com").is_match(line)
        || line.chars().any(|c| c.is_ascii_digit())
        || re(r"^\p{L}[\p{L}\s.'-]+,\s*(?:[A-Z]{2}|Canada)$").is_match(line)
}

fn headline(lines: &[&str], name: Option<&str>) -> Option<String> {
    let section = re(
        r"(?i)^(?:summary|profile|experience|work experience|education|skills|contact|objective|references|languages)\b",
    );
    let after = name
        .and_then(|n| lines.iter().position(|l| *l == n))
        .map_or(lines, |i| &lines[i + 1..]);
    for l in after.iter().take(8) {
        if Some(*l) == name {
            continue;
        }
        let len = l.chars().count();
        if len <= 3 || len >= 80 {
            continue;
        }
        if section.is_match(l) {
            break;
        }
        if contact(l) {
            continue;
        }
        return Some(l.trim_end_matches([':', '-']).trim().to_owned());
    }
    None
}

fn location(lines: &[&str]) -> Option<String> {
    let province = re(r"(?:^|\s)([A-Z][a-zA-Z\s]+(?:,\s*[A-Z]{2}))(?:\s|$)");
    let canada = re(r"(?i)(?:^|\s)([A-Z][a-zA-Z\s]+(?:,\s*Canada))(?:\s|$)");
    lines.iter().take(12).find_map(|l| {
        [&province, &canada]
            .iter()
            .find_map(|r| r.captures(l).and_then(|c| c.get(1)))
            .map(|m| m.as_str().trim().to_owned())
    })
}

fn summary(lines: &[&str]) -> Option<String> {
    let start = lines
        .iter()
        .position(|l| SUMMARY_HEADERS.contains(&header(l).as_str()))?
        + 1;
    let end = lines[start..]
        .iter()
        .position(|l| SECTION_BREAKERS.contains(&header(l).as_str()))
        .map_or(lines.len(), |i| start + i);
    let phone_only = re(r"^\+?\d[\d\-()\s]+$");
    let text = lines[start..end]
        .iter()
        .filter(|l| (!l.contains('@') || l.contains(' ')) && !phone_only.is_match(l))
        .copied()
        .collect::<Vec<_>>()
        .join(" ");
    let text = text.trim().to_owned();
    (text.chars().count() > 30).then_some(text)
}

fn current_role(text: &str, lines: &[&str]) -> Option<String> {
    if let Some(c) = re(r"(?i)(?:current role|current position|title|role)\s*[:-]\s*([^\n]+)")
        .captures(text)
        .and_then(|c| c.get(1))
    {
        return Some(c.as_str().trim().to_owned());
    }
    let start = lines.iter().position(|l| {
        matches!(
            l.to_lowercase().as_str(),
            "experience" | "work experience" | "professional experience"
        )
    })? + 1;
    lines.iter().skip(start).take(6).find_map(|l| {
        let lower = l.to_lowercase();
        let len = l.chars().count();
        (ROLE_WORDS.iter().any(|w| lower.contains(w)) && len > 3 && len < 70)
            .then(|| l.trim_end_matches([':', '-']).trim().to_owned())
    })
}

/// What a résumé's words say (the web's `parseResumeText`).
#[must_use]
pub fn parse_resume(raw: &str) -> CareersResumeFields {
    let spaces = re(r"[ \t]+");
    let text = spaces
        .replace_all(&raw.replace('\r', "\n"), " ")
        .trim()
        .to_owned();
    let lines: Vec<&str> = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    let linkedin = first(
        r#"(?i)https?://(?:www\.)?linkedin\.com/in/[^\s<>"']+"#,
        &text,
    );
    let urls: Vec<String> = re(r#"(?i)https?://[^\s<>"']+"#)
        .find_iter(&text)
        .map(|m| m.as_str().to_owned())
        .collect();
    let website = urls
        .iter()
        .find(|u| !u.to_lowercase().contains("linkedin.com"))
        .or_else(|| urls.first())
        .cloned()
        .filter(|w| Some(w) != linkedin.as_ref());
    let name = name(&lines);
    CareersResumeFields {
        email: first(r"[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}", &text),
        phone: first(
            r"(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}",
            &text,
        ),
        years_experience: re(
            r"(?i)(\d{1,2})(?:\+)?\s*(?:years?|yrs?)\s*(?:of\s*)?(?:experience|exp)",
        )
        .captures(&text)
        .and_then(|c| c.get(1))
        .and_then(|m| m.as_str().parse::<i64>().ok())
        .map(clamp_years),
        location: location(&lines),
        headline: headline(&lines, name.as_deref()),
        summary: summary(&lines),
        current_role: current_role(&text, &lines),
        name,
        linkedin,
        website,
        text: text.chars().take(MAX_RESUME).collect(),
    }
}

/// A résumé file's words: a PDF's pages, a Word file's paragraphs, plain
/// text as it is.
///
/// # Errors
/// `InvalidCareers` (`unsupported_file`, `file_too_large`,
/// `unreadable_file`).
pub fn resume_text(name: &str, bytes: &[u8]) -> Result<String> {
    if bytes.len() > MAX_RESUME_FILE {
        return Err(invalid("file_too_large"));
    }
    let ext = name
        .rsplit_once('.')
        .map_or_else(String::new, |(_, e)| e.to_ascii_lowercase());
    let text = match ext.as_str() {
        "pdf" => pdf(bytes),
        "docx" => docx(bytes),
        "txt" | "md" | "text" => Some(plain(bytes)),
        _ => return Err(invalid("unsupported_file")),
    }
    .ok_or_else(|| invalid("unreadable_file"))?;
    if text.trim().is_empty() {
        return Err(invalid("unreadable_file"));
    }
    Ok(text)
}

/// A file read into the profile's fields.
///
/// # Errors
/// As [`resume_text`].
pub fn read_resume(name: &str, bytes: &[u8]) -> Result<CareersResumeFields> {
    Ok(parse_resume(&resume_text(name, bytes)?))
}

/// The profile with what a résumé says (the web's `mergeExtracted`): its
/// text always replaces the résumé; every other field fills only where
/// the candidate left it empty.
#[must_use]
pub fn prefill_profile(mut p: CareersProfile, read: CareersResumeFields) -> CareersProfile {
    fn fill(slot: &mut String, v: Option<String>) {
        if slot.trim().is_empty()
            && let Some(v) = v
        {
            *slot = v;
        }
    }
    fn fill_opt(slot: &mut Option<String>, v: Option<String>) {
        if slot.as_deref().is_none_or(|s| s.trim().is_empty()) && v.is_some() {
            *slot = v;
        }
    }
    if !read.text.trim().is_empty() {
        p.resume_text = read.text;
    }
    fill(&mut p.name, read.name);
    fill(&mut p.email, read.email);
    fill(&mut p.location, read.location);
    fill(&mut p.headline, read.headline);
    fill(&mut p.summary, read.summary);
    fill_opt(&mut p.phone, read.phone);
    fill_opt(&mut p.current_role, read.current_role);
    fill_opt(&mut p.linkedin, read.linkedin);
    fill_opt(&mut p.website, read.website);
    if p.years_experience.is_none() {
        p.years_experience = read.years_experience;
    }
    p
}

#[cfg(test)]
mod tests {
    use super::*;

    const RESUME: &str = "Jane Tremblay\nSenior Product Manager\nToronto, ON | 416-555-0100 | jane@example.com\nhttps://www.linkedin.com/in/jane-t\nhttps://jane.dev\n\nSummary\nProduct leader with 10+ years of experience shipping payroll and scheduling tools.\n\nExperience\nSenior Product Manager, Maple Payroll\n2019 – present";

    #[test]
    fn a_resume_reads_like_the_web_reads_it() {
        let r = parse_resume(RESUME);
        assert_eq!(r.name.as_deref(), Some("Jane Tremblay"));
        assert_eq!(r.headline.as_deref(), Some("Senior Product Manager"));
        assert_eq!(r.email.as_deref(), Some("jane@example.com"));
        assert_eq!(r.phone.as_deref(), Some("416-555-0100"));
        assert_eq!(r.location.as_deref(), Some("Toronto, ON"));
        assert_eq!(
            r.linkedin.as_deref(),
            Some("https://www.linkedin.com/in/jane-t")
        );
        assert_eq!(r.website.as_deref(), Some("https://jane.dev"));
        assert_eq!(r.years_experience, Some(10));
        assert!(r.summary.unwrap().starts_with("Product leader"));
        assert_eq!(
            r.current_role.as_deref(),
            Some("Senior Product Manager, Maple Payroll")
        );
    }

    #[test]
    fn a_prefill_keeps_what_the_candidate_typed() {
        let typed = CareersProfile {
            name: "Jane T.".into(),
            headline: String::new(),
            resume_text: "old".into(),
            work_authorization: "unknown".into(),
            ..CareersProfile::default()
        };
        let p = prefill_profile(typed, parse_resume(RESUME));
        assert_eq!(p.name, "Jane T.");
        assert_eq!(p.headline, "Senior Product Manager");
        assert!(p.resume_text.starts_with("Jane Tremblay"));
    }

    #[test]
    fn only_a_resume_file_is_read() {
        assert!(matches!(
            resume_text("photo.png", b"x"),
            Err(crate::error::CoreError::InvalidCareers(c)) if c == "unsupported_file"
        ));
        assert!(matches!(
            resume_text("cv.pdf", b"not a pdf"),
            Err(crate::error::CoreError::InvalidCareers(c)) if c == "unreadable_file"
        ));
        assert_eq!(
            resume_text("cv.txt", b"Ada Lovelace\n").unwrap(),
            "Ada Lovelace\n"
        );
    }
}
