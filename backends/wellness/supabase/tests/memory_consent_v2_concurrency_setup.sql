-- Fixture for the two-independent-session consent concurrency check.
insert into auth.users (id, raw_user_meta_data) values
  ('99999999-9999-4999-8999-999999999999', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb)
on conflict (id) do nothing;

insert into public.portal_memory_items
  (id, user_id, domain, kind, text, source, confirmed_at, assistant_consent_at)
values
  ('19191919-1919-4919-8919-191919191919', '99999999-9999-4999-8999-999999999999',
   'wellness', 'fact', 'concurrency fixture', 'member_entered', now(), null)
on conflict (id) do nothing;
