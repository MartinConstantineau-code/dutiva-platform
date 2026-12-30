CREATE TABLE economie_ai_settings (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  device_consent_at_ms INTEGER,
  own_endpoint_consent_at_ms INTEGER,
  endpoint_url TEXT CHECK (endpoint_url IS NULL OR length(endpoint_url) BETWEEN 1 AND 2048),
  endpoint_model TEXT CHECK (endpoint_model IS NULL OR length(endpoint_model) BETWEEN 1 AND 200),
  endpoint_key TEXT CHECK (endpoint_key IS NULL OR length(endpoint_key) BETWEEN 1 AND 2048),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms > 0),
  CHECK (device_consent_at_ms IS NULL OR device_consent_at_ms > 0),
  CHECK (own_endpoint_consent_at_ms IS NULL OR own_endpoint_consent_at_ms > 0),
  CHECK ((endpoint_url IS NULL) = (endpoint_model IS NULL)),
  CHECK (endpoint_url IS NOT NULL OR endpoint_key IS NULL),
  CHECK (endpoint_model IS NULL OR endpoint_key IS NULL OR length(endpoint_key) > 0)
) STRICT;

CREATE TABLE economie_ai_audits (
  id TEXT PRIMARY KEY,
  operation_id TEXT NOT NULL UNIQUE CHECK (length(operation_id) BETWEEN 1 AND 128),
  execution_mode TEXT NOT NULL CHECK (execution_mode IN ('own_endpoint')),
  language TEXT NOT NULL CHECK (language IN ('en','fr')),
  model TEXT CHECK (model IS NULL OR length(model) BETWEEN 1 AND 200),
  endpoint_host TEXT CHECK (endpoint_host IS NULL OR length(endpoint_host) BETWEEN 1 AND 260),
  context_hash TEXT NOT NULL CHECK (length(context_hash) = 64),
  prompt_bytes INTEGER NOT NULL CHECK (prompt_bytes >= 0),
  response_bytes INTEGER NOT NULL CHECK (response_bytes >= 0),
  transaction_count INTEGER NOT NULL CHECK (transaction_count >= 0),
  outcome TEXT NOT NULL CHECK (outcome IN ('validated','rejected','safety_blocked','transport_failed','unavailable')),
  error_code TEXT CHECK (error_code IS NULL OR length(error_code) BETWEEN 1 AND 80),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  CHECK ((outcome = 'validated') = (error_code IS NULL))
) STRICT;

CREATE INDEX economie_ai_audits_by_time ON economie_ai_audits (created_at_ms, id);
