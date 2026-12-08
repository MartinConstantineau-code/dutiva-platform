-- Portal check-ins: sensory load (S2b of the Wellness rebuild, Phase 1).
-- One more 1-to-5 scale beside mood and energy, words in the app, never
-- the number; null for days saved before it existed. It counts as
-- something logged, as the day's mode does, so a day holding only a
-- sensory load is a check-in. Owner-only RLS already covers the table;
-- no new policy. The web portal selects its check-in columns by name
-- (portalData.ts, mira-chat/context.ts), so it does not see this column
-- until those selects add it — a follow-up, not this migration.

alter table public.portal_checkins add column if not exists sensory_load smallint
  check (sensory_load between 1 and 5);

alter table public.portal_checkins drop constraint if exists portal_checkins_something_logged;
alter table public.portal_checkins add constraint portal_checkins_something_logged check (
  mood is not null or energy is not null or nullif(btrim(note), '') is not null or day_mode is not null or sensory_load is not null
);

comment on column public.portal_checkins.sensory_load is
  'Sensory load, 1 (quiet) to 5 (too much); the app shows words, never the number.';
