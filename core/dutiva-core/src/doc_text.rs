//! A document's words, read on the device: a PDF's pages (`lopdf`), a
//! Word file's paragraphs and an Excel file's first sheet from their zip
//! (`miniz_oxide`), plain text as UTF-8 or Latin-1. Shared by HR's Advisor
//! attachments (`hr_attach`) and a candidate's résumé (`careers`), so
//! neither needs the other.

// A résumé reads PDF and Word only; the spreadsheet reader is HR's.
#![cfg_attr(
    not(any(feature = "hr_workspace", feature = "shelf")),
    allow(dead_code)
)]

use miniz_oxide::inflate::decompress_to_vec_with_limit;

/// What one zip entry or PDF page may inflate to (a bomb stops here).
pub(crate) const INFLATE_MAX: usize = 64 * 1024 * 1024;

/// A plain-text file's words: UTF-8 (its mark dropped), else each byte as
/// Windows-1252 would mostly read it (Latin-1).
pub(crate) fn plain(bytes: &[u8]) -> String {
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

/// A zip's central directory read once. EPUBs name every chapter through
/// it; looking each one up by rescanning the directory makes a hostile
/// directory quadratic work even when every entry is small.
pub(crate) struct ZipIndex<'a> {
    zip: &'a [u8],
    entries: std::collections::HashMap<&'a [u8], (u16, usize, usize)>,
}

impl<'a> ZipIndex<'a> {
    pub(crate) fn open(zip: &'a [u8]) -> Option<Self> {
        let end = (0..zip.len().saturating_sub(21))
            .rev()
            .find(|&i| zip[i..].starts_with(&[0x50, 0x4B, 0x05, 0x06]))?;
        // An untrusted zip can name 65,535 central entries. Refuse
        // directory sizes far past a real document or book before paying
        // for their names.
        let count = u16_at(zip, end + 10)?;
        if count > 8192 {
            return None;
        }
        let mut entries = std::collections::HashMap::with_capacity(count);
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
            let name = zip.get(at + 46..at.checked_add(46)?.checked_add(name_len)?)?;
            at = at.checked_add(46 + skip)?;
            let start = local
                .checked_add(30)?
                .checked_add(u16_at(zip, local + 26)?)?
                .checked_add(u16_at(zip, local + 28)?)?;
            entries
                .entry(name)
                .or_insert((u16::try_from(method).ok()?, start, size));
        }
        Some(Self { zip, entries })
    }

    /// One entry, stored or deflated.
    pub(crate) fn read(&self, want: &str) -> Option<Vec<u8>> {
        let &(method, start, size) = self.entries.get(want.as_bytes())?;
        let data = self.zip.get(start..start.checked_add(size)?)?;
        match method {
            0 => Some(data.to_vec()),
            8 => decompress_to_vec_with_limit(data, INFLATE_MAX).ok(),
            _ => None,
        }
    }
}

/// One entry of a zip (a Word or Excel file), stored or deflated.
pub(crate) fn unzip(zip: &[u8], want: &str) -> Option<Vec<u8>> {
    ZipIndex::open(zip)?.read(want)
}

// ---------------------------------------------------------------- XML

pub(crate) enum Ev<'a> {
    Open(&'a str, &'a str, bool),
    Close(&'a str),
    Text(&'a str),
}

/// The tags and text of an XML part, enough for Word's and Excel's.
pub(crate) fn events(xml: &str) -> Vec<Ev<'_>> {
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

pub(crate) fn unescape(s: &str) -> String {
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

pub(crate) fn attr<'a>(attrs: &'a str, key: &str) -> Option<&'a str> {
    let at = attrs.find(&format!("{key}=\""))? + key.len() + 2;
    let len = attrs[at..].find('"')?;
    Some(&attrs[at..at + len])
}

/// A Word file's words, for a test of a file the core wrote.
#[cfg(all(test, feature = "hr_workspace"))]
pub(crate) fn docx_text(bytes: &[u8]) -> Option<String> {
    docx(bytes)
}

/// One entry of a zip, for a test of a file the core wrote.
#[cfg(all(test, feature = "hr_workspace"))]
pub(crate) fn unzip_entry(zip: &[u8], want: &str) -> Option<Vec<u8>> {
    unzip(zip, want)
}

/// A Word file's words: its paragraphs, a line each.
pub(crate) fn docx(bytes: &[u8]) -> Option<String> {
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
pub(crate) fn xlsx(bytes: &[u8]) -> Option<String> {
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
#[cfg_attr(
    not(any(feature = "hr_workspace", feature = "resume")),
    allow(dead_code)
)]
pub(crate) fn pdf(bytes: &[u8]) -> Option<String> {
    pdf_with_pages(bytes).map(|(text, _)| text)
}

/// [`pdf`], with how many pages the document has.
pub(crate) fn pdf_with_pages(bytes: &[u8]) -> Option<(String, usize)> {
    let doc = lopdf::Document::load_mem(bytes).ok()?;
    let pages: Vec<u32> = doc.get_pages().keys().copied().collect();
    let text: Vec<String> = doc
        .extract_text_chunks_with_limit(&pages, INFLATE_MAX)
        .into_iter()
        .filter_map(std::result::Result::ok)
        .collect();
    Some((text.join(""), pages.len()))
}

#[cfg(test)]
mod tests {
    #[test]
    fn an_oversized_zip_directory_is_refused_before_scanning_it() {
        let mut zip = vec![0; 22];
        zip[0..4].copy_from_slice(&[0x50, 0x4b, 0x05, 0x06]);
        zip[8..10].copy_from_slice(&8193u16.to_le_bytes());
        zip[10..12].copy_from_slice(&8193u16.to_le_bytes());
        assert!(super::unzip(&zip, "word/document.xml").is_none());
    }
}
