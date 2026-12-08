#!/usr/bin/env bash
# Against a disposable database already migrated by ops_test.sql: eight
# independent sessions race the same proposed → confirmed claim. Exactly one
# may win; the other seven see no matching proposed row.
set -euo pipefail

org=$(psql -qAt -c "insert into public.organizations(name) values ('Proposal race fixture') returning id" | head -1)
proposal=$(psql -qAt -c "insert into public.helm_proposals(organization_id, tool_id, summary_en, summary_fr, action_kind) values ('$org','tasks.create','Race','Course','record') returning id" | head -1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "update public.helm_proposals set status='confirmed' where id='$proposal' and status='proposed' returning 1" >"$tmp/$i" 2>"$tmp/$i.err" &
done
wait
winners=$(cat "$tmp"/{1,2,3,4,5,6,7,8} 2>/dev/null | grep -c '^1$' || true)
if [ "$winners" != "1" ]; then
  echo "proposal race failed: $winners winners" >&2
  exit 1
fi
echo "PROPOSAL RACE PASSED"
