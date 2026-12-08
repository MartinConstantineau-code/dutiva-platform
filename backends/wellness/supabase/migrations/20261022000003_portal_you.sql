-- Portal P4 ("You"): profile fields Mira always has as context.
-- display_name/locale already exist; timezone + one-line focus round out
-- the member-stated basics. All nullable — profile is optional by design,
-- never a gate. Same owner RLS (select/update own) as the rest of
-- portal_members; insert stays invite-gated.

alter table public.portal_members
  add column if not exists timezone text,
  add column if not exists focus text;
