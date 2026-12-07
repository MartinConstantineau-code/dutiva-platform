-- REVIEW ONLY. Load after the matching round-12 candidate in a disposable DB.
-- This function is NOT a deployable migration and is not exposed to app roles.
begin;
create function public.portal_memory_v2_create(
  p_operation_id uuid, p_memory_id uuid, p_expected_epoch bigint,
  p_allow boolean, p_fields jsonb
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_owner uuid := auth.uid();
  v_epoch bigint;
  v_request jsonb;
  v_prior public.portal_memory_consent_receipts%rowtype;
  v_result text;
  v_snapshot jsonb;
  v_review timestamptz;
  v_expiry timestamptz;
  v_at timestamptz := clock_timestamp();
begin
  if v_owner is null or auth.role() is distinct from 'authenticated' then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_operation_id is null or p_memory_id is null or p_expected_epoch is null
    or p_expected_epoch < 0 or p_allow is null
    or jsonb_typeof(p_fields) is distinct from 'object'
  then raise exception 'invalid_create' using errcode = '22023'; end if;

  -- Only these member-confirmed fields are accepted. Neither timestamps
  -- controlling authorization nor owner, scope or identity come from JSON.
  if exists (select 1 from jsonb_object_keys(p_fields) as k(key)
    where k.key not in ('kind','text','source','subject_kind','subject_ref','review_at','expires_at'))
    or jsonb_typeof(p_fields->'text') is distinct from 'string'
    or char_length(btrim(p_fields->>'text')) not between 1 and 4000
    or jsonb_typeof(p_fields->'kind') is distinct from 'string'
    or p_fields->>'kind' not in ('fact','preference','goal','plan','philosophy','pattern','event')
    or jsonb_typeof(p_fields->'source') is distinct from 'string'
    or p_fields->>'source' not in ('member_entered','model_proposed','imported')
    or exists (select 1 from jsonb_each(p_fields) as f(key,value)
      where f.key in ('subject_kind','subject_ref','review_at','expires_at')
        and jsonb_typeof(f.value) not in ('string','null'))
    or ((p_fields->>'subject_kind' is null) <> (p_fields->>'subject_ref' is null))
    or (p_fields->>'subject_kind' is not null and p_fields->>'subject_kind' not in ('habit','guide_section','goal'))
    or (p_fields->>'subject_ref' is not null and char_length(btrim(p_fields->>'subject_ref')) not between 1 and 400)
  then raise exception 'invalid_create_fields' using errcode = '22023'; end if;

  v_review := (p_fields->>'review_at')::timestamptz;
  v_expiry := (p_fields->>'expires_at')::timestamptz;
  if (v_review is not null and not isfinite(v_review))
    or (v_expiry is not null and not isfinite(v_expiry))
  then raise exception 'invalid_create_dates' using errcode = '22023'; end if;

  -- Use canonical jsonb serialization for an exact retry check within this
  -- contract version. Digest is sensitive metadata: review keyed hashing,
  -- retention, erasure and version stability before production.
  -- No raw memory text is copied into the receipt.
  v_request := jsonb_build_array('create-v2',p_memory_id,p_expected_epoch,p_allow,
    encode(sha256(convert_to(p_fields::text,'UTF8')),'hex'));
  insert into public.portal_memory_consent_epoch(user_id) values (v_owner)
    on conflict (user_id) do nothing;
  select epoch into strict v_epoch from public.portal_memory_consent_epoch
    where user_id = v_owner for update;
  select * into v_prior from public.portal_memory_consent_receipts
    where user_id = v_owner and operation_id = p_operation_id;
  if found then
    v_result := case when v_prior.request = v_request then v_prior.result else 'key_conflict' end;
  elsif p_expected_epoch <> v_epoch then
    -- Retain the original content on the client for explicit reconciliation;
    -- never refresh a stale epoch and resend a positive create automatically.
    v_result := 'stale';
  elsif false
    or (p_fields->>'source' = 'imported' and p_allow)
    or (p_fields->>'kind' = 'pattern' and (p_allow or p_fields->>'source' = 'model_proposed'))
  then
    v_result := 'denied';
  else
    -- This creates only member-confirmed rows, not server-generated drafts.
    -- Same row ID may not overwrite an existing row, including tombstones.
    insert into public.portal_memory_items (
      id,user_id,domain,kind,subject_kind,subject_ref,text,source,provenance,scope,
      confirmed_at,assistant_consent_at,review_at,expires_at,created_at,updated_at,consent_revision)
    values (p_memory_id,v_owner,'wellness',p_fields->>'kind',p_fields->>'subject_kind',
      p_fields->>'subject_ref',btrim(p_fields->>'text'),p_fields->>'source','[]'::jsonb,'synced',
      v_at,case when p_allow then v_at end,
      coalesce(v_review,case when p_fields->>'kind' in ('plan','goal') then v_at + interval '90 days' end),
      v_expiry,v_at,v_at,0)
    on conflict (id) do nothing;
    v_result := case when found then 'ok' else 'denied' end;
  end if;
  if v_prior.operation_id is null then
    insert into public.portal_memory_consent_receipts(user_id,operation_id,request,result)
      values(v_owner,p_operation_id,v_request,v_result);
  end if;
  v_snapshot := public.portal_memory_v2_state(p_memory_id);
  return jsonb_build_object('operation_id',p_operation_id,'memory_id',p_memory_id,
    'result',v_result,'epoch',v_snapshot->'epoch','state',v_snapshot->'state');
end $$;
revoke all on function public.portal_memory_v2_create(uuid,uuid,bigint,boolean,jsonb)
  from public,anon,authenticated,service_role;
commit;
