//! A document as a Word file (`.docx`, OOXML), as the web's
//! `buildWordDoc` makes it (its `docs/EXPORT_PROTECTION.md`): the title,
//! a rule, the paragraphs in Georgia, the watermark block at the end and
//! the identity line in the page footer. The export's id rides in four
//! places: the core keywords, a custom property, an invisible run at the
//! end of the body (it survives copying the text out), and the visible
//! watermark.
//!
//! Written here, with no library: a handful of XML parts in a zip whose
//! entries are deflated (`miniz_oxide`, already the core's) and summed
//! with CRC-32.

use std::fmt::Write as _;

use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

/// The web's invisible tag: two word joiners, the export id's 128 bits as
/// zero-width non-joiners (0) and spaces (1), two word joiners. Empty for
/// an id that is not a UUID.
pub(crate) fn invisible_tag(export_id: &str) -> String {
    let hex: String = export_id.chars().filter(|c| *c != '-').collect();
    if hex.len() != 32 || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return String::new();
    }
    let mut out = String::from("\u{2060}\u{2060}");
    for c in hex.chars() {
        let nibble = c.to_digit(16).unwrap_or(0);
        for bit in (0..4).rev() {
            out.push(if (nibble >> bit) & 1 == 1 {
                '\u{200b}'
            } else {
                '\u{200c}'
            });
        }
    }
    out.push_str("\u{2060}\u{2060}");
    out
}

fn esc(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            // Characters XML 1.0 forbids never reach the file.
            c if (c as u32) < 0x20 && !matches!(c, '\t' | '\n' | '\r') => {}
            c => out.push(c),
        }
    }
    out
}

/// One paragraph's runs: each line a run, a break between them.
fn runs(text: &str, size: u32, color: Option<&str>, bold: bool) -> String {
    let mut props =
        String::from(r#"<w:rFonts w:ascii="Georgia" w:hAnsi="Georgia" w:cs="Georgia"/>"#);
    if bold {
        props.push_str("<w:b/>");
    }
    if let Some(c) = color {
        let _ = write!(props, r#"<w:color w:val="{c}"/>"#);
    }
    let _ = write!(props, r#"<w:sz w:val="{size}"/><w:szCs w:val="{size}"/>"#);
    let mut out = String::new();
    for (i, line) in text.split('\n').enumerate() {
        let brk = if i > 0 { "<w:br/>" } else { "" };
        let _ = write!(
            out,
            r#"<w:r><w:rPr>{props}</w:rPr>{brk}<w:t xml:space="preserve">{}</w:t></w:r>"#,
            esc(line)
        );
    }
    out
}

/// What the Word file says about itself.
pub(crate) struct DocxInfo<'a> {
    pub(crate) title: &'a str,
    pub(crate) author: &'a str,
    pub(crate) workspace: &'a str,
    pub(crate) export_id: &'a str,
    pub(crate) lang: &'a str,
    pub(crate) at: OffsetDateTime,
}

const W: &str = r#"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships""#;
const RULE: &str =
    r#"<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="D3D8DE"/></w:pBdr>"#;
const MUTED: &str = "6A7280";

/// The `.docx` bytes.
pub(crate) fn docx(info: &DocxInfo<'_>, paragraphs: &[String], footer: &[String; 2]) -> Vec<u8> {
    let locale = if info.lang == "fr" { "fr-CA" } else { "en-CA" };
    let mut body = String::new();
    let _ = write!(
        body,
        r#"<w:p><w:pPr><w:pStyle w:val="Heading1"/><w:spacing w:after="120"/></w:pPr>{}</w:p>"#,
        runs(info.title, 32, None, true)
    );
    let _ = write!(
        body,
        r#"<w:p><w:pPr>{RULE}<w:spacing w:after="280"/></w:pPr></w:p>"#
    );
    for p in paragraphs {
        let _ = write!(
            body,
            r#"<w:p><w:pPr><w:spacing w:after="200" w:line="276" w:lineRule="auto"/></w:pPr>{}</w:p>"#,
            runs(p, 22, None, false)
        );
    }
    let tag = invisible_tag(info.export_id);
    if !tag.is_empty() {
        let _ = write!(
            body,
            r#"<w:p><w:r><w:t xml:space="preserve">{tag}</w:t></w:r></w:p>"#
        );
    }
    let _ = write!(
        body,
        r#"<w:p><w:pPr><w:pBdr><w:top w:val="single" w:sz="6" w:space="8" w:color="D3D8DE"/></w:pBdr><w:spacing w:before="400"/></w:pPr>{}</w:p>"#,
        runs(
            &format!("{}\n{}", footer[0], footer[1]),
            17,
            Some(MUTED),
            false
        )
    );
    let document = format!(
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document {W}><w:body>{body}<w:sectPr><w:footerReference w:type="default" r:id="rIdFooter"/><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body></w:document>"#
    );
    let footer_xml = format!(
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr {W}><w:p>{}</w:p></w:ftr>"#,
        runs(&footer[0], 16, Some(MUTED), false)
    );
    let at = info.at.format(&Rfc3339).unwrap_or_default();
    let core = format!(
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>{}</dc:title><dc:creator>{}</dc:creator><cp:keywords>dutiva-export-id:{}</cp:keywords><dc:description>Dutiva workspace: {} ({locale})</dc:description><dcterms:created xsi:type="dcterms:W3CDTF">{at}</dcterms:created></cp:coreProperties>"#,
        esc(info.title),
        esc(info.author),
        esc(info.export_id),
        esc(info.workspace),
    );
    let prop = |pid: u32, name: &str, value: &str| {
        format!(
            r#"<property fmtid="{{D5CDD505-2E9C-101B-9397-08002B2CF9AE}}" pid="{pid}" name="{name}"><vt:lpwstr>{}</vt:lpwstr></property>"#,
            esc(value)
        )
    };
    let custom = format!(
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/custom-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">{}{}{}</Properties>"#,
        prop(2, "dutiva-export-id", info.export_id),
        prop(3, "dutiva-workspace", info.workspace),
        prop(4, "dutiva-lang", locale),
    );
    let types = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/><Override PartName="/docProps/custom.xml" ContentType="application/vnd.openxmlformats-officedocument.custom-properties+xml"/></Types>"#;
    let rels = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/custom-properties" Target="docProps/custom.xml"/></Relationships>"#;
    let doc_rels = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>"#;
    zip(&[
        ("[Content_Types].xml", types),
        ("_rels/.rels", rels),
        ("word/document.xml", &document),
        ("word/_rels/document.xml.rels", doc_rels),
        ("word/footer1.xml", &footer_xml),
        ("docProps/core.xml", &core),
        ("docProps/custom.xml", &custom),
    ])
}

/// CRC-32 (IEEE), as zip sums its entries.
fn crc32(bytes: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFF_u32;
    for &b in bytes {
        crc ^= u32::from(b);
        for _ in 0..8 {
            crc = if crc & 1 == 1 {
                (crc >> 1) ^ 0xEDB8_8320
            } else {
                crc >> 1
            };
        }
    }
    !crc
}

/// A zip of deflated entries (a fixed 1980 date: the file says nothing of
/// when, the core properties do).
fn zip(entries: &[(&str, &str)]) -> Vec<u8> {
    let le16 = |v: usize| u16::try_from(v).unwrap_or(u16::MAX).to_le_bytes();
    let le32 = |v: usize| u32::try_from(v).unwrap_or(u32::MAX).to_le_bytes();
    let mut out = Vec::new();
    let mut central = Vec::new();
    for (name, body) in entries {
        let raw = body.as_bytes();
        let packed = miniz_oxide::deflate::compress_to_vec(raw, 6);
        let crc = crc32(raw).to_le_bytes();
        let at = out.len();
        // version 2.0, UTF-8 names, deflate, 1980-01-01 00:00
        let head = |sig: &[u8]| {
            let mut h = sig.to_vec();
            h.extend_from_slice(&[20, 0, 0, 0x08, 8, 0, 0, 0, 0x21, 0]);
            h.extend_from_slice(&crc);
            h.extend_from_slice(&le32(packed.len()));
            h.extend_from_slice(&le32(raw.len()));
            h.extend_from_slice(&le16(name.len()));
            h
        };
        out.extend(head(&[0x50, 0x4B, 0x03, 0x04]));
        out.extend_from_slice(&[0, 0]);
        out.extend_from_slice(name.as_bytes());
        out.extend_from_slice(&packed);
        central.extend_from_slice(&[0x50, 0x4B, 0x01, 0x02, 20, 0]);
        central.extend(head(&[]));
        central.extend_from_slice(&[0; 12]);
        central.extend_from_slice(&le32(at));
        central.extend_from_slice(name.as_bytes());
    }
    let cd = out.len();
    let cd_len = central.len();
    out.extend(central);
    out.extend_from_slice(&[0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0]);
    out.extend_from_slice(&le16(entries.len()));
    out.extend_from_slice(&le16(entries.len()));
    out.extend_from_slice(&le32(cd_len));
    out.extend_from_slice(&le32(cd));
    out.extend_from_slice(&[0, 0]);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crc32_is_zips() {
        assert_eq!(crc32(b"123456789"), 0xCBF4_3926);
        assert_eq!(crc32(b""), 0);
    }

    #[test]
    fn the_tag_carries_the_export_id_invisibly() {
        let tag = invisible_tag("123e4567-e89b-42d3-a456-426614174000");
        assert_eq!(tag.chars().count(), 4 + 128);
        assert!(
            tag.chars()
                .all(|c| matches!(c, '\u{2060}' | '\u{200b}' | '\u{200c}'))
        );
        assert_eq!(invisible_tag("not-an-id"), "");
    }

    #[test]
    fn a_word_file_reads_back_with_its_words_and_its_stamp() {
        let at = OffsetDateTime::from_unix_timestamp(1_795_000_000).unwrap();
        let bytes = docx(
            &DocxInfo {
                title: "Offer <letter> & terms",
                author: "owner@example.ca",
                workspace: "Érable & Co",
                export_id: "123e4567-e89b-42d3-a456-426614174000",
                lang: "fr",
                at,
            },
            &["Première ligne\nseconde ligne".into(), "Fin.".into()],
            &["Exporté de Dutiva — ID 123e".into(), "Confidentiel".into()],
        );
        let text = crate::hr_attach::docx_text(&bytes).unwrap();
        assert!(text.contains("Offer <letter> & terms"));
        assert!(text.contains("Première ligne\nseconde ligne"));
        assert!(text.contains("Exporté de Dutiva — ID 123e\nConfidentiel"));
        let core =
            String::from_utf8(crate::hr_attach::unzip_entry(&bytes, "docProps/core.xml").unwrap())
                .unwrap();
        assert!(core.contains("dutiva-export-id:123e4567-e89b-42d3-a456-426614174000"));
        assert!(core.contains("Érable &amp; Co (fr-CA)"));
        let footer =
            String::from_utf8(crate::hr_attach::unzip_entry(&bytes, "word/footer1.xml").unwrap())
                .unwrap();
        assert!(footer.contains("Exporté de Dutiva"));
        for part in [
            "[Content_Types].xml",
            "_rels/.rels",
            "word/_rels/document.xml.rels",
            "docProps/custom.xml",
        ] {
            assert!(
                crate::hr_attach::unzip_entry(&bytes, part).is_some(),
                "{part}"
            );
        }
    }
}
