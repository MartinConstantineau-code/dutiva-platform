-- Guide lines and section-consent switches admit once and carry server-owned
-- ordering. The server never trusts a device clock for conflict order, and a
-- retried lost response names the same durable operation instead of writing a
-- second time. Guide removal is archival and restorable, never member hard deletion.

alter table public.portal_guide_lines
  add column if not exists sync_revision bigint;
alter table public.portal_guide_sections
  add column if not exists sync_revision bigint;

alter table public.portal_member_sync_operations
  drop constraint if exists portal_member_sync_operations_coll_check;
alter table public.portal_member_sync_operations
  add constraint portal_member_sync_operations_coll_check
  check (coll in (
    'portal_journal_entries', 'portal_health_items', 'portal_habits',
    'portal_habit_logs', 'portal_checkins', 'portal_guide_lines',
    'portal_guide_sections'
  ));

create or replace function public.portal_member_row_order_stamp()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  new.user_id := auth.uid();
  new.updated_at := now();
  new.sync_revision := nextval('public.portal_sync_revision_seq');
  return new;
end;
$$;

drop trigger if exists portal_guide_lines_order_stamp on public.portal_guide_lines;
create trigger portal_guide_lines_order_stamp
before insert or update on public.portal_guide_lines
for each row execute function public.portal_member_row_order_stamp();

drop trigger if exists portal_guide_sections_order_stamp on public.portal_guide_sections;
create trigger portal_guide_sections_order_stamp
before insert or update on public.portal_guide_sections
for each row execute function public.portal_member_row_order_stamp();

create or replace function public.portal_guide_lines_no_member_hard_delete()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null then
    raise exception 'guide_line_delete_denied' using errcode = '42501';
  end if;
  return old;
end;
$$;

drop trigger if exists portal_guide_lines_no_member_hard_delete on public.portal_guide_lines;
create trigger portal_guide_lines_no_member_hard_delete
before delete on public.portal_guide_lines
for each row execute function public.portal_guide_lines_no_member_hard_delete();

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
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_revision bigint;
  v_kinds text[];
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null or p_line_id is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;

  select result into v_receipt
    from public.portal_member_sync_operations
   where user_id = v_user
     and operation_id = p_operation_id
     and coll = 'portal_guide_lines'
     and row_id = p_line_id::text;
  if found then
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

  -- A pair reference must stay inside the member's own guide. Whether it
  -- still names a live sign is a product display rule the core already
  -- applies; an archived sign may remain referenced by an archived move.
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
    archived_at = excluded.archived_at;

  select sync_revision into v_revision
    from public.portal_guide_lines
   where id = p_line_id and user_id = v_user;

  v_receipt := jsonb_build_object(
    'line_id', p_line_id,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, result)
  values
    (v_user, p_operation_id, 'portal_guide_lines', p_line_id::text, v_receipt);
  return v_receipt;
end;
$$;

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
declare
  v_user uuid := auth.uid();
  v_receipt jsonb;
  v_revision bigint;
begin
  if v_user is null then
    raise exception 'unauthenticated' using errcode = '28000';
  end if;
  if p_operation_id is null then
    raise exception 'invalid_sync_operation' using errcode = '22023';
  end if;
  if p_section not in ('s1','s2','s3','s4','s5','s6','s7','s8','s9')
     or (p_section = 's6' and p_mira_shared_at is not null) then
    raise exception 'invalid_guide_section' using errcode = '22023';
  end if;

  select result into v_receipt
    from public.portal_member_sync_operations
   where user_id = v_user
     and operation_id = p_operation_id
     and coll = 'portal_guide_sections'
     and row_id = p_section;
  if found then
    return v_receipt;
  end if;

  insert into public.portal_guide_sections as row (user_id, section, mira_shared_at)
  values (v_user, p_section, p_mira_shared_at)
  on conflict (user_id, section) do update
    set mira_shared_at = excluded.mira_shared_at;

  select sync_revision into v_revision
    from public.portal_guide_sections
   where user_id = v_user and section = p_section;

  v_receipt := jsonb_build_object(
    'section', p_section,
    'revision', v_revision
  );
  insert into public.portal_member_sync_operations
    (user_id, operation_id, coll, row_id, result)
  values
    (v_user, p_operation_id, 'portal_guide_sections', p_section, v_receipt);
  return v_receipt;
end;
$$;

revoke all on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean) from public, anon;
revoke all on function public.portal_guide_section_write(uuid, text, timestamptz) from public, anon;
grant execute on function public.portal_guide_line_write(uuid, uuid, text, text, text, text, integer, text, timestamptz, timestamptz, timestamptz, text, text, uuid, boolean) to authenticated;
grant execute on function public.portal_guide_section_write(uuid, text, timestamptz) to authenticated;

-- Erasure is service-mediated with no authenticated member id, so the member
-- hard-delete guard does not obstruct it. Operation receipts and guide rows
-- remain keyed by auth.users and disappear with the erased account.
