-- Pre-v2 Wellness memory rows, inserted after the original vault migration
-- and before the consent-v2 migration.
begin;

insert into auth.users (id, raw_user_meta_data) values
  ('44444444-4444-4444-8444-444444444444', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb)
on conflict (id) do nothing;

insert into public.portal_mira_memories (id, user_id, kind, content, source, created_at) values
  ('44444444-0000-4000-8000-000000000001', '44444444-4444-4444-8444-444444444444',
   'note', 'Legacy Wellness memory one', 'member', '2026-01-01T00:00:00Z'),
  ('44444444-0000-4000-8000-000000000002', '44444444-4444-4444-8444-444444444444',
   'note', 'Legacy Wellness memory two', 'member', '2026-01-02T00:00:00Z')
on conflict (id) do nothing;

commit;
