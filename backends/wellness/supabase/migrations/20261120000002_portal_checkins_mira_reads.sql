-- Who may read a check-in: "Mira may read" (true, the default, today's
-- behaviour for every existing row) or "Just me" (false). The native app
-- has sent this column since 2026-11-18 (dutiva-platform b5a0716) and
-- reads it on every sync; without it every check-in push and pull failed
-- (PostgREST 400 PGRST204 / 42703), so check-ins never reached the server
-- and Home said "Our side didn't answer properly".
--
-- Visibility governs Mira's access, not storage: a "Just me" day still
-- syncs. mira-chat's context, get_recent_record and prepare_provider_note,
-- and portal-embed's index and backfill read only mira_reads = true rows.

alter table public.portal_checkins
  add column if not exists mira_reads boolean not null default true;

comment on column public.portal_checkins.mira_reads is
  'Per-entry visibility: true = Mira may read the whole row, false = "Just me". Not a storage switch: the row syncs either way.';
