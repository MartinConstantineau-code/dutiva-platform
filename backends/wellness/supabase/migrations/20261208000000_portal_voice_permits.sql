-- portal voice permits — trusted, one-use authorization for generated
-- server speech. A permit carries no text or audio: only the exact text's
-- SHA-256 digest, its owner, voice, language, route, provider-configuration
-- revision, consent epoch, expiry and one-use state. Issuance and
-- consumption are service-role-only RPCs; neither table nor function is a
-- client API.

begin;

create table public.portal_voice_permits (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  source_message_id uuid references public.portal_chat_messages(id) on delete cascade,
  route text not null check (route in ('parts','legacy')),
  voice text not null check (char_length(voice) between 1 and 80 and voice !~ '\s'),
  lang text not null check (lang in ('en','fr')),
  text_digest text not null check (text_digest ~ '^[0-9a-f]{64}$'),
  consent_epoch bigint not null check (consent_epoch >= 0),
  provider_revision text not null check (provider_revision ~ '^[0-9a-f]{64}$'),
  safety_classification text not null check (safety_classification = 'non_safety'),
  status text not null default 'pending' check (status in ('pending','consumed')),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  check ((status = 'consumed') = (consumed_at is not null))
);

alter table public.portal_voice_permits enable row level security;
revoke all on public.portal_voice_permits from public, anon, authenticated, service_role;

create index portal_voice_permits_user_idx
  on public.portal_voice_permits (user_id, created_at desc);

comment on table public.portal_voice_permits is
  'One-use generated-speech authorization. Digests and routing metadata only; never text or audio.';


-- Trusted generation artifacts. The product server writes one after its
-- final safety verdict, keyed for a chat reply by that reply's message id.
-- Clients can still edit their transcript rows, so the chat row itself is
-- not authority: this service-only digest is. No text or audio is stored.
create table public.portal_voice_trusted_texts (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  source_message_id uuid references public.portal_chat_messages(id) on delete cascade,
  text_digest text not null check (text_digest ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  -- A persisted chat reply already retains its text as the member's
  -- record, so its digest may live with it. An unpersisted one-off line
  -- keeps only a short-lived issuance artifact.
  check ((source_message_id is null) = (expires_at is not null))
);
alter table public.portal_voice_trusted_texts enable row level security;
revoke all on public.portal_voice_trusted_texts from public, anon, authenticated, service_role;
create index portal_voice_trusted_texts_user_idx
  on public.portal_voice_trusted_texts (user_id, created_at desc);

comment on table public.portal_voice_trusted_texts is
  'Server-recorded exact digests of non-safety generated text eligible for trusted speech authorization.';

-- Record trusted generated text after the server's final safety verdict.
-- Service-role only. When the text is a persisted chat reply, the function
-- proves the source row belongs to the same member, is Mira's exact text
-- and carries no crisis/safety mark. Clients have no execute grant, so a
-- client-supplied safety classification can never create this authority.
create function public.portal_voice_record_trusted_text(
  p_user_id uuid,
  p_text text,
  p_trusted_text_id uuid default null,
  p_source_message_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid := coalesce(p_trusted_text_id, gen_random_uuid());
  v_source public.portal_chat_messages%rowtype;
begin
  if p_user_id is null
    or p_text is null or char_length(p_text) not between 1 and 2000 or btrim(p_text) = ''
  then
    raise exception 'invalid_voice_trusted_text' using errcode = '22023';
  end if;

  if p_source_message_id is not null then
    select * into v_source from public.portal_chat_messages where id = p_source_message_id;
    if not found
      or v_source.user_id <> p_user_id
      or v_source.role <> 'mira'
      or v_source.content <> p_text
      or coalesce(v_source.meta->>'crisis', 'false')::boolean
      or coalesce(v_source.meta->>'safetyMark', 'false')::boolean
      or v_source.meta ? 'safety'
    then
      raise exception 'untrusted_voice_text' using errcode = '22023';
    end if;
  end if;

  insert into public.portal_voice_trusted_texts (
    id,user_id,source_message_id,text_digest,expires_at
  ) values (
    v_id,p_user_id,p_source_message_id,
    encode(extensions.digest(convert_to(p_text, 'UTF8'), 'sha256'), 'hex'),
    case when p_source_message_id is null then clock_timestamp() + interval '15 minutes' else null end
  );
  return v_id;
end;
$$;

-- Trusted issuance. The exact text digest comes only from the service-only
-- trusted-generation artifact above; a caller cannot supply or alter text,
-- safety classification or provenance. The permit copies that digest into
-- the one-use operation identity.
create function public.portal_voice_issue_permit(
  p_user_id uuid,
  p_trusted_text_id uuid,
  p_route text,
  p_voice text,
  p_lang text,
  p_provider_revision text,
  p_ttl_seconds integer default 90
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid := gen_random_uuid();
  v_epoch bigint;
  v_trusted public.portal_voice_trusted_texts%rowtype;
begin
  if p_user_id is null
    or p_route not in ('parts','legacy')
    or p_voice is null or char_length(p_voice) not between 1 and 80 or p_voice ~ '\s'
    or p_lang not in ('en','fr')
    or p_provider_revision is null or p_provider_revision !~ '^[0-9a-f]{64}$'
    or p_ttl_seconds not between 15 and 300
    or not public.mira_ai_access(p_user_id)
  then
    raise exception 'invalid_voice_permit' using errcode = '22023';
  end if;

  select * into v_trusted from public.portal_voice_trusted_texts
    where id = p_trusted_text_id and user_id = p_user_id;
  if not found or (v_trusted.expires_at is not null and v_trusted.expires_at <= clock_timestamp()) then
    raise exception 'untrusted_voice_text' using errcode = '22023';
  end if;

  insert into public.portal_memory_consent_epoch(user_id) values (p_user_id)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch
    from public.portal_memory_consent_epoch
    where user_id = p_user_id
    for update;

  insert into public.portal_voice_permits (
    id,user_id,source_message_id,route,voice,lang,text_digest,consent_epoch,
    provider_revision,safety_classification,expires_at
  ) values (
    v_id,p_user_id,v_trusted.source_message_id,p_route,p_voice,p_lang,
    v_trusted.text_digest,v_epoch,p_provider_revision,'non_safety',
    clock_timestamp() + make_interval(secs => p_ttl_seconds)
  );
  return v_id;
end;
$$;

-- Shared validation for the initial atomic consumption and the per-part
-- freshness check. Service-role only; the caller is portal-voice, not a
-- client. `p_expect_consumed` distinguishes the after-consume recheck.
create function public.portal_voice_permit_state(
  p_user_id uuid,
  p_permit_id uuid,
  p_route text,
  p_voice text,
  p_lang text,
  p_text_digest text,
  p_provider_revision text,
  p_expect_consumed boolean
) returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_permit public.portal_voice_permits%rowtype;
  v_epoch bigint;
begin
  if p_user_id is null or p_permit_id is null then return 'not_found'; end if;
  select * into v_permit from public.portal_voice_permits
    where id = p_permit_id and user_id = p_user_id
    for update;
  if not found then return 'not_found'; end if;
  if v_permit.status = 'consumed' and not p_expect_consumed then return 'replayed'; end if;
  if v_permit.status <> 'consumed' and p_expect_consumed then return 'not_consumed'; end if;
  if v_permit.expires_at <= clock_timestamp() then return 'expired'; end if;
  if v_permit.route <> p_route
    or v_permit.voice <> p_voice
    or v_permit.lang <> p_lang
    or v_permit.text_digest <> lower(coalesce(p_text_digest, ''))
    or v_permit.provider_revision <> lower(coalesce(p_provider_revision, ''))
  then return 'mismatch'; end if;
  if not public.mira_ai_access(p_user_id) then return 'not_entitled'; end if;

  select epoch into v_epoch from public.portal_memory_consent_epoch
    where user_id = p_user_id
    for update;
  if not found or v_epoch <> v_permit.consent_epoch then return 'stale_consent'; end if;
  return 'ok';
end;
$$;

-- Atomically consume the one-use operation identity. The row lock makes
-- exactly one concurrent consumption win; the loser observes replayed.
create function public.portal_voice_consume_permit(
  p_user_id uuid,
  p_permit_id uuid,
  p_route text,
  p_voice text,
  p_lang text,
  p_text_digest text,
  p_provider_revision text
) returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_state text;
begin
  v_state := public.portal_voice_permit_state(
    p_user_id,p_permit_id,p_route,p_voice,p_lang,p_text_digest,p_provider_revision,false
  );
  if v_state <> 'ok' then return v_state; end if;
  update public.portal_voice_permits
     set status = 'consumed', consumed_at = clock_timestamp()
   where id = p_permit_id
     and user_id = p_user_id
     and status = 'pending';
  if not found then return 'replayed'; end if;
  return 'ok';
end;
$$;

-- The multipart freshness check: the already-consumed permit still names
-- the same exact text/config, and consent/entitlement/expiry remain current.
create function public.portal_voice_check_permit(
  p_user_id uuid,
  p_permit_id uuid,
  p_route text,
  p_voice text,
  p_lang text,
  p_text_digest text,
  p_provider_revision text
) returns text
language sql
security definer
set search_path = pg_catalog, public
as $$
  select public.portal_voice_permit_state(
    p_user_id,p_permit_id,p_route,p_voice,p_lang,p_text_digest,p_provider_revision,true
  );
$$;

revoke all on function public.portal_voice_record_trusted_text(uuid,text,uuid,uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_voice_issue_permit(uuid,uuid,text,text,text,text,integer)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_voice_permit_state(uuid,uuid,text,text,text,text,text,boolean)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_voice_consume_permit(uuid,uuid,text,text,text,text,text)
  from public, anon, authenticated, service_role;
revoke all on function public.portal_voice_check_permit(uuid,uuid,text,text,text,text,text)
  from public, anon, authenticated, service_role;
grant execute on function public.portal_voice_record_trusted_text(uuid,text,uuid,uuid)
  to service_role;
grant execute on function public.portal_voice_issue_permit(uuid,uuid,text,text,text,text,integer)
  to service_role;
grant execute on function public.portal_voice_check_permit(uuid,uuid,text,text,text,text,text)
  to service_role;
grant execute on function public.portal_voice_consume_permit(uuid,uuid,text,text,text,text,text)
  to service_role;

-- The existing daily memory sweep also removes expired unpersisted
-- speech-authority digests. Source-backed digests follow the chat row's own
-- lifecycle; unpersisted generated text was never stored, so its digest is
-- not retained merely for a voice feature the member may never invoke.
create or replace function public.portal_memory_housekeeping() returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  update public.portal_memory_items set deleted_at = now()
   where deleted_at is null
     and ((expires_at is not null and expires_at <= now())
       or (confirmed_at is null and created_at < now() - interval '30 days'));
  delete from public.portal_voice_trusted_texts
   where expires_at is not null and expires_at <= now();
  delete from public.portal_voice_permits
   where expires_at <= now();
end;
$$;

revoke all on function public.portal_memory_housekeeping() from public, anon, authenticated;

-- Account erasure takes outstanding/consumed authorization metadata too.
create or replace function public.erase_member(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
begin
  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
  ) s;

  delete from public.moderation_events where subject_id = any (subjects);
  delete from public.moderation_queue where subject_id = any (subjects);
  update public.moderation_queue set resolved_by = null where resolved_by = uid;

  delete from public.portal_guide_markers where user_id = uid;
  delete from public.portal_guide_versions where user_id = uid;
  delete from public.portal_guide_lines where user_id = uid;
  delete from public.portal_guide_sections where user_id = uid;

  delete from public.portal_entitlements where user_id = uid;
  delete from public.portal_mira_turns where user_id = uid;
  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_mira_feedback where user_id = uid;
  delete from public.portal_voice_permits where user_id = uid;
  delete from public.portal_voice_trusted_texts where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  delete from public.portal_memory_items where user_id = uid;
  delete from public.portal_memory_consent_receipts where user_id = uid;
  delete from public.portal_memory_consent_epoch where user_id = uid;
  delete from public.portal_mira_letters where user_id = uid;
  delete from public.portal_embeddings where user_id = uid;
  delete from public.portal_screenings where user_id = uid;
  delete from public.portal_exercise_runs where user_id = uid;
  delete from public.portal_path_enrollments where user_id = uid;
  delete from public.portal_journal_entries where user_id = uid;
  delete from public.portal_health_items where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkins where user_id = uid;
  delete from public.portal_notification_prefs where user_id = uid;
  delete from public.portal_push_subscriptions where user_id = uid;
  delete from public.portal_device_tokens where user_id = uid;
  delete from public.portal_rate_events where user_id = uid;

  delete from public.community_note_reports where reporter_id = uid;
  delete from public.community_note_blocks where blocker_id = uid or blocked_id = uid;
  delete from public.community_note_messages where author_id = uid;
  delete from public.community_note_requests where sender_id = uid or recipient_id = uid;
  delete from public.community_note_threads where member_a = uid or member_b = uid;
  delete from public.community_reports where reporter_id = uid;
  delete from public.community_posts where author_id = uid;
  delete from public.community_space_members where member_id = uid;
  delete from public.community_handles where user_id = uid;
  delete from public.member_standing where user_id = uid;

  delete from public.portal_members where user_id = uid;
end;
$$;

revoke all on function public.erase_member(uuid) from public, anon, authenticated;
grant execute on function public.erase_member(uuid) to service_role;

commit;
