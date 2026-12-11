/* Personal-account erasure (self-serve): organization-owned HR records stay
   with their organization, while the person who created them may delete
   their own account. The actor columns on those records therefore become
   historical attribution only until erasure, then null — the same shape the
   rest of the schema already uses for created_by/actor references.

   Without this, auth.users deletion is blocked by the early HR module
   foreign keys even though every personal row is otherwise cascade-owned.

   Rollback: recreate the listed constraints without ON DELETE SET NULL. */

alter table public.employees
  drop constraint if exists employees_created_by_fkey;

alter table public.employees
  add constraint employees_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_case_notes
  drop constraint if exists hr_case_notes_created_by_fkey;

alter table public.hr_case_notes
  add constraint hr_case_notes_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_cases
  drop constraint if exists hr_cases_created_by_fkey;

alter table public.hr_cases
  add constraint hr_cases_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_communications
  drop constraint if exists hr_communications_created_by_fkey;

alter table public.hr_communications
  add constraint hr_communications_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_compensation_records
  drop constraint if exists hr_compensation_records_created_by_fkey;

alter table public.hr_compensation_records
  add constraint hr_compensation_records_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_document_versions
  drop constraint if exists hr_document_versions_created_by_fkey;

alter table public.hr_document_versions
  add constraint hr_document_versions_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_employee_notes
  drop constraint if exists hr_employee_notes_created_by_fkey;

alter table public.hr_employee_notes
  add constraint hr_employee_notes_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_expiry_records
  drop constraint if exists hr_expiry_records_created_by_fkey;

alter table public.hr_expiry_records
  add constraint hr_expiry_records_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_generated_documents
  drop constraint if exists hr_generated_documents_created_by_fkey;

alter table public.hr_generated_documents
  add constraint hr_generated_documents_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_generated_documents
  drop constraint if exists hr_generated_documents_updated_by_fkey;

alter table public.hr_generated_documents
  add constraint hr_generated_documents_updated_by_fkey
  foreign key (updated_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_leaves
  drop constraint if exists hr_leaves_created_by_fkey;

alter table public.hr_leaves
  add constraint hr_leaves_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_obligations
  drop constraint if exists hr_obligations_created_by_fkey;

alter table public.hr_obligations
  add constraint hr_obligations_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_onboarding_tasks
  drop constraint if exists hr_onboarding_tasks_created_by_fkey;

alter table public.hr_onboarding_tasks
  add constraint hr_onboarding_tasks_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_performance_reviews
  drop constraint if exists hr_performance_reviews_created_by_fkey;

alter table public.hr_performance_reviews
  add constraint hr_performance_reviews_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_policies
  drop constraint if exists hr_policies_created_by_fkey;

alter table public.hr_policies
  add constraint hr_policies_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

alter table public.hr_wellbeing_initiatives
  drop constraint if exists hr_wellbeing_initiatives_created_by_fkey;

alter table public.hr_wellbeing_initiatives
  add constraint hr_wellbeing_initiatives_created_by_fkey
  foreign key (created_by)
  references auth.users(id)
  on delete set null;

/* Assistant action proposals are organization receipts: deleting the staff
   account must not delete the organization's evidence that an action was
   requested or consumed. Their actor columns therefore become nullable
   historical attribution too. The consumed/failed check can no longer
   require a live user reference after erasure; consumed_at remains the row's
   execution-time invariant. */
alter table public.advisor_agent_proposals
  alter column requested_by_user_id drop not null;

alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_requested_by_user_id_fkey;

alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_requested_by_user_id_fkey
  foreign key (requested_by_user_id)
  references auth.users(id)
  on delete set null;

alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_check;
alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_check1;

alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_execution_time check (
    (status in ('consumed','failed')) = (consumed_at is not null)
  );
