-- 21 — headlines as the device last read them (news.rs; Invest): the
-- shared feed's rows for what the holder holds and watches, in the
-- server's order (newest first), and the sources the holder muted. A
-- copy of the server's rows, replaced whole on every sync and wiped on
-- sign-out; a mute lands here once the server has it.
CREATE TABLE headlines (
  id           TEXT PRIMARY KEY,
  seq          INTEGER NOT NULL,
  symbol       TEXT NOT NULL,
  title        TEXT NOT NULL,
  url          TEXT NOT NULL,
  source       TEXT,
  published_at TEXT,
  via_theme    TEXT,
  kind         TEXT
) STRICT;
CREATE TABLE news_mutes (
  source TEXT PRIMARY KEY
) STRICT;
