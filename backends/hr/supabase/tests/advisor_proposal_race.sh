#!/usr/bin/env bash
set -euo pipefail
# Eight independent sessions race the one-use pending -> consumed claim.
# Exactly one may win; every other update must match zero rows.
DB=${PGDATABASE:-hr_test}
HOST=${PGHOST:-127.0.0.1}
PORT=${PGPORT:-55435}
USER=${PGUSER:-postgres}
export PGPASSWORD=${PGPASSWORD:-postgres}
ID=$(psql -h "$HOST" -p "$PORT" -U "$USER" -d "$DB" -qAt <<'SQL'
insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111',
  'tasks.create','record','{"title":"race"}',repeat('e',64),repeat('f',64)
) returning id;
SQL
)
run_claim() {
  psql -h "$HOST" -p "$PORT" -U "$USER" -d "$DB" -qAt <<SQL | head -1
update public.advisor_agent_proposals
   set status='consumed', consumed_at=now(), consumed_by_user_id='11111111-1111-4111-8111-111111111111'
 where id='$ID' and status='pending'
 returning id;
SQL
}
for _ in 1 2 3 4 5 6 7 8; do run_claim >"/tmp/claim.$$.$RANDOM" & done
wait
wins=$(cat /tmp/claim.$$.* 2>/dev/null | grep -c . || true)
rm -f /tmp/claim.$$.*
if [ "$wins" != "1" ]; then
  echo "expected exactly one claim winner, got $wins" >&2
  exit 1
fi
echo 'ADVISOR PROPOSAL RACE PASSED'
