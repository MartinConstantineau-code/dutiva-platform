//! Dutiva HR's document exports (ADR-0020, decision 1), as the web's
//! export protection makes them (its `docs/EXPORT_PROTECTION.md`).
//!
//! - **A signed document as a PDF**: its current version as text, each
//!   signer's name, date and drawn signature, then the signing completion
//!   record; every page footed with who exported it, when, from which
//!   workspace and the export's id, and the id in the file's keywords. The
//!   copy is stored (`hr-document-exports`), listed (`hr_document_exports`),
//!   the document marked exported and the export written to its trail.
//!   Owners and admins only, online: the stored copy is the record.
//! - **A stored copy again**: a signed link, good for an hour.
//! - **The completion record** as text.
//! - **Any document as a PDF or a Word file** (the web's document studio):
//!   its current version as text, every page footed the same way, the id in
//!   the file's properties (and, in Word, an invisible run in the body).
//!   Anyone who may read documents; not stored (the trail is the record).
//!
//! Every export first passes the device's velocity guard (12 in five
//! minutes, 100 a day, over the device's own trail), then the server's
//! claim (`record-export`), whose refusal is final; a claim that cannot be
//! reached leaves the export to the device's decision with an id minted
//! here, as the web does.
//!
//! The PDF is drawn here: Helvetica in `WinAnsi` (Québec French passes; a
//! character it has no form for becomes `?`), Letter pages, the web's
//! layout and sizes. A signature arrives as a PNG and is laid on white.

use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::api::now_rfc3339;
use crate::error::{CoreError, Result};
use crate::hr_documents::HrDocBlock;
use crate::hr_work::HrCoreRef;
use crate::hr_work::{Kind, invalid};

const BUCKET: &str = "hr-document-exports";
const BURST_SECONDS: i64 = 300;
const BURST_LIMIT: usize = 12;
const DAILY_LIMIT: usize = 100;
const TRAIL_KEPT: usize = 300;

pub use dutiva_types::hr::HrExportFile;

/// A stored copy of an exported document.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrStoredExport {
    /// Its id.
    pub id: String,
    /// The version exported.
    pub version: u32,
    /// Its size in bytes, if recorded.
    pub size_bytes: Option<u64>,
    /// When (RFC 3339).
    pub created_at: Option<String>,
}

// ---------------------------------------------------------------- the stamp

const NOTICE_EN: &str = "Exported from Dutiva — {workspace} · {actor} · {ts} UTC · Export ID {id}.";
const NOTICE_FR: &str =
    "Exporté de Dutiva — {workspace} · {actor} · {ts} UTC · ID d’exportation {id}.";
const CONFIDENTIAL_EN: &str =
    "Confidential: for internal HR use only. This copy is traceable to the exporting account.";
const CONFIDENTIAL_FR: &str =
    "Confidentiel : réservé à l’usage RH interne. Cette copie est traçable au compte exportateur.";

/// `2026-07-30 18:04`, UTC.
fn stamp_time(at: OffsetDateTime) -> String {
    let at = at.to_offset(time::UtcOffset::UTC);
    format!(
        "{}-{:02}-{:02} {:02}:{:02}",
        at.year(),
        u8::from(at.month()),
        at.day(),
        at.hour(),
        at.minute()
    )
}

/// The identity line and the confidentiality line, in `lang`.
fn footer(workspace: &str, actor: &str, at: OffsetDateTime, id: &str, lang: &str) -> [String; 2] {
    let (notice, confidential) = if lang == "fr" {
        (NOTICE_FR, CONFIDENTIAL_FR)
    } else {
        (NOTICE_EN, CONFIDENTIAL_EN)
    };
    [
        notice
            .replace("{workspace}", workspace)
            .replace("{actor}", actor)
            .replace("{ts}", &stamp_time(at))
            .replace("{id}", id),
        confidential.to_owned(),
    ]
}

/// `dutiva-termination-letter-20260730.pdf`: accents folded, lowercase,
/// capped at 60.
fn file_name(title: &str, ext: &str, at: OffsetDateTime) -> String {
    let mut slug = String::new();
    for c in title.chars().flat_map(char::to_lowercase) {
        let folded = match c {
            'à' | 'â' | 'ä' | 'á' | 'ã' | 'å' => "a",
            'ç' => "c",
            'é' | 'è' | 'ê' | 'ë' => "e",
            'î' | 'ï' | 'í' | 'ì' => "i",
            'ô' | 'ö' | 'ó' | 'ò' | 'õ' => "o",
            'ù' | 'û' | 'ü' | 'ú' => "u",
            'ÿ' => "y",
            'œ' => "oe",
            'æ' => "ae",
            c if c.is_ascii_alphanumeric() => {
                slug.push(c);
                continue;
            }
            _ => "-",
        };
        slug.push_str(folded);
    }
    let mut out = String::new();
    for part in slug.split('-').filter(|p| !p.is_empty()) {
        if !out.is_empty() {
            out.push('-');
        }
        out.push_str(part);
    }
    let mut out: String = out.chars().take(60).collect();
    while out.ends_with('-') {
        out.pop();
    }
    if out.is_empty() {
        out = "document".into();
    }
    let at = at.to_offset(time::UtcOffset::UTC);
    format!(
        "dutiva-{out}-{}{:02}{:02}.{ext}",
        at.year(),
        u8::from(at.month()),
        at.day()
    )
}

fn sha256_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .fold(String::new(), |mut s, b| {
            use std::fmt::Write as _;
            let _ = write!(s, "{b:02x}");
            s
        })
}

// ------------------------------------------------------------ the document

fn joined(b: &HrDocBlock) -> String {
    b.segments.iter().map(|s| s.text.as_str()).collect()
}

/// The web's `splitProseParagraphs`.
fn prose(text: &str) -> Vec<String> {
    let t = text.trim();
    if t.is_empty() {
        return Vec::new();
    }
    let doubles: Vec<String> = t
        .split("\n\n")
        .map(|p| p.trim_matches('\n'))
        .filter(|p| !p.trim().is_empty())
        .map(str::to_owned)
        .collect();
    if doubles.len() > 1 {
        return doubles;
    }
    let singles: Vec<&str> = t.split('\n').filter(|l| !l.trim().is_empty()).collect();
    if singles.len() > 1 && !singles.iter().any(|l| l.starts_with("* ")) {
        return singles.into_iter().map(str::to_owned).collect();
    }
    vec![t.to_owned()]
}

/// A signer as the export reads them.
#[derive(Debug, Clone, Default)]
pub(crate) struct SignedBy {
    pub(crate) order: u32,
    pub(crate) name: String,
    pub(crate) email: String,
    pub(crate) signed: bool,
    pub(crate) signed_at: Option<String>,
    pub(crate) signed_name: Option<String>,
    pub(crate) image: Option<String>,
}

/// The document as paragraphs, and where each signature image goes (the
/// web's `blocksToPlainTextExport`).
pub(crate) fn paragraphs(
    blocks: &[HrDocBlock],
    signers: &[SignedBy],
    lang: &str,
) -> (Vec<String>, Vec<(usize, String)>) {
    let mut out: Vec<String> = Vec::new();
    let mut images = Vec::new();
    let prefix = |b: &HrDocBlock| {
        let heading = b.heading.clone().unwrap_or_default();
        b.n.map_or(heading.clone(), |n| format!("{n}. {heading}"))
    };
    for b in blocks {
        match b.kind.as_str() {
            "letterhead" => {
                let parts: Vec<String> = [joined(b), b.date.clone().unwrap_or_default()]
                    .into_iter()
                    .filter(|p| !p.trim().is_empty())
                    .collect();
                if !parts.is_empty() {
                    out.push(parts.join("\n\n"));
                }
            }
            "clause" => {
                let parts = prose(&joined(b));
                let Some(first) = parts.first() else { continue };
                let p = prefix(b);
                out.push(if p.is_empty() {
                    first.clone()
                } else {
                    format!("{p}\n{first}")
                });
                out.extend(parts.into_iter().skip(1));
            }
            "fill" => {
                let ruled = vec!["_".repeat(32); b.lines.unwrap_or(3) as usize].join("\n");
                let parts: Vec<String> = [prefix(b), joined(b), ruled]
                    .into_iter()
                    .filter(|p| !p.is_empty())
                    .collect();
                out.push(parts.join("\n"));
            }
            "note" => {
                let label = match (b.tone.as_deref(), lang) {
                    (Some("risk"), "fr") => "Avis",
                    (Some("risk"), _) => "Notice",
                    _ => "Note",
                };
                let parts = prose(&joined(b));
                let Some(first) = parts.first() else { continue };
                out.push(format!("{label}: {first}"));
                out.extend(parts.into_iter().skip(1));
            }
            "sig" => {
                for (i, role) in b.roles.iter().enumerate() {
                    let n = u32::try_from(i + 1).unwrap_or(u32::MAX);
                    let who = signers
                        .iter()
                        .find(|s| s.order == n)
                        .or_else(|| signers.get(i));
                    match who {
                        Some(s) if s.signed => {
                            let day = s
                                .signed_at
                                .as_deref()
                                .and_then(|d| d.get(..10))
                                .unwrap_or_default();
                            out.push(format!(
                                "{role}\n{}\n{day}",
                                s.signed_name.clone().unwrap_or_else(|| s.name.clone())
                            ));
                            if let Some(img) =
                                s.image.as_ref().filter(|i| i.starts_with("data:image/png"))
                            {
                                images.push((out.len() - 1, img.clone()));
                            }
                        }
                        _ => out.push(format!("{role}\n_________________________")),
                    }
                }
            }
            _ => out.extend(prose(&joined(b))),
        }
    }
    (out, images)
}

/// The envelope a completion record attests.
#[derive(Debug, Clone, Default)]
pub(crate) struct Envelope {
    pub(crate) reference: String,
    pub(crate) title: String,
    pub(crate) id: String,
    pub(crate) provider: String,
    pub(crate) content_hash: Option<String>,
}

/// The web's `completionRecordText`; `None` until someone signed.
pub(crate) fn completion_record(e: &Envelope, signers: &[SignedBy], lang: &str) -> Option<String> {
    let mut signed: Vec<&SignedBy> = signers
        .iter()
        .filter(|s| s.signed && s.signed_at.is_some())
        .collect();
    let completed = signed.iter().filter_map(|s| s.signed_at.clone()).max()?;
    signed.sort_by_key(|s| s.order);
    let fr = lang == "fr";
    let mut lines: Vec<String> = if fr {
        vec![
            "Dutiva — registre de complétion de signature".into(),
            format!("Référence : {}", e.reference),
            format!("Document : {}", e.title),
            format!("Enveloppe : {}", e.id),
            format!("Fournisseur : {}", e.provider),
        ]
    } else {
        vec![
            "Dutiva — signature completion record".into(),
            format!("Reference: {}", e.reference),
            format!("Document: {}", e.title),
            format!("Envelope: {}", e.id),
            format!("Provider: {}", e.provider),
        ]
    };
    if let Some(h) = &e.content_hash {
        lines.push(if fr {
            format!("Empreinte du contenu : {h}")
        } else {
            format!("Content fingerprint: {h}")
        });
    }
    lines.push(if fr {
        format!("Complété le : {completed}")
    } else {
        format!("Completed: {completed}")
    });
    lines.push(String::new());
    lines.push(if fr { "Signataires :" } else { "Signers:" }.into());
    for s in &signed {
        lines.push(format!(
            "{}. {} <{}> — {}",
            s.order,
            s.signed_name.as_ref().unwrap_or(&s.name),
            s.email,
            s.signed_at.clone().unwrap_or_default()
        ));
    }
    lines.push(String::new());
    lines.push(if fr {
        "Ce registre atteste des signatures capturées dans Dutiva. Il ne constitue pas un avis juridique sur la validité d’une signature électronique dans votre contexte.".into()
    } else {
        "This record attests to signatures captured in Dutiva. It is not legal advice on whether an electronic signature is sufficient for your circumstances.".into()
    });
    // The web drops empty lines when it joins them (`filter(Boolean)`).
    Some(
        lines
            .into_iter()
            .filter(|l| !l.is_empty())
            .collect::<Vec<_>>()
            .join("\n"),
    )
}

// ------------------------------------------------------------------ the PDF

const PAGE_W: f64 = 612.0;
const PAGE_H: f64 = 792.0;
const MARGIN_X: f64 = 56.0;
const BODY_TOP: f64 = 716.0;
const BODY_BOTTOM: f64 = 84.0;
const TITLE_SIZE: f64 = 13.0;
const BODY_SIZE: f64 = 10.5;
const LEADING: f64 = 15.5;
const FOOTER_SIZE: f64 = 6.5;
const BODY_WRAP: usize = 95;
const TITLE_WRAP: usize = 69;
const SIG_W: f64 = 180.0;
const SIG_H: f64 = 48.0;

/// The web's `wrapLine`: words to `width` characters, a longer word cut.
fn wrap(line: &str, width: usize) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    for word in line.split(' ') {
        let mut word: Vec<char> = word.chars().collect();
        while word.len() > width {
            if !current.is_empty() {
                out.push(std::mem::take(&mut current));
            }
            out.push(word[..width].iter().collect());
            word.drain(..width);
        }
        let word: String = word.into_iter().collect();
        if current.is_empty() {
            current = word;
        } else if current.chars().count() + 1 + word.chars().count() <= width {
            current.push(' ');
            current.push_str(&word);
        } else {
            out.push(std::mem::replace(&mut current, word));
        }
    }
    if !current.is_empty() {
        out.push(current);
    }
    if out.is_empty() {
        out.push(String::new());
    }
    out
}

/// Text as a PDF literal string in `WinAnsi`.
fn pdf_text(text: &str) -> Vec<u8> {
    let mut out = vec![b'('];
    for c in text.chars() {
        let byte: u8 = match c {
            '\u{200b}' | '\u{200c}' | '\u{200d}' | '\u{2060}' => continue,
            '\t' => {
                out.extend_from_slice(b"  ");
                continue;
            }
            '\\' | '(' | ')' => {
                out.push(b'\\');
                c as u8
            }
            ' '..='~' => c as u8,
            '\u{a0}'..='\u{ff}' => u8::try_from(u32::from(c)).unwrap_or(b'?'),
            '€' => 0x80,
            '‚' => 0x82,
            '„' => 0x84,
            '…' => 0x85,
            '†' => 0x86,
            '‡' => 0x87,
            '‰' => 0x89,
            '‹' => 0x8b,
            'Œ' => 0x8c,
            '‘' => 0x91,
            '’' => 0x92,
            '“' => 0x93,
            '”' => 0x94,
            '•' => 0x95,
            '–' => 0x96,
            '—' => 0x97,
            '˜' => 0x98,
            '™' => 0x99,
            '›' => 0x9b,
            'œ' => 0x9c,
            'Ÿ' => 0x9f,
            _ => b'?',
        };
        out.push(byte);
    }
    out.push(b')');
    out
}

fn num(x: f64) -> String {
    let s = format!("{x:.2}");
    s.trim_end_matches('0').trim_end_matches('.').to_owned()
}

/// A signature: width, height and its RGB samples zlib-compressed, laid on
/// white.
struct Image {
    w: u32,
    h: u32,
    data: Vec<u8>,
}

fn base64(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(text.len() * 3 / 4);
    let (mut acc, mut bits) = (0u32, 0u32);
    for c in text.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            b'=' | b'\n' | b'\r' | b' ' => continue,
            _ => return None,
        };
        acc = (acc << 6) | u32::from(v);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push(u8::try_from((acc >> bits) & 0xff).unwrap_or(0));
        }
    }
    Some(out)
}

fn signature_image(data_url: &str) -> Option<Image> {
    let bytes = base64(data_url.split_once(',')?.1)?;
    let mut decoder = png::Decoder::new(std::io::Cursor::new(bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().ok()?;
    /* A compressed solid-color PNG of a few kilobytes can otherwise decode
    to gigabytes before the first page is drawn. A signature is a small
    ink mark; refuse absurd dimensions before allocating its pixels. */
    let (w, h) = (reader.info().width, reader.info().height);
    if w == 0 || h == 0 || w > 4096 || h > 4096 || u64::from(w) * u64::from(h) > 4_000_000 {
        return None;
    }
    let mut buf = vec![0; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buf).ok()?;
    let px = info.width as usize * info.height as usize;
    let mut rgb = Vec::with_capacity(px * 3);
    let over = |c: u8, a: u8| {
        let (c, a) = (u16::from(c), u16::from(a));
        u8::try_from((c * a + 255 * (255 - a) + 127) / 255).unwrap_or(255)
    };
    let src = &buf[..info.buffer_size()];
    match info.color_type {
        png::ColorType::Rgba => src
            .as_chunks::<4>()
            .0
            .iter()
            .for_each(|p| rgb.extend([over(p[0], p[3]), over(p[1], p[3]), over(p[2], p[3])])),
        png::ColorType::Rgb => rgb.extend_from_slice(src),
        png::ColorType::GrayscaleAlpha => src.as_chunks::<2>().0.iter().for_each(|p| {
            let g = over(p[0], p[1]);
            rgb.extend([g, g, g]);
        }),
        png::ColorType::Grayscale => src.iter().for_each(|g| rgb.extend([*g, *g, *g])),
        png::ColorType::Indexed => return None,
    }
    Some(Image {
        w: info.width,
        h: info.height,
        data: miniz_oxide::deflate::compress_to_vec_zlib(&rgb, 6),
    })
}

/// What a PDF says about itself.
pub(crate) struct PdfInfo<'a> {
    pub(crate) title: &'a str,
    pub(crate) author: &'a str,
    pub(crate) workspace: &'a str,
    pub(crate) export_id: &'a str,
    pub(crate) at: OffsetDateTime,
}

enum Line {
    Title(String),
    Text(String, f64),
    Image(usize, f64),
}

/// The web's `buildSignedDocumentPdf`, drawn here.
#[allow(clippy::too_many_lines)] // One layout, page by page, read best whole.
pub(crate) fn signed_pdf(
    info: &PdfInfo<'_>,
    paragraphs: &[String],
    images: &[(usize, String)],
    footer: &[String; 2],
) -> Vec<u8> {
    let decoded: Vec<Option<Image>> = images.iter().map(|(_, d)| signature_image(d)).collect();
    // Characters a line holds at Helvetica's mean advance, as the web
    // reckons them: (612 − 112) / (10.5 × 0.5) and / (13 × 0.55).
    let (body_wrap, title_wrap) = (BODY_WRAP, TITLE_WRAP);
    let mut lines = Vec::new();
    for t in wrap(info.title, title_wrap) {
        lines.push(Line::Title(t));
    }
    for (i, p) in paragraphs.iter().enumerate() {
        let mut first = true;
        for raw in p.split('\n') {
            for w in wrap(raw, body_wrap) {
                lines.push(Line::Text(w, if first { LEADING * 0.75 } else { 0.0 }));
                first = false;
            }
        }
        if let Some(k) = images.iter().position(|(after, _)| *after == i)
            && decoded[k].is_some()
        {
            lines.push(Line::Image(k, LEADING * 0.35));
        }
    }

    let foot = |page: &mut Vec<u8>| {
        for (line, y) in footer.iter().zip([40.0, 31.0]) {
            page.extend_from_slice(
                format!(
                    "0.45 0.47 0.51 rg BT /F1 {} Tf {} {} Td ",
                    num(FOOTER_SIZE),
                    num(MARGIN_X),
                    num(y)
                )
                .as_bytes(),
            );
            page.extend(pdf_text(line));
            page.extend_from_slice(b" Tj ET\n");
        }
    };
    let mut pages: Vec<Vec<u8>> = Vec::new();
    let mut page = Vec::new();
    let mut y = BODY_TOP;
    for line in &lines {
        match line {
            Line::Image(k, gap) => {
                let Some(img) = &decoded[*k] else { continue };
                let (w, h) = (f64::from(img.w), f64::from(img.h));
                let scale = (SIG_W / w).min(SIG_H / h).min(1.0);
                let dh = h * scale;
                y -= gap;
                if y - dh < BODY_BOTTOM {
                    foot(&mut page);
                    pages.push(std::mem::take(&mut page));
                    y = BODY_TOP;
                }
                page.extend_from_slice(
                    format!(
                        "q {} 0 0 {} {} {} cm /Im{k} Do Q\n",
                        num(w * scale),
                        num(dh),
                        num(MARGIN_X),
                        num(y - dh)
                    )
                    .as_bytes(),
                );
                y -= dh + LEADING * 0.5;
            }
            Line::Title(text) | Line::Text(text, _) => {
                let title = matches!(line, Line::Title(_));
                let (size, gap, step) = match line {
                    Line::Text(_, gap) => (BODY_SIZE, *gap, LEADING),
                    _ => (TITLE_SIZE, 0.0, TITLE_SIZE + 6.0),
                };
                y -= gap;
                if y - step < BODY_BOTTOM {
                    foot(&mut page);
                    pages.push(std::mem::take(&mut page));
                    y = BODY_TOP;
                }
                page.extend_from_slice(
                    format!(
                        "0 0 0 rg BT /{} {} Tf {} {} Td ",
                        if title { "F2" } else { "F1" },
                        num(size),
                        num(MARGIN_X),
                        num(y - size)
                    )
                    .as_bytes(),
                );
                page.extend(pdf_text(text));
                page.extend_from_slice(b" Tj ET\n");
                y -= step;
            }
        }
    }
    foot(&mut page);
    pages.push(page);

    // Objects: 1 catalog, 2 pages, 3 and 4 the fonts, 5 the info, then the
    // images, then each page and its content.
    let mut objects: Vec<Vec<u8>> = Vec::new();
    let first_image = 6;
    let first_page = first_image + decoded.len();
    let kids: Vec<String> = (0..pages.len())
        .map(|i| format!("{} 0 R", first_page + i * 2))
        .collect();
    objects.push(b"<< /Type /Catalog /Pages 2 0 R >>".to_vec());
    objects.push(
        format!(
            "<< /Type /Pages /Kids [{}] /Count {} >>",
            kids.join(" "),
            pages.len()
        )
        .into_bytes(),
    );
    objects.push(
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"
            .to_vec(),
    );
    objects.push(
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"
            .to_vec(),
    );
    let at = info.at.to_offset(time::UtcOffset::UTC);
    let date = format!(
        "D:{}{:02}{:02}{:02}{:02}{:02}Z",
        at.year(),
        u8::from(at.month()),
        at.day(),
        at.hour(),
        at.minute(),
        at.second()
    );
    let mut meta = b"<< /Title ".to_vec();
    meta.extend(pdf_text(info.title));
    meta.extend_from_slice(b" /Author ");
    meta.extend(pdf_text(info.author));
    meta.extend_from_slice(b" /Subject ");
    meta.extend(pdf_text(info.workspace));
    meta.extend_from_slice(b" /Keywords ");
    meta.extend(pdf_text(&format!("dutiva-export-id:{}", info.export_id)));
    meta.extend_from_slice(
        format!(" /Producer (Dutiva export protection) /CreationDate ({date}) >>").as_bytes(),
    );
    objects.push(meta);
    for img in &decoded {
        let mut o = Vec::new();
        if let Some(img) = img {
            o.extend_from_slice(
                format!(
                    "<< /Type /XObject /Subtype /Image /Width {} /Height {} /ColorSpace /DeviceRGB \
                     /BitsPerComponent 8 /Filter /FlateDecode /Length {} >>\nstream\n",
                    img.w,
                    img.h,
                    img.data.len()
                )
                .as_bytes(),
            );
            o.extend_from_slice(&img.data);
            o.extend_from_slice(b"\nendstream");
        } else {
            o.extend_from_slice(b"null");
        }
        objects.push(o);
    }
    let xobjects = decoded
        .iter()
        .enumerate()
        .filter(|(_, d)| d.is_some())
        .fold(String::new(), |mut s, (k, _)| {
            use std::fmt::Write as _;
            let _ = write!(s, "/Im{k} {} 0 R ", first_image + k);
            s
        });
    for (i, content) in pages.iter().enumerate() {
        let packed = miniz_oxide::deflate::compress_to_vec_zlib(content, 6);
        objects.push(
            format!(
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {} {}] /Resources << /Font << /F1 3 0 R \
                 /F2 4 0 R >> /XObject << {xobjects}>> >> /Contents {} 0 R >>",
                num(PAGE_W),
                num(PAGE_H),
                first_page + i * 2 + 1
            )
            .into_bytes(),
        );
        let mut c = format!(
            "<< /Length {} /Filter /FlateDecode >>\nstream\n",
            packed.len()
        )
        .into_bytes();
        c.extend_from_slice(&packed);
        c.extend_from_slice(b"\nendstream");
        objects.push(c);
    }

    let mut out = b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n".to_vec();
    let mut offsets = Vec::with_capacity(objects.len());
    for (i, o) in objects.iter().enumerate() {
        offsets.push(out.len());
        out.extend_from_slice(format!("{} 0 obj\n", i + 1).as_bytes());
        out.extend_from_slice(o);
        out.extend_from_slice(b"\nendobj\n");
    }
    let xref = out.len();
    out.extend_from_slice(
        format!("xref\n0 {}\n0000000000 65535 f \n", objects.len() + 1).as_bytes(),
    );
    for o in offsets {
        out.extend_from_slice(format!("{o:010} 00000 n \n").as_bytes());
    }
    out.extend_from_slice(
        format!(
            "trailer\n<< /Size {} /Root 1 0 R /Info 5 0 R >>\nstartxref\n{xref}\n%%EOF\n",
            objects.len() + 1
        )
        .as_bytes(),
    );
    out
}

// ------------------------------------------------------------------ the core

fn st(v: &Value, key: &str) -> Option<String> {
    v.get(key)
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl HrCoreRef<'_> {
    /// The device's velocity guard over its own trail: `export_limit`
    /// when 12 exports in five minutes or 100 in a day have left it.
    fn export_guard(&self, org: &str) -> Result<()> {
        let now = OffsetDateTime::now_utc();
        let ats: Vec<OffsetDateTime> = self
            .db()
            .records(Kind::ExportTrail, org)?
            .into_iter()
            .filter_map(|(v, _)| OffsetDateTime::parse(v["at"].as_str()?, &Rfc3339).ok())
            .collect();
        for (seconds, limit) in [(BURST_SECONDS, BURST_LIMIT), (24 * 3600, DAILY_LIMIT)] {
            let since = now - time::Duration::seconds(seconds);
            if ats.iter().filter(|t| **t >= since && **t <= now).count() >= limit {
                return Err(invalid("export_limit"));
            }
        }
        Ok(())
    }

    /// The guard, then the server's claim: the export's id and whether the
    /// server recorded it.
    fn claim_export(
        &self,
        org: &str,
        kind: &str,
        title: &str,
        content: &str,
        lang: &str,
    ) -> Result<(String, bool)> {
        self.export_guard(org)?;
        let body = json!({
            "surface": "doclib", "kind": kind,
            "title": title.chars().take(200).collect::<String>(),
            "content_sha256": sha256_hex(content.as_bytes()),
            "content_chars": content.chars().count(), "lang": lang,
        });
        let claimed = self.fresh_session().and_then(|mut session| {
            self.once(&mut session, |t| {
                self.remote.call_function(t, "record-export", &body)
            })
        });
        let (id, recorded) = match claimed {
            Err(CoreError::Rejected(code)) if code == "rate_limited" || code == "export_limit" => {
                return Err(invalid("export_limit"));
            }
            Ok(answer) => match st(&answer, "export_id") {
                Some(id) => (id, true),
                None => (Uuid::new_v4().to_string(), false),
            },
            // Unreachable or refused for another reason: the device decides.
            Err(_) => (Uuid::new_v4().to_string(), false),
        };
        let trail = json!({
            "id": id, "surface": "doclib", "kind": kind,
            "title": title.chars().take(120).collect::<String>(),
            "content_sha256": sha256_hex(content.as_bytes()),
            "content_chars": content.chars().count(), "lang": lang,
            "actor": self.export_actor(), "at": now_rfc3339(), "recorded_remotely": recorded,
        });
        self.db().put_quiet(Kind::ExportTrail, org, &id, &trail)?;
        let mut kept: Vec<(String, String)> = self
            .db()
            .records(Kind::ExportTrail, org)?
            .into_iter()
            .filter_map(|(v, _)| Some((st(&v, "at")?, st(&v, "id")?)))
            .collect();
        kept.sort_by(|a, b| b.0.cmp(&a.0));
        for (_, old) in kept.into_iter().skip(TRAIL_KEPT) {
            self.db().forget_record(Kind::ExportTrail, &old)?;
        }
        Ok((id, recorded))
    }

    #[cfg(test)]
    pub(crate) fn claim_export_for_test(&self, org: &str) -> Result<(String, bool)> {
        self.claim_export(org, "pdf", "T", "c", "en")
    }

    /// One call, renewing the session once if it had lapsed.
    fn once<T>(
        &self,
        session: &mut crate::remote::Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    fn export_actor(&self) -> String {
        self.signed_in_email()
            .ok()
            .flatten()
            .unwrap_or_else(|| "Admin".into())
    }

    /// The document's signers and envelope, from the device's copy.
    fn signed_parts(&self, org: &str, id: &str) -> Result<(Vec<SignedBy>, Option<Value>)> {
        let mut signers: Vec<SignedBy> = self
            .db()
            .records(Kind::DocRecipient, org)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v["document_id"].as_str() == Some(id))
            .map(|v| SignedBy {
                order: v["signing_order"]
                    .as_u64()
                    .and_then(|n| u32::try_from(n).ok())
                    .unwrap_or(1),
                name: st(&v, "name").unwrap_or_default(),
                email: st(&v, "email").unwrap_or_default(),
                signed: v["status"].as_str() == Some("signed"),
                signed_at: st(&v, "signed_at"),
                signed_name: st(&v, "signed_name"),
                image: st(&v, "signature_image"),
            })
            .collect();
        signers.sort_by_key(|s| s.order);
        let envelope = self
            .db()
            .records(Kind::DocSignature, org)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v["document_id"].as_str() == Some(id))
            .max_by(|a, b| st(a, "sent_at").cmp(&st(b, "sent_at")));
        Ok((signers, envelope))
    }

    /// A signed document as a watermarked PDF (online; owners and admins):
    /// the copy stored, listed and the export on the document's trail.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_signed`, `export_limit`,
    /// `not_allowed`); `Offline`, `SignedOut`, `Rejected`.
    pub(crate) fn hr_export_document_pdf(&self, id: &str, lang: &str) -> Result<HrExportFile> {
        let m = self.hr_writer(Kind::Document)?;
        let org = m.organization_id.clone();
        let detail = self.hr_document(id, lang)?;
        let doc = &detail.document;
        if doc.signature_status != "signed" {
            return Err(invalid("not_signed"));
        }
        let (signers, envelope) = self.signed_parts(&org, id)?;
        let envelope = envelope.ok_or_else(|| invalid("not_signed"))?;
        let doc_lang = doc.language.as_str();
        let (mut paras, images) = paragraphs(&detail.blocks, &signers, doc_lang);
        let record = completion_record(
            &Envelope {
                reference: doc.reference.clone(),
                title: doc.title.clone(),
                id: st(&envelope, "external_envelope_id").unwrap_or_default(),
                provider: st(&envelope, "provider").unwrap_or_default(),
                content_hash: st(&envelope, "content_hash"),
            },
            &signers,
            doc_lang,
        );
        if let Some(r) = record {
            paras.extend(r.split("\n\n").map(str::to_owned));
        }
        let content = std::iter::once(doc.title.clone())
            .chain(paras.iter().cloned())
            .collect::<Vec<_>>()
            .join("\n\n");
        let (export_id, recorded) = self.claim_export(&org, "pdf", &doc.title, &content, lang)?;
        let at = OffsetDateTime::now_utc();
        let actor = self.export_actor();
        let lines = footer(&m.organization_name, &actor, at, &export_id, lang);
        let bytes = signed_pdf(
            &PdfInfo {
                title: &doc.title,
                author: &actor,
                workspace: &m.organization_name,
                export_id: &export_id,
                at,
            },
            &paras,
            &images,
            &lines,
        );
        let path = format!("{org}/{id}/{export_id}.pdf");
        let sha = sha256_hex(&bytes);
        let mut session = self.fresh_session()?;
        let refused = |r: Option<String>| r.map_or(Ok(()), |c| Err(CoreError::Rejected(c)));
        refused(self.with_renewal(&mut session, |t| {
            self.remote
                .upload_object(t, BUCKET, &path, "application/pdf", &bytes)
        })?)?;
        let row_id = Uuid::new_v4().to_string();
        let row = json!({
            "id": row_id, "organization_id": org, "document_id": id,
            "version_number": doc.current_version, "format": "pdf",
            "export_event_id": if recorded { Value::String(export_id.clone()) } else { Value::Null },
            "storage_path": path, "file_sha256": sha, "size_bytes": bytes.len(),
            "content_type": "application/pdf", "created_at": now_rfc3339(),
        });
        refused(self.with_renewal(&mut session, |t| {
            self.remote
                .insert_member_row(t, "hr_document_exports", &row)
        })?)?;
        let doc_path =
            format!("/rest/v1/hr_generated_documents?id=eq.{id}&organization_id=eq.{org}");
        let fields = json!({ "status": "exported", "updated_at": now_rfc3339() });
        refused(self.with_renewal(&mut session, |t| {
            self.remote.patch_rows(t, &doc_path, &fields)
        })?)?;
        let audit = json!({
            "organization_id": org, "document_id": id, "event_type": "document_exported",
            "actor_label": actor, "meta": format!("PDF · {} · stored", &export_id[..8.min(export_id.len())]),
        });
        refused(self.with_renewal(&mut session, |t| {
            self.remote
                .insert_member_row(t, "hr_document_audit_events", &audit)
        })?)?;
        // The device's copy follows at once; the next sync brings the rest.
        self.db().put_quiet(Kind::DocExport, &org, &row_id, &row)?;
        // Read, then write: the store's lock is not held across the two.
        let current = self
            .db()
            .records(Kind::Document, &org)?
            .into_iter()
            .find(|(v, _)| v["id"].as_str() == Some(id));
        if let Some((mut body, _)) = current {
            body["status"] = json!("exported");
            self.db().put_quiet(Kind::Document, &org, id, &body)?;
        }
        Ok(HrExportFile {
            name: file_name(&doc.title, "pdf", at),
            mime: "application/pdf".into(),
            bytes,
            export_id,
        })
    }

    /// Any document's current version as a watermarked PDF or Word file
    /// (online for the claim; the device decides when it cannot reach it):
    /// the web's document studio export. Not stored.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `bad_param` for a format other than `pdf`
    /// or `docx`, `export_limit`, `not_allowed`).
    pub(crate) fn hr_export_document(
        &self,
        id: &str,
        lang: &str,
        format: &str,
    ) -> Result<HrExportFile> {
        let kind = match format {
            "pdf" => "pdf",
            "docx" => "word",
            _ => return Err(invalid("bad_param")),
        };
        let m = self
            .hr_reader(Kind::Document)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let org = m.organization_id.clone();
        let detail = self.hr_document(id, lang)?;
        let doc = &detail.document;
        let (paras, _) = paragraphs(&detail.blocks, &[], doc.language.as_str());
        let content = std::iter::once(doc.title.clone())
            .chain(paras.iter().cloned())
            .collect::<Vec<_>>()
            .join(
                "

",
            );
        let (export_id, _) = self.claim_export(&org, kind, &doc.title, &content, lang)?;
        let at = OffsetDateTime::now_utc();
        let actor = self.export_actor();
        let lines = footer(&m.organization_name, &actor, at, &export_id, lang);
        let (bytes, mime) = if format == "pdf" {
            let info = PdfInfo {
                title: &doc.title,
                author: &actor,
                workspace: &m.organization_name,
                export_id: &export_id,
                at,
            };
            (signed_pdf(&info, &paras, &[], &lines), "application/pdf")
        } else {
            let info = crate::hr_docx::DocxInfo {
                title: &doc.title,
                author: &actor,
                workspace: &m.organization_name,
                export_id: &export_id,
                lang,
                at,
            };
            (
                crate::hr_docx::docx(&info, &paras, &lines),
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            )
        };
        Ok(HrExportFile {
            name: file_name(&doc.title, format, at),
            mime: mime.into(),
            bytes,
            export_id,
        })
    }

    /// A document's stored copies, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn hr_document_exports(&self, id: &str) -> Result<Vec<HrStoredExport>> {
        let Some(m) = self.hr_reader(Kind::DocExport)? else {
            return Ok(Vec::new());
        };
        let mut out: Vec<HrStoredExport> = self
            .db()
            .records(Kind::DocExport, &m.organization_id)?
            .into_iter()
            .map(|(v, _)| v)
            .filter(|v| v["document_id"].as_str() == Some(id) && st(v, "storage_path").is_some())
            .map(|v| HrStoredExport {
                id: st(&v, "id").unwrap_or_default(),
                version: v["version_number"]
                    .as_u64()
                    .and_then(|n| u32::try_from(n).ok())
                    .unwrap_or(1),
                size_bytes: v["size_bytes"].as_u64(),
                created_at: st(&v, "created_at"),
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// A signed link to a stored copy, good for an hour (online), after
    /// the guard and the server's claim.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `export_limit`); `Offline`, `SignedOut`,
    /// `Rejected`.
    pub(crate) fn hr_stored_export_link(&self, export_id: &str, lang: &str) -> Result<String> {
        let m = self
            .hr_reader(Kind::DocExport)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let org = m.organization_id.clone();
        let row = self
            .db()
            .records(Kind::DocExport, &org)?
            .into_iter()
            .map(|(v, _)| v)
            .find(|v| v["id"].as_str() == Some(export_id))
            .ok_or_else(|| invalid("not_found"))?;
        let path = st(&row, "storage_path").ok_or_else(|| invalid("not_found"))?;
        let doc = st(&row, "document_id").unwrap_or_default();
        let title = self
            .hr_document(&doc, lang)
            .map_or_else(|_| String::new(), |d| d.document.title);
        let content = st(&row, "file_sha256").unwrap_or_else(|| path.clone());
        self.claim_export(&org, "pdf", &title, &content, lang)?;
        let mut session = self.fresh_session()?;
        self.once(&mut session, |t| {
            self.remote.sign_object(t, BUCKET, &path, 3600)
        })
    }

    /// A signed document's completion record as text, after the guard and
    /// the server's claim.
    ///
    /// # Errors
    /// `InvalidHr` (`not_found`, `not_signed`, `export_limit`).
    pub(crate) fn hr_completion_record(&self, id: &str, lang: &str) -> Result<HrExportFile> {
        let m = self
            .hr_reader(Kind::Document)?
            .ok_or_else(|| invalid("not_allowed"))?;
        let org = m.organization_id.clone();
        let detail = self.hr_document(id, lang)?;
        let (signers, envelope) = self.signed_parts(&org, id)?;
        let envelope = envelope.ok_or_else(|| invalid("not_signed"))?;
        let text = completion_record(
            &Envelope {
                reference: detail.document.reference.clone(),
                title: detail.document.title.clone(),
                id: st(&envelope, "external_envelope_id").unwrap_or_default(),
                provider: st(&envelope, "provider").unwrap_or_default(),
                content_hash: st(&envelope, "content_hash"),
            },
            &signers,
            lang,
        )
        .ok_or_else(|| invalid("not_signed"))?;
        let (export_id, _) =
            self.claim_export(&org, "text", &detail.document.title, &text, lang)?;
        Ok(HrExportFile {
            name: format!("{}-completion.txt", detail.document.reference),
            mime: "text/plain".into(),
            bytes: text.into_bytes(),
            export_id,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hr_documents::HrSegment;

    fn block(kind: &str, text: &str) -> HrDocBlock {
        HrDocBlock {
            kind: kind.into(),
            lang: "en".into(),
            n: None,
            heading: None,
            segments: vec![HrSegment {
                kind: "text".into(),
                text: text.into(),
            }],
            date: None,
            roles: Vec::new(),
            tone: None,
            lines: None,
            align: None,
        }
    }

    #[test]
    fn the_stamp_and_the_name_read_as_the_webs() {
        let at = OffsetDateTime::parse("2026-07-30T18:04:59Z", &Rfc3339).unwrap();
        let [who, conf] = footer("Maple", "o@maple.ca", at, "abc", "fr");
        assert_eq!(
            who,
            "Exporté de Dutiva — Maple · o@maple.ca · 2026-07-30 18:04 UTC · ID d’exportation abc."
        );
        assert!(conf.starts_with("Confidentiel"));
        assert_eq!(
            file_name("Lettre de cessation d’emploi — Élise", "pdf", at),
            "dutiva-lettre-de-cessation-d-emploi-elise-20260730.pdf"
        );
        assert_eq!(file_name("—", "txt", at), "dutiva-document-20260730.txt");
    }

    #[test]
    fn wrapping_and_winansi_match_the_web() {
        assert_eq!(wrap("aaa bbb ccc", 7), ["aaa bbb", "ccc"]);
        assert_eq!(wrap("abcdefghij", 4), ["abcd", "efgh", "ij"]);
        assert_eq!(wrap("", 10), [""]);
        assert_eq!(
            pdf_text("é (1) — ok\u{200b}✓"),
            b"(\xe9 \\(1\\) \x97 ok?)".to_vec()
        );
    }

    #[test]
    fn blocks_become_paragraphs_with_signatures_where_they_were_signed() {
        let mut clause = block("clause", "First part\n\nSecond part");
        clause.n = Some(2);
        clause.heading = Some("Pay".into());
        let mut sig = block("sig", "");
        sig.roles = vec!["Employer".into(), "Employee".into()];
        let mut note = block("note", "Check the date.");
        note.tone = Some("risk".into());
        let signers = vec![SignedBy {
            order: 1,
            name: "Ada".into(),
            signed: true,
            signed_at: Some("2026-11-20T15:00:00Z".into()),
            signed_name: Some("Ada Lovelace".into()),
            image: Some("data:image/png;base64,AAAA".into()),
            ..SignedBy::default()
        }];
        let (p, images) = paragraphs(&[clause, note, sig], &signers, "fr");
        assert_eq!(
            p,
            [
                "2. Pay\nFirst part",
                "Second part",
                "Avis: Check the date.",
                "Employer\nAda Lovelace\n2026-11-20",
                "Employee\n_________________________",
            ]
        );
        assert_eq!(images, [(3, "data:image/png;base64,AAAA".to_owned())]);
    }

    #[test]
    fn a_completion_record_lists_who_signed_and_its_hedge() {
        let signers = vec![
            SignedBy {
                order: 2,
                name: "Bo".into(),
                email: "bo@x.ca".into(),
                signed: true,
                signed_at: Some("2026-11-21T10:00:00Z".into()),
                ..SignedBy::default()
            },
            SignedBy {
                order: 1,
                name: "Ada".into(),
                email: "ada@x.ca".into(),
                signed: true,
                signed_at: Some("2026-11-20T10:00:00Z".into()),
                ..SignedBy::default()
            },
        ];
        let e = Envelope {
            reference: "DOC-1".into(),
            title: "Offer".into(),
            id: "ENV-1".into(),
            provider: "dutiva_embedded".into(),
            content_hash: None,
        };
        let r = completion_record(&e, &signers, "en").unwrap();
        assert!(r.contains("Completed: 2026-11-21T10:00:00Z"));
        assert!(r.find("1. Ada <ada@x.ca>").unwrap() < r.find("2. Bo <bo@x.ca>").unwrap());
        assert!(r.ends_with("sufficient for your circumstances."));
        assert!(!r.contains("fingerprint"));
        assert_eq!(completion_record(&e, &[], "en"), None);
    }

    #[test]
    fn the_pdf_is_well_formed_with_its_id_and_a_signature_on_white() {
        // A 2x1 PNG: one opaque black pixel, one transparent.
        let mut png_bytes = Vec::new();
        {
            let mut enc = png::Encoder::new(&mut png_bytes, 2, 1);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            let mut w = enc.write_header().unwrap();
            w.write_image_data(&[0, 0, 0, 255, 0, 0, 0, 0]).unwrap();
        }
        let b64 = {
            const A: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
            let mut s = String::new();
            for c in png_bytes.chunks(3) {
                let n = (u32::from(c[0]) << 16)
                    | (u32::from(*c.get(1).unwrap_or(&0)) << 8)
                    | u32::from(*c.get(2).unwrap_or(&0));
                for i in 0..4 {
                    if i <= c.len() {
                        s.push(A[((n >> (18 - 6 * i)) & 63) as usize] as char);
                    } else {
                        s.push('=');
                    }
                }
            }
            s
        };
        let img = signature_image(&format!("data:image/png;base64,{b64}")).unwrap();
        assert_eq!((img.w, img.h), (2, 1));
        let raw = miniz_oxide::inflate::decompress_to_vec_zlib(&img.data).unwrap();
        assert_eq!(raw, [0, 0, 0, 255, 255, 255]);

        let at = OffsetDateTime::parse("2026-11-22T12:00:00Z", &Rfc3339).unwrap();
        let long: Vec<String> = (0..80)
            .map(|i| format!("Paragraph {i} of the agreement."))
            .collect();
        let pdf = signed_pdf(
            &PdfInfo {
                title: "Offer letter",
                author: "o@maple.ca",
                workspace: "Maple",
                export_id: "e1",
                at,
            },
            &long,
            &[(2, format!("data:image/png;base64,{b64}"))],
            &footer("Maple", "o@maple.ca", at, "e1", "en"),
        );
        let text = String::from_utf8_lossy(&pdf);
        assert!(text.starts_with("%PDF-1.7"));
        assert!(text.ends_with("%%EOF\n"));
        assert!(text.contains("(dutiva-export-id:e1)"));
        // Eighty paragraphs fill four Letter pages.
        assert!(text.contains("/Count 4"));
        assert!(text.contains("/Subtype /Image /Width 2 /Height 1"));
        // The cross-reference points at every object.
        // The cross-reference points at every object (bytes, not text: the
        // streams are binary).
        let find = |needle: &[u8]| {
            pdf.windows(needle.len())
                .rposition(|w| w == needle)
                .unwrap()
        };
        let tail = &pdf[find(b"startxref\n") + 10..];
        let at_xref: usize = String::from_utf8_lossy(tail)
            .lines()
            .next()
            .unwrap()
            .parse()
            .unwrap();
        assert!(pdf[at_xref..].starts_with(b"xref"));
        assert!(text.contains("4 0 obj"));
    }
}
