//! Ops's records module (ADR-0023; `MODULES.md`, Records): documents and
//! their versions, the links that tie a document to what it documents, and
//! knowledge entries, on `ops.rs`'s outbox.
//!
//! - A version is immutable: added, never edited or deleted but with its
//!   document. Each new one is numbered after the last and becomes the
//!   document's current version; its content hash (SHA-256 of the text) is
//!   the document's too. No file storage yet: a version names where its
//!   file will live and carries the text's hash.
//! - A document is `draft → active → archived` (archived may be active
//!   again); active needs a current version; nothing returns to draft. A
//!   duplicate (the same content hash) is a warning, never a merge.
//! - A link is one document, one kind of record, one row; once.
//! - A knowledge entry is `draft → active → archived` (and back to
//!   active); a person marks it reviewed.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use crate::api::now_rfc3339;
use crate::error::Result;
use crate::ops::{
    Kind, OpsCoreRef, OpsSyncState, invalid, one_of, one_of_or, optional_id, required, text,
};

/// A version's text at most (`document_versions.content`): 1 MiB of UTF-8.
const MAX_CONTENT: usize = 1_048_576;

/// What a document may be linked to (`document_links.entity_type`).
pub const OPS_LINKABLE: [&str; 22] = [
    "crm_companies",
    "crm_contacts",
    "crm_opportunities",
    "comms_log",
    "tasks",
    "plans",
    "workflows",
    "approvals",
    "knowledge_entries",
    "finance_entities",
    "finance_parties",
    "finance_accounts",
    "finance_deals",
    "finance_commitments",
    "finance_capital_calls",
    "finance_holdings",
    "finance_decisions",
    "gov_records",
    "gov_decisions",
    "gov_officers",
    "gov_shareholders",
    "gov_filings",
];

/// A document (`documents`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsDocument {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its title.
    pub title: String,
    /// Its folder (`/`, `/contracts/2026`).
    pub folder_path: String,
    /// Its tags.
    pub tags: Vec<String>,
    /// What kind of document it is (free text, `other` when blank).
    pub kind: String,
    /// `draft`, `active`, `archived`.
    pub status: String,
    /// Its current version (set by adding one).
    pub current_version_id: Option<String>,
    /// Its current version's content hash.
    pub content_hash: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A document's version (`document_versions`): immutable.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsDocumentVersion {
    /// Its id.
    pub id: String,
    /// Its document.
    pub document_id: String,
    /// Its number, from 1.
    pub version_no: u32,
    /// Where its file lives (or will).
    pub storage_path: String,
    /// Its text (blank for a file), at most 1 MiB of UTF-8.
    pub content: String,
    /// The SHA-256 of its content, hex.
    pub content_hash: Option<String>,
    /// Who added it.
    pub author_member_id: Option<String>,
    /// When.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A link from a document to a record (`document_links`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsDocumentLink {
    /// Its id (empty for a new one).
    pub id: String,
    /// The document.
    pub document_id: String,
    /// The record's table (`OPS_LINKABLE`).
    pub entity_type: String,
    /// The record's id.
    pub entity_id: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// A knowledge entry (`knowledge_entries`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct OpsKnowledgeEntry {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its title.
    pub title: String,
    /// `sop`, `reference`, `note`.
    pub kind: String,
    /// Its text in English.
    pub body_en: String,
    /// Its text in French.
    pub body_fr: String,
    /// Its tags.
    pub tags: Vec<String>,
    /// When a person last reviewed it.
    pub reviewed_at: Option<String>,
    /// `draft`, `active`, `archived`.
    pub status: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// When it last changed.
    pub updated_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: OpsSyncState,
}

/// The SHA-256 of a text, hex.
#[must_use]
pub fn ops_content_hash(content: &str) -> String {
    Sha256::digest(content.as_bytes())
        .iter()
        .fold(String::with_capacity(64), |mut out, b| {
            use std::fmt::Write;
            let _ = write!(out, "{b:02x}");
            out
        })
}

/// Tags: trimmed, blank ones dropped, each once (whatever the case), 60
/// characters and 50 tags at most.
fn tags(list: &[String]) -> Result<Vec<String>> {
    let mut out: Vec<String> = Vec::new();
    for t in list {
        let t = t.trim();
        if t.is_empty() {
            continue;
        }
        if t.chars().count() > 60 {
            return Err(invalid("bad_tag"));
        }
        if !out.iter().any(|o| o.eq_ignore_ascii_case(t)) {
            out.push(t.to_owned());
        }
    }
    if out.len() > 50 {
        return Err(invalid("bad_tag"));
    }
    Ok(out)
}

/// A move of a document or a knowledge entry: never back to draft.
fn record_moves(from: &str, to: &str) -> bool {
    from == to || to != "draft"
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl OpsCoreRef<'_> {
    /// The documents, the latest changed first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_documents(&self) -> Result<Vec<OpsDocument>> {
        let mut out = self.ops_list(Kind::Document, |d: &mut OpsDocument, s| d.sync = s)?;
        out.sort_by(|a, b| {
            b.updated_at
                .as_ref()
                .or(b.created_at.as_ref())
                .cmp(&a.updated_at.as_ref().or(a.created_at.as_ref()))
        });
        Ok(out)
    }

    /// Saves a document's details (offline, queued); its versions come
    /// from [`Core::ops_add_document_version`].
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`,
    /// `bad_folder`, `bad_tag`, `bad_status`, `no_version`, `not_found`).
    pub(crate) fn ops_save_document(&self, d: &OpsDocument) -> Result<String> {
        self.ops_writes(Kind::Document)?;
        let status = one_of_or(
            &d.status,
            "draft",
            &["draft", "active", "archived"],
            "bad_status",
        )?;
        let folder = if d.folder_path.trim().is_empty() {
            "/".to_owned()
        } else {
            text(&d.folder_path, 500)?
        };
        if !folder.starts_with('/') {
            return Err(invalid("bad_folder"));
        }
        let current = if d.id.trim().is_empty() {
            None
        } else {
            let before: OpsDocument = self.ops_get(Kind::Document, &d.id)?;
            if !record_moves(&before.status, &status) {
                return Err(invalid("bad_status"));
            }
            before.current_version_id
        };
        if status == "active" && current.is_none() {
            return Err(invalid("no_version"));
        }
        let kind = text(&d.kind, 60)?;
        self.ops_save(
            Kind::Document,
            &d.id,
            json!({
                "title": required(&d.title, 300, "blank_title")?, "folder_path": folder,
                "tags": tags(&d.tags)?,
                "kind": if kind.is_empty() { "other".to_owned() } else { kind },
                "status": status,
            }),
        )
    }

    /// A document's versions, by number (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_document_versions(
        &self,
        document_id: &str,
    ) -> Result<Vec<OpsDocumentVersion>> {
        let mut out: Vec<OpsDocumentVersion> = self
            .ops_list(Kind::DocumentVersion, |v: &mut OpsDocumentVersion, s| {
                v.sync = s;
            })?
            .into_iter()
            .filter(|v| v.document_id == document_id.trim())
            .collect();
        out.sort_by_key(|v| v.version_no);
        Ok(out)
    }

    /// Adds a version to a document (offline, queued): numbered after the
    /// last, at `storage_path` (blank: the organization's place for it),
    /// its text kept with it (at most 1 MiB) and its hash computed here; it
    /// becomes the document's current version. Its id.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `too_long`, `not_found`).
    pub(crate) fn ops_add_document_version(
        &self,
        document_id: &str,
        storage_path: &str,
        content: &str,
    ) -> Result<String> {
        self.ops_writes(Kind::DocumentVersion)?;
        let doc: OpsDocument = self.ops_get(Kind::Document, document_id)?;
        let n = self
            .ops_document_versions(&doc.id)?
            .iter()
            .map(|v| v.version_no)
            .max()
            .unwrap_or(0)
            + 1;
        let org = self.ops_active()?.organization_id;
        let path = text(storage_path, 1000)?;
        let path = if path.is_empty() {
            format!("{org}/{}/v{n}", doc.id)
        } else {
            path
        };
        if content.len() > MAX_CONTENT {
            return Err(invalid("too_long"));
        }
        let hash = (!content.is_empty()).then(|| ops_content_hash(content));
        let id = self.ops_save(
            Kind::DocumentVersion,
            "",
            json!({
                "document_id": doc.id, "version_no": n, "storage_path": path,
                "content": (!content.is_empty()).then_some(content),
                "content_hash": hash.clone(), "author_member_id": self.ops_my_member_id()?,
            }),
        )?;
        // Only the offline preview of what the server's document trigger
        // derives when this version lands: the pointer and hash are never
        // queued as client writes (migration 0011).
        let mut body = self.ops_body(Kind::Document, &doc.id)?;
        body["current_version_id"] = json!(id);
        body["content_hash"] = hash.map_or(Value::Null, Value::String);
        self.db()
            .ops_put_quiet(Kind::Document, &org, &doc.id, &body)?;
        Ok(id)
    }

    /// Other documents with the same content as this one (a warning; never
    /// merged).
    ///
    /// # Errors
    /// `InvalidOps("not_found")`; a store failure.
    pub(crate) fn ops_document_duplicates(&self, id: &str) -> Result<Vec<String>> {
        let d: OpsDocument = self.ops_get(Kind::Document, id)?;
        let Some(hash) = d.content_hash else {
            return Ok(Vec::new());
        };
        Ok(self
            .ops_documents()?
            .into_iter()
            .filter(|o| o.id != d.id && o.content_hash.as_deref() == Some(hash.as_str()))
            .map(|o| o.id)
            .collect())
    }

    /// The links from documents to records (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_document_links(&self) -> Result<Vec<OpsDocumentLink>> {
        self.ops_list(Kind::DocumentLink, |l: &mut OpsDocumentLink, s| l.sync = s)
    }

    /// The documents linked to a record (offline): records surface their
    /// documents by link.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_documents_for(
        &self,
        entity_type: &str,
        entity_id: &str,
    ) -> Result<Vec<OpsDocument>> {
        let linked: Vec<String> = self
            .ops_document_links()?
            .into_iter()
            .filter(|l| l.entity_type == entity_type && l.entity_id == entity_id.trim())
            .map(|l| l.document_id)
            .collect();
        Ok(self
            .ops_documents()?
            .into_iter()
            .filter(|d| linked.contains(&d.id))
            .collect())
    }

    /// Links a document to a record (offline, queued), once.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `immutable`, `bad_entity`, `duplicate`,
    /// `not_found`).
    pub(crate) fn ops_save_document_link(&self, l: &OpsDocumentLink) -> Result<String> {
        self.ops_writes(Kind::DocumentLink)?;
        let doc = self.ops_ref_required(Kind::Document, &l.document_id, "not_found")?;
        let entity_type = one_of(l.entity_type.trim(), &OPS_LINKABLE, "bad_entity")?;
        let Value::String(entity) = optional_id(Some(&l.entity_id))? else {
            return Err(invalid("not_found"));
        };
        let kind = crate::ops::Kind::ALL
            .into_iter()
            .find(|k| k.table() == entity_type)
            .ok_or_else(|| invalid("bad_entity"))?;
        if !self.ops_reaches(kind)? || !self.ops_exists(kind, &entity)? {
            return Err(invalid("not_found"));
        }
        if self.ops_is_activation_preview(kind, &entity)? {
            return Err(invalid("immutable"));
        }
        if self.ops_document_links()?.iter().any(|o| {
            o.id != l.id.trim()
                && o.document_id == doc
                && o.entity_type == entity_type
                && o.entity_id == entity
        }) {
            return Err(invalid("duplicate"));
        }
        self.ops_save(
            Kind::DocumentLink,
            &l.id,
            json!({ "document_id": doc, "entity_type": entity_type, "entity_id": entity }),
        )
    }

    /// The knowledge entries, by title (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn ops_knowledge(&self) -> Result<Vec<OpsKnowledgeEntry>> {
        let mut out = self.ops_list(Kind::Knowledge, |k: &mut OpsKnowledgeEntry, s| k.sync = s)?;
        out.sort_by_key(|k| k.title.to_lowercase());
        Ok(out)
    }

    /// Saves a knowledge entry (offline, queued); nothing returns to draft.
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `blank_title`, `too_long`, `bad_kind`,
    /// `bad_tag`, `bad_status`, `not_found`).
    pub(crate) fn ops_save_knowledge(&self, k: &OpsKnowledgeEntry) -> Result<String> {
        self.ops_writes(Kind::Knowledge)?;
        let status = one_of_or(
            &k.status,
            "draft",
            &["draft", "active", "archived"],
            "bad_status",
        )?;
        if !k.id.trim().is_empty() {
            let before: OpsKnowledgeEntry = self.ops_get(Kind::Knowledge, &k.id)?;
            if !record_moves(&before.status, &status) {
                return Err(invalid("bad_status"));
            }
        }
        self.ops_save(
            Kind::Knowledge,
            &k.id,
            json!({
                "title": required(&k.title, 300, "blank_title")?,
                "kind": one_of_or(&k.kind, "note", &["sop", "reference", "note"], "bad_kind")?,
                "body_en": text(&k.body_en, 100_000)?, "body_fr": text(&k.body_fr, 100_000)?,
                "tags": tags(&k.tags)?, "status": status,
            }),
        )
    }

    /// Marks a knowledge entry reviewed now (offline, queued).
    ///
    /// # Errors
    /// `InvalidOps` (`not_allowed`, `not_found`).
    pub(crate) fn ops_mark_knowledge_reviewed(&self, id: &str) -> Result<()> {
        self.ops_writes(Kind::Knowledge)?;
        let k: OpsKnowledgeEntry = self.ops_get(Kind::Knowledge, id)?;
        self.ops_save(
            Kind::Knowledge,
            &k.id,
            json!({ "reviewed_at": now_rfc3339() }),
        )
        .map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ops::testkit::*;

    #[test]
    fn a_document_mints_versions_and_is_active_only_with_one() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        assert_eq!(
            refused(core.ops().ops_save_document(&OpsDocument {
                title: "Lease".into(),
                folder_path: "contracts".into(),
                ..Default::default()
            })),
            "bad_folder"
        );
        let doc = core
            .ops()
            .ops_save_document(&OpsDocument {
                title: "Lease".into(),
                folder_path: "/contracts".into(),
                tags: vec![
                    " lease ".into(),
                    "Lease".into(),
                    String::new(),
                    "2026".into(),
                ],
                ..Default::default()
            })
            .unwrap();
        let d = core.ops().ops_documents().unwrap().remove(0);
        assert_eq!(d.tags, vec!["lease", "2026"]);
        assert_eq!((d.kind.as_str(), d.status.as_str()), ("other", "draft"));
        let mut active = d.clone();
        active.status = "active".into();
        assert_eq!(refused(core.ops().ops_save_document(&active)), "no_version");
        let v1 = core
            .ops()
            .ops_add_document_version(&doc, "", "First text")
            .unwrap();
        let v2 = core
            .ops()
            .ops_add_document_version(&doc, "", "Second text")
            .unwrap();
        let versions = core.ops().ops_document_versions(&doc).unwrap();
        assert_eq!(
            versions.iter().map(|v| v.version_no).collect::<Vec<_>>(),
            vec![1, 2]
        );
        assert_eq!(versions[1].storage_path, format!("{org}/{doc}/v2"));
        assert_eq!(versions[1].content, "Second text");
        assert_eq!(
            refused(
                core.ops()
                    .ops_add_document_version(&doc, "", &"x".repeat(1_048_577))
            ),
            "too_long"
        );
        assert_eq!(
            versions[1].content_hash.as_deref(),
            Some(ops_content_hash("Second text").as_str())
        );
        let d = core.ops().ops_documents().unwrap().remove(0);
        assert_eq!(d.current_version_id.as_deref(), Some(v2.as_str()));
        core.ops().ops_save_document(&active).unwrap();
        let mut back = active.clone();
        back.status = "draft".into();
        assert_eq!(refused(core.ops().ops_save_document(&back)), "bad_status");
        // Immutable: a version is never saved over or deleted on its own.
        assert_eq!(
            refused(core.ops().ops_delete_record("document_version", &v1)),
            "immutable"
        );
        // Sent in order: the document first (as a draft, no version), then
        // its versions (inserted, never upserted), then its current version.
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        let first = s.sent.iter().find(|(t, _)| t == "documents").unwrap();
        assert!(first.1["current_version_id"].is_null());
        assert_eq!(first.1["status"], json!("draft"));
        assert!(s.log.contains(&"insert document_versions".to_owned()));
        assert!(!s.log.contains(&"upsert document_versions".to_owned()));
        assert_eq!(s.tables["documents"][&doc]["current_version_id"], json!(v2));
        assert_eq!(s.tables["documents"][&doc]["status"], json!("active"));
    }

    #[test]
    fn a_lost_document_version_response_replays_only_the_row_that_arrived() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let doc = core
            .ops()
            .ops_save_document(&OpsDocument {
                title: "Lease".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_add_document_version(&doc, "", "First text")
            .unwrap();
        core.sync().unwrap();

        // Another device filed version 2 first. This device still proposes 2;
        // the committed first attempt was serialized by the server to 3 before
        // its response was lost.
        let elsewhere = uuid::Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("document_versions")
            .unwrap()
            .insert(
                elsewhere.clone(),
                json!({
                    "id": elsewhere, "organization_id": org, "document_id": doc,
                    "version_no": 2, "storage_path": format!("{org}/{doc}/v2"),
                    "content": "Elsewhere", "content_hash": ops_content_hash("Elsewhere"),
                    "created_at": "2026-11-23T12:00:00Z"
                }),
            );
        let mine = core
            .ops()
            .ops_add_document_version(&doc, "", "Mine")
            .unwrap();
        let mut arrived = core.ops().ops_body(Kind::DocumentVersion, &mine).unwrap();
        arrived["organization_id"] = json!(org);
        arrived["version_no"] = json!(3);
        arrived["storage_path"] = json!(format!("{org}/{doc}/v3"));
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("document_versions".into())
            .or_default()
            .insert(mine.clone(), arrived);
        core.sync().unwrap();
        let mine_row = core
            .ops()
            .ops_document_versions(&doc)
            .unwrap()
            .into_iter()
            .find(|v| v.id == mine)
            .unwrap();
        assert_eq!(
            mine_row.sync.error, None,
            "the exact arrival is the lost response"
        );
        assert_eq!(mine_row.version_no, 3);

        let altered_id = core
            .ops()
            .ops_add_document_version(&doc, "", "This device wrote these words")
            .unwrap();
        let mut altered = core
            .ops()
            .ops_body(Kind::DocumentVersion, &altered_id)
            .unwrap();
        altered["organization_id"] = json!(org);
        altered["content"] = json!("different words already on the server");
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("document_versions".into())
            .or_default()
            .insert(altered_id.clone(), altered);
        core.sync().unwrap();
        let altered_row = core
            .ops()
            .ops_document_versions(&doc)
            .unwrap()
            .into_iter()
            .find(|v| v.id == altered_id)
            .unwrap();
        assert_eq!(altered_row.sync.error.as_deref(), Some("key_conflict"));
    }

    #[test]
    fn the_server_numbers_a_version_minted_past_another_device() {
        let fake = Fake::default();
        let (core, org) = org(&fake);
        let doc = core
            .ops()
            .ops_save_document(&OpsDocument {
                title: "Lease".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_add_document_version(&doc, "", "First text")
            .unwrap();
        core.sync().unwrap();

        // Another device minted its own second version while this one was
        // away. This device still calculates 2; the server serializes the
        // immutable row to 3 and files it as current in the same transaction.
        let elsewhere = uuid::Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("document_versions")
            .unwrap()
            .insert(
                elsewhere.clone(),
                json!({
                    "id": elsewhere, "organization_id": org, "document_id": doc,
                    "version_no": 2, "storage_path": format!("{org}/{doc}/v2"),
                    "content": "Elsewhere", "content_hash": ops_content_hash("Elsewhere"),
                    "created_at": "2026-11-23T12:00:00Z"
                }),
            );
        let mine = core
            .ops()
            .ops_add_document_version(&doc, "", "Mine")
            .unwrap();
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert_eq!(s.tables["document_versions"][&mine]["version_no"], json!(3));
        assert_eq!(
            s.tables["document_versions"][&mine]["storage_path"],
            json!(format!("{org}/{doc}/v3"))
        );
        assert_eq!(
            s.tables["documents"][&doc]["current_version_id"],
            json!(mine)
        );
        assert_eq!(s.tables["documents"][&doc]["status"], json!("draft"));
        drop(s);
        let mine = core.ops().ops_document_versions(&doc).unwrap().remove(2);
        assert_eq!(mine.version_no, 3);
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn a_duplicate_warns_and_links_surface_documents() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let a = core
            .ops()
            .ops_save_document(&OpsDocument {
                title: "Bylaws".into(),
                ..Default::default()
            })
            .unwrap();
        let b = core
            .ops()
            .ops_save_document(&OpsDocument {
                title: "Bylaws (copy)".into(),
                ..Default::default()
            })
            .unwrap();
        core.ops()
            .ops_add_document_version(&a, "", "Same words")
            .unwrap();
        core.ops()
            .ops_add_document_version(&b, "", "Same words")
            .unwrap();
        assert_eq!(
            core.ops().ops_document_duplicates(&a).unwrap(),
            vec![b.clone()]
        );
        assert_eq!(core.ops().ops_documents().unwrap().len(), 2, "never merged");
        let task = core
            .ops()
            .ops_save_task(&crate::ops_work::OpsTask {
                title: "Adopt".into(),
                ..Default::default()
            })
            .unwrap();
        let link = OpsDocumentLink {
            document_id: a.clone(),
            entity_type: "tasks".into(),
            entity_id: task.clone(),
            ..Default::default()
        };
        core.ops().ops_save_document_link(&link).unwrap();
        assert_eq!(
            refused(core.ops().ops_save_document_link(&link)),
            "duplicate"
        );
        assert_eq!(
            refused(core.ops().ops_save_document_link(&OpsDocumentLink {
                entity_type: "payroll".into(),
                ..link.clone()
            })),
            "bad_entity"
        );
        assert_eq!(
            core.ops().ops_documents_for("tasks", &task).unwrap()[0].id,
            a
        );
        let preview = uuid::Uuid::new_v4().to_string();
        let org = core.ops().ops_active().unwrap().organization_id;
        core.db()
            .ops_put_quiet(
                crate::ops::Kind::Task,
                &org,
                &preview,
                &serde_json::json!({
                    "id": preview,
                    "title": "Preview",
                    "status": "open",
                    crate::ops::ACTIVATION_PREVIEW: true,
                }),
            )
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_document_link(&OpsDocumentLink {
                entity_id: preview.clone(),
                ..link.clone()
            })),
            "immutable",
            "a preview is not yet a record a document may point to"
        );
        assert_eq!(
            refused(core.ops().ops_save_document_link(&OpsDocumentLink {
                entity_id: uuid::Uuid::new_v4().to_string(),
                ..link.clone()
            })),
            "not_found"
        );
        let offered: Vec<_> = core
            .ops()
            .ops_records_of("tasks")
            .unwrap()
            .into_iter()
            .map(|r| r.id)
            .collect();
        assert!(offered.contains(&task));
        assert!(
            !offered.contains(&preview),
            "a preview is not offered for a link or approval"
        );
        // A document's deletion takes its versions and links.
        core.ops().ops_delete_record("document", &a).unwrap();
        assert_eq!(core.ops().ops_document_links().unwrap().len(), 0);
        assert_eq!(core.ops().ops_document_versions(&a).unwrap().len(), 0);
    }

    #[test]
    fn knowledge_is_reviewed_by_a_person_and_never_returns_to_draft() {
        let fake = Fake::default();
        let (core, _) = org(&fake);
        let id = core
            .ops()
            .ops_save_knowledge(&OpsKnowledgeEntry {
                title: "Month-end close".into(),
                kind: "sop".into(),
                body_en: "Reconcile, then report.".into(),
                body_fr: "Rapprocher, puis rendre compte.".into(),
                status: "active".into(),
                ..Default::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.ops().ops_save_knowledge(&OpsKnowledgeEntry {
                title: "x".into(),
                kind: "faq".into(),
                ..Default::default()
            })),
            "bad_kind"
        );
        let mut k = core.ops().ops_knowledge().unwrap().remove(0);
        assert!(k.reviewed_at.is_none());
        core.ops().ops_mark_knowledge_reviewed(&id).unwrap();
        assert!(core.ops().ops_knowledge().unwrap()[0].reviewed_at.is_some());
        k.status = "draft".into();
        assert_eq!(refused(core.ops().ops_save_knowledge(&k)), "bad_status");
        k.status = "archived".into();
        core.ops().ops_save_knowledge(&k).unwrap();
        let home = core.ops().ops_home("").unwrap();
        assert_eq!(home.recent_records[0].kind, "knowledge");
    }
}
