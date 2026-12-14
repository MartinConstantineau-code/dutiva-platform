/* 0011_org_integrity_and_usage_caps — the desk's server-side integrity
   backstops.

   The core remains the product's rulebook, but the anon/sign-in keys can
   address PostgREST directly. These guards keep the rows members share —
   and the public newsroom those rows feed — inside the same boundaries the
   core already enforces:

   - organization identity (`id`, `org_id`, author, creation time) is not
     rewritten by a later table write;
   - every foreign reference inside the desk points at a parent in the same
     organization;
   - a published release or visible press-kit asset is bilingual and file-
     complete before it is public, immutable while it stays public, and is
     not deleted out from under the newsroom; a sent pitch is kept;
   - organization creation and owner changes serialize the races that could
     duplicate a slug or remove every owner;
   - AI usage claims serialize under one ledger lock and carry a token
     reservation while in flight, so concurrent claims cannot both spend
     the same remaining allowance. */

-- ── Organization creation and ownership races ───────────────────────────────

create or replace function press_private.press_create_org(p_name text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_base text;
  v_slug text;
  v_n integer := 1;
  v_id uuid;
begin
  if auth.uid() is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;
  if length(v_name) = 0 then
    return jsonb_build_object('error', 'blank_name');
  end if;
  if length(v_name) > 200 then
    return jsonb_build_object('error', 'too_long');
  end if;
  v_base := left(public.press_slug(v_name), 60);
  -- The existence check alone raced two creators of the same name. Try the
  -- insert and let the unique index arbitrate; a conflict moves to the next
  -- suffix inside this transaction.
  while v_n <= 100 loop
    v_slug := case when v_n = 1 then v_base else v_base || '-' || v_n end;
    begin
      insert into public.press_orgs (name, slug, created_by)
      values (v_name, v_slug, auth.uid())
      returning id into v_id;
      insert into public.press_access (org_id, user_id, role, granted_by)
      values (v_id, auth.uid(), 'owner', auth.uid());
      return jsonb_build_object('id', v_id, 'slug', v_slug);
    exception when unique_violation then
      v_n := v_n + 1;
    end;
  end loop;
  return jsonb_build_object('error', 'slug_taken');
end;
$$;

create or replace function press_private.press_set_role(p_org uuid, p_user uuid, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
  v_them text;
begin
  if p_role not in ('owner','admin','member') then
    return jsonb_build_object('error', 'bad_role');
  end if;
  if p_org is not null then
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || p_org::text, 0));
  end if;
  select role into v_me from public.press_access where org_id = p_org and user_id = auth.uid();
  if v_me is null or v_me = 'member' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.press_access where org_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (v_them = 'owner' or p_role = 'owner') and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and p_role <> 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  update public.press_access set role = p_role where org_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

create or replace function press_private.press_remove_member(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
  v_them text;
begin
  if p_org is not null then
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || p_org::text, 0));
  end if;
  select role into v_me from public.press_access where org_id = p_org and user_id = auth.uid();
  if v_me is null or v_me = 'member' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select role into v_them from public.press_access where org_id = p_org and user_id = p_user for update;
  if v_them is null then
    return jsonb_build_object('error', 'not_found');
  end if;
  if v_them = 'owner' and v_me <> 'owner' then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_them = 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.press_access where org_id = p_org and user_id = p_user;
  return '{}'::jsonb;
end;
$$;

create or replace function press_private.press_leave_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_me text;
begin
  if p_org is not null then
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || p_org::text, 0));
  end if;
  select role into v_me from public.press_access
   where org_id = p_org and user_id = auth.uid() for update;
  if v_me is null then
    return jsonb_build_object('error', 'not_a_member');
  end if;
  if v_me = 'owner' and public.press_owner_count(p_org) <= 1 then
    return jsonb_build_object('error', 'last_owner');
  end if;
  delete from public.press_access where org_id = p_org and user_id = auth.uid();
  return '{}'::jsonb;
end;
$$;

/* Invitation claims join the same serialization: a sole owner deleting
   their account must not race a new member into an ownerless desk. */
create or replace function press_private.claim_press_invitations()
returns integer
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_email text := lower(btrim(coalesce(auth.jwt() ->> 'email', '')));
  v_inv record;
  v_count integer := 0;
begin
  if auth.uid() is null or v_email = '' then
    return 0;
  end if;
  for v_inv in
    select * from public.press_invitations
     where email = v_email and claimed_at is null
     order by org_id, id
     for update
  loop
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || v_inv.org_id::text, 0));
    insert into public.press_access (org_id, user_id, role, granted_by)
    values (v_inv.org_id, auth.uid(), v_inv.role, v_inv.invited_by)
    on conflict (org_id, user_id) do nothing;
    update public.press_invitations
       set claimed_at = now(), claimed_by = auth.uid()
     where id = v_inv.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

/* The account-delete door's membership step, atomic across every desk the
   person belongs to. The edge function still deletes the auth user and the
   person's own rows; this RPC is the serialized owner check plus the access
   deletion, so two owners cannot concurrently remove one another's backstop. */
create or replace function press_private.press_delete_account_access(p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v record;
  v_blocked uuid[] := '{}'::uuid[];
begin
  if p_user is null then
    return jsonb_build_object('error', 'user_required');
  end if;
  for v in
    select org_id, role from public.press_access
     where user_id = p_user
     order by org_id
  loop
    perform pg_advisory_xact_lock(hashtextextended('press_org_membership:' || v.org_id::text, 0));
    if v.role = 'owner'
       and exists (select 1 from public.press_access
                    where org_id = v.org_id and user_id is distinct from p_user)
       and not exists (select 1 from public.press_access
                        where org_id = v.org_id and user_id is distinct from p_user and role = 'owner') then
      v_blocked := v_blocked || v.org_id;
    end if;
  end loop;
  if array_length(v_blocked, 1) is not null then
    return jsonb_build_object('error', 'last_owner', 'org_ids', v_blocked);
  end if;
  delete from public.press_access where user_id = p_user;
  return jsonb_build_object('ok', true);
end;
$$;

create or replace function public.press_delete_account_access(p_user uuid)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return press_private.press_delete_account_access(p_user);
end;
$$;

revoke all on function press_private.press_delete_account_access(uuid) from public, anon, authenticated, service_role;
grant execute on function press_private.press_delete_account_access(uuid) to service_role;
revoke all on function public.press_delete_account_access(uuid) from public, anon, authenticated;
grant execute on function public.press_delete_account_access(uuid) to service_role;

-- ── Identity and same-organization references ───────────────────────────────

/* Rows may change; their identity may not. In particular a member of two
   organizations must not move a row from one desk to the other by updating
   org_id (0002's row-level policy otherwise allows it: both the old and new
   organizations are theirs), and an organization's slug is its permanent
   public address. The JSONB comparison lets one trigger fit tables with
   different columns; absent keys compare null on both sides. */
create or replace function public.press_immutable_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (to_jsonb(new) -> 'id') is distinct from (to_jsonb(old) -> 'id')
     or (to_jsonb(new) -> 'org_id') is distinct from (to_jsonb(old) -> 'org_id')
     or (to_jsonb(new) -> 'created_at') is distinct from (to_jsonb(old) -> 'created_at')
     or (tg_table_name = 'press_orgs'
       and (to_jsonb(new) -> 'slug') is distinct from (to_jsonb(old) -> 'slug')) then
    raise exception 'immutable_record_identity' using errcode = '23514';
  end if;
  /* Erasure is the one writer that may remove the person key: the foreign
     keys' ON DELETE SET NULL runs with no member JWT, as does the service
     role. A signed-in member can neither reassign nor blank provenance. */
  if auth.uid() is not null
     and ((to_jsonb(new) -> 'user_id') is distinct from (to_jsonb(old) -> 'user_id')
       or (to_jsonb(new) -> 'created_by') is distinct from (to_jsonb(old) -> 'created_by')) then
    raise exception 'immutable_record_identity' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function public.press_immutable_identity() from public, anon, authenticated;

do $$
declare
  t text;
begin
  foreach t in array array[
    'press_orgs','press_access','press_invitations','press_campaigns','press_content_items',
    'press_releases','press_outlets','press_media_contacts','press_lists','press_list_members',
    'press_pitches','press_keywords','press_mentions','press_geo_prompts','press_feeds',
    'press_connections','press_briefs','press_assets','press_suggestions','press_desk_runs',
    'press_memories','press_chat_threads','press_chat_messages','press_chat_attachments']
  loop
    execute format('drop trigger if exists %I on public.%I', t || '_immutable_identity', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.press_immutable_identity()',
      t || '_immutable_identity', t);
  end loop;
end
$$;

/* One relationship per trigger: TG_ARGV[0] is the parent table, TG_ARGV[1]
   the foreign-key column on NEW. A missing parent, a parent in another
   organization, or (for the member-owned chat tables) a parent owned by
   someone else is refused even when the database-level foreign key itself
   is only on the id. */
create or replace function public.press_reference_org()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ref text;
  v_parent jsonb;
  v_parent_org uuid;
  v_parent_user uuid;
  v_org uuid;
  v_user uuid;
begin
  v_ref := to_jsonb(new) ->> tg_argv[1];
  if v_ref is null then
    return new;
  end if;
  execute format('select to_jsonb(t) from public.%I t where id = $1', tg_argv[0])
    into v_parent using v_ref::uuid;
  v_parent_org := nullif(v_parent ->> 'org_id', '')::uuid;
  v_parent_user := nullif(v_parent ->> 'user_id', '')::uuid;
  v_org := (to_jsonb(new) ->> 'org_id')::uuid;
  v_user := nullif(to_jsonb(new) ->> 'user_id', '')::uuid;
  if v_parent is null or v_parent_org is null or v_parent_org is distinct from v_org then
    raise exception 'cross_organization_reference' using errcode = '23514';
  end if;
  if v_parent_user is not null and v_user is not null and v_parent_user is distinct from v_user then
    raise exception 'cross_owner_reference' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function public.press_reference_org() from public, anon, authenticated;

/* On a member write, the author is the signed-in member. The service role
   (`auth.uid()` null) may file cron rows without an actor; a member may
   neither impersonate another member nor leave provenance blank. */
create or replace function public.press_created_by_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_creator text;
  v_exists boolean;
begin
  if auth.uid() is null then
    return new;
  end if;
  /* PostgREST upserts are INSERT … ON CONFLICT DO UPDATE, so this trigger
     also runs for a member's edit of a row another member created. When the
     id is already there the insert is not the write that lands; the update
     identity trigger keeps the original author. A plain duplicate still
     fails its key as before. */
  execute format('select exists (select 1 from public.%I where id = $1)', tg_table_name)
    into v_exists using (to_jsonb(new) ->> 'id')::uuid;
  if v_exists then
    return new;
  end if;
  v_creator := to_jsonb(new) ->> 'created_by';
  if v_creator is null or v_creator::uuid is distinct from auth.uid() then
    raise exception 'created_by_must_be_caller' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function public.press_created_by_guard() from public, anon, authenticated;

do $$
declare
  t text;
begin
  foreach t in array array[
    'press_orgs','press_campaigns','press_content_items','press_releases','press_outlets',
    'press_media_contacts','press_lists','press_pitches','press_keywords','press_mentions',
    'press_geo_prompts','press_feeds','press_briefs','press_assets']
  loop
    execute format('drop trigger if exists %I on public.%I', t || '_created_by_guard', t);
    execute format('create trigger %I before insert on public.%I for each row execute function public.press_created_by_guard()',
      t || '_created_by_guard', t);
  end loop;
end
$$;

do $$
declare
  spec record;
begin
  for spec in
    select * from (values
      ('press_content_items','press_content_campaign_org','press_campaigns','campaign_id'),
      ('press_releases','press_release_campaign_org','press_campaigns','campaign_id'),
      ('press_media_contacts','press_contact_outlet_org','press_outlets','outlet_id'),
      ('press_list_members','press_list_member_list_org','press_lists','list_id'),
      ('press_list_members','press_list_member_contact_org','press_media_contacts','contact_id'),
      ('press_pitches','press_pitch_contact_org','press_media_contacts','contact_id'),
      ('press_pitches','press_pitch_outlet_org','press_outlets','outlet_id'),
      ('press_pitches','press_pitch_campaign_org','press_campaigns','campaign_id'),
      ('press_mentions','press_mention_outlet_org','press_outlets','outlet_id'),
      ('press_mentions','press_mention_campaign_org','press_campaigns','campaign_id'),
      ('press_chat_messages','press_chat_message_thread_org','press_chat_threads','thread_id'),
      ('press_chat_attachments','press_chat_attachment_message_org','press_chat_messages','message_id')
    ) as x(table_name, trigger_name, parent_table, column_name)
  loop
    execute format('drop trigger if exists %I on public.%I', spec.trigger_name, spec.table_name);
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.press_reference_org(%L, %L)',
      spec.trigger_name, spec.table_name, spec.parent_table, spec.column_name);
  end loop;
end
$$;

-- ── Contact addresses are mail-safe ─────────────────────────────────────────

/* A contact's address is interpolated into the recipient part of a mailto.
   Trimming and lower-casing match the core; the dotted-domain shape is the
   newsroom address's. In particular `?` and `&` can never smuggle cc/bcc or
   a prefilled subject into the member's own mail. */
create or replace function public.press_contact_email_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.email := pg_catalog.btrim(pg_catalog.lower(coalesce(new.email, '')));
  if new.email <> ''
     and (pg_catalog.length(new.email) > 254
          or new.email !~ '^[a-z0-9._%+-]+@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$') then
    raise exception 'bad_email' using errcode = '23514';
  end if;
  return new;
end;
$$;

revoke execute on function public.press_contact_email_guard() from public, anon, authenticated;

drop trigger if exists press_contact_email_guard on public.press_media_contacts;
create trigger press_contact_email_guard
  before insert or update on public.press_media_contacts
  for each row execute function public.press_contact_email_guard();

-- Addresses the app hands to the browser are web addresses or blank. These
-- are NOT VALID only so a grandfathered row cannot block the migration;
-- every insert and update is checked.
alter table public.press_outlets drop constraint if exists press_outlets_website_web;
alter table public.press_outlets add constraint press_outlets_website_web
  check (website = '' or website ~* '^https?://') not valid;
alter table public.press_content_items drop constraint if exists press_content_published_url_web;
alter table public.press_content_items add constraint press_content_published_url_web
  check (published_url = '' or published_url ~* '^https?://') not valid;
alter table public.press_mentions drop constraint if exists press_mentions_url_web;
alter table public.press_mentions add constraint press_mentions_url_web
  check (url = '' or url ~* '^https?://') not valid;
alter table public.press_keywords drop constraint if exists press_keywords_target_url_web;
alter table public.press_keywords add constraint press_keywords_target_url_web
  check (target_url = '' or target_url ~* '^https?://') not valid;

-- ── Public and sent rows stay intact ────────────────────────────────────────

create or replace function public.press_release_public_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.newsroom_state = 'published' then
    if new.state <> 'newsroom' or new.published_at is null then
      raise exception 'bad_newsroom_state' using errcode = '23514';
    end if;
    if pg_catalog.length(pg_catalog.btrim(new.title_en)) = 0
       or pg_catalog.length(pg_catalog.btrim(new.title_fr)) = 0
       or pg_catalog.length(pg_catalog.btrim(new.body_en)) = 0
       or pg_catalog.length(pg_catalog.btrim(new.body_fr)) = 0 then
      raise exception 'not_bilingual' using errcode = '23514';
    end if;
  end if;
  if tg_op = 'UPDATE' and old.newsroom_state = 'published' and new.newsroom_state = 'published'
     and ((to_jsonb(new) -> 'slug') is distinct from (to_jsonb(old) -> 'slug')
       or (to_jsonb(new) -> 'title_en') is distinct from (to_jsonb(old) -> 'title_en')
       or (to_jsonb(new) -> 'title_fr') is distinct from (to_jsonb(old) -> 'title_fr')
       or (to_jsonb(new) -> 'body_en') is distinct from (to_jsonb(old) -> 'body_en')
       or (to_jsonb(new) -> 'body_fr') is distinct from (to_jsonb(old) -> 'body_fr')
       or (to_jsonb(new) -> 'state') is distinct from (to_jsonb(old) -> 'state')
       or (to_jsonb(new) -> 'published_at') is distinct from (to_jsonb(old) -> 'published_at')) then
    raise exception 'published_immutable' using errcode = '23514';
  end if;
  return new;
end;
$$;

create or replace function public.press_asset_public_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_has_text boolean;
  v_needs_file boolean;
begin
  if new.newsroom_visible then
    v_has_text := pg_catalog.length(pg_catalog.btrim(new.body_en)) > 0
      or pg_catalog.length(pg_catalog.btrim(new.body_fr)) > 0;
    v_needs_file := new.kind in ('logo', 'photo');
    if v_has_text and (pg_catalog.length(pg_catalog.btrim(new.body_en)) = 0
                       or pg_catalog.length(pg_catalog.btrim(new.body_fr)) = 0) then
      raise exception 'not_bilingual' using errcode = '23514';
    end if;
    if v_needs_file and (new.storage_key is null or pg_catalog.btrim(new.storage_key) = '') then
      raise exception 'no_file' using errcode = '23514';
    end if;
    if not v_has_text and not v_needs_file then
      raise exception 'not_bilingual' using errcode = '23514';
    end if;
  end if;
  if tg_op = 'UPDATE' and old.newsroom_visible and new.newsroom_visible
     and ((to_jsonb(new) -> 'kind') is distinct from (to_jsonb(old) -> 'kind')
       or (to_jsonb(new) -> 'title') is distinct from (to_jsonb(old) -> 'title')
       or (to_jsonb(new) -> 'body_en') is distinct from (to_jsonb(old) -> 'body_en')
       or (to_jsonb(new) -> 'body_fr') is distinct from (to_jsonb(old) -> 'body_fr')
       or (to_jsonb(new) -> 'storage_key') is distinct from (to_jsonb(old) -> 'storage_key')) then
    raise exception 'published_immutable' using errcode = '23514';
  end if;
  return new;
end;
$$;

create or replace function public.press_external_row_kept()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'press_releases' and (to_jsonb(old) ->> 'newsroom_state') = 'published' then
    raise exception 'published' using errcode = '23514';
  end if;
  if tg_table_name = 'press_assets' and (to_jsonb(old) ->> 'newsroom_visible')::boolean then
    raise exception 'published' using errcode = '23514';
  end if;
  if tg_table_name = 'press_pitches' and (to_jsonb(old) ->> 'sent_at') is not null then
    raise exception 'sent_kept' using errcode = '23514';
  end if;
  return old;
end;
$$;

revoke execute on function public.press_release_public_guard(),
  public.press_asset_public_guard(), public.press_external_row_kept()
  from public, anon, authenticated;

drop trigger if exists press_release_public_guard on public.press_releases;
create trigger press_release_public_guard
  before insert or update on public.press_releases
  for each row execute function public.press_release_public_guard();
drop trigger if exists press_release_kept on public.press_releases;
create trigger press_release_kept
  before delete on public.press_releases
  for each row execute function public.press_external_row_kept();

drop trigger if exists press_asset_public_guard on public.press_assets;
create trigger press_asset_public_guard
  before insert or update on public.press_assets
  for each row execute function public.press_asset_public_guard();
drop trigger if exists press_asset_kept on public.press_assets;
create trigger press_asset_kept
  before delete on public.press_assets
  for each row execute function public.press_external_row_kept();

drop trigger if exists press_pitch_sent_kept on public.press_pitches;
create trigger press_pitch_sent_kept
  before delete on public.press_pitches
  for each row execute function public.press_external_row_kept();

/* The core clips every free-text field before it writes. A member can also
   write through PostgREST directly, so the database carries the same outer
   bounds (and outer bounds on the JSON blobs those rows carry): an oversized
   row cannot become part of the sync payload or the model's desk context by
   bypassing the core. */
create or replace function public.press_length_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_spec jsonb;
  v_row jsonb := to_jsonb(new);
  v_field record;
begin
  v_spec := case tg_table_name
    when 'press_orgs' then '{"name":200,"website":2000,"newsroom_email":254}'::jsonb
    when 'press_invitations' then '{"email":254}'::jsonb
    when 'press_campaigns' then '{"name":200,"objective":4000}'::jsonb
    when 'press_content_items' then '{"title_en":300,"title_fr":300,"body_en":20000,"body_fr":20000,"channel":100,"published_url":2000}'::jsonb
    when 'press_releases' then '{"slug":80,"title_en":300,"title_fr":300,"body_en":40000,"body_fr":40000}'::jsonb
    when 'press_outlets' then '{"name":200,"website":2000,"note":4000}'::jsonb
    when 'press_media_contacts' then '{"name":200,"beat":200,"email":254,"note":4000}'::jsonb
    when 'press_lists' then '{"name":200,"note":2000}'::jsonb
    when 'press_pitches' then '{"subject_en":300,"subject_fr":300,"body_en":20000,"body_fr":20000,"outcome_note":4000}'::jsonb
    when 'press_keywords' then '{"keyword":200,"target_url":2000}'::jsonb
    when 'press_mentions' then '{"source":200,"title":500,"url":2000}'::jsonb
    when 'press_geo_prompts' then '{"prompt":1000,"note":2000}'::jsonb
    when 'press_feeds' then '{"url":2000,"label":200}'::jsonb
    when 'press_connections' then '{"account_label":200}'::jsonb
    when 'press_briefs' then '{"title_en":300,"title_fr":300,"body_en":20000,"body_fr":20000}'::jsonb
    when 'press_assets' then '{"title":300,"body_en":20000,"body_fr":20000,"storage_key":1000}'::jsonb
    when 'press_suggestions' then '{"kind":100,"title_en":300,"title_fr":300,"source":20,"dedupe_key":300,"resolved_action":100,"payload":50000}'::jsonb
    when 'press_memories' then '{"text_en":1000,"text_fr":1000}'::jsonb
    when 'press_chat_threads' then '{"title":200}'::jsonb
    when 'press_chat_messages' then '{"content":12000,"reasoning":20000,"feedback_reason":80,"action":100000,"sources":10000}'::jsonb
    when 'press_chat_attachments' then '{"storage_key":1000,"mime":100}'::jsonb
    else null::jsonb
  end;
  if v_spec is null then
    return new;
  end if;
  for v_field in select key, value::integer as max_length from jsonb_each_text(v_spec) loop
    if pg_catalog.length(coalesce(v_row ->> v_field.key, '')) > v_field.max_length then
      raise exception 'too_long' using errcode = '23514';
    end if;
  end loop;
  return new;
end;
$$;

revoke execute on function public.press_length_guard() from public, anon, authenticated;

do $$
declare
  t text;
begin
  foreach t in array array[
    'press_orgs','press_invitations','press_campaigns','press_content_items','press_releases',
    'press_outlets','press_media_contacts','press_lists','press_pitches','press_keywords',
    'press_mentions','press_geo_prompts','press_feeds','press_connections','press_briefs',
    'press_assets','press_suggestions','press_memories','press_chat_threads','press_chat_messages','press_chat_attachments']
  loop
    execute format('drop trigger if exists %I on public.%I', t || '_length_guard', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.press_length_guard()',
      t || '_length_guard', t);
  end loop;
end
$$;

-- ── AI usage caps: serialized claims and in-flight token reservations ───────

alter table public.ai_usage_claims
  add column if not exists reserved_tokens integer not null default 0;
alter table public.ai_usage_claims
  drop constraint if exists ai_usage_claims_reserved_tokens_check;
alter table public.ai_usage_claims
  add constraint ai_usage_claims_reserved_tokens_check check (reserved_tokens >= 0);

-- Erasure anonymizes the ledger instead of deleting the organization's
-- aggregate token evidence, so the person key may leave.
alter table public.ai_usage_claims
  alter column user_id drop not null;

-- Rows predating 0009's day column inherit the migration date as a default;
-- their real UTC day is the day they were claimed.
update public.ai_usage_claims
   set day = (timezone('utc', claimed_at))::date
 where day is distinct from (timezone('utc', claimed_at))::date;

create or replace function press_private.press_claim_ai_usage(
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
  v_today date := (timezone('utc', now()))::date;
  v_reserved integer := greatest(0, coalesce(p_reserved_tokens, 0));
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
  -- The platform cap is shared state, so per-user locking could not serialize
  -- it. The ledger is short and claims are rare beside model latency; one
  -- transaction-scoped ledger lock makes every limit check and insert atomic.
  perform pg_advisory_xact_lock(hashtextextended('press_ai_usage', 0));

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

  select coalesce(sum(coalesce(total_tokens, reserved_tokens)), 0) into v_used
    from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used + v_reserved >= p_daily_token_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily_tokens', 'limit', p_daily_token_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  if p_org is not null then
    select ai_daily_token_cap into v_org_cap
      from public.press_orgs
     where id = p_org;
    if v_org_cap is not null then
      select coalesce(sum(coalesce(total_tokens, reserved_tokens)), 0) into v_used
        from public.ai_usage_claims
       where org_id = p_org
         and day = v_today
         and status <> 'released';
      if v_used + v_reserved >= v_org_cap then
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
  values (p_org, p_user, p_operation, p_route, v_today, v_reserved)
  returning id into v_id;
  return jsonb_build_object('allowed', true, 'claim_id', v_id);
end;
$$;

-- The pre-reservation signature stays for compatibility with an older edge
-- release during rolling deploys. It still fails closed, using the same
-- operation hold the edge would have sent rather than opening a gap.
create or replace function public.press_claim_ai_usage(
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
security invoker
set search_path = ''
as $$
  select press_private.press_claim_ai_usage(p_user, p_org, p_operation, p_route,
    p_burst_window_seconds, p_burst_limit, p_daily_limit, p_daily_token_limit,
    p_platform_daily_limit,
    case p_operation
      when 'chat' then 24000
      when 'draft' then 9000
      when 'recommend' then 6000
      when 'summarize' then 2500
      when 'classify' then 12000
      when 'tone' then 1500
      when 'react' then 2000
      else 8000
    end);
$$;

create or replace function public.press_claim_ai_usage(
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
security invoker
set search_path = ''
as $$
begin
  return press_private.press_claim_ai_usage(p_user, p_org, p_operation, p_route,
    p_burst_window_seconds, p_burst_limit, p_daily_limit, p_daily_token_limit,
    p_platform_daily_limit, p_reserved_tokens);
end;
$$;

revoke all on function press_private.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer) from public, anon, authenticated, service_role;
grant execute on function press_private.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer) to service_role;
revoke all on function public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer) from public, anon, authenticated;
revoke all on function public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer) from public, anon, authenticated;
grant execute on function public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer) to service_role;
grant execute on function public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer, integer) to service_role;
