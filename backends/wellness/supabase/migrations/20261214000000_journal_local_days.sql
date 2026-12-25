-- Journal entries keep the member-local calendar day captured when they are
-- written. UTC alone cannot reconstruct that day after travel or a
-- daylight-saving change. Existing rows stay null: backfilling from UTC would
-- invent dates for members near midnight, so only legacy rows use the
-- client's compatibility fallback.
alter table public.portal_journal_entries
  add column if not exists local_day date;

comment on column public.portal_journal_entries.local_day is
  'Member-local calendar day captured by the client when the entry was written; null only for rows written before this contract.';
