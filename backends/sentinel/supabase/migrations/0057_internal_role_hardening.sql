-- ADR-0037 migration 0057: internal database-principal hardening. The custom
-- verifier, dispatcher and audit-exporter roles must be least-privilege terminal
-- principals: authenticator may become them for a verified request, but they do
-- not inherit privileges from any role they might accidentally be made a member
-- of later. No production credential, dispatch or execution is provisioned by
-- this migration.

alter role sentinel_command_verifier noinherit;
alter role sentinel_enrollment_verifier noinherit;
alter role sentinel_receipt_verifier noinherit;
alter role sentinel_dispatcher noinherit;
alter role sentinel_audit_exporter noinherit;

-- The row-sync admission function is security-definer and uses dynamic SQL.
-- Its dynamic object names are already schema-qualified; an empty fixed search
-- path removes unnecessary dependency on the exposed public schema.
alter function sentinel_private.sentinel_row_sync_write(uuid, text, uuid, uuid, bigint, jsonb, boolean)
  set search_path = '';
