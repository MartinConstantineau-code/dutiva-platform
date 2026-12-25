#!/usr/bin/env bash
# Against the disposable database already migrated by
# advisor_agent_proposals.test.sql: race the endpoint-shaped Advisor claim,
# recovery-lease, terminal-receipt and withdrawal compare-updates in real
# concurrent PostgreSQL sessions. These drills do not execute an action; they
# prove the row state transitions serialize before any action executor runs.
set -euo pipefail

DB=${PGDATABASE:-hr_test}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

psql_quiet() {
  psql -X -v ON_ERROR_STOP=1 -qAt -d "$DB" "$@"
}

org='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
actor='11111111-1111-4111-8111-111111111111'

require_fixture() {
  local found
  found=$(psql_quiet <<SQL
select count(*)
  from public.organizations o
  join public.organization_members m
    on m.organization_id = o.id and m.user_id = '$actor'
  join auth.users u on u.id = '$actor'
 where o.id = '$org'
SQL
)
  if [ "$found" != "1" ]; then
    echo "advisor race fixture missing; run advisor_agent_proposals.test.sql first" >&2
    exit 1
  fi
}

new_proposal() {
  local marker=$1
  psql_quiet <<SQL
insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision
) values (
  '$org','$actor','tasks.create','record','{"title":"race $marker"}',
  md5('$marker proposal') || md5('$marker digest'),
  md5('$marker authorization') || md5('$marker revision')
) returning id;
SQL
}

run_race() {
  local name=$1 count=$2 sql=$3 i
  for ((i = 1; i <= count; i++)); do
    psql_quiet -c "$sql" >"$tmp/$name-$i" 2>"$tmp/$name-$i.err" &
  done
  wait
  if grep -h . "$tmp/$name"-*.err >/dev/null 2>&1; then
    echo "advisor $name race produced PostgreSQL errors" >&2
    cat "$tmp/$name"-*.err >&2
    exit 1
  fi
  cat "$tmp/$name"-* 2>/dev/null | grep -Ec '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' || true
}

require_fixture

# Eight independent sessions race the first pending -> executing claim.
# Exactly one compare-update may win; every other admission attempt must see
# execution_in_progress rather than starting a second executor.
claim_id=$(new_proposal claim)
claim_winners=$(run_race claim 8 "update public.advisor_agent_proposals
   set status='executing', consumed_at=now(), consumed_by_user_id='$actor',
       execution_started_at=now(), execution_lease_at=clock_timestamp()
 where id='$claim_id' and status='pending'
 returning id")
if [ "$claim_winners" != "1" ]; then
  echo "expected exactly one first-claim winner, got $claim_winners" >&2
  exit 1
fi
claim_state=$(psql_quiet -c "select status from public.advisor_agent_proposals where id='$claim_id'")
if [ "$claim_state" != "executing" ]; then
  echo "first-claim race left state $claim_state" >&2
  exit 1
fi

# Four recovery attempts race the exact lease they observed. The row lock and
# lease comparison must leave one winner; the losers retry later instead of
# splitting recovery authority.
lease_id=$(psql_quiet <<SQL
insert into public.advisor_agent_proposals(
  organization_id,requested_by_user_id,tool_id,action_kind,payload,payload_digest,authorization_revision,
  status,consumed_at,consumed_by_user_id,execution_started_at,execution_lease_at
) values (
  '$org','$actor','tasks.create','record','{"title":"lease race"}',
  md5('lease race proposal') || md5('lease race digest'),
  md5('lease race authorization') || md5('lease race revision'),
  'executing',now(),'$actor',now(),now() - interval '10 minutes'
) returning id;
SQL
)
observed_lease=$(psql_quiet -c "select execution_lease_at from public.advisor_agent_proposals where id='$lease_id'")
lease_winners=$(run_race lease 4 "update public.advisor_agent_proposals
   set execution_lease_at=clock_timestamp()
 where id='$lease_id'
   and organization_id='$org'
   and status='executing'
   and execution_lease_at='$observed_lease'
 returning id")
if [ "$lease_winners" != "1" ]; then
  echo "expected exactly one recovery-lease winner, got $lease_winners" >&2
  exit 1
fi
lease_changed=$(psql_quiet -c "select execution_lease_at <> '$observed_lease' from public.advisor_agent_proposals where id='$lease_id'")
if [ "$lease_changed" != "t" ]; then
  echo "recovery-lease race did not advance the lease" >&2
  exit 1
fi

# If several executors finish after an uncertain overlap, only the first
# terminal receipt may be written. PostgreSQL rechecks status='executing'
# after row-lock waits, so every later compare-update matches zero rows.
receipt_winners=$(run_race receipt 4 "update public.advisor_agent_proposals
   set status='consumed', result_detail='{\"status\":\"done\",\"items\":[]}',
       execution_lease_at=null
 where id='$lease_id' and status='executing'
 returning id")
if [ "$receipt_winners" != "1" ]; then
  echo "expected exactly one terminal-receipt winner, got $receipt_winners" >&2
  exit 1
fi
receipt_state=$(psql_quiet -c "select status from public.advisor_agent_proposals where id='$lease_id'")
if [ "$receipt_state" != "consumed" ]; then
  echo "terminal-receipt race left state $receipt_state" >&2
  exit 1
fi

# Concurrent withdrawals of one still-pending row have the same one-winner
# boundary: the loser sees not_pending and the row is withdrawn once.
withdraw_id=$(new_proposal withdraw)
withdraw_winners=$(run_race withdraw 4 "update public.advisor_agent_proposals
   set status='withdrawn'
 where id='$withdraw_id' and status='pending'
 returning id")
if [ "$withdraw_winners" != "1" ]; then
  echo "expected exactly one withdrawal winner, got $withdraw_winners" >&2
  exit 1
fi
withdraw_state=$(psql_quiet -c "select status from public.advisor_agent_proposals where id='$withdraw_id'")
if [ "$withdraw_state" != "withdrawn" ]; then
  echo "withdrawal race left state $withdraw_state" >&2
  exit 1
fi

echo 'ADVISOR PROPOSAL RACE PASSED'
