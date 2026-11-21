-- 15 — the portfolio as the device last read it (portfolio.rs; Invest):
-- holdings, prices, exchange rates, the daily whole-book values, the
-- market index's closes and what changed overnight. A copy of the
-- server's rows, replaced whole on every sync and wiped on sign-out;
-- nothing here is written by the holder. Amounts are decimal text.
CREATE TABLE positions (
  id                TEXT PRIMARY KEY,
  account_id        TEXT NOT NULL,
  asset_class       TEXT NOT NULL,
  symbol            TEXT NOT NULL,
  quantity          TEXT NOT NULL,
  avg_cost          TEXT NOT NULL,
  currency          TEXT NOT NULL,
  target_weight_pct TEXT,
  last_price        TEXT
) STRICT;
-- One row per instrument and source: the holder's own mark ('manual')
-- beside the feed's.
CREATE TABLE price_marks (
  asset_class TEXT NOT NULL,
  symbol      TEXT NOT NULL,
  source      TEXT NOT NULL,
  price       TEXT NOT NULL,
  currency    TEXT,
  quote_name  TEXT,
  as_of       TEXT NOT NULL,
  PRIMARY KEY (asset_class, symbol, source)
) STRICT;
CREATE TABLE fx_rates (
  from_ccy TEXT NOT NULL,
  to_ccy   TEXT NOT NULL,
  rate     TEXT NOT NULL,
  as_of    TEXT NOT NULL,
  PRIMARY KEY (from_ccy, to_ccy)
) STRICT;
-- The server's daily value of the whole book (its verdict, never
-- recomputed here).
CREATE TABLE book_marks (
  mark_date TEXT PRIMARY KEY,
  value     TEXT NOT NULL,
  currency  TEXT NOT NULL
) STRICT;
CREATE TABLE index_marks (
  symbol    TEXT NOT NULL,
  mark_date TEXT NOT NULL,
  close     TEXT NOT NULL,
  PRIMARY KEY (symbol, mark_date)
) STRICT;
-- The daily check's new insights, in both languages as the server wrote
-- them.
CREATE TABLE overnight (
  id         TEXT PRIMARY KEY,
  title      TEXT NOT NULL,
  body       TEXT,
  title_fr   TEXT,
  body_fr    TEXT,
  created_at TEXT NOT NULL
) STRICT;
