-- 35 — Invest calls as the device last read them (calls.rs, ADR-0036).
-- The server computes them; the device stores and renders, never decides.

CREATE TABLE invest_calls (
  id               TEXT PRIMARY KEY,
  symbol           TEXT NOT NULL,
  asset_class      TEXT NOT NULL,
  stance           TEXT NOT NULL,
  reasons          TEXT NOT NULL,
  entry            TEXT NOT NULL,
  exit_plan        TEXT,
  size             TEXT NOT NULL,
  placement        TEXT NOT NULL,
  defaults_used    INTEGER NOT NULL,
  missing          TEXT NOT NULL,
  mark             TEXT,
  mark_as_of       TEXT,
  sleeve           TEXT,
  benchmark_symbol TEXT,
  benchmark_mark   TEXT,
  issued_at        TEXT NOT NULL
) STRICT;
CREATE INDEX invest_calls_symbol ON invest_calls (asset_class, symbol);

CREATE TABLE invest_call_scores (
  call_id                     TEXT NOT NULL,
  horizon_months              INTEGER NOT NULL,
  symbol                      TEXT NOT NULL,
  asset_class                 TEXT NOT NULL,
  stance                      TEXT NOT NULL,
  reasons                     TEXT NOT NULL,
  sleeve                      TEXT,
  benchmark_symbol            TEXT,
  symbol_return_pct           TEXT,
  benchmark_return_pct        TEXT,
  excess_vs_benchmark_pct     TEXT,
  excess_vs_doing_nothing_pct TEXT,
  measured_at                 TEXT NOT NULL,
  PRIMARY KEY (call_id, horizon_months)
) STRICT;
