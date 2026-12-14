#!/usr/bin/env bash
# Against a disposable database already migrated by sentinel_test.sql: race
# managed enrollment consumption and grant revocation/plan creation in real
# concurrent PostgreSQL sessions. No managed execution is involved.
set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

ids=$(psql -qAt <<'SQL'
with u as (
  insert into auth.users(id,email) values (gen_random_uuid(),'managed-race-' || gen_random_uuid() || '@example.test') returning id
), o as (
  insert into public.organizations(name,created_by)
  select 'Managed race fixture', id from u returning id
), m as (
  insert into public.organization_members(organization_id,user_id,role,invited_by)
  select o.id,u.id,'owner',u.id from o,u
), a as (
  insert into public.sentinel_assets(organization_id,kind,identifier,created_by)
  select o.id,'host','198.51.100.77',u.id from o,u returning id
)
select (select id from u)::text || ' ' || (select id from o)::text || ' ' || (select id from a)::text
SQL
)
read -r owner org asset <<<"$ids"

invite_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$asset')" | tail -1)
invitation=$(printf '%s' "$invite_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
token=$(printf '%s' "$invite_json" | sed -n 's/.*"token": "\([^"]*\)".*/\1/p')
if [ -z "$invitation" ] || [ -z "$token" ]; then
  echo "managed race fixture could not create its invitation" >&2
  exit 1
fi
digest=$(printf '%s' "$token" | sha256sum | cut -d' ' -f1)

# Eight independent sessions race the same one-use invitation with distinct
# device public keys. Exactly one may enroll; every other session must fail.
for i in 1 2 3 4 5 6 7 8; do
  key=$(printf '%064x' "$i")
  psql -qAt -c "select coalesce(public.sentinel_managed_consume_invite('$org','$asset','$invitation','$digest','$key')::text,'')" \
    >"$tmp/enroll-$i" 2>"$tmp/enroll-$i.err" &
done
wait
enrolled=$(cat "$tmp"/enroll-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -Ec '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || true)
if [ "$enrolled" != "1" ]; then
  echo "managed enrollment race failed: $enrolled winners" >&2
  exit 1
fi
stored=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollments where organization_id='$org' and asset_id='$asset'")
if [ "$stored" != "1" ]; then
  echo "managed enrollment race stored $stored enrollments" >&2
  exit 1
fi
enrollment=$(psql -qAtc "select id from public.sentinel_managed_enrollments where organization_id='$org' and asset_id='$asset'")

grant=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_issue_grant('$org','$asset','$enrollment','$owner','host_firewall',1,now()+interval '1 hour')" | tail -1)
if ! printf '%s' "$grant" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; then
  echo "managed race fixture could not issue its grant" >&2
  exit 1
fi

# A revoker races independent plan creators. Every successful creator must
# have serialized before the revocation on the same grant row; after the race,
# none of the resulting plans may be reservable for review.
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_revoke_grant('$org','$grant')" \
  | tail -1 >"$tmp/revoke" 2>"$tmp/revoke.err" &
for i in 1 2 3 4 5 6; do
  plan_digest=$(printf '%064x' $((256+i)))
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$plan_digest',now()+interval '20 minutes')::text,'')" \
    | tail -1 >"$tmp/plan-$i" 2>"$tmp/plan-$i.err" &
done
wait
if grep -h . "$tmp"/{revoke,plan-{1,2,3,4,5,6}}.err >/dev/null 2>&1; then
  echo "managed authority race produced PostgreSQL errors" >&2
  cat "$tmp"/{revoke,plan-{1,2,3,4,5,6}}.err >&2
  exit 1
fi
if [ "$(cat "$tmp/revoke")" != "t" ]; then
  echo "managed grant revocation did not commit" >&2
  exit 1
fi
created=$(cat "$tmp"/plan-{1,2,3,4,5,6} 2>/dev/null | grep -Ec '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || true)
if [ "$created" -gt 6 ]; then
  echo "managed authority race produced impossible plan count $created" >&2
  exit 1
fi
revocations=$(psql -qAtc "select count(*) from public.sentinel_managed_grant_revocations where organization_id='$org' and grant_id='$grant'")
if [ "$revocations" != "1" ]; then
  echo "managed grant race stored $revocations revocations" >&2
  exit 1
fi
while IFS= read -r plan; do
  [ -n "$plan" ] || continue
  outcome=$(psql -qAtc "set role service_role; select public.sentinel_managed_reserve_review('$org','$plan','$owner',(select parameters_digest from public.sentinel_managed_plans where id='$plan'))" | tail -1)
  if [ "$outcome" != "refused" ]; then
    echo "revoked grant admitted review outcome $outcome" >&2
    exit 1
  fi
done < <(psql -qAtc "select id from public.sentinel_managed_plans where organization_id='$org' and grant_id='$grant'")

echo "MANAGED AUTHORITY RACE PASSED"
