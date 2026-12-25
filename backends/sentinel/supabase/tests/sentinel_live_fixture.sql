-- Disposable live-harness schema for Sentinel managed enrollment control.
-- Applies the real migrations without test assertions or production data.
\set ON_ERROR_STOP on
\ir supabase_standin.sql
\ir ../migrations/0001_shared.sql
\ir ../migrations/0002_sentinel.sql
\ir ../migrations/0003_sentinel_self_serve.sql
\ir ../migrations/0004_sentinel_lockdown.sql
\ir ../migrations/0005_sentinel_functions.sql
\ir ../migrations/0006_sentinel_sweep_schedule.sql
\ir ../migrations/0007_organization_agent_ceiling.sql
\ir ../migrations/0008_advisor_function_boundary.sql
\ir ../migrations/0009_sentinel_watch_policy_split.sql
\ir ../migrations/0010_ai_spend_caps.sql
\ir ../migrations/0011_agent_suggestion_authorization.sql
\ir ../migrations/0012_sentinel_audit_hardening.sql
\ir ../migrations/0013_verified_account_erasure.sql
\ir ../migrations/0014_erasure_operation_receipts.sql
\ir ../migrations/0015_managed_protection_foundation.sql
\ir ../migrations/0016_managed_review_reservation.sql
\ir ../migrations/0017_managed_grant_authority.sql
\ir ../migrations/0018_managed_enrollment.sql
\ir ../migrations/0019_managed_plan_approval_authority.sql
\ir ../migrations/0020_managed_erasure.sql
\ir ../migrations/0021_risk_accept_operation_admission.sql
\ir ../migrations/0022_external_processor_routes_off.sql
\ir ../migrations/0023_row_sync_concurrency.sql
\ir ../migrations/0024_managed_command_admission.sql
\ir ../migrations/0025_managed_receipt_device_key.sql
\ir ../migrations/0026_managed_enrollment_verifier.sql
\ir ../migrations/0027_managed_plan_parameters.sql
\ir ../migrations/0028_managed_receipt_verifier.sql
\ir ../migrations/0029_managed_policy_definitions.sql
\ir ../migrations/0030_verifier_rate_limits.sql
\ir ../migrations/0031_enrollment_renewal.sql
\ir ../migrations/0032_enrollment_key_rotation.sql
\ir ../migrations/0033_invitation_cancellation.sql
\ir ../migrations/0034_command_cancellation.sql
\ir ../migrations/0035_dispatch_claims.sql
\ir ../migrations/0036_execution_rechecks.sql
\ir ../migrations/0037_dispatch_work.sql
\ir ../migrations/0038_dispatcher_rate_limits.sql
\ir ../migrations/0039_managed_dispatch_audit.sql
\ir ../migrations/0040_managed_audit_export.sql
\ir ../migrations/0041_managed_grant_audit.sql
\ir ../migrations/0042_managed_approval_audit.sql
\ir ../migrations/0043_managed_plan_creation_audit.sql
\ir ../migrations/0044_managed_plan_exact_retry.sql
\ir ../migrations/0045_managed_review_audit.sql
\ir ../migrations/0046_managed_pause_audit.sql
\ir ../migrations/0047_command_cancellation_audit.sql
\ir ../migrations/0048_receipt_audit.sql
\ir ../migrations/0049_command_admission_audit.sql
\ir ../migrations/0050_invitation_audit.sql
\ir ../migrations/0051_enrollment_consumption_audit.sql
\ir ../migrations/0052_enrollment_renewal_audit.sql
\ir ../migrations/0053_enrollment_rotation_audit.sql
\ir ../migrations/0054_enrollment_withdrawal_audit.sql
\ir ../migrations/0055_erasure_authority_audit.sql
\ir ../migrations/0056_audit_export_rate_limits.sql
\ir ../migrations/0057_internal_role_hardening.sql
\ir ../migrations/0058_audit_export_anchor.sql
\ir ../migrations/0059_managed_asset_offboarding.sql
\ir ../migrations/0060_managed_enrollment_status.sql
\ir ../migrations/0061_managed_status_enrollable.sql
\ir ../migrations/0062_managed_status_offboarded.sql
\ir ../migrations/0063_managed_plan_read_model.sql
\ir ../migrations/0064_managed_review_authenticated.sql
\ir ../migrations/0065_managed_execution_status.sql
\ir ../migrations/0066_enrollment_expiry_verifier.sql
\ir ../migrations/0067_receipt_rotation_exact_retry.sql
\ir ../migrations/0068_loopback_rollback_policy.sql
\ir ../migrations/0069_execution_channel_recheck.sql
\ir ../migrations/0070_enrollment_status_verifier.sql
\ir ../migrations/0071_membership_agent_ceiling.sql
\ir ../migrations/0072_command_signer_hybrid.sql
\ir ../migrations/0073_device_chain_hybrid.sql

do $$ begin
  create role authenticator noinherit;
exception when duplicate_object then
  alter role authenticator nologin noinherit;
end $$;
grant anon, authenticated, service_role to authenticator;

insert into auth.users values
  ('00000000-0000-0000-0000-000000000001', 'sentinel-live@example.test'),
  ('00000000-0000-0000-0000-000000000009', 'sentinel-foreign@example.test');

-- A foreign tenant fixture proves that the status RPC does not enumerate or
-- read another organization's asset through the member-facing core path.
insert into public.organizations (id,name)
values ('00000000-0000-0000-0000-0000000000f0','Foreign live tenant');
insert into public.organization_members (organization_id,user_id,role)
values ('00000000-0000-0000-0000-0000000000f0','00000000-0000-0000-0000-000000000009','owner');
insert into public.sentinel_assets (id,organization_id,kind,identifier,created_by)
values ('00000000-0000-0000-0000-0000000000a0','00000000-0000-0000-0000-0000000000f0',
  'host','198.51.100.90','00000000-0000-0000-0000-000000000009');
