-- Open sign-up; the cloud AI stays invite-only (the founder, 2026-11-19).
--
-- Anyone can now find Wellness, sign up and use it (AGENTS.md:
-- self-serve, every product). What costs money per use — Mira's server
-- turns, her greeting and weekly letter, the server voice, memory
-- embeddings and the community bots' replies — stays with the people
-- on the invite list for now (docs/adr/0011 in dutiva-platform).
--
-- Design notes:
-- * portal_members: a signed-in person may create their own row, and a
--   new auth user gets one at once (the trigger), so no client step can
--   leave an account without its member row.
-- * The invite tables keep their shape and meaning, narrowed: they now
--   say who may use the cloud AI, not who may use the app.
-- * mira_ai_access(uid) is the one rule the AI functions ask, server
--   side (service role only). An invited email or domain, staff, or a
--   paid plan passes. Safety never asks it: crisis detection, the fixed
--   crisis reply, the help card and 9-8-8 work for everyone (ADR-0006,
--   decision 2).
-- * my_ai_access() lets a member's app say what it can offer; the app
--   shows it and never decides it (AGENTS.md rule 3).

-- ── Member rows: open ─────────────────────────────────────────────────
drop policy if exists portal_members_insert_invited on public.portal_members;
drop policy if exists portal_members_insert_own on public.portal_members;
create policy portal_members_insert_own
  on public.portal_members
  for insert
  to authenticated
  with check (user_id = auth.uid());

create or replace function public.portal_member_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.portal_members (user_id) values (new.id)
  on conflict (user_id) do nothing;
  return new;
end;
$$;
revoke all on function public.portal_member_for_new_user() from public, anon, authenticated;

drop trigger if exists portal_member_for_new_user on auth.users;
create trigger portal_member_for_new_user
  after insert on auth.users
  for each row execute function public.portal_member_for_new_user();

-- Accounts made before sign-up opened (an uninvited try) get their row.
insert into public.portal_members (user_id)
select u.id from auth.users u
where not exists (select 1 from public.portal_members m where m.user_id = u.id)
on conflict (user_id) do nothing;

comment on table public.portal_members is
  'One row per member, created when the account is (open sign-up, 2026-11-19). All member content tables RLS on user_id.';
comment on table public.portal_invites is
  'Cloud AI access list (since 2026-11-19 sign-up is open): an email here may use Mira''s server turns, the server voice, embeddings and bot replies. Staff inserts rows via SQL/service role; members can only confirm their own email is listed.';
comment on table public.portal_invite_domains is
  'Cloud AI access by email domain, alongside per-email portal_invites (sign-up itself is open).';

-- ── Cloud AI access: invite-only ──────────────────────────────────────
create or replace function public.mira_ai_access(uid uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  em text;
begin
  select lower(u.email) into em from auth.users u where u.id = uid;
  if em is null then return false; end if;
  return exists (select 1 from public.portal_invites i where lower(i.email) = em)
      or exists (select 1 from public.portal_invite_domains d where em like '%@' || d.domain)
      or exists (select 1 from public.portal_members m where m.user_id = uid and m.is_staff)
      or public.mira_plan(uid) = 'plus';
end;
$$;
revoke all on function public.mira_ai_access(uuid) from public, anon, authenticated;
grant execute on function public.mira_ai_access(uuid) to service_role;

create or replace function public.my_ai_access()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.mira_ai_access(auth.uid());
$$;
revoke all on function public.my_ai_access() from public, anon;
grant execute on function public.my_ai_access() to authenticated;
