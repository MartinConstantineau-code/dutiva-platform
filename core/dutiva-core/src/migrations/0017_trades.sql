-- 17 — trades as the device last read them (trades.rs; Invest): orders
-- from draft to done, how each went through, the watchlist, recurring
-- contributions and the holder's saved "what if" scenarios. A copy of
-- the server's rows, replaced whole on every sync and wiped on sign-out;
-- a write lands here only once the server has answered. Amounts are
-- decimal text.
CREATE TABLE orders (
  id              TEXT PRIMARY KEY,
  account_id      TEXT NOT NULL,
  asset_class     TEXT NOT NULL,
  symbol          TEXT NOT NULL,
  side            TEXT NOT NULL,
  quantity        TEXT NOT NULL,
  mode            TEXT NOT NULL,
  order_type      TEXT NOT NULL,
  limit_price     TEXT,
  status          TEXT NOT NULL,
  signal_id       TEXT,
  strategy_id     TEXT,
  requested_price TEXT,
  executed_price  TEXT,
  executed_at     TEXT,
  note            TEXT,
  error           TEXT,
  cooling_until   TEXT,
  override_reason TEXT,
  created_at      TEXT NOT NULL
) STRICT;
CREATE TABLE order_fills (
  id               TEXT PRIMARY KEY,
  order_id         TEXT,
  account_id       TEXT,
  asset_class      TEXT,
  symbol           TEXT,
  side             TEXT,
  quantity         TEXT NOT NULL,
  price            TEXT NOT NULL,
  avg_cost_at_fill TEXT,
  filled_at        TEXT NOT NULL
) STRICT;
CREATE TABLE watchlist (
  id          TEXT PRIMARY KEY,
  asset_class TEXT NOT NULL,
  symbol      TEXT NOT NULL,
  created_at  TEXT NOT NULL
) STRICT;
CREATE TABLE recurring (
  id          TEXT PRIMARY KEY,
  account_id  TEXT NOT NULL,
  amount      TEXT NOT NULL,
  cadence     TEXT NOT NULL,
  next_run_on TEXT NOT NULL,
  enabled     INTEGER NOT NULL,
  seq         INTEGER NOT NULL
) STRICT;
CREATE TABLE scenarios (
  id     TEXT PRIMARY KEY,
  name   TEXT NOT NULL,
  shocks TEXT NOT NULL,
  seq    INTEGER NOT NULL
) STRICT;
