-- Fixture for the two-independent-session voice permit consumption race.
insert into auth.users (id, email, raw_user_meta_data) values
  ('88888888-8888-4888-8888-888888888888','voice-race@example.test', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb)
on conflict (id) do nothing;
insert into public.portal_members (user_id,is_staff) values
  ('88888888-8888-4888-8888-888888888888',true)
on conflict (user_id) do update set is_staff = true;
insert into public.portal_memory_consent_epoch (user_id,epoch) values
  ('88888888-8888-4888-8888-888888888888',0)
on conflict (user_id) do nothing;
insert into public.portal_voice_permits (
  id,user_id,route,voice,lang,text_digest,consent_epoch,provider_revision,
  safety_classification,expires_at
) values (
  '78787878-7878-4878-8878-787878787878',
  '88888888-8888-4888-8888-888888888888',
  'parts','june@1','en',
  '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',0,
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92',
  'non_safety',clock_timestamp() + interval '2 minutes'
) on conflict (id) do update set
  status = 'pending', consumed_at = null,
  expires_at = clock_timestamp() + interval '2 minutes';
