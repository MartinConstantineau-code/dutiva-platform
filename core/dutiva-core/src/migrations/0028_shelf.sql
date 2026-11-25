-- 28 — Dutiva Library's shelf (shelf.rs; ADR-0028): the person's items,
-- their collections and the words to search them by. An item's bytes are
-- never here: they are sealed in `shelf@1` chunks and kept by the app
-- (a file per item on a device, the site's private files in a browser);
-- this keeps what opens them (the header and the wrapped file key) and
-- what describes them.
CREATE TABLE shelf_items (
  id          TEXT PRIMARY KEY,
  kind        TEXT NOT NULL,
  mime        TEXT NOT NULL,
  playable    INTEGER NOT NULL,
  title       TEXT NOT NULL,
  file_name   TEXT NOT NULL,
  size        INTEGER NOT NULL,
  place       TEXT NOT NULL DEFAULT 'device',
  header      BLOB NOT NULL,
  wrapped_key BLOB NOT NULL,
  tags        TEXT NOT NULL DEFAULT '[]',
  notes       TEXT NOT NULL DEFAULT '',
  author      TEXT,
  pages       INTEGER,
  thumbnail   BLOB,
  locator     TEXT,
  fraction    REAL,
  left_at     TEXT,
  added_at    TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  deleted_at  TEXT
) STRICT;

CREATE INDEX shelf_items_live ON shelf_items (deleted_at, added_at);

CREATE TABLE shelf_collections (
  id         TEXT PRIMARY KEY,
  name       TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE shelf_members (
  collection_id TEXT NOT NULL REFERENCES shelf_collections (id) ON DELETE CASCADE,
  item_id       TEXT NOT NULL REFERENCES shelf_items (id) ON DELETE CASCADE,
  PRIMARY KEY (collection_id, item_id)
) STRICT;

-- Search runs on the device (decision 5): an item's title; its tags,
-- notes and author; and the words read from its file, inside the
-- encrypted store.
CREATE VIRTUAL TABLE shelf_text USING fts5 (
  item_id UNINDEXED,
  title,
  meta,
  body,
  tokenize = 'unicode61 remove_diacritics 2'
);
