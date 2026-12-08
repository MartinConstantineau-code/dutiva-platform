-- Server authority for Vigil's organization mutations (dutiva-platform
-- ADR-0034 decision 8 and the round-12 organization-action contract):
-- every server-filed review proposal carries its action kind, exact payload
-- digest, expiry and observed authority revision. `requested_by` is the
-- existing immutable actor context. Members may still dismiss only through
-- the status column; identity and context are not client-writable.

alter table public.sentinel_suggestions
  add column if not exists action_kind text,
  add column if not exists payload_digest text,
  add column if not exists authorization_revision text,
  add column if not exists expires_at timestamptz not null default (now() + interval '7 days');

alter table public.sentinel_suggestions
  drop constraint if exists sentinel_suggestions_action_kind_valid;
alter table public.sentinel_suggestions
  add constraint sentinel_suggestions_action_kind_valid
  check (action_kind is null or action_kind in ('read', 'organize', 'remind', 'draft',
    'record', 'send', 'money', 'verdict'));

alter table public.sentinel_suggestions
  drop constraint if exists sentinel_suggestions_payload_digest_shape;
alter table public.sentinel_suggestions
  add constraint sentinel_suggestions_payload_digest_shape
  check (payload_digest is null or payload_digest ~ '^[0-9a-f]{64}$');

alter table public.sentinel_suggestions
  drop constraint if exists sentinel_suggestions_authorization_revision_shape;
alter table public.sentinel_suggestions
  add constraint sentinel_suggestions_authorization_revision_shape
  check (authorization_revision is null or authorization_revision ~ '^[0-9a-f]{64}$');

create unique index if not exists sentinel_suggestions_pending_identity_uniq
  on public.sentinel_suggestions (organization_id, payload_digest)
  where status = 'pending' and payload_digest is not null;

comment on column public.sentinel_suggestions.action_kind is
  'The ADR-0034 action kind, copied by the server when filed so ceiling withdrawal does not depend on client state.';
comment on column public.sentinel_suggestions.payload_digest is
  'SHA-256 of the canonical organization, actor, kind and payload; sentinel-ai refuses rows without it.';
comment on column public.sentinel_suggestions.authorization_revision is
  'SHA-256 of the role and organization ceiling observed when the proposal was filed.';
comment on column public.sentinel_suggestions.expires_at is
  'After this time the proposal is stale and sentinel-ai refuses execution.';

-- `off` withdraws pending proposals of that kind. The trigger is
-- definer-owned so an admin's ceiling update can settle rows members may
-- only read; it writes no content anywhere else.
create or replace function public.sentinel_withdraw_ceiling_off()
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
    update public.sentinel_suggestions
       set status = 'dismissed',
           resolved_at = now(),
           resolved_by = null
     where organization_id = new.id
       and status = 'pending'
       and (action_kind = k or action_kind is null);
  end loop;
  return new;
end;
$$;

revoke execute on function public.sentinel_withdraw_ceiling_off() from public, anon, authenticated;

drop trigger if exists organizations_withdraw_ceiling_off on public.organizations;
create trigger organizations_withdraw_ceiling_off
  after update of agent_ceiling on public.organizations
  for each row
  when (old.agent_ceiling is distinct from new.agent_ceiling)
  execute function public.sentinel_withdraw_ceiling_off();
