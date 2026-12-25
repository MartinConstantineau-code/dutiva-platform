-- voice_permits — trusted generated-speech authorization.
-- Run against a disposable local Postgres, never a live project.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, match text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like ('FAIL%') then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

create temporary table voice_permit_ids (label text primary key, id uuid);
grant all on voice_permit_ids to service_role;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000c1','voice1@example.test', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000c2','voice2@example.test', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);
insert into public.portal_members (user_id,is_staff) values
  ('00000000-0000-4000-8000-0000000000c1',true),
  ('00000000-0000-4000-8000-0000000000c2',false)
on conflict (user_id) do update set is_staff = excluded.is_staff;
insert into public.portal_chat_threads (id,user_id) values
  ('00000000-0000-4000-8000-0000000000d1','00000000-0000-4000-8000-0000000000c1');
insert into public.portal_chat_messages
  (id,thread_id,user_id,role,content,meta) values
  ('00000000-0000-4000-8000-0000000000e1','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{}'),
  ('00000000-0000-4000-8000-0000000000e2','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{"safetyMark":true}'),
  ('00000000-0000-4000-8000-0000000000e3','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{"crisis":true}'),
  ('00000000-0000-4000-8000-0000000000e4','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','member','A calm line.','{}'),
  ('00000000-0000-4000-8000-0000000000e5','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c2','mira','A calm line.','{}'),
  ('00000000-0000-4000-8000-0000000000e6','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{"safety":"legal_limit"}'),
  ('00000000-0000-4000-8000-0000000000e7','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{"safety":"replaced"}'),
  ('00000000-0000-4000-8000-0000000000e8','00000000-0000-4000-8000-0000000000d1',
   '00000000-0000-4000-8000-0000000000c1','mira','A calm line.','{"safety":"reshaped"}');

-- Clients have no table or function path at all.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';
set local request.jwt.claim.role = 'authenticated';
select pg_temp.raises(
  $$select * from public.portal_voice_permits$$,
  'permission denied',
  'members cannot read voice permits');
select pg_temp.raises(
  $$select public.portal_voice_issue_permit(
    '00000000-0000-4000-8000-0000000000c1',null,'parts','june@1','en',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')$$,
  'permission denied',
  'members cannot issue voice permits');
select pg_temp.raises(
  $$select * from public.portal_voice_trusted_texts$$,
  'permission denied',
  'members cannot read trusted speech digests');
reset role;
reset request.jwt.claim.sub;
reset request.jwt.claim.role;

-- Trusted issuance binds exact trusted text, owner, voice, route, provider
-- revision, consent epoch and expiry without retaining the text.
set local role service_role;
select pg_temp.ok(
  public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f1','00000000-0000-4000-8000-0000000000e1')
  = '00000000-0000-4000-8000-0000000000f1',
  'the trusted server records the exact non-safety digest');
insert into voice_permit_ids
select 'base', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
reset role;
select pg_temp.ok(
  (select text_digest = '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a'
          and consent_epoch = 0 and status = 'pending' and consumed_at is null
          and expires_at > clock_timestamp()
     from public.portal_voice_permits where id = (select id from voice_permit_ids where label='base')),
  'trusted issuance stores only the exact digest and live one-use state');
set local role service_role;
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f2','00000000-0000-4000-8000-0000000000e2')$$,
  'untrusted_voice_text',
  'a safety-marked source never enters trusted speech authority');
select pg_temp.ok(
  public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f8','00000000-0000-4000-8000-0000000000e6')
  = '00000000-0000-4000-8000-0000000000f8',
  'the fixed legal-limit answer is trusted server text');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f9','00000000-0000-4000-8000-0000000000e7')$$,
  'untrusted_voice_text',
  'guard-replaced model text never enters trusted speech authority');
select pg_temp.ok(
  public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000fa','00000000-0000-4000-8000-0000000000e8')
  = '00000000-0000-4000-8000-0000000000fa',
  'the fixed reshaped answer is trusted server text');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line?',
    '00000000-0000-4000-8000-0000000000f3','00000000-0000-4000-8000-0000000000e1')$$,
  'untrusted_voice_text',
  'altered source text cannot enter trusted speech authority');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f5','00000000-0000-4000-8000-0000000000e3')$$,
  'untrusted_voice_text',
  'a crisis-marked source never enters trusted speech authority');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f6','00000000-0000-4000-8000-0000000000e4')$$,
  'untrusted_voice_text',
  'member-authored text is not trusted generated speech');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','A calm line.',
    '00000000-0000-4000-8000-0000000000f7','00000000-0000-4000-8000-0000000000e5')$$,
  'untrusted_voice_text',
  'another member''s reply cannot back this member''s speech authority');
select pg_temp.raises(
  $$select public.portal_voice_record_trusted_text(
    '00000000-0000-4000-8000-0000000000c1','',null,null)$$,
  'invalid_voice_trusted_text',
  'blank text never enters trusted speech authority');
select pg_temp.raises(
  $$select public.portal_voice_issue_permit(
    '00000000-0000-4000-8000-0000000000c1',
    '00000000-0000-4000-8000-0000000000f4','parts','june@1','en',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')$$,
  'untrusted_voice_text',
  'an unknown trusted-text identity never issues');

-- The initial consumption is atomic and one-use; the after-consume check
-- remains available for multipart freshness.
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='base') = 'ok',
  'a valid permit consumes once');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='base') = 'replayed',
  'replaying the operation is refused');
select pg_temp.ok(
  (select public.portal_voice_check_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='base') = 'ok',
  'a consumed permit passes the multipart freshness check while current');

-- Exact binding failures: text, voice, route, language and provider config.
insert into voice_permit_ids
select 'mismatch', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '9f8272625fb4684998cd7021b1fb9de90c1da03cf30f1b783bb8bb870f16ea7e',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='mismatch') = 'mismatch',
  'altered text cannot consume');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@2','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='mismatch') = 'mismatch',
  'the wrong voice cannot consume');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'legacy','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='mismatch') = 'mismatch',
  'the wrong route cannot consume');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','fr',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='mismatch') = 'mismatch',
  'the wrong language cannot consume');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '4339bd062afa76fc213a579d4359772615c57a3e4f6c59d413122cc5693cbf3a')
   from voice_permit_ids where label='mismatch') = 'mismatch',
  'a changed provider configuration cannot consume');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c2',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='mismatch') = 'not_found',
  'a foreign owner cannot consume or distinguish the permit');

-- Expiry refuses before consumption.
insert into voice_permit_ids
select 'expired', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
reset role;
update public.portal_voice_permits set expires_at = clock_timestamp() - interval '1 second'
 where id = (select id from voice_permit_ids where label='expired');
set local role service_role;
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='expired') = 'expired',
  'an expired permit refuses');

-- Account-wide memory consent withdrawal advances the consent generation;
-- a permit issued before it is stale even when everything else matches.
insert into voice_permit_ids
select 'consent', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';
set local request.jwt.claim.role = 'authenticated';
select pg_temp.ok(
  (select public.portal_memory_v2_apply(
    '00000000-0000-4000-8000-000000000111','revoke_all',null,null,null,null)->>'result') = 'ok',
  'account-wide withdrawal is accepted');
reset role;
reset request.jwt.claim.sub;
reset request.jwt.claim.role;
set local role service_role;
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='consent') = 'stale_consent',
  'consent withdrawal before dispatch stale-marks the permit');

-- The same freshness rule applies after consumption, which is what stops
-- a later sentence when consent is withdrawn during multipart speech.
insert into voice_permit_ids
select 'midstream', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='midstream') = 'ok',
  'a permit issued after re-consent consumes for multipart speech');
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';
set local request.jwt.claim.role = 'authenticated';
select public.portal_memory_v2_apply(
  '00000000-0000-4000-8000-000000000112','revoke_all',null,null,null,null);
reset role;
reset request.jwt.claim.sub;
reset request.jwt.claim.role;
set local role service_role;
select pg_temp.ok(
  (select public.portal_voice_check_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='midstream') = 'stale_consent',
  'consent withdrawal during multipart speech fails the next-part check');

-- Losing cloud AI access after issuance closes the permit too.
insert into voice_permit_ids
select 'entitlement', public.portal_voice_issue_permit(
  '00000000-0000-4000-8000-0000000000c1',
  '00000000-0000-4000-8000-0000000000f1','parts','june@1','en',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
reset role;
update public.portal_members set is_staff = false
 where user_id = '00000000-0000-4000-8000-0000000000c1';
set local role service_role;
select pg_temp.ok(
  (select public.portal_voice_consume_permit(
    '00000000-0000-4000-8000-0000000000c1',id,'parts','june@1','en',
    '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
    '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')
   from voice_permit_ids where label='entitlement') = 'not_entitled',
  'losing cloud AI access before dispatch closes the permit');
reset role;
update public.portal_members set is_staff = true
 where user_id = '00000000-0000-4000-8000-0000000000c1';


-- Unpersisted generated one-offs keep only a short-lived digest, never the
-- words; expiry both refuses issuance and lets housekeeping remove it.
set local role service_role;
insert into voice_permit_ids
select 'unpersisted', public.portal_voice_record_trusted_text(
  '00000000-0000-4000-8000-0000000000c1','A brief unpersisted note.',null,null);
reset role;
select pg_temp.ok(
  exists (
    select 1 from public.portal_voice_trusted_texts t join voice_permit_ids v on v.id=t.id
    where v.label='unpersisted' and t.expires_at is not null
  ),
  'an unpersisted trusted text is only a short-lived digest artifact');
update public.portal_voice_trusted_texts t set expires_at = clock_timestamp() - interval '1 second'
  from voice_permit_ids v where v.id=t.id and v.label='unpersisted';
set local role service_role;
select pg_temp.raises(
  $$select public.portal_voice_issue_permit(
    '00000000-0000-4000-8000-0000000000c1',
    (select id::text from voice_permit_ids where label='unpersisted')::uuid,
    'parts','june@1','en','12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92')$$,
  'untrusted_voice_text',
  'an expired unpersisted trusted digest cannot issue');
reset role;
select public.portal_memory_housekeeping();
select pg_temp.ok(
  not exists (
    select 1 from public.portal_voice_trusted_texts t join voice_permit_ids v on v.id=t.id
    where v.label='unpersisted'
  ),
  'housekeeping deletes an expired unpersisted speech digest');
select pg_temp.ok(
  not exists (
    select 1 from public.portal_voice_permits p join voice_permit_ids v on v.id=p.id
    where v.label='expired'
  ),
  'housekeeping deletes expired voice permits');

-- Erasure removes permit metadata as member data.
select public.erase_member('00000000-0000-4000-8000-0000000000c1');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_voice_permits
    where user_id = '00000000-0000-4000-8000-0000000000c1'),
  'erase_member takes voice authorization metadata');

rollback;
do $$ begin raise notice 'voice_permits: all assertions passed'; end $$;
