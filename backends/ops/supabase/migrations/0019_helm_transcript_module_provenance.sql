-- 0019: Helm's server transcript carries the module scope that produced it.
--
-- A `dutiva` turn is answered with the module summaries the member could reach
-- at that moment. Even when the reply names no row, those summaries (including
-- their counts and absences) were part of the model input, so the turn's
-- conservative provenance is the whole reachable module set. When a
-- consultant's grant later narrows, row security must not serve that derived
-- evidence back through the member-owned transcript.
--
-- `null` is unknown provenance, not clean provenance: rows written before this
-- migration are visible only to a member who currently reaches every module.
-- An empty array is clean provenance (the shell of a manually opened thread;
-- each later turn carries its own message-row provenance).

alter table public.helm_threads
  add column if not exists source_modules text[];
alter table public.helm_messages
  add column if not exists source_modules text[];

alter table public.helm_threads
  drop constraint if exists helm_threads_source_modules_known;
alter table public.helm_threads
  add constraint helm_threads_source_modules_known
  check (source_modules is null
         or source_modules <@ array['relationships','work','records','finance','governance']::text[]);

alter table public.helm_messages
  drop constraint if exists helm_messages_source_modules_known;
alter table public.helm_messages
  add constraint helm_messages_source_modules_known
  check (source_modules is null
         or source_modules <@ array['relationships','work','records','finance','governance']::text[]);

comment on column public.helm_threads.source_modules is
  'Server-derived module scope of the turn that opened this thread; null means unknown pre-provenance history.';
comment on column public.helm_messages.source_modules is
  'Server-derived module scope whose evidence shaped this turn; null means unknown pre-provenance history.';

create or replace function ops_private.ops_helm_source_visible(p_org uuid, p_modules text[])
returns boolean
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  v_module text;
begin
  -- Unknown provenance may quote any module. It is visible only while the
  -- member reaches the whole module set.
  if p_modules is null then
    foreach v_module in array array['relationships','work','records','finance','governance']::text[] loop
      if not ops_private.can_reach_module(p_org, v_module) then
        return false;
      end if;
    end loop;
    return true;
  end if;

  -- Every named module must still be reachable. An empty array is clean: a
  -- manually opened thread before any server turn. An unknown value fails
  -- closed even though the column check should already prevent one.
  foreach v_module in array p_modules loop
    if v_module is null
       or v_module not in ('relationships','work','records','finance','governance')
       or not ops_private.can_reach_module(p_org, v_module) then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

revoke all on function ops_private.ops_helm_source_visible(uuid, text[])
  from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_source_visible(uuid, text[])
  to authenticated, service_role;

-- A member can open and title their own thread, but only the server writes
-- the provenance. An authenticated insert that omits it is clean (`{}`); a
-- supplied or rewritten value is forged provenance and refused.
create or replace function ops_private.ops_helm_thread_provenance_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_role = 'authenticated' then
    if tg_op = 'INSERT' then
      if new.source_modules is not null then
        raise exception 'provenance_by_server' using errcode = 'P0001';
      end if;
      new.source_modules := '{}'::text[];
    elsif new.source_modules is distinct from old.source_modules then
      raise exception 'provenance_by_server' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists helm_threads_provenance_guard on public.helm_threads;
create trigger helm_threads_provenance_guard
  before insert or update of source_modules on public.helm_threads
  for each row execute function ops_private.ops_helm_thread_provenance_guard();

revoke all on function ops_private.ops_helm_thread_provenance_guard()
  from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_thread_provenance_guard()
  to authenticated, service_role;

-- Messages are already server-written. This guard keeps a future accidental
-- authenticated grant from becoming a provenance forge.
create or replace function ops_private.ops_helm_message_provenance_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_role = 'authenticated' then
    raise exception 'provenance_by_server' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists helm_messages_provenance_guard on public.helm_messages;
create trigger helm_messages_provenance_guard
  before insert or update of source_modules on public.helm_messages
  for each row execute function ops_private.ops_helm_message_provenance_guard();

revoke all on function ops_private.ops_helm_message_provenance_guard()
  from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_helm_message_provenance_guard()
  to authenticated, service_role;

-- Clearing a thread is the member's destructive operation over every row they
-- own in it, including rows row security currently redacts. PostgreSQL applies
-- read visibility before a direct member DELETE, so the edge uses this narrow
-- server-verified RPC rather than the member's table delete grant. The RPC
-- keeps the thread-visibility boundary: a thread row security hides is unknown
-- here too, while a visible thread clears even its redacted message rows.
create or replace function public.ops_helm_clear_thread(p_org uuid, p_thread uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member uuid;
begin
  v_member := public.ops_member_id(p_org);
  if v_member is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if not exists (
    select 1
      from public.helm_threads
     where organization_id = p_org
       and id = p_thread
       and member_id = v_member
       and ops_private.ops_helm_source_visible(p_org, source_modules)
  ) then
    return jsonb_build_object('error', 'unknown_thread');
  end if;

  delete from public.helm_messages
   where organization_id = p_org
     and thread_id = p_thread
     and member_id = v_member;
  return '{}'::jsonb;
end;
$$;

revoke all on function public.ops_helm_clear_thread(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.ops_helm_clear_thread(uuid, uuid)
  to authenticated, service_role;

drop policy if exists "A member keeps their threads" on public.helm_threads;
create policy "A member reads their threads" on public.helm_threads
  for select to authenticated using (
    member_id = public.ops_member_id(organization_id)
    and ops_private.ops_helm_source_visible(organization_id, source_modules));
create policy "A member adds their threads" on public.helm_threads
  for insert to authenticated with check (member_id = public.ops_member_id(organization_id));
create policy "A member renames their threads" on public.helm_threads
  for update to authenticated using (
    member_id = public.ops_member_id(organization_id)
    and ops_private.ops_helm_source_visible(organization_id, source_modules))
  with check (member_id = public.ops_member_id(organization_id));
create policy "A member deletes their threads" on public.helm_threads
  for delete to authenticated using (member_id = public.ops_member_id(organization_id));

drop policy if exists "A member reads their messages" on public.helm_messages;
create policy "A member reads their messages" on public.helm_messages
  for select to authenticated using (
    member_id = public.ops_member_id(organization_id)
    and ops_private.ops_helm_source_visible(organization_id, source_modules));

-- Message deletion stays member-scoped, but PostgreSQL still applies read
-- visibility before a direct DELETE. Clearing therefore goes through the
-- server-verified operation above, so redacted rows cannot survive and return.
