-- Conditional field-guide writes on server-issued revisions.
--
-- The legacy fifteen-argument line RPC and three-argument section RPC remain
-- during client cutover and keep their historic unconditional behavior,
-- including their exact-receipt fingerprints. The sixteen-argument line form
-- and four-argument section form are the safe client contracts: a write to a
-- row the server already holds must name the server revision the member's
-- change was based on. A stale base is `sync_conflict`, never silent
-- last-writer-wins.
--
-- Receipt lookup uses the shared compatibility exception established for
-- journal and record admission: a receipt written by a pre-conditional RPC
-- cannot contain a base revision, because that fact did not exist on the
-- wire. The helper replays such a legacy receipt for the upgraded retry's
-- otherwise identical mutation facts. It does not weaken new conditional
-- receipts: those are stored under the base-bearing fingerprint; changing only the base remains `key_conflict`.

create or replace function public.portal_guide_line_write_impl(
  p_operation_id uuid,
  p_line_id uuid,
  p_section text,
  p_kind text,
  p_body text,
  p_mode text,
  p_sort_order integer,
  p_source text,
  p_affirmed_at timestamptz,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_link_type text,
  p_link_ref text,
  p_pair_id uuid,
  p_provider_include boolean,
  p_base_revision bigint,
  p_enforce_base boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_request_fingerprint text;
  v_legacy_fingerprint text;
  v_revision bigint;
  v_current bigint;
  v_kinds text[];
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_line_id is null or p_enforce_base is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_guide_line_write',
    'line_id', p_line_id,
    'section', p_section,
    'kind', p_kind,
    'body', p_body,
    'mode', p_mode,
    'sort_order', p_sort_order,
    'source', p_source,
    'affirmed_at', extract(epoch from p_affirmed_at),
    'created_at', extract(epoch from p_created_at),
    'archived_at', extract(epoch from p_archived_at),
    'link_type', p_link_type,
    'link_ref', p_link_ref,
    'pair_id', p_pair_id,
    'provider_include', p_provider_include
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_guide_line_write',
      'line_id', p_line_id,
      'section', p_section,
      'kind', p_kind,
      'body', p_body,
      'mode', p_mode,
      'sort_order', p_sort_order,
      'source', p_source,
      'affirmed_at', extract(epoch from p_affirmed_at),
      'created_at', extract(epoch from p_created_at),
      'archived_at', extract(epoch from p_archived_at),
      'link_type', p_link_type,
      'link_ref', p_link_ref,
      'pair_id', p_pair_id,
      'provider_include', p_provider_include,
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_receipt := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_guide_lines', p_line_id::text,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_receipt is not null then
    return v_receipt;
  end if;

  if p_section not in ('s1','s2','s3','s4','s5','s6','s7','s8','s9') then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;
  v_kinds := case p_section
    when 's1' then array['note','reason']
    when 's2' then array['reason']
    when 's3' then array['sign','move']
    when 's4' then array['move','note']
    when 's5' then array['sign','move']
    when 's6' then array['move','note','letter']
    else array['note']
  end;
  if not (p_kind = any(v_kinds))
     or nullif(btrim(coalesce(p_body, '')), '') is null
     or char_length(p_body) > 4000
     or coalesce(p_source, '') not in ('member', 'mira_proposed')
     or (p_section = 's6' and p_source = 'mira_proposed')
     or (p_mode is not null and (p_mode not in ('full','steady','low') or p_section <> 's4'))
     or (coalesce(p_provider_include, false) and p_section not in ('s5','s8','s9'))
     or ((p_link_type is null) <> (p_link_ref is null)) then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;

  if p_pair_id is not null and not exists (
    select 1 from public.portal_guide_lines
     where id = p_pair_id and user_id = v_user
  ) then
    raise exception 'invalid_guide' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.portal_guide_lines
     where id = p_line_id and user_id is distinct from v_user
  ) then
    raise exception 'foreign_row' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_guide_lines:' || p_line_id::text));
  if p_enforce_base then
    select sync_revision into v_current
      from public.portal_guide_lines
     where id = p_line_id and user_id = v_user
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  insert into public.portal_guide_lines as row (
    id, user_id, section, kind, body, mode, sort_order, pair_id,
    link_type, link_ref, provider_include, source, affirmed_at,
    created_at, archived_at
  ) values (
    p_line_id, v_user, p_section, p_kind, btrim(p_body), p_mode,
    coalesce(p_sort_order, 0), p_pair_id, p_link_type, p_link_ref,
    coalesce(p_provider_include, false), p_source,
    coalesce(p_affirmed_at, now()), coalesce(p_created_at, now()), p_archived_at
  )
  on conflict (id) do update set
    section = excluded.section,
    kind = excluded.kind,
    body = excluded.body,
    mode = excluded.mode,
    sort_order = excluded.sort_order,
    pair_id = excluded.pair_id,
    link_type = excluded.link_type,
    link_ref = excluded.link_ref,
    provider_include = excluded.provider_include,
    source = excluded.source,
    affirmed_at = excluded.affirmed_at,
    archived_at = excluded.archived_at
    where row.user_id = v_user
      and (not p_enforce_base
           or row.sync_revision = p_base_revision)
  returning sync_revision into v_revision;

  if v_revision is null then
    if p_enforce_base then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_receipt := jsonb_build_object(
    'line_id', p_line_id,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_guide_lines', p_line_id::text, v_request_fingerprint, v_receipt);
  return v_receipt;
end;
$$;

revoke execute on function public.portal_guide_line_write_impl(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint, boolean)
  from public, anon, authenticated;

create or replace function public.portal_guide_line_write(
  p_operation_id uuid,
  p_line_id uuid,
  p_section text,
  p_kind text,
  p_body text,
  p_mode text,
  p_sort_order integer,
  p_source text,
  p_affirmed_at timestamptz,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_link_type text,
  p_link_ref text,
  p_pair_id uuid,
  p_provider_include boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return public.portal_guide_line_write_impl(
    p_operation_id, p_line_id, p_section, p_kind, p_body, p_mode,
    p_sort_order, p_source, p_affirmed_at, p_created_at, p_archived_at,
    p_link_type, p_link_ref, p_pair_id, p_provider_include, null, false
  );
end;
$$;

create or replace function public.portal_guide_line_write(
  p_operation_id uuid,
  p_line_id uuid,
  p_section text,
  p_kind text,
  p_body text,
  p_mode text,
  p_sort_order integer,
  p_source text,
  p_affirmed_at timestamptz,
  p_created_at timestamptz,
  p_archived_at timestamptz,
  p_link_type text,
  p_link_ref text,
  p_pair_id uuid,
  p_provider_include boolean,
  p_base_revision bigint
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return public.portal_guide_line_write_impl(
    p_operation_id, p_line_id, p_section, p_kind, p_body, p_mode,
    p_sort_order, p_source, p_affirmed_at, p_created_at, p_archived_at,
    p_link_type, p_link_ref, p_pair_id, p_provider_include, p_base_revision, true
  );
end;
$$;

revoke execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean)
  from public, anon;
revoke execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint)
  from public, anon;
grant execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean)
  to authenticated;
grant execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint)
  to authenticated;

create or replace function public.portal_guide_section_write_impl(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz,
  p_base_revision bigint,
  p_enforce_base boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_request_fingerprint text;
  v_legacy_fingerprint text;
  v_revision bigint;
  v_current bigint;
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_enforce_base is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;
  if p_section not in ('s1','s2','s3','s4','s5','s6','s7','s8','s9')
     or (p_section = 's6' and p_mira_shared_at is not null) then
    raise exception 'invalid_guide_section' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_legacy_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
    'function', 'portal_guide_section_write',
    'section', p_section,
    'mira_shared_at', extract(epoch from p_mira_shared_at)
  ));
  if p_enforce_base then
    v_request_fingerprint := public.portal_member_sync_fingerprint(jsonb_build_object(
      'function', 'portal_guide_section_write',
      'section', p_section,
      'mira_shared_at', extract(epoch from p_mira_shared_at),
      'base_revision', p_base_revision
    ));
  else
    v_request_fingerprint := v_legacy_fingerprint;
  end if;
  v_receipt := public.portal_member_sync_replay(
    v_user, p_operation_id, v_request_fingerprint, 'portal_guide_sections', p_section,
    case when p_enforce_base then v_legacy_fingerprint end
  );
  if v_receipt is not null then
    return v_receipt;
  end if;

  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:portal_guide_sections:' || p_section));
  if p_enforce_base then
    select sync_revision into v_current
      from public.portal_guide_sections
     where user_id = v_user and section = p_section
     for update;
    if found then
      if p_base_revision is distinct from v_current then
        raise exception 'sync_conflict' using errcode = '22023';
      end if;
    elsif p_base_revision is not null then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
  end if;

  insert into public.portal_guide_sections as row (user_id, section, mira_shared_at)
  values (v_user, p_section, p_mira_shared_at)
  on conflict (user_id, section) do update
    set mira_shared_at = excluded.mira_shared_at
    where not p_enforce_base
       or row.sync_revision = p_base_revision
  returning sync_revision into v_revision;

  if v_revision is null then
    if p_enforce_base then
      raise exception 'sync_conflict' using errcode = '22023';
    end if;
    raise exception 'access_denied' using errcode = '42501';
  end if;

  v_receipt := jsonb_build_object(
    'section', p_section,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, request_fingerprint, result)
  values
    (v_user, p_operation_id, 'portal_guide_sections', p_section, v_request_fingerprint, v_receipt);
  return v_receipt;
end;
$$;

revoke execute on function public.portal_guide_section_write_impl(uuid, text, timestamptz, bigint, boolean)
  from public, anon, authenticated;

create or replace function public.portal_guide_section_write(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return public.portal_guide_section_write_impl(
    p_operation_id, p_section, p_mira_shared_at, null, false
  );
end;
$$;

create or replace function public.portal_guide_section_write(
  p_operation_id uuid,
  p_section text,
  p_mira_shared_at timestamptz,
  p_base_revision bigint
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  return public.portal_guide_section_write_impl(
    p_operation_id, p_section, p_mira_shared_at, p_base_revision, true
  );
end;
$$;

revoke execute on function public.portal_guide_section_write(uuid, text, timestamptz)
  from public, anon;
revoke execute on function public.portal_guide_section_write(uuid, text, timestamptz, bigint)
  from public, anon;
grant execute on function public.portal_guide_section_write(uuid, text, timestamptz)
  to authenticated;
grant execute on function public.portal_guide_section_write(uuid, text, timestamptz, bigint)
  to authenticated;

comment on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean, bigint) is
  'Server-ordered conditional field-guide line write. Exact operation receipts replay durable results; updates must name the authoritative base server revision, and stale writes fail with sync_conflict rather than silently overwriting another device.';
comment on function public.portal_guide_section_write(uuid, text, timestamptz, bigint) is
  'Server-ordered conditional field-guide section consent write. Exact operation receipts replay durable results; updates must name the authoritative base server revision, and stale writes fail with sync_conflict rather than silently overwriting another device.';
