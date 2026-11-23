//! Files a member attaches to an Advisor message (ADR-0020, decision 7),
//! the web's `attachments.ts` in the core: an image goes to the model as
//! itself (a data URL), a document as its text, read here on the device
//! (a PDF's pages, a Word file's paragraphs, a spreadsheet's first sheet,
//! plain text as it is). No file leaves the device until the message is
//! sent, and then only to `advisor-chat`, which checks everything again.
//!
//! The core keeps what was attached until the message goes (or the member
//! removes it, or leaves the conversation): the app hands a file over
//! once and shows the list; the send takes it. The limits are the web's:
//! four files, an image up to 5 MB, a document up to 10 MB and 18,000
//! characters of text, and 40,000 for every document of one message
//! together (the server's cap), a later file cut to what is left.

use std::sync::Mutex;

use miniz_oxide::inflate::decompress_to_vec_with_limit;
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::Result;
use crate::hr_work::invalid;

/// At most this many files a message.
pub const MAX_FILES: usize = 4;
const MAX_IMAGE: usize = 5 * 1024 * 1024;
const MAX_DOCUMENT: usize = 10 * 1024 * 1024;
/// A document's text, cut here (below the server's 20,000).
pub const MAX_TEXT: usize = 18_000;
/// Every document's text in one message, together (the server's cap).
pub const MAX_ALL_TEXT: usize = 40_000;
const NAME_MAX: usize = 120;
/// What one zip entry or PDF page may inflate to (a bomb stops here).
const INFLATE_MAX: usize = 64 * 1024 * 1024;

/// A file attached to the next Advisor message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrAttachment {
    /// Its id, to remove it.
    pub id: String,
    /// `image` or `document`.
    pub kind: String,
    /// Its file name.
    pub name: String,
    /// Its size in bytes.
    pub size: u64,
    /// Its text was cut to fit.
    pub truncated: bool,
}

/// An attachment as the core holds it: the image's data URL or the
/// document's text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Staged {
    pub(crate) file: HrAttachment,
    pub(crate) payload: String,
}

impl Staged {
    pub(crate) fn is_image(&self) -> bool {
        self.file.kind == "image"
    }

    /// What `advisor-chat` takes.
    pub(crate) fn wire(&self) -> Value {
        if self.is_image() {
            json!({ "kind": "image", "name": self.file.name, "data_url": self.payload })
        } else {
            json!({ "kind": "document", "name": self.file.name, "text": self.payload })
        }
    }

    /// A document as a model on this device reads it.
    pub(crate) fn inline(&self) -> String {
        format!(
            "Attached document \"{}\":\n---\n{}\n---",
            self.file.name, self.payload
        )
    }

    /// The line kept in the conversation for it (the web's manifest).
    pub(crate) fn manifest(&self) -> String {
        format!("[Attached {}: {}]", self.file.kind, self.file.name)
    }
}

/// The attachments waiting for the next message.
#[derive(Default)]
pub(crate) struct Tray(Mutex<Vec<Staged>>);

impl Tray {
    fn with<T>(&self, f: impl FnOnce(&mut Vec<Staged>) -> T) -> T {
        f(&mut self
            .0
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

fn ext(name: &str) -> String {
    name.rsplit_once('.')
        .map_or_else(String::new, |(_, e)| e.to_ascii_lowercase())
}

fn image_mime(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(&[0x89, b'P', b'N', b'G']) {
        Some("image/png")
    } else if bytes.starts_with(&[0xFF, 0xD8, 0xFF]) {
        Some("image/jpeg")
    } else if bytes.starts_with(b"GIF8") {
        Some("image/gif")
    } else if bytes.len() > 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        Some("image/webp")
    } else {
        None
    }
}

/// A plain-text file's words: UTF-8 (its mark dropped), else each byte as
/// Windows-1252 would mostly read it (Latin-1).
fn plain(bytes: &[u8]) -> String {
    let bytes = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(bytes);
    std::str::from_utf8(bytes).map_or_else(
        |_| bytes.iter().map(|b| char::from(*b)).collect(),
        str::to_owned,
    )
}

// ---------------------------------------------------------------- zip

fn u16_at(b: &[u8], at: usize) -> Option<usize> {
    b.get(at..at + 2)
        .map(|s| usize::from(u16::from_le_bytes([s[0], s[1]])))
}

fn u32_at(b: &[u8], at: usize) -> Option<usize> {
    b.get(at..at + 4)
        .and_then(|s| usize::try_from(u32::from_le_bytes([s[0], s[1], s[2], s[3]])).ok())
}

/// One entry of a zip (a Word or Excel file), stored or deflated.
fn unzip(zip: &[u8], want: &str) -> Option<Vec<u8>> {
    let end = (0..zip.len().saturating_sub(21))
        .rev()
        .find(|&i| zip[i..].starts_with(&[0x50, 0x4B, 0x05, 0x06]))?;
    let count = u16_at(zip, end + 10)?;
    let mut at = u32_at(zip, end + 16)?;
    for _ in 0..count {
        if !zip.get(at..)?.starts_with(&[0x50, 0x4B, 0x01, 0x02]) {
            return None;
        }
        let method = u16_at(zip, at + 10)?;
        let size = u32_at(zip, at + 20)?;
        let name_len = u16_at(zip, at + 28)?;
        let skip = name_len + u16_at(zip, at + 30)? + u16_at(zip, at + 32)?;
        let local = u32_at(zip, at + 42)?;
        let name = zip.get(at + 46..at + 46 + name_len)?;
        at += 46 + skip;
        if name != want.as_bytes() {
            continue;
        }
        let start = local + 30 + u16_at(zip, local + 26)? + u16_at(zip, local + 28)?;
        let data = zip.get(start..start.checked_add(size)?)?;
        return match method {
            0 => Some(data.to_vec()),
            8 => decompress_to_vec_with_limit(data, INFLATE_MAX).ok(),
            _ => None,
        };
    }
    None
}

// ---------------------------------------------------------------- XML

enum Ev<'a> {
    Open(&'a str, &'a str, bool),
    Close(&'a str),
    Text(&'a str),
}

/// The tags and text of an XML part, enough for Word's and Excel's.
fn events(xml: &str) -> Vec<Ev<'_>> {
    let mut out = Vec::new();
    let mut rest = xml;
    while let Some(lt) = rest.find('<') {
        if lt > 0 {
            out.push(Ev::Text(&rest[..lt]));
        }
        let Some(gt) = rest[lt..].find('>') else {
            break;
        };
        let tag = &rest[lt + 1..lt + gt];
        rest = &rest[lt + gt + 1..];
        if tag.starts_with('?') || tag.starts_with('!') {
            continue;
        }
        if let Some(name) = tag.strip_prefix('/') {
            out.push(Ev::Close(name.trim()));
            continue;
        }
        let closed = tag.ends_with('/');
        let tag = tag.trim_end_matches('/');
        let (name, attrs) = tag.split_once(char::is_whitespace).unwrap_or((tag, ""));
        out.push(Ev::Open(name, attrs, closed));
    }
    if !rest.is_empty() {
        out.push(Ev::Text(rest));
    }
    out
}

fn unescape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        let Some(semi) = rest[amp..].find(';') else {
            out.push_str(&rest[amp..]);
            return out;
        };
        let name = &rest[amp + 1..amp + semi];
        let ch = match name {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" => Some('\''),
            n => n
                .strip_prefix("#x")
                .or_else(|| n.strip_prefix("#X"))
                .and_then(|h| u32::from_str_radix(h, 16).ok())
                .or_else(|| n.strip_prefix('#').and_then(|d| d.parse().ok()))
                .and_then(char::from_u32),
        };
        match ch {
            Some(c) => out.push(c),
            None => out.push_str(&rest[amp..=amp + semi]),
        }
        rest = &rest[amp + semi + 1..];
    }
    out.push_str(rest);
    out
}

fn attr<'a>(attrs: &'a str, key: &str) -> Option<&'a str> {
    let at = attrs.find(&format!("{key}=\""))? + key.len() + 2;
    let len = attrs[at..].find('"')?;
    Some(&attrs[at..at + len])
}

/// A Word file's words, for a test of a file the core wrote.
#[cfg(test)]
pub(crate) fn docx_text(bytes: &[u8]) -> Option<String> {
    docx(bytes)
}

/// One entry of a zip, for a test of a file the core wrote.
#[cfg(test)]
pub(crate) fn unzip_entry(zip: &[u8], want: &str) -> Option<Vec<u8>> {
    unzip(zip, want)
}

/// A Word file's words: its paragraphs, a line each.
fn docx(bytes: &[u8]) -> Option<String> {
    let xml = String::from_utf8(unzip(bytes, "word/document.xml")?).ok()?;
    let mut out = String::new();
    let mut inside = false;
    for ev in events(&xml) {
        match ev {
            Ev::Open("w:t", _, false) => inside = true,
            Ev::Close("w:t") => inside = false,
            Ev::Text(t) if inside => out.push_str(&unescape(t)),
            Ev::Open("w:tab", _, _) => out.push('\t'),
            Ev::Open("w:br" | "w:cr", _, _) | Ev::Close("w:p") => out.push('\n'),
            _ => {}
        }
    }
    Some(out)
}

/// An Excel file's first sheet: its rows, the cells of each joined by
/// ` | ` (the web's reading), empty rows left out.
fn xlsx(bytes: &[u8]) -> Option<String> {
    let shared: Vec<String> = unzip(bytes, "xl/sharedStrings.xml")
        .and_then(|b| String::from_utf8(b).ok())
        .map_or_else(Vec::new, |xml| {
            let mut list = Vec::new();
            let mut cur = String::new();
            let mut inside = false;
            for ev in events(&xml) {
                match ev {
                    Ev::Open("si", _, _) => cur.clear(),
                    Ev::Close("si") => list.push(std::mem::take(&mut cur)),
                    Ev::Open("t", _, false) => inside = true,
                    Ev::Close("t") => inside = false,
                    Ev::Text(t) if inside => cur.push_str(&unescape(t)),
                    _ => {}
                }
            }
            list
        });
    let xml = String::from_utf8(unzip(bytes, "xl/worksheets/sheet1.xml")?).ok()?;
    let mut rows = Vec::new();
    let mut row: Vec<String> = Vec::new();
    let mut kind = String::new();
    let mut cell = String::new();
    let mut inside = false;
    for ev in events(&xml) {
        match ev {
            Ev::Open("row", _, _) => row.clear(),
            Ev::Close("row") => {
                if row.iter().any(|c| !c.trim().is_empty()) {
                    rows.push(row.join(" | "));
                }
            }
            Ev::Open("c", attrs, closed) => {
                attr(attrs, "t").unwrap_or("n").clone_into(&mut kind);
                cell.clear();
                if closed {
                    row.push(String::new());
                }
            }
            Ev::Close("c") => {
                let value = if kind == "s" {
                    cell.trim()
                        .parse::<usize>()
                        .ok()
                        .and_then(|i| shared.get(i).cloned())
                        .unwrap_or_default()
                } else if kind == "b" {
                    (if cell.trim() == "1" { "TRUE" } else { "FALSE" }).to_owned()
                } else {
                    std::mem::take(&mut cell)
                };
                row.push(value);
            }
            Ev::Open("v" | "t", _, false) => inside = true,
            Ev::Close("v" | "t") => inside = false,
            Ev::Text(t) if inside => cell.push_str(&unescape(t)),
            _ => {}
        }
    }
    Some(rows.join("\n"))
}

/// A PDF's text, page by page; a page that cannot be read is left out.
fn pdf(bytes: &[u8]) -> Option<String> {
    let doc = lopdf::Document::load_mem(bytes).ok()?;
    let pages: Vec<u32> = doc.get_pages().keys().copied().collect();
    let text: Vec<String> = doc
        .extract_text_chunks_with_limit(&pages, INFLATE_MAX)
        .into_iter()
        .filter_map(std::result::Result::ok)
        .collect();
    Some(text.join(""))
}

/// Reads one file into an attachment: an image as its data URL, a
/// document as its text (cut to `room` characters).
fn read(name: &str, bytes: &[u8], room: usize) -> Result<Staged> {
    let name: String = name.trim().chars().take(NAME_MAX).collect();
    let name = if name.is_empty() {
        "attachment".to_owned()
    } else {
        name
    };
    if bytes.is_empty() {
        return Err(invalid("empty_file"));
    }
    let size = u64::try_from(bytes.len()).unwrap_or(u64::MAX);
    let e = ext(&name);
    if matches!(e.as_str(), "png" | "jpg" | "jpeg" | "webp" | "gif") {
        if bytes.len() > MAX_IMAGE {
            return Err(invalid("file_too_large"));
        }
        let mime = image_mime(bytes).ok_or_else(|| invalid("unreadable_file"))?;
        return Ok(Staged {
            file: HrAttachment {
                id: Uuid::new_v4().to_string(),
                kind: "image".into(),
                name,
                size,
                truncated: false,
            },
            payload: format!("data:{mime};base64,{}", crate::hr_sign::base64(bytes)),
        });
    }
    if !matches!(
        e.as_str(),
        "pdf" | "docx" | "xlsx" | "txt" | "md" | "csv" | "tsv" | "json"
    ) {
        return Err(invalid("unsupported_file"));
    }
    if bytes.len() > MAX_DOCUMENT {
        return Err(invalid("file_too_large"));
    }
    let text = match e.as_str() {
        "pdf" => pdf(bytes),
        "docx" => docx(bytes),
        "xlsx" => xlsx(bytes),
        _ => Some(plain(bytes)),
    }
    .ok_or_else(|| invalid("unreadable_file"))?;
    let text = text.trim();
    if text.is_empty() {
        return Err(invalid("empty_file"));
    }
    let limit = room.min(MAX_TEXT);
    let truncated = text.chars().count() > limit;
    let payload: String = text.chars().take(limit).collect();
    Ok(Staged {
        file: HrAttachment {
            id: Uuid::new_v4().to_string(),
            kind: "document".into(),
            name,
            size,
            truncated,
        },
        payload: payload.trim_end().to_owned(),
    })
}

impl Core {
    /// Attaches a file to the next Advisor message: an image (PNG, JPEG,
    /// WebP, GIF) or a document (PDF, DOCX, XLSX, TXT, MD, CSV, TSV,
    /// JSON), read on this device. Kept until the message is sent.
    ///
    /// # Errors
    /// `InvalidHr`: `too_many_files` (four already), `unsupported_file`,
    /// `file_too_large`, `empty_file` (or no text in it), `unreadable_file`,
    /// `too_much_text` (the message's documents already hold all they may),
    /// `not_allowed`.
    pub fn hr_advisor_attach(&self, name: &str, bytes: &[u8]) -> Result<HrAttachment> {
        self.advisor_here()?;
        let (count, used) = self.hr_tray.with(|t| {
            (
                t.len(),
                t.iter()
                    .filter(|s| !s.is_image())
                    .map(|s| s.payload.chars().count())
                    .sum::<usize>(),
            )
        });
        if count >= MAX_FILES {
            return Err(invalid("too_many_files"));
        }
        let room = MAX_ALL_TEXT.saturating_sub(used);
        let staged = read(name, bytes, room)?;
        if !staged.is_image() && room == 0 {
            return Err(invalid("too_much_text"));
        }
        let file = staged.file.clone();
        self.hr_tray.with(|t| t.push(staged));
        Ok(file)
    }

    /// What is attached to the next message, in order.
    #[must_use]
    pub fn hr_advisor_attachments(&self) -> Vec<HrAttachment> {
        self.hr_tray
            .with(|t| t.iter().map(|s| s.file.clone()).collect())
    }

    /// Removes one attachment.
    pub fn hr_advisor_detach(&self, id: &str) {
        self.hr_tray.with(|t| t.retain(|s| s.file.id != id));
    }

    /// Removes every attachment (leaving the conversation).
    pub fn hr_advisor_clear_attachments(&self) {
        self.hr_tray.with(Vec::clear);
    }

    /// The attachments the next message carries.
    pub(crate) fn hr_staged(&self) -> Vec<Staged> {
        self.hr_tray.with(|t| t.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A zip with stored entries, as a test's Word or Excel file.
    pub(crate) fn zip(entries: &[(&str, &str)]) -> Vec<u8> {
        let mut out = Vec::new();
        let mut central = Vec::new();
        for (name, body) in entries {
            let at = u32::try_from(out.len()).unwrap();
            let n = u16::try_from(name.len()).unwrap();
            let size = u32::try_from(body.len()).unwrap();
            out.extend_from_slice(&[0x50, 0x4B, 0x03, 0x04, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
            out.extend_from_slice(&[0; 4]);
            out.extend_from_slice(&size.to_le_bytes());
            out.extend_from_slice(&size.to_le_bytes());
            out.extend_from_slice(&n.to_le_bytes());
            out.extend_from_slice(&[0, 0]);
            out.extend_from_slice(name.as_bytes());
            out.extend_from_slice(body.as_bytes());
            central.extend_from_slice(&[0x50, 0x4B, 0x01, 0x02, 20, 0, 20, 0, 0, 0, 0, 0]);
            central.extend_from_slice(&[0; 8]);
            central.extend_from_slice(&size.to_le_bytes());
            central.extend_from_slice(&size.to_le_bytes());
            central.extend_from_slice(&n.to_le_bytes());
            central.extend_from_slice(&[0; 12]);
            central.extend_from_slice(&at.to_le_bytes());
            central.extend_from_slice(name.as_bytes());
        }
        let cd = u32::try_from(out.len()).unwrap();
        let count = u16::try_from(entries.len()).unwrap();
        let cd_len = u32::try_from(central.len()).unwrap();
        out.extend_from_slice(&central);
        out.extend_from_slice(&[0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0]);
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&count.to_le_bytes());
        out.extend_from_slice(&cd_len.to_le_bytes());
        out.extend_from_slice(&cd.to_le_bytes());
        out.extend_from_slice(&[0, 0]);
        out
    }

    #[test]
    fn a_word_file_reads_as_its_paragraphs() {
        let doc = zip(&[(
            "word/document.xml",
            r#"<?xml version="1.0"?><w:document><w:body><w:p><w:r><w:t>Offer &amp; terms</w:t></w:r></w:p><w:p><w:r><w:t xml:space="preserve">Start: </w:t><w:tab/><w:t>Monday</w:t></w:r></w:p></w:body></w:document>"#,
        )]);
        assert_eq!(docx(&doc).unwrap(), "Offer & terms\nStart: \tMonday\n");
    }

    #[test]
    fn a_spreadsheet_reads_as_rows_of_cells() {
        let book = zip(&[
            (
                "xl/sharedStrings.xml",
                "<sst><si><t>Name</t></si><si><t>Ada</t></si><si><r><t>Pay</t></r><r><t> rate</t></r></si></sst>",
            ),
            (
                "xl/worksheets/sheet1.xml",
                r#"<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>2</v></c></row><row r="2"><c r="A2"/></row><row r="3"><c r="A3" t="s"><v>1</v></c><c r="B3"><v>24.50</v></c><c r="C3" t="inlineStr"><is><t>full &lt;time&gt;</t></is></c></row></sheetData></worksheet>"#,
            ),
        ]);
        assert_eq!(
            xlsx(&book).unwrap(),
            "Name | Pay rate\nAda | 24.50 | full <time>"
        );
    }

    #[test]
    fn a_pdf_reads_as_its_text() {
        use lopdf::content::{Content, Operation};
        use lopdf::{Document, Object, Stream, dictionary};
        let mut doc = Document::with_version("1.5");
        let pages = doc.new_object_id();
        let font = doc.add_object(dictionary! {
            "Type" => "Font", "Subtype" => "Type1", "BaseFont" => "Helvetica",
        });
        let resources = doc.add_object(dictionary! { "Font" => dictionary! { "F1" => font } });
        let content = Content {
            operations: vec![
                Operation::new("BT", vec![]),
                Operation::new("Tf", vec!["F1".into(), 12.into()]),
                Operation::new("Td", vec![72.into(), 720.into()]),
                Operation::new("Tj", vec![Object::string_literal("Eight weeks notice")]),
                Operation::new("ET", vec![]),
            ],
        };
        let stream = doc.add_object(Stream::new(dictionary! {}, content.encode().unwrap()));
        let page = doc.add_object(dictionary! {
            "Type" => "Page", "Parent" => pages, "Contents" => stream, "Resources" => resources,
        });
        doc.objects.insert(
            pages,
            Object::Dictionary(dictionary! {
                "Type" => "Pages", "Kids" => vec![page.into()], "Count" => 1,
                "MediaBox" => vec![0.into(), 0.into(), 612.into(), 792.into()],
            }),
        );
        let catalog = doc.add_object(dictionary! { "Type" => "Catalog", "Pages" => pages });
        doc.trailer.set("Root", catalog);
        let mut bytes = Vec::new();
        doc.save_to(&mut bytes).unwrap();
        let read = read("policy.pdf", &bytes, MAX_ALL_TEXT).unwrap();
        assert_eq!(read.file.kind, "document");
        assert!(
            read.payload.contains("Eight weeks notice"),
            "{:?}",
            read.payload
        );
    }

    #[test]
    fn files_are_checked_like_the_webs() {
        let png = [0x89, b'P', b'N', b'G', 13, 10, 26, 10, 0, 0];
        let img = read("photo.PNG", &png, MAX_ALL_TEXT).unwrap();
        assert!(img.is_image() && img.payload.starts_with("data:image/png;base64,iVBORw0KGgo"));
        let code = |r: Result<Staged>| match r {
            Err(crate::error::CoreError::InvalidHr(c)) => c,
            other => panic!("{other:?}"),
        };
        // A name that says image over bytes that are not one.
        assert_eq!(
            code(read("photo.jpg", b"hello", MAX_ALL_TEXT)),
            "unreadable_file"
        );
        assert_eq!(
            code(read("run.exe", b"MZ", MAX_ALL_TEXT)),
            "unsupported_file"
        );
        assert_eq!(code(read("notes.txt", b"", MAX_ALL_TEXT)), "empty_file");
        assert_eq!(
            code(read("notes.txt", b"  \n ", MAX_ALL_TEXT)),
            "empty_file"
        );
        assert_eq!(
            code(read("letter.docx", b"not a zip", MAX_ALL_TEXT)),
            "unreadable_file"
        );
        assert_eq!(
            code(read("scan.pdf", b"%PDF-broken", MAX_ALL_TEXT)),
            "unreadable_file"
        );
        let big = vec![b'a'; MAX_IMAGE + 1];
        assert_eq!(code(read("big.gif", &big, MAX_ALL_TEXT)), "file_too_large");
        // Text past the cap, or past what the message has left, is cut.
        let long = "é".repeat(MAX_TEXT + 5);
        let doc = read("long.md", long.as_bytes(), MAX_ALL_TEXT).unwrap();
        assert!(doc.file.truncated);
        assert_eq!(doc.payload.chars().count(), MAX_TEXT);
        let doc = read("short.csv", b"a,b\n1,2", 3).unwrap();
        assert_eq!((doc.payload.as_str(), doc.file.truncated), ("a,b", true));
        // Latin-1 when it is not UTF-8.
        assert_eq!(
            read("old.txt", &[b'c', 0xE9], 10).unwrap().payload,
            "c\u{e9}"
        );
    }
}
