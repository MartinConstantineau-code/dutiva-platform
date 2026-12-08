#!/usr/bin/env bash
# Against a disposable database already migrated by press_test.sql: eight
# independent sessions race the same pending → accepted claim. Exactly one
# may win; the other seven see no matching pending row.
set -euo pipefail

org=$(psql -qAt -c "insert into public.press_orgs(name, slug) values ('Suggestion race fixture', 'suggestion-race-fixture') returning id" | head -1)
suggestion=$(psql -qAt -c "insert into public.press_suggestions(org_id, kind, action_kind, payload_digest) values ('$org','geo_prompt','record',repeat('b',64)) returning id" | head -1)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "update public.press_suggestions set status='accepted', resolved_at=now() where id='$suggestion' and status='pending' returning 1" >"$tmp/$i" 2>"$tmp/$i.err" &
done
wait
winners=$(cat "$tmp"/{1,2,3,4,5,6,7,8} 2>/dev/null | grep -c '^1$' || true)
if [ "$winners" != "1" ]; then
  echo "suggestion race failed: $winners winners" >&2
  exit 1
fi
echo "SUGGESTION RACE PASSED"
