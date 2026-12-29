CREATE TABLE economie_accounts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
  account_type TEXT NOT NULL CHECK (account_type IN ('chequing','credit_card','savings','cash')),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  balance_minor INTEGER NOT NULL CHECK (abs(balance_minor) <= 1000000000),
  credit_limit_minor INTEGER NOT NULL CHECK (credit_limit_minor BETWEEN 0 AND 1000000000),
  legacy_default_account INTEGER NOT NULL DEFAULT 0 CHECK (legacy_default_account IN (0,1)),
  last_reconciled_at_ms INTEGER NOT NULL CHECK (last_reconciled_at_ms >= 0),
  last_reconciled_on TEXT CHECK (last_reconciled_on IS NULL OR last_reconciled_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK ((account_type = 'credit_card') OR credit_limit_minor = 0),
  CHECK ((last_reconciled_at_ms = 0) = (last_reconciled_on IS NULL)),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_operations (
  operation_id TEXT PRIMARY KEY CHECK (length(operation_id) BETWEEN 1 AND 128),
  mutation_kind TEXT NOT NULL CHECK (length(mutation_kind) BETWEEN 1 AND 64),
  canonical_payload_hash TEXT NOT NULL CHECK (length(canonical_payload_hash) = 64),
  result_table TEXT CHECK (result_table IS NULL OR result_table IN ('accounts','categories','budget_allocations','transactions','recurring_rules','recurring_occurrences','reconciliations','backup_receipts','import_receipts')),
  result_id TEXT CHECK (result_id IS NULL OR length(result_id) BETWEEN 1 AND 128),
  result_summary TEXT,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE TABLE economie_reconciliations (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES economie_accounts(id),
  previous_balance_minor INTEGER NOT NULL CHECK (abs(previous_balance_minor) <= 1000000000),
  actual_balance_minor INTEGER NOT NULL CHECK (abs(actual_balance_minor) <= 1000000000),
  difference_minor INTEGER NOT NULL CHECK (abs(difference_minor) <= 2000000000),
  reconciled_at_ms INTEGER NOT NULL CHECK (reconciled_at_ms > 0),
  reconciled_on TEXT NOT NULL CHECK (reconciled_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  operation_id TEXT NOT NULL REFERENCES economie_operations(operation_id),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= reconciled_at_ms),
  CHECK (difference_minor = actual_balance_minor - previous_balance_minor)
) STRICT;

CREATE TABLE economie_categories (
  id TEXT PRIMARY KEY,
  name TEXT CHECK (name IS NULL OR length(name) BETWEEN 1 AND 40),
  semantic_key TEXT UNIQUE CHECK (semantic_key IS NULL OR length(semantic_key) BETWEEN 1 AND 40),
  icon_key TEXT NOT NULL CHECK (length(icon_key) BETWEEN 1 AND 30),
  color_key TEXT NOT NULL CHECK (length(color_key) BETWEEN 1 AND 20),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK ((semantic_key IS NULL AND name IS NOT NULL) OR (semantic_key IS NOT NULL AND name IS NULL)),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

INSERT INTO economie_categories (
  id, name, semantic_key, icon_key, color_key, currency, created_at_ms, updated_at_ms
) VALUES (
  'semantic-uncategorized', NULL, 'uncategorized', 'uncategorized', 'neutral', 'CAD', 1, 1
);

CREATE TABLE economie_budget_allocations (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL REFERENCES economie_categories(id),
  effective_month TEXT NOT NULL CHECK (effective_month GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]'),
  limit_minor INTEGER CHECK (limit_minor IS NULL OR limit_minor BETWEEN 0 AND 1000000000),
  legacy_source TEXT,
  legacy_source_id TEXT,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  UNIQUE (category_id, effective_month),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128)
) STRICT;

CREATE TABLE economie_transactions (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
  amount_minor INTEGER NOT NULL CHECK (amount_minor BETWEEN 1 AND 1000000000),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  category_id TEXT REFERENCES economie_categories(id),
  category_name TEXT CHECK (category_name IS NULL OR length(category_name) BETWEEN 1 AND 40),
  mood_tag TEXT CHECK (mood_tag IS NULL OR mood_tag IN ('planned','essential','treat','impulse')),
  note TEXT CHECK (note IS NULL OR length(note) <= 200),
  occurred_on TEXT NOT NULL CHECK (occurred_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  occurred_at_ms INTEGER CHECK (occurred_at_ms IS NULL OR occurred_at_ms > 0),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('expense','refund','income','transfer')),
  is_pre_tax_income INTEGER NOT NULL DEFAULT 0 CHECK (is_pre_tax_income IN (0,1)),
  is_tax_deductible INTEGER NOT NULL DEFAULT 0 CHECK (is_tax_deductible IN (0,1)),
  tax_category TEXT CHECK (tax_category IS NULL OR length(tax_category) <= 40),
  account_id TEXT REFERENCES economie_accounts(id),
  account_delta_minor INTEGER,
  transfer_to_amount_minor INTEGER,
  transfer_to_account_delta_minor INTEGER,
  transfer_to_account_id TEXT REFERENCES economie_accounts(id),
  reconciliation_adjustment INTEGER NOT NULL DEFAULT 0 CHECK (reconciliation_adjustment IN (0,1)),
  reconciliation_account_id TEXT REFERENCES economie_accounts(id),
  recurring_rule_id TEXT REFERENCES economie_recurring_rules(id),
  recurring_period_key TEXT CHECK (recurring_period_key IS NULL OR recurring_period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  legacy_linked_debt_id TEXT,
  legacy_debt_balance_reduction_minor INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK (entry_type = 'transfer' OR amount_minor <= 100000000),
  CHECK (entry_type NOT IN ('expense','refund') OR category_id IS NOT NULL),
  CHECK (is_pre_tax_income = 0 OR entry_type = 'income'),
  CHECK (is_tax_deductible = 0 OR entry_type = 'expense'),
  CHECK (mood_tag IS NULL OR entry_type = 'expense'),
  CHECK (tax_category IS NULL OR is_tax_deductible = 1),
  CHECK (account_delta_minor IS NULL OR abs(account_delta_minor) <= 1000000000),
  CHECK (transfer_to_amount_minor IS NULL OR transfer_to_amount_minor BETWEEN 1 AND 1000000000),
  CHECK (transfer_to_amount_minor IS NULL OR transfer_to_account_id IS NOT NULL),
  CHECK (transfer_to_account_delta_minor IS NULL OR abs(transfer_to_account_delta_minor) <= 1000000000),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_debt_balance_reduction_minor BETWEEN 0 AND 1000000000),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_debt_balance_reduction_minor <= amount_minor),
  CHECK (legacy_linked_debt_id IS NULL OR length(legacy_linked_debt_id) BETWEEN 1 AND 128),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_linked_debt_id IS NOT NULL),
  CHECK (account_delta_minor IS NULL OR account_id IS NOT NULL),
  CHECK (transfer_to_account_delta_minor IS NULL OR transfer_to_account_id IS NOT NULL),
  CHECK (transfer_to_account_id IS NULL OR account_id IS NOT NULL),
  CHECK (transfer_to_account_id IS NULL OR transfer_to_account_id <> account_id),
  CHECK ((reconciliation_adjustment = 0) = (reconciliation_account_id IS NULL)),
  CHECK (reconciliation_adjustment = 0 OR entry_type IN ('expense','refund','income')),
  CHECK (reconciliation_adjustment = 0 OR (account_id IS NULL AND account_delta_minor IS NULL AND transfer_to_account_id IS NULL)),
  CHECK ((recurring_rule_id IS NULL) = (recurring_period_key IS NULL))
) STRICT;

CREATE UNIQUE INDEX economie_transactions_recurring_period_unique
  ON economie_transactions (recurring_rule_id, recurring_period_key)
  WHERE recurring_rule_id IS NOT NULL;
CREATE INDEX economie_transactions_by_date ON economie_transactions (occurred_on, occurred_at_ms);
CREATE INDEX economie_transactions_by_category_month ON economie_transactions (category_id, occurred_on);
CREATE INDEX economie_transactions_by_account ON economie_transactions (account_id, occurred_on);

CREATE TABLE economie_recurring_rules (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
  amount_minor INTEGER NOT NULL CHECK (amount_minor BETWEEN 1 AND 100000000),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('expense','refund','income')),
  category_id TEXT REFERENCES economie_categories(id),
  category_name TEXT CHECK (category_name IS NULL OR length(category_name) BETWEEN 1 AND 40),
  account_id TEXT REFERENCES economie_accounts(id),
  cadence TEXT NOT NULL CHECK (cadence IN ('weekly','biweekly','semimonthly','monthly')),
  next_due_on TEXT NOT NULL CHECK (next_due_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  active INTEGER NOT NULL CHECK (active IN (0,1)),
  automation_enabled INTEGER NOT NULL DEFAULT 1 CHECK (automation_enabled IN (0,1)),
  last_logged_period_key TEXT CHECK (last_logged_period_key IS NULL OR last_logged_period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  anchor_day_of_month INTEGER NOT NULL CHECK (anchor_day_of_month BETWEEN 0 AND 31),
  legacy_auto_log_enabled INTEGER NOT NULL DEFAULT 0 CHECK (legacy_auto_log_enabled IN (0,1)),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK (entry_type NOT IN ('expense','refund') OR category_id IS NOT NULL),
  CHECK (cadence <> 'monthly' OR anchor_day_of_month BETWEEN 1 AND 31),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

CREATE INDEX economie_recurring_rules_due ON economie_recurring_rules (active, automation_enabled, next_due_on);

CREATE TABLE economie_recurring_occurrences (
  id TEXT PRIMARY KEY,
  recurring_rule_id TEXT NOT NULL REFERENCES economie_recurring_rules(id),
  period_key TEXT NOT NULL CHECK (period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  outcome TEXT NOT NULL CHECK (outcome IN ('logged','skipped','review_required')),
  transaction_id TEXT,
  review_reason TEXT CHECK (review_reason IS NULL OR length(review_reason) BETWEEN 1 AND 64),
  transaction_deleted_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  UNIQUE (recurring_rule_id, period_key),
  CHECK ((outcome = 'logged') = (transaction_id IS NOT NULL)),
  CHECK ((outcome = 'review_required') = (review_reason IS NOT NULL)),
  CHECK (outcome = 'logged' OR transaction_deleted_at_ms IS NULL),
  CHECK (transaction_deleted_at_ms IS NULL OR transaction_deleted_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_balance_effects (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES economie_accounts(id),
  effect_kind TEXT NOT NULL CHECK (effect_kind IN ('transaction_post','transaction_edit_correction','transaction_delete_reversal','reconciliation')),
  transaction_id TEXT CHECK (transaction_id IS NULL OR length(transaction_id) BETWEEN 1 AND 128),
  reconciliation_id TEXT REFERENCES economie_reconciliations(id),
  delta_minor INTEGER NOT NULL CHECK (delta_minor <> 0 AND abs(delta_minor) <= 2000000000),
  previous_balance_minor INTEGER NOT NULL CHECK (abs(previous_balance_minor) <= 1000000000),
  resulting_balance_minor INTEGER NOT NULL CHECK (abs(resulting_balance_minor) <= 1000000000),
  operation_id TEXT NOT NULL REFERENCES economie_operations(operation_id),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  CHECK (resulting_balance_minor = previous_balance_minor + delta_minor),
  CHECK ((effect_kind = 'reconciliation') = (reconciliation_id IS NOT NULL)),
  CHECK ((effect_kind = 'reconciliation') = (transaction_id IS NULL))
) STRICT;

CREATE TABLE economie_vault_identity (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  vault_id TEXT NOT NULL CHECK (length(vault_id) BETWEEN 16 AND 64),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE TABLE economie_tombstones (
  subject_table TEXT NOT NULL CHECK (subject_table IN ('accounts','categories','budget_allocations','transactions','recurring_rules')),
  subject_id TEXT NOT NULL CHECK (length(subject_id) BETWEEN 1 AND 128),
  deleted_at_ms INTEGER NOT NULL CHECK (deleted_at_ms > 0),
  deletion_operation_id TEXT CHECK (deletion_operation_id IS NULL OR length(deletion_operation_id) BETWEEN 1 AND 128),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= deleted_at_ms),
  PRIMARY KEY (subject_table, subject_id)
) STRICT;
