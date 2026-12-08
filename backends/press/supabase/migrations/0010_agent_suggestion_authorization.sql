-- Server authority for Paige's organization mutations (dutiva-platform
-- ADR-0034 decision 8 and the round-12 organization-action contract):
-- every server-filed review proposal carries its immutable actor context,
-- action kind, exact payload digest, expiry and observed authority revision.
-- Members may still resolve only the resolve columns; identity and context
-- are not client-writable.

alter table public.press_suggestions
  add column if not exists requested_by_user_id uuid references auth.users(id) on delete set null,
  add column if not exists action_kind text,
  add column if not exists payload_digest text,
  add column if not exists authorization_revision text,
  add column if not exists expires_at timestamptz not null default (now() + interval '7 days');

alter table public.press_suggestions
  drop constraint if exists press_suggestions_action_kind_valid;
alter table public.press_suggestions
  add constraint press_suggestions_action_kind_valid
  check (action_kind is null or action_kind in ('read', 'organize', 'remind', 'draft',
    'record', 'send', 'money', 'verdict'));

alter table public.press_suggestions
  drop constraint if exists press_suggestions_payload_digest_shape;
alter table public.press_suggestions
  add constraint press_suggestions_payload_digest_shape
  check (payload_digest is null or payload_digest ~ '^[0-9a-f]{64}$');

alter table public.press_suggestions
  drop constraint if exists press_suggestions_authorization_revision_shape;
alter table public.press_suggestions
  add constraint press_suggestions_authorization_revision_shape
  check (authorization_revision is null or authorization_revision ~ '^[0-9a-f]{64}$');

create unique index if not exists press_suggestions_pending_identity_uniq
  on public.press_suggestions (org_id, payload_digest)
  where status = 'pending' and payload_digest is not null;

comment on column public.press_suggestions.requested_by_user_id is
  'The authenticated member whose assistant turn filed the proposal; null only for legacy rows.';
comment on column public.press_suggestions.action_kind is
  'The ADR-0034 action kind, copied by the server when filed so ceiling withdrawal does not depend on client state.';
comment on column public.press_suggestions.payload_digest is
  'SHA-256 of the canonical organization, actor, kind and payload; press-ai refuses rows without it.';
comment on column public.press_suggestions.authorization_revision is
  'SHA-256 of the role and organization ceiling observed when the proposal was filed.';
comment on column public.press_suggestions.expires_at is
  'After this time the proposal is stale and press-ai refuses execution.';

-- `off` withdraws pending proposals of that kind. The trigger is
-- definer-owned so an admin's ceiling update can settle rows members may
-- only read; it writes no content anywhere else.
create or replace function public.press_withdraw_ceiling_off()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
begin
  for k in
    select e.key
      from jsonb_each_text(new.agent_ceiling) as e(key, level)
     where e.level = 'off'
       and coalesce(old.agent_ceiling ->> e.key, 'act') <> 'off'
  loop
    update public.press_suggestions
       set status = 'dismissed',
           resolved_at = now(),
           resolved_action = 'org_ceiling_off'
     where org_id = new.id
       and status = 'pending'
       and (action_kind = k or action_kind is null);
  end loop;
  return new;
end;
$$;

revoke execute on function public.press_withdraw_ceiling_off() from public, anon, authenticated;

drop trigger if exists press_orgs_withdraw_ceiling_off on public.press_orgs;
create trigger press_orgs_withdraw_ceiling_off
  after update of agent_ceiling on public.press_orgs
  for each row
  when (old.agent_ceiling is distinct from new.agent_ceiling)
  execute function public.press_withdraw_ceiling_off();
