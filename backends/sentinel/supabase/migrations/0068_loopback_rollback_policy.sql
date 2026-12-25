-- ADR-0037 migration 0068: immutable typed rollback policy for the disposable
-- loopback firewall laboratory. Registering bytes is still inert planning input,
-- never production execution authority. The rollback operation is exact and
-- narrow: it may remove only the laboratory table whose contents exactly match
-- the approved loopback service-drop policy.

insert into public.sentinel_managed_policy_definitions
  (capability,policy_version,parameter_format)
values
  ('host_firewall',2,'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1');

create or replace function sentinel_private.sentinel_managed_parameters_valid(
  p_capability text, p_policy_version bigint, p_parameters bytea
) returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_format text;
  v_operation text;
  v_text text;
  v_lines text[];
  v_service integer;
  v_management integer;
begin
  if p_capability is null or p_policy_version is null or p_parameters is null then
    return false;
  end if;
  select d.parameter_format into v_format
    from public.sentinel_managed_policy_definitions d
   where d.capability=p_capability and d.policy_version=p_policy_version;
  if not found then
    return false;
  end if;
  if v_format = 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1' then
    v_operation := 'loopback_service_drop';
  elsif v_format = 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-ROLLBACK-V1' then
    v_operation := 'loopback_service_drop_rollback';
  else
    return false;
  end if;
  begin
    v_text := pg_catalog.convert_from(p_parameters,'UTF8');
  exception when others then
    return false;
  end;
  v_lines := pg_catalog.string_to_array(v_text,pg_catalog.chr(10));
  if coalesce(pg_catalog.array_length(v_lines,1),0) <> 5
     or coalesce(v_lines[1],'') <> 'DUTIVA-SENTINEL-HOST-FIREWALL-V1'
     or coalesce(v_lines[2],'') <> v_operation
     or coalesce(v_lines[3],'') !~ '^service_port=(0|[1-9][0-9]{0,4})$'
     or coalesce(v_lines[4],'') !~ '^management_port=(0|[1-9][0-9]{0,4})$'
     or coalesce(v_lines[5],'missing') <> '' then
    return false;
  end if;
  v_service := pg_catalog.substring(v_lines[3],14)::integer;
  v_management := pg_catalog.substring(v_lines[4],17)::integer;
  return v_service between 1 and 65535
     and v_management between 1 and 65535
     and v_service <> v_management;
end;
$$;

revoke all on function sentinel_private.sentinel_managed_parameters_valid(text,bigint,bytea)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

comment on function sentinel_private.sentinel_managed_parameters_valid(text,bigint,bytea) is
  'ADR-0037 internal exact typed parameter validation for immutable managed policy definitions; never execution authority.';
