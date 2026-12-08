/* Careers' auto-apply is consent based (dutiva-platform ADR-0034, amended
   2026-11-27). The candidate's consent is kept with their agent settings:
   when they gave it, which wording they agreed to, and the daily limit
   they agreed to. Applying on their behalf is only possible while that
   consent stands, and never above the limit it named; raising the limit
   asks again. Applied to the project on 2026-11-27 from the platform
   repo; this file records it.

   Rollback:
     alter table public.candidate_agent_settings
       drop constraint if exists candidate_agent_settings_auto_submit_consent_check,
       drop column if exists auto_submit_consented_at,
       drop column if exists auto_submit_consent_version,
       drop column if exists auto_submit_consented_cap; */

alter table public.candidate_agent_settings
  add column if not exists auto_submit_consented_at timestamptz,
  add column if not exists auto_submit_consent_version text,
  add column if not exists auto_submit_consented_cap integer;

alter table public.candidate_agent_settings
  drop constraint if exists candidate_agent_settings_auto_submit_consent_check;

alter table public.candidate_agent_settings
  add constraint candidate_agent_settings_auto_submit_consent_check check (
    autonomy <> 'auto_submit'
    or (
      auto_submit_consented_at is not null
      and auto_submit_consent_version is not null
      and auto_submit_consented_cap is not null
      and daily_apply_cap <= auto_submit_consented_cap
    )
  );

comment on column public.candidate_agent_settings.auto_submit_consented_at is
  'When the candidate agreed to applications sent on their behalf (ADR-0034).';
comment on column public.candidate_agent_settings.auto_submit_consent_version is
  'Which consent wording they agreed to.';
comment on column public.candidate_agent_settings.auto_submit_consented_cap is
  'The daily limit they agreed to; auto_submit never runs above it.';
