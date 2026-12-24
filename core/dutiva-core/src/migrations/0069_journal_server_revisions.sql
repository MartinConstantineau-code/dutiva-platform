-- 69 — the journal row's authoritative server revision. It is metadata for
-- conditional writes, never a device clock or a member-editable fact. Rows
-- written before this column existed reconcile it from the server pull; a
-- legacy row whose base is still unknown cannot silently overwrite an
-- existing server row through the conditional RPC.
ALTER TABLE journal_entries ADD COLUMN server_revision INTEGER;
