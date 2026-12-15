-- 0059_charter_sign_commit — atomic, serialized Charter signing.
--
-- The edge function reads and lints the draft, but the lifecycle commit must
-- be one database transaction. Direct PostgREST updates could supersede the
-- version in force and then fail before signing the draft, and a review sign
-- could overwrite a newer draft save with the older body it had read.

begin;

create or replace function public.invest_charter_sign_commit(
  p_user_id uuid,
  p_draft_id uuid,
  p_base_revision bigint,
  p_body jsonb,
  p_version integer,
  p_rules_pack text,
  p_change_reason text,
  p_signed_at timestamptz,
  p_signed_name text,
  p_stress_edit boolean,
  p_effective_at timestamptz,
  p_eval_state text,
  p_eval_detail jsonb,
  p_last_evaluated_at timestamptz,
  p_supersedes uuid,
  p_review_what text,
  p_review_why text,
  p_review_payload jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_draft record;
  v_revision bigint;
begin
  if p_user_id is null
     or not exists (select 1 from public.invest_access where user_id = p_user_id) then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_draft_id is null
     or p_base_revision is null
     or jsonb_typeof(coalesce(p_body, 'null'::jsonb)) is distinct from 'object'
     or p_version is null or p_version < 1
     or p_rules_pack is null
     or p_signed_at is null
     or p_signed_name is null or btrim(p_signed_name) = ''
     or p_stress_edit is null
     or ((p_review_what is null) <> (p_review_why is null))
     or ((p_review_what is null) <> (p_review_payload is null))
     or (p_review_payload is not null and jsonb_typeof(p_review_payload) is distinct from 'object') then
    raise exception 'bad_sign_commit' using errcode = '22023';
  end if;

  -- The same lifecycle lock as draft compare-write admission. A save that
  -- wins first advances the revision and makes this commit fail closed; a
  -- commit that wins first makes the save's base stale.
  perform pg_advisory_xact_lock(hashtext(p_user_id::text || ':invest_charter_draft'));

  select id, sync_revision into v_draft
    from public.invest_charters
   where user_id = p_user_id and id = p_draft_id and status = 'draft'
   for update;
  if not found or v_draft.sync_revision is distinct from p_base_revision then
    raise exception 'sync_conflict';
  end if;

  if p_supersedes is not null then
    update public.invest_charters
       set status = 'superseded'
     where user_id = p_user_id and id = p_supersedes and status = 'signed';
    if not found then
      raise exception 'sync_conflict';
    end if;
  end if;

  update public.invest_charters
     set body = p_body,
         status = 'signed',
         version = p_version,
         rules_pack = p_rules_pack,
         change_reason = p_change_reason,
         signed_at = p_signed_at,
         signed_name = p_signed_name,
         stress_edit = p_stress_edit,
         effective_at = p_effective_at,
         eval_state = p_eval_state,
         eval_detail = p_eval_detail,
         last_evaluated_at = p_last_evaluated_at
   where user_id = p_user_id and id = p_draft_id and status = 'draft'
  returning sync_revision into v_revision;

  if p_review_what is not null then
    insert into public.invest_decisions
      (user_id, kind, charter_id, what, why, payload)
    values
      (p_user_id, 'review', p_draft_id, p_review_what, p_review_why, p_review_payload);
  end if;

  return jsonb_build_object(
    'result', 'ok',
    'id', p_draft_id,
    'revision', v_revision
  );
end;
$$;

-- This is the service edge function's commit boundary, never a member write
-- path: the edge has already authenticated the caller and computed the verdict.
revoke execute on function public.invest_charter_sign_commit(
  uuid, uuid, bigint, jsonb, integer, text, text, timestamptz, text, boolean,
  timestamptz, text, jsonb, timestamptz, uuid, text, text, jsonb
) from public, anon, authenticated;
grant execute on function public.invest_charter_sign_commit(
  uuid, uuid, bigint, jsonb, integer, text, text, timestamptz, text, boolean,
  timestamptz, text, jsonb, timestamptz, uuid, text, text, jsonb
) to service_role;

comment on function public.invest_charter_sign_commit(
  uuid, uuid, bigint, jsonb, integer, text, text, timestamptz, text, boolean,
  timestamptz, text, jsonb, timestamptz, uuid, text, text, jsonb
) is
  'Atomic compare-and-sign commit for a Charter draft, serialized with draft writes.';

commit;
