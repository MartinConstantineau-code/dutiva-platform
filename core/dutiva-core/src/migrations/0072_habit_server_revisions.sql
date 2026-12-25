-- 72 — the habit row's authoritative server revision. It is metadata for
-- conditional writes, never a device clock or a member-editable fact. Rows
-- written before this column existed reconcile it from the server pull; a
-- legacy row whose base is still unknown cannot silently overwrite an
-- existing server row through the conditional RPC.
ALTER TABLE habits ADD COLUMN server_revision INTEGER;
