/* 0012_sentinel_audit_hardening — close the audit's server-side gaps:
   member-writable estate rows carry the same shape rules the core enforces,
   service/deploy identifiers use real canonical ports, watch values dedupe
   without regard to case, owner transitions serialize, suggestion authority is
   claimed atomically at its expiry and revision, account deletion serializes
   with owner transitions, and memory provenance cannot be impersonated by a
   member write. */

-- Canonical service/deploy origins: ports are TCP ports (1–65535), and the
-- scheme's default port is omitted, exactly as the core canonicalizes them.
create or replace function public.sentinel_identifier_ok(p_kind text, p_id text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_dom constant text := '([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?';
  v_ip4 constant text := '((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])';
  v_inet inet;
  v_match text[];
  v_port integer;
begin
  if p_id is null or length(p_id) = 0 or length(p_id) > 300 then
    return false;
  end if;
  case p_kind
    when 'domain' then
      return length(p_id) <= 253 and p_id ~ ('^' || v_dom || '$');
    when 'host' then
      if p_id ~ ('^' || v_dom || '$') or p_id ~ ('^' || v_ip4 || '$') then
        return length(p_id) <= 253;
      end if;
      if position(':' in p_id) = 0 then
        return false;
      end if;
      begin
        v_inet := p_id::inet;
      exception when others then
        return false;
      end;
      return family(v_inet) = 6 and masklen(v_inet) = 128 and host(v_inet) = p_id;
    when 'service', 'deploy' then
      if p_id !~ ('^https?://(' || v_dom || '|' || v_ip4 || ')(:[0-9]+)?$') then
        return false;
      end if;
      v_match := regexp_match(p_id, ':([0-9]+)$');
      if v_match is null then
        return true;
      end if;
      v_port := v_match[1]::integer;
      if v_port < 1 or v_port > 65535 then
        return false;
      end if;
      return not ((p_id like 'http://%' and v_port = 80) or (p_id like 'https://%' and v_port = 443));
    when 'repo' then
      return p_id ~ ('^' || v_dom || '(/[a-z0-9._-]+)+$') and p_id !~ '/\.\.?(/|$)';
    when 'cloud_project', 'device', 'account' then
      return p_id = btrim(p_id) and length(p_id) <= 200 and p_id !~ '[[:cntrl:]]';
    else
      return false;
  end case;
end;
$$;

-- The asset record's JSON and array shape, as the core writes it. The guard
-- calls this before the trusted-service bypass too: server writers receive
-- the same canonical contract.
create or replace function sentinel_private.sentinel_validate_asset_shape(
  p_stack jsonb,
  p_probe_ports integer[],
  p_tags text[]
)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_item jsonb;
  v_key text;
  v_text text;
  v_port integer;
  v_ports integer[] := '{}';
  v_tags text[] := '{}';
begin
  if jsonb_typeof(p_stack) is distinct from 'array' or jsonb_array_length(p_stack) > 200 then
    raise exception 'bad_stack';
  end if;
  for v_item in select value from jsonb_array_elements(p_stack)
  loop
    if jsonb_typeof(v_item) is distinct from 'object' then
      raise exception 'bad_stack';
    end if;
    for v_key in select key from jsonb_object_keys(v_item) as k(key)
    loop
      if v_key not in ('ecosystem','name','version') then
        raise exception 'bad_stack';
      end if;
    end loop;
    if (v_item ->> 'ecosystem') not in
       ('npm','pypi','maven','nuget','go','crates','rubygems','packagist','deb','rpm','product')
       or nullif(btrim(v_item ->> 'name'), '') is null
       or length(v_item ->> 'name') > 200 then
      raise exception 'bad_stack';
    end if;
    if jsonb_typeof(v_item -> 'version') is distinct from 'null'
       and (jsonb_typeof(v_item -> 'version') is distinct from 'string'
            or length(v_item ->> 'version') > 100) then
      raise exception 'bad_stack';
    end if;
  end loop;

  foreach v_port in array p_probe_ports
  loop
    if v_port is null or v_port < 1 or v_port > 65535 or cardinality(p_probe_ports) > 64
       or v_port = any(v_ports) or (cardinality(v_ports) > 0 and v_port < v_ports[cardinality(v_ports)]) then
      raise exception 'bad_port';
    end if;
    v_ports := v_ports || v_port;
  end loop;

  if cardinality(p_tags) > 20 then
    raise exception 'bad_tag';
  end if;
  foreach v_text in array p_tags
  loop
    if v_text is null or v_text = '' or v_text <> lower(btrim(v_text)) or length(v_text) > 40
       or v_text = any(v_tags) then
      raise exception 'bad_tag';
    end if;
    v_tags := v_tags || v_text;
  end loop;
end;
$$;

-- A check scope: known keys only; valid existing asset ids, asset kinds and
-- canonical unique tags, at most 200 selectors in all.
create or replace function sentinel_private.sentinel_validate_check_scope(p_org uuid, p_scope jsonb)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  v_key text;
  v_text text;
  v_id uuid;
  v_seen text[] := '{}';
  v_count integer := 0;
begin
  if jsonb_typeof(p_scope) is distinct from 'object' then
    raise exception 'bad_scope';
  end if;
  for v_key in select key from jsonb_object_keys(p_scope) as k(key)
  loop
    if v_key not in ('assetIds','kinds','tags') then
      raise exception 'bad_scope';
    end if;
  end loop;
  for v_key in select unnest(array['assetIds','kinds','tags']) as key
  loop
    if p_scope ? v_key and jsonb_typeof(p_scope -> v_key) is distinct from 'array' then
      raise exception 'bad_scope';
    end if;
  end loop;

  if p_scope ? 'assetIds' then
    for v_text in select jsonb_array_elements_text(p_scope -> 'assetIds')
    loop
      begin
        v_id := v_text::uuid;
      exception when others then
        raise exception 'bad_scope';
      end;
      if v_text = any(v_seen) or not exists (
        select 1 from public.sentinel_assets a
         where a.organization_id = p_org and a.id = v_id
      ) then
        raise exception 'bad_scope';
      end if;
      v_seen := v_seen || v_text;
      v_count := v_count + 1;
    end loop;
  end if;
  if p_scope ? 'kinds' then
    for v_text in select jsonb_array_elements_text(p_scope -> 'kinds')
    loop
      if v_text not in ('domain','host','service','repo','cloud_project','deploy','device','account')
         or v_text = any(v_seen) then
        raise exception 'bad_scope';
      end if;
      v_seen := v_seen || v_text;
      v_count := v_count + 1;
    end loop;
  end if;
  if p_scope ? 'tags' then
    for v_text in select jsonb_array_elements_text(p_scope -> 'tags')
    loop
      if v_text = '' or v_text <> lower(btrim(v_text)) or length(v_text) > 40 or v_text = any(v_seen) then
        raise exception 'bad_scope';
      end if;
      v_seen := v_seen || v_text;
      v_count := v_count + 1;
    end loop;
  end if;
  if v_count > 200 then
    raise exception 'bad_scope';
  end if;
end;
$$;

-- A check's parameters, by kind, with the core's value sets and bounds.
create or replace function sentinel_private.sentinel_validate_check_params(p_kind text, p_params jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_key text;
  v_text text;
  v_seen text[] := '{}';
  v_int integer;
  v_assert text;
  v_allowed text[];
begin
  if jsonb_typeof(p_params) is distinct from 'object' then
    raise exception 'bad_params';
  end if;
  v_allowed := case p_kind
    when 'dns_record' then array['assert','expected']
    when 'tls_cert' then array['daysToExpiry','issuerChanged']
    when 'http_surface' then array['requireHeaders','httpsRedirect','noServerLeak','forbiddenPaths']
    when 'port_surface' then array['allowedPorts']
    when 'vuln_match' then array['minSeverity','kevOnly','ecosystems']
    when 'hygiene' then array['assert','maxPatchAgeDays']
    when 'attestation_due' then array['claims','warnDays']
    else array[]::text[]
  end;
  if cardinality(v_allowed) = 0 then
    raise exception 'bad_kind';
  end if;
  for v_key in select key from jsonb_object_keys(p_params) as k(key)
  loop
    if v_key <> all(v_allowed) then
      raise exception 'bad_params';
    end if;
  end loop;

  if p_kind = 'dns_record' then
    v_assert := p_params ->> 'assert';
    if v_assert not in ('spf_present','dmarc_present','dkim_present','dnssec','expected_mx','expected_ns','no_dangling_cname') then
      raise exception 'bad_params';
    end if;
    if p_params ? 'expected' and jsonb_typeof(p_params -> 'expected') is distinct from 'array' then
      raise exception 'bad_params';
    end if;
    if v_assert in ('expected_mx','expected_ns') then
      if not (p_params ? 'expected') or jsonb_array_length(p_params -> 'expected') = 0
         or jsonb_array_length(p_params -> 'expected') > 20 then
        raise exception 'bad_params';
      end if;
      for v_text in select jsonb_array_elements_text(p_params -> 'expected')
      loop
        if not public.sentinel_identifier_ok('domain', v_text) then
          raise exception 'bad_params';
        end if;
      end loop;
    elsif p_params ? 'expected' and jsonb_array_length(p_params -> 'expected') <> 0 then
      raise exception 'bad_params';
    end if;
    return;
  end if;

  if p_kind = 'tls_cert' then
    if p_params ? 'daysToExpiry' then
      if (p_params ->> 'daysToExpiry') !~ '^[0-9]+$' then raise exception 'bad_params'; end if;
      v_int := (p_params ->> 'daysToExpiry')::integer;
      if v_int < 1 or v_int > 365 then raise exception 'bad_params'; end if;
    end if;
    if p_params ? 'issuerChanged' and jsonb_typeof(p_params -> 'issuerChanged') is distinct from 'boolean' then
      raise exception 'bad_params';
    end if;
    return;
  end if;

  if p_kind = 'http_surface' then
    for v_key in select unnest(array['httpsRedirect','noServerLeak']) as key
    loop
      if p_params ? v_key and jsonb_typeof(p_params -> v_key) is distinct from 'boolean' then
        raise exception 'bad_params';
      end if;
    end loop;
    if p_params ? 'requireHeaders' then
      if jsonb_typeof(p_params -> 'requireHeaders') is distinct from 'array' then raise exception 'bad_params'; end if;
      for v_text in select jsonb_array_elements_text(p_params -> 'requireHeaders')
      loop
        if v_text not in ('content-security-policy','strict-transport-security','x-content-type-options','frame-ancestors','referrer-policy','permissions-policy')
           or v_text = any(v_seen) then
          raise exception 'bad_params';
        end if;
        v_seen := v_seen || v_text;
      end loop;
    end if;
    v_seen := '{}';
    if p_params ? 'forbiddenPaths' then
      if jsonb_typeof(p_params -> 'forbiddenPaths') is distinct from 'array'
         or jsonb_array_length(p_params -> 'forbiddenPaths') > 20 then
        raise exception 'bad_params';
      end if;
      for v_text in select jsonb_array_elements_text(p_params -> 'forbiddenPaths')
      loop
        if v_text !~ '^/[^?# ]{0,199}$' or position('..' in v_text) > 0 then
          raise exception 'bad_params';
        end if;
      end loop;
    end if;
    return;
  end if;

  if p_kind = 'port_surface' then
    if p_params ? 'allowedPorts' then
      if jsonb_typeof(p_params -> 'allowedPorts') is distinct from 'array'
         or jsonb_array_length(p_params -> 'allowedPorts') > 64 then
        raise exception 'bad_params';
      end if;
      v_seen := '{}';
      for v_text in select jsonb_array_elements_text(p_params -> 'allowedPorts')
      loop
        if v_text !~ '^[0-9]+$' then raise exception 'bad_params'; end if;
        v_int := v_text::integer;
        if v_int < 1 or v_int > 65535 or v_text = any(v_seen)
           or (cardinality(v_seen) > 0 and v_int < v_seen[cardinality(v_seen)]::integer) then
          raise exception 'bad_params';
        end if;
        v_seen := v_seen || v_text;
      end loop;
    end if;
    return;
  end if;

  if p_kind = 'vuln_match' then
    if coalesce(p_params ->> 'minSeverity', 'medium') not in ('critical','high','medium','low','info') then
      raise exception 'bad_params';
    end if;
    if p_params ? 'kevOnly' and jsonb_typeof(p_params -> 'kevOnly') is distinct from 'boolean' then
      raise exception 'bad_params';
    end if;
    if p_params ? 'ecosystems' then
      if jsonb_typeof(p_params -> 'ecosystems') is distinct from 'array' then raise exception 'bad_params'; end if;
      for v_text in select jsonb_array_elements_text(p_params -> 'ecosystems')
      loop
        if v_text not in ('npm','pypi','maven','nuget','go','crates','rubygems','packagist','deb','rpm','product')
           or v_text = any(v_seen) then
          raise exception 'bad_params';
        end if;
        v_seen := v_seen || v_text;
      end loop;
    end if;
    return;
  end if;

  if p_kind = 'hygiene' then
    v_assert := p_params ->> 'assert';
    if v_assert not in ('mfa','patch_window','disk_encrypted','screen_lock','firewall') then
      raise exception 'bad_params';
    end if;
    if p_params ? 'maxPatchAgeDays' and jsonb_typeof(p_params -> 'maxPatchAgeDays') is distinct from 'null' then
      if (p_params ->> 'maxPatchAgeDays') !~ '^[0-9]+$' then raise exception 'bad_params'; end if;
      v_int := (p_params ->> 'maxPatchAgeDays')::integer;
      if v_int < 1 or v_int > 365 then raise exception 'bad_params'; end if;
    end if;
    return;
  end if;

  if p_kind = 'attestation_due' then
    if not (p_params ? 'claims') or jsonb_typeof(p_params -> 'claims') is distinct from 'array'
       or jsonb_array_length(p_params -> 'claims') = 0 then
      raise exception 'bad_params';
    end if;
    for v_text in select jsonb_array_elements_text(p_params -> 'claims')
    loop
      if v_text not in ('mfa','patch_current','disk_encrypted','screen_lock','firewall','backup_tested','review_done','training_done')
         or v_text = any(v_seen) then
        raise exception 'bad_params';
      end if;
      v_seen := v_seen || v_text;
    end loop;
    if p_params ? 'warnDays' then
      if (p_params ->> 'warnDays') !~ '^[0-9]+$' then raise exception 'bad_params'; end if;
      v_int := (p_params ->> 'warnDays')::integer;
      if v_int < 1 or v_int > 90 then raise exception 'bad_params'; end if;
    end if;
  end if;
end;
$$;

-- Apply those rules in the existing guards, before the server's trusted
-- bypass. The rest of each guard is unchanged.
create or replace function public.sentinel_asset_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_admin boolean;
begin
  if not public.sentinel_identifier_ok(new.kind, new.identifier) then
    raise exception 'bad_identifier';
  end if;
  perform sentinel_private.sentinel_validate_asset_shape(new.stack, new.probe_ports, new.tags);
  if public.sentinel_trusted() then
    return new;
  end if;
  v_admin := public.is_sentinel_admin(new.organization_id);
  if tg_op = 'INSERT' then
    new.verification := 'unverified';
    new.verification_method := null;
    new.verified_at := null;
    new.source := 'manual';
    if not v_admin and (new.probe_max_tier > 0 or cardinality(new.probe_ports) > 0 or new.internal) then
      raise exception 'admin_only';
    end if;
  else
    if new.kind is distinct from old.kind or new.identifier is distinct from old.identifier then
      raise exception 'identifier_fixed';
    end if;
    new.verification := old.verification;
    new.verification_method := old.verification_method;
    new.verified_at := old.verified_at;
    new.source := old.source;
    if not v_admin and (new.probe_max_tier > old.probe_max_tier
                        or not (new.probe_ports <@ old.probe_ports)
                        or new.internal is distinct from old.internal) then
      raise exception 'admin_only';
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.sentinel_check_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.kind is distinct from old.kind then
    raise exception 'kind_fixed';
  end if;
  perform sentinel_private.sentinel_validate_check_scope(new.organization_id, new.scope);
  perform sentinel_private.sentinel_validate_check_params(new.kind, new.params);
  if public.sentinel_trusted() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.last_evaluated_at := null;
  else
    new.last_evaluated_at := old.last_evaluated_at;
  end if;
  if new.enabled and public.sentinel_check_tier(new.kind) >= 1
     and (tg_op = 'INSERT' or not old.enabled)
     and not public.is_sentinel_admin(new.organization_id) then
    raise exception 'admin_only';
  end if;
  return new;
end;
$$;

-- A member cannot make their manual memory look model-authored. If a trusted
-- server path ever files a Vigil memory, a later edit preserves that mark.
create or replace function public.sentinel_memory_provenance()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.sentinel_trusted() then
    if tg_op = 'INSERT' then
      new.source := 'manual';
    else
      new.source := old.source;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists sentinel_memories_provenance on public.sentinel_memories;
create trigger sentinel_memories_provenance before insert or update on public.sentinel_memories
  for each row execute function public.sentinel_memory_provenance();

revoke execute on function public.sentinel_memory_provenance() from public, anon, authenticated;

-- Claim a pending suggestion and its authority in one database transaction.
-- The caller's edge function reads fresh role/ceiling first; this function
-- locks those rows, requires the same values, requires the filed revision
-- when one exists, and consumes the proposal only while unexpired.
create or replace function sentinel_private.sentinel_claim_suggestion(
  p_id uuid,
  p_user uuid,
  p_role text,
  p_ceiling jsonb,
  p_revision text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_s public.sentinel_suggestions;
  v_role text;
  v_ceiling jsonb;
begin
  if p_user is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;
  select * into v_s from public.sentinel_suggestions where id = p_id;
  if v_s.id is null then
    return jsonb_build_object('error', 'not_found');
  end if;

  select agent_ceiling into v_ceiling from public.organizations
   where id = v_s.organization_id for update;
  select role into v_role from public.organization_members
   where organization_id = v_s.organization_id and user_id = p_user for update;
  if v_role is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_role is distinct from p_role or v_ceiling is distinct from coalesce(p_ceiling, '{}'::jsonb) then
    return jsonb_build_object('error', 'stale_authority');
  end if;

  select * into v_s from public.sentinel_suggestions where id = p_id for update;
  if coalesce(v_ceiling ->> v_s.action_kind, 'act') not in ('prepare','act') then
    return jsonb_build_object('error', 'org_ceiling');
  end if;
  if v_s.status <> 'pending' then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_s.expires_at is null or v_s.expires_at <= now() then
    return jsonb_build_object('error', 'stale_authority');
  end if;
  if v_s.authorization_revision is not null and v_s.authorization_revision is distinct from p_revision then
    return jsonb_build_object('error', 'stale_authority');
  end if;

  update public.sentinel_suggestions
     set status = 'accepted', resolved_at = now(), resolved_by = p_user
   where id = p_id and status = 'pending' and expires_at > now()
   returning * into v_s;
  if v_s.id is null then
    return jsonb_build_object('error', 'stale_authority');
  end if;
  return jsonb_build_object('suggestion', to_jsonb(v_s));
end;
$$;

create or replace function public.sentinel_claim_suggestion(
  p_id uuid,
  p_user uuid,
  p_role text,
  p_ceiling jsonb,
  p_revision text
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_claim_suggestion(p_id, p_user, p_role, p_ceiling, p_revision);
end;
$$;

revoke all on function sentinel_private.sentinel_claim_suggestion(uuid, uuid, text, jsonb, text)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_claim_suggestion(uuid, uuid, text, jsonb, text)
  to service_role;
revoke all on function public.sentinel_claim_suggestion(uuid, uuid, text, jsonb, text) from public, anon, authenticated;
grant execute on function public.sentinel_claim_suggestion(uuid, uuid, text, jsonb, text)
  to service_role;

-- Validation helpers are trigger machinery, outside the API schema.
revoke all on function sentinel_private.sentinel_validate_asset_shape(jsonb, integer[], text[])
  from public, anon, authenticated, service_role;
revoke all on function sentinel_private.sentinel_validate_check_scope(uuid, jsonb)
  from public, anon, authenticated, service_role;
revoke all on function sentinel_private.sentinel_validate_check_params(text, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_validate_asset_shape(jsonb, integer[], text[])
  to authenticated, service_role;
grant execute on function sentinel_private.sentinel_validate_check_scope(uuid, jsonb)
  to authenticated, service_role;
grant execute on function sentinel_private.sentinel_validate_check_params(text, jsonb)
  to authenticated, service_role;

comment on column public.sentinel_suggestions.authorization_revision is
  'SHA-256 of the role and organization ceiling observed when a person-filed proposal was filed; null where no person originated it.';


-- Owner transitions serialize on the organization's row. Without that lock,
-- two concurrent role changes/removals could both count two owners and leave
-- none. (The target membership row is still locked before it changes.)
create or replace function sentinel_private.sentinel_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := sentinel_private.sentinel_role(p_org);
  v_them text;
begin
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if p_role is null or p_role not in ('owner','admin','member') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  perform id from public.organizations where id = p_org for update;
  -- Authority is read again inside the organization serialization point: a
  -- concurrent demotion of the caller cannot be spent after it commits.
  select role into v_me from public.organization_members
   where organization_id = p_org and user_id = auth.uid();
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.organization_members
   where organization_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (v_them = 'owner' or p_role = 'owner') and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and p_role <> 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  update public.organization_members set role = p_role
   where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

create or replace function sentinel_private.sentinel_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text := sentinel_private.sentinel_role(p_org);
  v_them text;
begin
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  perform id from public.organizations where id = p_org for update;
  -- Authority is read again inside the organization serialization point: a
  -- concurrent demotion of the caller cannot be spent after it commits.
  select role into v_me from public.organization_members
   where organization_id = p_org and user_id = auth.uid();
  if v_me is null or v_me not in ('owner','admin') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.organization_members
   where organization_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_them = 'owner' and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  -- Ending membership ends access to the member's own rows too, however it
  -- happens; inaccessible reminders serve no one in the organization.
  delete from public.sentinel_memories where organization_id = p_org and user_id = p_user;
  delete from public.sentinel_chat_threads where organization_id = p_org and user_id = p_user;
  delete from public.sentinel_chat_attachments where organization_id = p_org and user_id = p_user;
  delete from public.organization_members where organization_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

create or replace function sentinel_private.sentinel_leave_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me text;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  perform id from public.organizations where id = p_org for update;
  select role into v_me from public.organization_members
   where organization_id = p_org and user_id = auth.uid() for update;
  if v_me is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me = 'owner' and public.sentinel_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.sentinel_memories where organization_id = p_org and user_id = auth.uid();
  delete from public.sentinel_chat_threads where organization_id = p_org and user_id = auth.uid();
  delete from public.sentinel_chat_attachments where organization_id = p_org and user_id = auth.uid();
  delete from public.organization_members where organization_id = p_org and user_id = auth.uid();
  return '{}'::jsonb;
end;
$$;

revoke all on function sentinel_private.sentinel_set_role(uuid, uuid, text) from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_set_role(uuid, uuid, text) to authenticated, service_role;
revoke all on function sentinel_private.sentinel_remove_member(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_remove_member(uuid, uuid) to authenticated, service_role;
revoke all on function sentinel_private.sentinel_leave_org(uuid) from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_leave_org(uuid) to authenticated, service_role;

-- Watch duplicates are case-insensitive, matching the core's rule. Preserve
-- the member's chosen case in the row; identity ignores it.
alter table public.sentinel_watch
  drop constraint if exists sentinel_watch_organization_id_kind_value_key;
create unique index if not exists sentinel_watch_org_kind_value_lower_key
  on public.sentinel_watch (organization_id, kind, lower(value));

-- Account deletion must race neither another deletion nor an owner transition:
-- the same organization locks serialize all three, then the auth row itself
-- goes in the same transaction. The edge function calls this as the service;
-- a member never executes it directly.
create or replace function sentinel_private.sentinel_delete_account(p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org uuid;
begin
  if p_user is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;
  for v_org in
    select m.organization_id from public.organization_members m
     where m.user_id = p_user and m.role = 'owner'
     order by m.organization_id
  loop
    perform id from public.organizations where id = v_org for update;
  end loop;
  for v_org in
    select m.organization_id from public.organization_members m
     where m.user_id = p_user and m.role = 'owner'
     order by m.organization_id
  loop
    if public.sentinel_owner_count(v_org) <= 1 then
      return jsonb_build_object('error', 'last_owner');
    end if;
  end loop;
  delete from auth.users where id = p_user;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  return '{}'::jsonb;
end;
$$;

create or replace function public.sentinel_delete_account(p_user uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_delete_account(p_user);
end;
$$;

revoke all on function sentinel_private.sentinel_delete_account(uuid)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_delete_account(uuid) to service_role;
revoke all on function public.sentinel_delete_account(uuid) from public, anon, authenticated;
grant execute on function public.sentinel_delete_account(uuid) to service_role;

-- A conversation row belongs to the thread owner's own conversation, not
-- merely to some thread in the same organization. Thread ids are identifiers,
-- never capabilities.
create or replace function sentinel_private.sentinel_chat_message_thread_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
begin
  select t.user_id into v_user
    from public.sentinel_chat_threads t
   where t.organization_id = new.organization_id
     and t.id = new.thread_id;
  if v_user is null or v_user is distinct from new.user_id then
    raise exception 'thread_owner';
  end if;
  return new;
end;
$$;

drop trigger if exists sentinel_chat_messages_thread_guard on public.sentinel_chat_messages;
create trigger sentinel_chat_messages_thread_guard before insert or update on public.sentinel_chat_messages
  for each row execute function sentinel_private.sentinel_chat_message_thread_guard();

revoke all on function sentinel_private.sentinel_chat_message_thread_guard()
  from public, anon, authenticated, service_role;

-- AI usage is a reservation, not only an after-the-fact meter: an in-flight
-- call counts against token caps before the provider answers, and claims
-- serialize across the platform so concurrent requests cannot spend the same
-- remaining budget. Finalization replaces the reservation with measured
-- tokens; an unmeasured answer keeps the conservative reserve.
alter table public.ai_usage_claims
  add column if not exists reserved_tokens integer not null default 0;
alter table public.ai_usage_claims
  drop constraint if exists ai_usage_claims_reserved_tokens_check;
alter table public.ai_usage_claims
  add constraint ai_usage_claims_reserved_tokens_check check (reserved_tokens >= 0);

create or replace function public.sentinel_claim_ai_usage(
  p_user uuid,
  p_org uuid,
  p_operation text,
  p_route text,
  p_burst_window_seconds integer,
  p_burst_limit integer,
  p_daily_limit integer,
  p_daily_token_limit integer,
  p_platform_daily_limit integer,
  p_reserved_tokens integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_used bigint;
  v_id uuid;
  v_org_cap integer;
  v_reserve integer := greatest(coalesce(p_reserved_tokens, 0), 0);
  v_today date := (timezone('utc', now()))::date;
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
  perform pg_advisory_xact_lock(hashtextextended('sentinel_ai_usage', 0));

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and operation = p_operation and status <> 'released'
     and claimed_at > now() - make_interval(secs => p_burst_window_seconds);
  if v_used >= p_burst_limit then
    return jsonb_build_object('allowed', false, 'scope', 'burst', 'limit', p_burst_limit,
      'used', v_used, 'retry_after_seconds', p_burst_window_seconds);
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily', 'limit', p_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  select coalesce(sum(case
           when status = 'claimed' then reserved_tokens
           else coalesce(total_tokens, reserved_tokens)
         end), 0) into v_used
    from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used + v_reserve > p_daily_token_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily_tokens', 'limit', p_daily_token_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  if p_org is not null then
    select ai_daily_token_cap into v_org_cap
      from public.organizations
     where id = p_org;
    if v_org_cap is not null then
      select coalesce(sum(case
               when status = 'claimed' then reserved_tokens
               else coalesce(total_tokens, reserved_tokens)
             end), 0) into v_used
        from public.ai_usage_claims
       where org_id = p_org
         and day = v_today
         and status <> 'released';
      if v_used + v_reserve > v_org_cap then
        return jsonb_build_object('allowed', false, 'scope', 'org_daily_tokens', 'limit', v_org_cap,
          'used', v_used, 'retry_after_seconds', 3600);
      end if;
    end if;
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_platform_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'platform_daily', 'limit', p_platform_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  insert into public.ai_usage_claims (org_id, user_id, operation, route_key, day, reserved_tokens)
  values (p_org, p_user, p_operation, p_route, v_today, v_reserve)
  returning id into v_id;
  return jsonb_build_object('allowed', true, 'claim_id', v_id);
end;
$$;

-- Deploys can briefly run the previous edge against the migrated database:
-- the old signature still claims, but without a useful token reservation.
create or replace function public.sentinel_claim_ai_usage(
  p_user uuid,
  p_org uuid,
  p_operation text,
  p_route text,
  p_burst_window_seconds integer,
  p_burst_limit integer,
  p_daily_limit integer,
  p_daily_token_limit integer,
  p_platform_daily_limit integer
)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select public.sentinel_claim_ai_usage(
    p_user, p_org, p_operation, p_route, p_burst_window_seconds, p_burst_limit,
    p_daily_limit, p_daily_token_limit, p_platform_daily_limit, 0);
$$;

revoke all on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer)
  to service_role;
revoke all on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  to service_role;

-- Organization deletion authority is also re-read inside the organization
-- lock. Otherwise an owner transition committed while a deletion request was
-- waiting could still be spent by the demoted caller.
create or replace function sentinel_private.sentinel_request_deletion(p_org uuid, p_typed_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  perform id from public.organizations where id = p_org for update;
  if sentinel_private.sentinel_role(p_org) is distinct from 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select name into v_name from public.organizations where id = p_org;
  if btrim(coalesce(p_typed_name, '')) <> v_name then
    return jsonb_build_object('error', 'name_mismatch');
  end if;
  update public.organizations set deletion_requested_at = coalesce(deletion_requested_at, now())
   where id = p_org;
  return '{}'::jsonb;
end;
$$;

create or replace function sentinel_private.sentinel_cancel_deletion(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform id from public.organizations where id = p_org for update;
  if sentinel_private.sentinel_role(p_org) is distinct from 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  update public.organizations set deletion_requested_at = null
   where id = p_org and deletion_requested_at is not null;
  if not found then
    return jsonb_build_object('error', 'not_requested');
  end if;
  return '{}'::jsonb;
end;
$$;
