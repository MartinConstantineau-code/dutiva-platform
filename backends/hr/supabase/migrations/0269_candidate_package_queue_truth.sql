-- Careers' external-application queue truth (ADR-0034; migration 0264):
-- `queued` means a reservation exists and a send is in flight or its outcome
-- is unknown. Packages written before reservations existed never had one;
-- returning them to review lets the candidate approve or skip them instead
-- of leaving them untouchable behind the update guard.
begin;

update public.candidate_external_applications a
   set status = 'needs_review', updated_at = clock_timestamp()
 where a.status = 'queued'
   and not exists (
     select 1 from public.candidate_submission_reservations r
      where r.application_id = a.id
   );

commit;
