#!/usr/bin/env bash
# Against a disposable database already migrated by sentinel_test.sql: race
# managed enrollment consumption, replacement/authority-losing invitation
# administration, command/receipt authority, enrollment renewal, key rotation,
# invitation/command cancellation, dispatch claiming and grant revocation/plan
# creation in real concurrent PostgreSQL sessions. No managed execution is
# involved.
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
  key=$(printf '%03968x' "$i")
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
consume_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='consume_invitation' and outcome='consumed' and detail->>'target_invitation_id'='$invitation'")
consume_refusal_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='consume_invitation' and outcome='refused' and detail->>'target_invitation_id'='$invitation'")
if [ "$consume_audit" != "1" ] || [ "$consume_refusal_audit" != "7" ]; then
  echo "managed enrollment race audit failed: $consume_audit consumed, $consume_refusal_audit refused" >&2
  exit 1
fi

# Four independent sessions race the exact same first consumption. The
# invitation row lock serializes them; the first fact is consumed once and
# every exact retry reconciles to the same enrollment identity.
exact_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.78','$owner') returning id")
exact_invite_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$exact_asset')" | tail -1)
exact_invitation=$(printf '%s' "$exact_invite_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
exact_token=$(printf '%s' "$exact_invite_json" | sed -n 's/.*"token": "\([^"]*\)".*/\1/p')
if [ -z "$exact_invitation" ] || [ -z "$exact_token" ]; then
  echo "managed race fixture could not create its exact-consumption invitation" >&2
  exit 1
fi
exact_digest=$(printf '%s' "$exact_token" | sha256sum | cut -d' ' -f1)
exact_key=$(printf '%03968x' 10)
for i in 1 2 3 4; do
  psql -qAt -c "select coalesce(public.sentinel_managed_consume_invite('$org','$exact_asset','$exact_invitation','$exact_digest','$exact_key')::text,'')"     >"$tmp/exact-enroll-$i" 2>"$tmp/exact-enroll-$i.err" &
done
wait
if grep -h . "$tmp"/exact-enroll-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed exact-enrollment race produced PostgreSQL errors" >&2
  cat "$tmp"/exact-enroll-{1,2,3,4}.err >&2
  exit 1
fi
exact_winners=$(cat "$tmp"/exact-enroll-{1,2,3,4} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
exact_unique=$(cat "$tmp"/exact-enroll-{1,2,3,4} 2>/dev/null | sort -u | grep -Ec '^[0-9a-f-]{36}$' || true)
exact_stored=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollments where organization_id='$org' and asset_id='$exact_asset'")
exact_consumed_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='consume_invitation' and outcome='consumed' and detail->>'target_invitation_id'='$exact_invitation'")
exact_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='consume_invitation' and outcome='already_consumed' and detail->>'target_invitation_id'='$exact_invitation'")
if [ "$exact_winners" != "4" ] || [ "$exact_unique" != "1" ] || [ "$exact_stored" != "1" ] || [ "$exact_consumed_audit" != "1" ] || [ "$exact_retry_audit" != "3" ]; then
  echo "managed exact-enrollment race failed: $exact_winners winners, $exact_unique unique, $exact_stored stored, audits $exact_consumed_audit/$exact_retry_audit" >&2
  exit 1
fi

# Four independent administrator sessions race replacement invitations for one
# asset. Asset-row locking must serialize replacement into one withdrawal
# chain: no duplicated outstanding invitation, no lost superseding edge and no
# branch in the protected audit evidence.
admin2=$(psql -qAtc "insert into auth.users(id,email) values (gen_random_uuid(),'managed-race-admin-' || gen_random_uuid() || '@example.test') returning id")
psql -qAtc "insert into public.organization_members(organization_id,user_id,role,invited_by) values ('$org','$admin2','admin','$owner')" >/dev/null
replace_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.79','$owner') returning id")
for i in 1 2 3 4; do
  caller=$owner
  if [ $((i % 2)) -eq 0 ]; then caller=$admin2; fi
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$caller',false); select public.sentinel_managed_invite('$org','$replace_asset')" \
    | tail -1 >"$tmp/replace-invite-$i" 2>"$tmp/replace-invite-$i.err" &
done
wait
if grep -h . "$tmp"/replace-invite-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed replacement-invitation race produced PostgreSQL errors" >&2
  cat "$tmp"/replace-invite-{1,2,3,4}.err >&2
  exit 1
fi
for i in 1 2 3 4; do
  sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p' "$tmp/replace-invite-$i" >"$tmp/replace-invitation-$i"
done
replace_successes=$(cat "$tmp"/replace-invitation-{1,2,3,4} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
replace_unique=$(cat "$tmp"/replace-invitation-{1,2,3,4} 2>/dev/null | sort -u | grep -Ec '^[0-9a-f-]{36}$' || true)
replace_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where organization_id='$org' and asset_id='$replace_asset'")
replace_outstanding=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where organization_id='$org' and asset_id='$replace_asset' and consumed_at is null and withdrawn_at is null")
replace_issue_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='issued' and detail->>'target_asset_id'='$replace_asset'")
replace_withdraw_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_invitation' and outcome='withdrawn' and detail->>'target_asset_id'='$replace_asset'")
replace_chain_ok=$(psql -qAt <<SQL
with edges as (
  select distinct detail->>'target_invitation_id' as older,
    detail->>'superseded_by_invitation_id' as newer
    from public.sentinel_managed_audit_events
   where organization_id='$org' and action='withdraw_invitation' and outcome='withdrawn'
     and detail->>'target_asset_id'='$replace_asset'
), initial as (
  select older from edges except select newer from edges
), terminal as (
  select newer from edges except select older from edges
), outstanding as (
  select id::text from public.sentinel_managed_invitations
   where organization_id='$org' and asset_id='$replace_asset'
     and consumed_at is null and withdrawn_at is null
)
select (select count(*) from edges)=3
  and (select count(distinct older) from edges)=3
  and (select count(distinct newer) from edges)=3
  and (select count(*) from initial)=1
  and (select count(*) from terminal)=1
  and (select count(*) from outstanding)=1
  and (select count(*) from outstanding o join terminal t on o.id=t.newer)=1
SQL
)
if [ "$replace_successes" != "4" ] || [ "$replace_unique" != "4" ] || [ "$replace_rows" != "4" ] || [ "$replace_outstanding" != "1" ] || [ "$replace_issue_audit" != "4" ] || [ "$replace_withdraw_audit" != "3" ] || [ "$replace_chain_ok" != "t" ]; then
  echo "managed replacement-invitation race failed: $replace_successes success, $replace_unique unique, rows $replace_rows, outstanding $replace_outstanding, audits $replace_issue_audit/$replace_withdraw_audit, chain $replace_chain_ok" >&2
  exit 1
fi

# Authority loss overlapping invitation administration is serialized rather
# than half-visible. Each authority-changing transaction holds its row lock
# across the overlap; the invitation attempt must wait, then fail closed with
# one truthful refusal and no usable invitation row.
role_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.80','$owner') returning id")
psql -qAt -c "begin; delete from public.organization_members where organization_id='$org' and user_id='$admin2'; select pg_sleep(0.75); commit;" \
  >"$tmp/role-removal-lock" 2>"$tmp/role-removal-lock.err" &
role_lock_pid=$!
sleep 0.2
role_invite_start=$(date +%s%N)
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$admin2',false); select public.sentinel_managed_invite('$org','$role_asset')" \
  | tail -1 >"$tmp/role-removal-invite" 2>"$tmp/role-removal-invite.err"
role_invite_end=$(date +%s%N)
wait "$role_lock_pid"
if [ -s "$tmp/role-removal-lock.err" ] || [ -s "$tmp/role-removal-invite.err" ]; then
  echo "managed role-removal invitation race produced PostgreSQL errors" >&2
  cat "$tmp/role-removal-lock.err" "$tmp/role-removal-invite.err" >&2
  exit 1
fi
role_invite_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where organization_id='$org' and asset_id='$role_asset'")
role_issue_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='issued' and detail->>'target_asset_id'='$role_asset'")
role_refusal_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='refused' and detail->>'target_asset_id'='$role_asset'")
role_elapsed_ms=$(( (role_invite_end - role_invite_start) / 1000000 ))
if [ "$role_elapsed_ms" -lt 250 ]; then
  echo "managed role-removal invitation race did not overlap the authority lock ($role_elapsed_ms ms)" >&2
  exit 1
fi
if [ -n "$(cat "$tmp/role-removal-invite")" ] && [ "$(cat "$tmp/role-removal-invite")" != "null" ]; then
  echo "managed role-removal invitation race unexpectedly issued an invitation" >&2
  exit 1
fi
if [ "$role_invite_rows" != "0" ] || [ "$role_issue_audit" != "0" ] || [ "$role_refusal_audit" != "1" ]; then
  echo "managed role-removal invitation race failed: rows $role_invite_rows, audits $role_issue_audit/$role_refusal_audit" >&2
  exit 1
fi

delete_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.81','$owner') returning id")
psql -qAt -c "begin; update public.organizations set deletion_requested_at=now() where id='$org'; select pg_sleep(0.75); commit;" \
  >"$tmp/org-delete-lock" 2>"$tmp/org-delete-lock.err" &
org_lock_pid=$!
sleep 0.2
org_invite_start=$(date +%s%N)
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$delete_asset')" \
  | tail -1 >"$tmp/org-delete-invite" 2>"$tmp/org-delete-invite.err"
org_invite_end=$(date +%s%N)
wait "$org_lock_pid"
if [ -s "$tmp/org-delete-lock.err" ] || [ -s "$tmp/org-delete-invite.err" ]; then
  echo "managed organization-deletion invitation race produced PostgreSQL errors" >&2
  cat "$tmp/org-delete-lock.err" "$tmp/org-delete-invite.err" >&2
  exit 1
fi
delete_invite_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where organization_id='$org' and asset_id='$delete_asset'")
delete_issue_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='issued' and detail->>'target_asset_id'='$delete_asset'")
delete_refusal_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='refused' and detail->>'target_asset_id'='$delete_asset'")
org_elapsed_ms=$(( (org_invite_end - org_invite_start) / 1000000 ))
if [ "$org_elapsed_ms" -lt 250 ]; then
  echo "managed organization-deletion invitation race did not overlap the authority lock ($org_elapsed_ms ms)" >&2
  exit 1
fi
if [ -n "$(cat "$tmp/org-delete-invite")" ] && [ "$(cat "$tmp/org-delete-invite")" != "null" ]; then
  echo "managed organization-deletion invitation race unexpectedly issued an invitation" >&2
  exit 1
fi
if [ "$delete_invite_rows" != "0" ] || [ "$delete_issue_audit" != "0" ] || [ "$delete_refusal_audit" != "1" ]; then
  echo "managed organization-deletion invitation race failed: rows $delete_invite_rows, audits $delete_issue_audit/$delete_refusal_audit" >&2
  exit 1
fi
psql -qAtc "update public.organizations set deletion_requested_at=null where id='$org'" >/dev/null

archive_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.82','$owner') returning id")
psql -qAt -c "begin; update public.sentinel_assets set archived_at=now() where organization_id='$org' and id='$archive_asset'; select pg_sleep(0.75); commit;" \
  >"$tmp/asset-archive-lock" 2>"$tmp/asset-archive-lock.err" &
asset_lock_pid=$!
sleep 0.2
asset_invite_start=$(date +%s%N)
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$archive_asset')" \
  | tail -1 >"$tmp/asset-archive-invite" 2>"$tmp/asset-archive-invite.err"
asset_invite_end=$(date +%s%N)
wait "$asset_lock_pid"
if [ -s "$tmp/asset-archive-lock.err" ] || [ -s "$tmp/asset-archive-invite.err" ]; then
  echo "managed asset-archival invitation race produced PostgreSQL errors" >&2
  cat "$tmp/asset-archive-lock.err" "$tmp/asset-archive-invite.err" >&2
  exit 1
fi
archive_invite_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where organization_id='$org' and asset_id='$archive_asset'")
archive_issue_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='issued' and detail->>'target_asset_id'='$archive_asset'")
archive_refusal_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='issue_invitation' and outcome='refused' and detail->>'target_asset_id'='$archive_asset'")
asset_elapsed_ms=$(( (asset_invite_end - asset_invite_start) / 1000000 ))
if [ "$asset_elapsed_ms" -lt 250 ]; then
  echo "managed asset-archival invitation race did not overlap the authority lock ($asset_elapsed_ms ms)" >&2
  exit 1
fi
if [ -n "$(cat "$tmp/asset-archive-invite")" ] && [ "$(cat "$tmp/asset-archive-invite")" != "null" ]; then
  echo "managed asset-archival invitation race unexpectedly issued an invitation" >&2
  exit 1
fi
if [ "$archive_invite_rows" != "0" ] || [ "$archive_issue_audit" != "0" ] || [ "$archive_refusal_audit" != "1" ]; then
  echo "managed asset-archival invitation race failed: rows $archive_invite_rows, audits $archive_issue_audit/$archive_refusal_audit" >&2
  exit 1
fi

grant=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_issue_grant('$org','$asset','$enrollment','$owner','host_firewall',1,now()+interval '1 hour')" | tail -1)
if ! printf '%s' "$grant" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; then
  echo "managed race fixture could not issue its grant" >&2
  exit 1
fi

# Concurrent emergency-stop writes serialize on the organization row. The
# first pause/resume is distinct from its exact idempotent retry in durable
# audit evidence, while every caller still receives success.
for i in 1 2; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_set_execution_paused('$org',true)" \
    | tail -1 >"$tmp/pause-$i" 2>"$tmp/pause-$i.err" &
done
wait
pause_successes=$(cat "$tmp"/pause-{1,2} 2>/dev/null | grep -Ec '^t$' || true)
pause_first_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='set_execution_paused' and outcome='paused'")
pause_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='set_execution_paused' and outcome='already_paused'")
if [ "$pause_successes" != "2" ] || [ "$pause_first_audit" != "1" ] || [ "$pause_retry_audit" != "1" ]; then
  echo "managed emergency-pause race failed: $pause_successes successes, $pause_first_audit/$pause_retry_audit audits" >&2
  exit 1
fi
for i in 1 2; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_set_execution_paused('$org',false)" \
    | tail -1 >"$tmp/resume-$i" 2>"$tmp/resume-$i.err" &
done
wait
resume_successes=$(cat "$tmp"/resume-{1,2} 2>/dev/null | grep -Ec '^t$' || true)
resume_first_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='set_execution_paused' and outcome='resumed'")
resume_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='set_execution_paused' and outcome='already_resumed'")
if [ "$resume_successes" != "2" ] || [ "$resume_first_audit" != "1" ] || [ "$resume_retry_audit" != "1" ]; then
  echo "managed emergency-resume race failed: $resume_successes successes, $resume_first_audit/$resume_retry_audit audits" >&2
  exit 1
fi

payload_digest() {
  psql -qAt -c "select encode(extensions.digest(decode('$1','hex'),'sha256'),'hex')"
}
firewall_payload_hex() {
  psql -qAt -c "select encode(convert_to('DUTIVA-SENTINEL-HOST-FIREWALL-V1'||chr(10)||'loopback_service_drop'||chr(10)||'service_port='||'$1'||chr(10)||'management_port=45002'||chr(10),'UTF8'),'hex')"
}

# Admitting distinct commands for one approved plan is serialized by the
# database: six independent sessions race, exactly one reservation may exist.
plan_payload=$(firewall_payload_hex 45001)
plan_digest=$(payload_digest "$plan_payload")
plan_expiry=$(psql -qAtc "select now()+interval '20 minutes'")
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$plan_payload','$plan_digest','$plan_expiry')::text,'')" \
    | tail -1 >"$tmp/plan-create-$i" 2>"$tmp/plan-create-$i.err" &
done
wait
if grep -h . "$tmp"/plan-create-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed plan-creation race produced PostgreSQL errors" >&2
  cat "$tmp"/plan-create-{1,2,3,4}.err >&2
  exit 1
fi
plan=$(cat "$tmp/plan-create-1")
plan_successes=$(cat "$tmp"/plan-create-{1,2,3,4} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
plan_unique=$(cat "$tmp"/plan-create-{1,2,3,4} 2>/dev/null | sort -u | grep -Ec '^[0-9a-f-]{36}$' || true)
created_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='create_plan' and outcome='created' and detail->>'target_plan_id'='$plan'")
already_created_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='create_plan' and outcome='already_created' and detail->>'target_plan_id'='$plan'")
if [ "$plan_successes" != "4" ] || [ "$plan_unique" != "1" ] || [ "$created_audit" != "1" ] || [ "$already_created_audit" != "3" ]; then
  echo "managed plan-creation race failed: $plan_successes successes, $plan_unique unique, $created_audit created audits, $already_created_audit retry audits" >&2
  exit 1
fi

# A keyset review page stays exact while another session commits a newer plan:
# the insertion must not duplicate the boundary row or hide the older row. The
# second-page readers race the writer, but the cursor ordering makes either
# serialization produce the same terminal page.
page_newer_payload=$(firewall_payload_hex 45003)
page_newer_digest=$(payload_digest "$page_newer_payload")
page_newer=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$page_newer_payload','$page_newer_digest',now()+interval '20 minutes')::text,'')" | tail -1)
if ! printf '%s' "$page_newer" | grep -Eq '^[0-9a-f-]{36}$'; then
  echo "managed plan-read fixture could not create its newer plan" >&2
  exit 1
fi
page_first_line=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); with page as (select public.sentinel_managed_plan_page('$org','$asset',null::bigint,null::uuid,1) j) select (j->'rows'->0->>'plan_id') || '|' || (j->>'next_before_created_at_epoch_microseconds') || '|' || (j->>'next_before_id') from page" | tail -1)
IFS='|' read -r page_first_plan page_cursor_epoch page_cursor_id <<<"$page_first_line"
if [ "$page_first_plan" != "$page_newer" ] || ! printf '%s' "$page_cursor_epoch" | grep -Eq '^[0-9]+$' || ! printf '%s' "$page_cursor_id" | grep -Eq '^[0-9a-f-]{36}$'; then
  echo "managed plan-read first page failed: $page_first_line" >&2
  exit 1
fi
page_newest_payload=$(firewall_payload_hex 45004)
page_newest_digest=$(payload_digest "$page_newest_payload")
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$page_newest_payload','$page_newest_digest',now()+interval '20 minutes')"   | tail -1 >"$tmp/plan-read-insert" 2>"$tmp/plan-read-insert.err" &
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); with page as (select public.sentinel_managed_plan_page('$org','$asset','$page_cursor_epoch','$page_cursor_id',1) j) select (j->'rows'->0->>'plan_id') || '|' || (j->>'has_more') from page"     | tail -1 >"$tmp/plan-read-second-$i" 2>"$tmp/plan-read-second-$i.err" &
done
wait
if grep -h . "$tmp"/{plan-read-insert,plan-read-second-{1,2,3,4}}.err >/dev/null 2>&1; then
  echo "managed plan-read insertion race produced PostgreSQL errors" >&2
  cat "$tmp"/{plan-read-insert,plan-read-second-{1,2,3,4}}.err >&2
  exit 1
fi
for i in 1 2 3 4; do
  if [ "$(cat "$tmp/plan-read-second-$i")" != "$plan|false" ]; then
    echo "managed plan-read insertion race returned $(cat "$tmp/plan-read-second-$i"), want $plan|false" >&2
    exit 1
  fi
done
page_read_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_plans where organization_id='$org' and asset_id='$asset'")
if [ "$page_read_rows" != "3" ]; then
  echo "managed plan-read insertion race stored $page_read_rows plans" >&2
  exit 1
fi
approval_expiry=$(psql -qAtc "select now()+interval '10 minutes'")
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_approve_plan('$org','$plan','$plan_digest','$approval_expiry')::text,'')" \
    | tail -1 >"$tmp/approval-$i" 2>"$tmp/approval-$i.err" &
done
wait
if grep -h . "$tmp"/approval-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed approval race produced PostgreSQL errors" >&2
  cat "$tmp"/approval-{1,2,3,4}.err >&2
  exit 1
fi
approval=$(cat "$tmp/approval-1")
approval_successes=$(cat "$tmp"/approval-{1,2,3,4} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
approval_unique=$(cat "$tmp"/approval-{1,2,3,4} 2>/dev/null | sort -u | grep -Ec '^[0-9a-f-]{36}$' || true)
approved_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='approve_plan' and outcome='approved' and detail->>'target_plan_id'='$plan'")
already_approved_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='approve_plan' and outcome='already_approved' and detail->>'target_plan_id'='$plan'")
if [ "$approval_successes" != "4" ] || [ "$approval_unique" != "1" ] || [ "$approved_audit" != "1" ] || [ "$already_approved_audit" != "3" ]; then
  echo "managed approval race failed: $approval_successes successes, $approval_unique unique, $approved_audit approved audits, $already_approved_audit retry audits" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "set role service_role; select public.sentinel_managed_reserve_review('$org','$plan','$owner','$plan_digest')" \
    | tail -1 >"$tmp/review-$i" 2>"$tmp/review-$i.err" &
done
wait
if grep -h . "$tmp"/review-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed review-reservation race produced PostgreSQL errors" >&2
  cat "$tmp"/review-{1,2,3,4}.err >&2
  exit 1
fi
review_successes=$(cat "$tmp"/review-{1,2,3,4} 2>/dev/null | grep -Ec '^(reserved_for_review|already_reserved)$' || true)
review_reserved=$(cat "$tmp"/review-{1,2,3,4} 2>/dev/null | grep -Ec '^reserved_for_review$' || true)
review_already=$(cat "$tmp"/review-{1,2,3,4} 2>/dev/null | grep -Ec '^already_reserved$' || true)
review_audit_reserved=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='reserve_review' and outcome='reserved_for_review' and detail->>'target_plan_id'='$plan'")
review_audit_already=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='reserve_review' and outcome='already_reserved' and detail->>'target_plan_id'='$plan'")
if [ "$review_successes" != "4" ] || [ "$review_reserved" != "1" ] || [ "$review_already" != "3" ] || [ "$review_audit_reserved" != "1" ] || [ "$review_audit_already" != "3" ]; then
  echo "managed review-reservation race failed: $review_successes successes, $review_reserved reserved, $review_already already, $review_audit_reserved/$review_audit_already audits" >&2
  exit 1
fi
review=reserved_for_review
if ! printf '%s' "$approval" | grep -Eq '^[0-9a-f-]{36}$' || [ "$review" != "reserved_for_review" ]; then
  echo "managed command race fixture could not prepare approval/review" >&2
  exit 1
fi
fingerprint=$(psql -qAtc "select key_fingerprint from public.sentinel_managed_enrollments where id='$enrollment'")
signer_key_id=fixture-release-signer
signer_public=04040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404040404
signer_fingerprint=e059f1ddb55e58893a6dbe5ec0f489b44b44e11b0294692d8dc03d45026518c2
psql -qAtc "insert into public.sentinel_managed_signer_keys(organization_id,key_id,public_key_hex,key_fingerprint) values ('$org','$signer_key_id','$signer_public','$signer_fingerprint')" >/dev/null
command_digest=$(printf '%064x' 301)
command_signature=$(printf '%06746x' 1)
for i in 1 2 3 4 5 6; do
  command_id=$(cat /proc/sys/kernel/random/uuid)
  nonce=$(printf '%064x' $((400+i)))
  psql -qAt -c "select coalesce(public.sentinel_managed_admit_command('$org','$plan','$command_id','$asset','$enrollment','$owner','$grant','$approval','host_firewall',1,'$plan_digest','$signer_key_id','$nonce','$command_digest','$command_signature','$signer_fingerprint',pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes')::text,'')"     >"$tmp/command-$i" 2>"$tmp/command-$i.err" &
done
wait
if grep -h . "$tmp"/command-{1,2,3,4,5,6}.err >/dev/null 2>&1; then
  echo "managed command race produced PostgreSQL errors" >&2
  cat "$tmp"/command-{1,2,3,4,5,6}.err >&2
  exit 1
fi
winners=$(cat "$tmp"/command-{1,2,3,4,5,6} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
stored_commands=$(psql -qAtc "select count(*) from public.sentinel_managed_commands where organization_id='$org' and plan_id='$plan'")
admission_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='admit_command' and outcome='admitted'")
admission_refusals=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='admit_command' and outcome='refused'")
if [ "$winners" != "1" ] || [ "$stored_commands" != "1" ] || [ "$admission_audit" != "1" ] || [ "$admission_refusals" != "5" ]; then
  echo "managed command race failed: $winners winners, $stored_commands stored, audits $admission_audit/$admission_refusals" >&2
  exit 1
fi

# Exact receipt retries race as well: every session reconciles the same
# immutable receipt and the table stores it once.
winner_index=0
for i in 1 2 3 4 5 6; do
  if grep -Eq '^[0-9a-f-]{36}$' "$tmp/command-$i"; then winner_index=$i; break; fi
done
if [ "$winner_index" = "0" ]; then
  echo "managed command race found no winning command" >&2
  exit 1
fi
admitted=$(cat "$tmp/command-$winner_index")
receipt_id=$(cat /proc/sys/kernel/random/uuid)
receipt_nonce=$(printf '%064x' 500)
receipt_digest=$(printf '%064x' 501)
receipt_signature=$(printf '%06746x' 2)
receipted=$(psql -qAtc 'select now()')
for i in 1 2 3 4 5 6; do
  psql -qAt -c "select coalesce(public.sentinel_managed_record_receipt('$org','$admitted','$receipt_id','$receipt_nonce','$receipt_digest','partial','$receipt_signature','$fingerprint','$receipted')::text,'')"     >"$tmp/receipt-$i" 2>"$tmp/receipt-$i.err" &
done
wait
if grep -h . "$tmp"/receipt-{1,2,3,4,5,6}.err >/dev/null 2>&1; then
  echo "managed receipt race produced PostgreSQL errors" >&2
  cat "$tmp"/receipt-{1,2,3,4,5,6}.err >&2
  exit 1
fi
receipt_winners=$(cat "$tmp"/receipt-{1,2,3,4,5,6} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
stored_receipts=$(psql -qAtc "select count(*) from public.sentinel_managed_command_receipts where organization_id='$org' and command_id='$admitted'")
receipt_recorded_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$admitted' and action='record_receipt' and outcome='recorded'")
receipt_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$admitted' and action='record_receipt' and outcome='already_recorded'")
if [ "$receipt_winners" != "6" ] || [ "$stored_receipts" != "1" ] || [ "$receipt_recorded_audit" != "1" ] || [ "$receipt_retry_audit" != "5" ]; then
  echo "managed receipt race failed: $receipt_winners reconciled, $stored_receipts stored, audits $receipt_recorded_audit/$receipt_retry_audit" >&2
  exit 1
fi

# Four independent sessions race the exact same first admission. Whether they
# reconcile through the precheck or the unique-violation recovery path, every
# retry names the same command and audit evidence distinguishes first admission
# from reconciliation.
exact_plan_payload=$(firewall_payload_hex 45111)
exact_plan_digest=$(payload_digest "$exact_plan_payload")
exact_plan=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$exact_plan_payload','$exact_plan_digest',now()+interval '20 minutes')::text,'')" | tail -1)
exact_approval=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_approve_plan('$org','$exact_plan','$exact_plan_digest',now()+interval '10 minutes')::text,'')" | tail -1)
exact_review=$(psql -qAt -c "set role service_role; select public.sentinel_managed_reserve_review('$org','$exact_plan','$owner','$exact_plan_digest')" | tail -1)
exact_command=$(cat /proc/sys/kernel/random/uuid)
exact_nonce=$(printf '%064x' 600)
exact_digest="$exact_nonce"
exact_times=$(psql -qAtc "select pg_catalog.date_trunc('second',now())::text || '|' || (pg_catalog.date_trunc('second',now())+interval '5 minutes')::text")
IFS='|' read -r exact_issued_at exact_expires_at <<<"$exact_times"
if ! printf '%s' "$exact_approval" | grep -Eq '^[0-9a-f-]{36}$' || [ "$exact_review" != "reserved_for_review" ]; then
  echo "managed exact-admission race fixture could not prepare approval/review" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "select coalesce(public.sentinel_managed_admit_command('$org','$exact_plan','$exact_command','$asset','$enrollment','$owner','$grant','$exact_approval','host_firewall',1,'$exact_plan_digest','$signer_key_id','$exact_nonce','$exact_digest','$command_signature','$signer_fingerprint','$exact_issued_at','$exact_expires_at')::text,'')"     >"$tmp/exact-admit-$i" 2>"$tmp/exact-admit-$i.err" &
done
wait
if grep -h . "$tmp"/exact-admit-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed exact-admission race produced PostgreSQL errors" >&2
  cat "$tmp"/exact-admit-{1,2,3,4}.err >&2
  exit 1
fi
exact_winners=$(cat "$tmp"/exact-admit-{1,2,3,4} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
exact_unique=$(cat "$tmp"/exact-admit-{1,2,3,4} 2>/dev/null | sort -u | grep -Ec '^[0-9a-f-]{36}$' || true)
exact_stored=$(psql -qAtc "select count(*) from public.sentinel_managed_commands where organization_id='$org' and id='$exact_command'")
exact_admitted_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$exact_command' and action='admit_command' and outcome='admitted'")
exact_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$exact_command' and action='admit_command' and outcome='already_admitted'")
if [ "$exact_winners" != "4" ] || [ "$exact_unique" != "1" ] || [ "$exact_stored" != "1" ] || [ "$exact_admitted_audit" != "1" ] || [ "$exact_retry_audit" != "3" ]; then
  echo "managed exact-admission race failed: $exact_winners winners, $exact_unique unique, $exact_stored stored, audits $exact_admitted_audit/$exact_retry_audit" >&2
  exit 1
fi

# A second approved plan lets grant revocation race command admission itself.
# The shared grant-row lock must serialize those transactions: either one
# command commits before revocation, or none does; never more than one.
revrace_plan_payload=$(firewall_payload_hex 45101)
revrace_plan_digest=$(payload_digest "$revrace_plan_payload")
revrace_plan=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$revrace_plan_payload','$revrace_plan_digest',now()+interval '20 minutes')::text,'')" | tail -1)
revrace_approval=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_approve_plan('$org','$revrace_plan','$revrace_plan_digest',now()+interval '10 minutes')::text,'')" | tail -1)
revrace_review=$(psql -qAt -c "set role service_role; select public.sentinel_managed_reserve_review('$org','$revrace_plan','$owner','$revrace_plan_digest')" | tail -1)
if ! printf '%s' "$revrace_approval" | grep -Eq '^[0-9a-f-]{36}$' || [ "$revrace_review" != "reserved_for_review" ]; then
  echo "managed revocation race fixture could not prepare approval/review" >&2
  exit 1
fi

# A revoker races independent plan creators and command admissions. Every
# successful writer must have serialized before the revocation on the same
# grant row; after the race, none of the resulting plans may be reservable
# for review. Each concurrent creation attempt must also have exactly one
# accepted or refused audit outcome.
create_race_before=$(psql -qAtc "select coalesce(max(sequence),0) from public.sentinel_managed_audit_events where organization_id='$org'")
psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_revoke_grant('$org','$grant')" \
  | tail -1 >"$tmp/revoke" 2>"$tmp/revoke.err" &
for i in 1 2 3 4 5 6; do
  plan_payload=$(firewall_payload_hex $((45200+i)))
  plan_digest=$(payload_digest "$plan_payload")
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$grant','$plan_payload','$plan_digest',now()+interval '20 minutes')::text,'')" \
    | tail -1 >"$tmp/plan-$i" 2>"$tmp/plan-$i.err" &
  revrace_command=$(cat /proc/sys/kernel/random/uuid)
  revrace_nonce=$(printf '%064x' $((430+i)))
  psql -qAt -c "select coalesce(public.sentinel_managed_admit_command('$org','$revrace_plan','$revrace_command','$asset','$enrollment','$owner','$grant','$revrace_approval','host_firewall',1,'$revrace_plan_digest','$signer_key_id','$revrace_nonce','$command_digest','$command_signature','$signer_fingerprint',pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes')::text,'')"     >"$tmp/revoke-command-$i" 2>"$tmp/revoke-command-$i.err" &
done
wait
if grep -h . "$tmp"/{revoke,plan-{1,2,3,4,5,6},revoke-command-{1,2,3,4,5,6}}.err >/dev/null 2>&1; then
  echo "managed authority race produced PostgreSQL errors" >&2
  cat "$tmp"/{revoke,plan-{1,2,3,4,5,6},revoke-command-{1,2,3,4,5,6}}.err >&2
  exit 1
fi
revoke_command_winners=$(cat "$tmp"/revoke-command-{1,2,3,4,5,6} 2>/dev/null | grep -Ec '^[0-9a-f-]{36}$' || true)
revoke_command_stored=$(psql -qAtc "select count(*) from public.sentinel_managed_commands where organization_id='$org' and plan_id='$revrace_plan'")
if [ "$revoke_command_winners" != "$revoke_command_stored" ] || [ "$revoke_command_stored" -gt 1 ]; then
  echo "revocation/admission race failed: $revoke_command_winners winners, $revoke_command_stored stored" >&2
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
create_audit_total=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='create_plan' and sequence>'$create_race_before' and detail->>'target_grant_id'='$grant'")
create_audit_created=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='create_plan' and outcome='created' and sequence>'$create_race_before' and detail->>'target_grant_id'='$grant'")
create_audit_refused=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='create_plan' and outcome='refused' and sequence>'$create_race_before' and detail->>'target_grant_id'='$grant'")
if [ "$create_audit_total" != "6" ] || [ "$create_audit_created" != "$created" ] || [ "$create_audit_refused" != "$((6-created))" ]; then
  echo "managed plan-creation audit race failed: $create_audit_total total, $create_audit_created created, $create_audit_refused refused, $created responses" >&2
  exit 1
fi
revocations=$(psql -qAtc "select count(*) from public.sentinel_managed_grant_revocations where organization_id='$org' and grant_id='$grant'")
if [ "$revocations" != "1" ]; then
  echo "managed grant race stored $revocations revocations" >&2
  exit 1
fi

# Exact revocation retries are also serialization-safe: four independent
# sessions reconcile the already-revoked state without a second authority row,
# while the protected chain distinguishes the first revocation from retries.
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_revoke_grant('$org','$grant')" \
    | tail -1 >"$tmp/revoke-retry-$i" 2>"$tmp/revoke-retry-$i.err" &
done
wait
if grep -h . "$tmp"/revoke-retry-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed grant revocation retry race produced PostgreSQL errors" >&2
  cat "$tmp"/revoke-retry-{1,2,3,4}.err >&2
  exit 1
fi
retry_successes=$(cat "$tmp"/revoke-retry-{1,2,3,4} 2>/dev/null | grep -Ec '^t$' || true)
revocations_after=$(psql -qAtc "select count(*) from public.sentinel_managed_grant_revocations where organization_id='$org' and grant_id='$grant'")
audit_revoked=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='revoke_grant' and outcome='revoked' and detail->>'target_grant_id'='$grant'")
audit_already=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='revoke_grant' and outcome='already_revoked' and detail->>'target_grant_id'='$grant'")
if [ "$retry_successes" != "4" ] || [ "$revocations_after" != "1" ] || [ "$audit_revoked" != "1" ] || [ "$audit_already" != "4" ]; then
  echo "grant revocation retry race failed: $retry_successes successes, $revocations_after rows, $audit_revoked revoked audits, $audit_already retry audits" >&2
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

# Eight independent sessions race one exact enrollment-renewal proof. Every
# session must reconcile the same immutable outcome; the evidence and lifetime
# extension are stored once.
renewal_id=$(cat /proc/sys/kernel/random/uuid)
renewal_digest=$(printf '%064x' 600)
renewal_signature=$(printf '%06746x' 3)
renewal_issued=$(psql -qAtc "select pg_catalog.date_trunc('second',now())")
renewal_expires=$(psql -qAtc "select pg_catalog.date_trunc('second',now())+interval '240 seconds'")
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "select coalesce(public.sentinel_managed_renew_enrollment('$org','$asset','$enrollment','$renewal_id','$fingerprint','$renewal_digest','$renewal_signature','$renewal_issued','$renewal_expires')::text,'')"     >"$tmp/renewal-$i" 2>"$tmp/renewal-$i.err" &
done
wait
if grep -h . "$tmp"/renewal-{1,2,3,4,5,6,7,8}.err >/dev/null 2>&1; then
  echo "managed renewal race produced PostgreSQL errors" >&2
  cat "$tmp"/renewal-{1,2,3,4,5,6,7,8}.err >&2
  exit 1
fi
renewal_outcomes=$(cat "$tmp"/renewal-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -c '"renewal"' || true)
renewal_unique=$(cat "$tmp"/renewal-{1,2,3,4,5,6,7,8} 2>/dev/null | sort -u | grep -c '"renewal"' || true)
renewal_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollment_renewals where organization_id='$org' and enrollment_id='$enrollment' and id='$renewal_id'")
renewal_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='renew_enrollment' and outcome='renewed' and detail->>'target_renewal_id'='$renewal_id'")
renewal_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='renew_enrollment' and outcome='already_renewed' and detail->>'target_renewal_id'='$renewal_id'")
if [ "$renewal_outcomes" != "8" ] || [ "$renewal_unique" != "1" ] || [ "$renewal_rows" != "1" ] || [ "$renewal_audit" != "1" ] || [ "$renewal_retry_audit" != "7" ]; then
  echo "managed renewal race failed: $renewal_outcomes outcomes, $renewal_unique unique, $renewal_rows rows, audits $renewal_audit/$renewal_retry_audit" >&2
  exit 1
fi

# Eight independent sessions race one exact administrator-authorized key
# rotation. Every session reconciles the same outcome; the key changes once.
rotation_invite_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite_rotation('$org','$asset','$enrollment')" | tail -1)
rotation_invitation=$(printf '%s' "$rotation_invite_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
rotation_token=$(printf '%s' "$rotation_invite_json" | sed -n 's/.*"token": "\([^"]*\)".*/\1/p')
if [ -z "$rotation_invitation" ] || [ -z "$rotation_token" ]; then
  echo "managed race fixture could not create its rotation invitation" >&2
  exit 1
fi
rotation_token_digest=$(printf '%s' "$rotation_token" | sha256sum | cut -d' ' -f1)
old_public=$(psql -qAtc "select public_key_hex from public.sentinel_managed_enrollments where id='$enrollment'")
old_fingerprint=$(psql -qAtc "select key_fingerprint from public.sentinel_managed_enrollments where id='$enrollment'")
new_public=$(printf '%03968x' 701)
new_fingerprint=$(psql -qAt -c "select encode(extensions.digest(decode('$new_public','hex'),'sha256'),'hex')")
rotation_id=$(cat /proc/sys/kernel/random/uuid)
rotation_digest=$(printf '%064x' 702)
rotation_issued=$(psql -qAtc "select pg_catalog.date_trunc('second',now())")
rotation_expires=$(psql -qAtc "select pg_catalog.date_trunc('second',now())+interval '240 seconds'")
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "select coalesce(public.sentinel_managed_rotate_enrollment_key('$org','$asset','$enrollment','$rotation_invitation','$rotation_id','$old_fingerprint','$new_fingerprint','$old_public','$new_public','$rotation_digest','$rotation_token_digest','$(printf '%06746x' 4)','$(printf '%06746x' 5)','$rotation_issued','$rotation_expires')::text,'')"     >"$tmp/rotation-$i" 2>"$tmp/rotation-$i.err" &
done
wait
if grep -h . "$tmp"/rotation-{1,2,3,4,5,6,7,8}.err >/dev/null 2>&1; then
  echo "managed rotation race produced PostgreSQL errors" >&2
  cat "$tmp"/rotation-{1,2,3,4,5,6,7,8}.err >&2
  exit 1
fi
rotation_outcomes=$(cat "$tmp"/rotation-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -c '"rotation"' || true)
rotation_unique=$(cat "$tmp"/rotation-{1,2,3,4,5,6,7,8} 2>/dev/null | sort -u | grep -c '"rotation"' || true)
rotation_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollment_key_rotations where organization_id='$org' and enrollment_id='$enrollment' and id='$rotation_id'")
current_key=$(psql -qAtc "select key_fingerprint from public.sentinel_managed_enrollments where id='$enrollment'")
if [ "$rotation_outcomes" != "8" ] || [ "$rotation_unique" != "1" ] || [ "$rotation_rows" != "1" ] || [ "$current_key" != "$new_fingerprint" ]; then
  echo "managed rotation race failed: $rotation_outcomes outcomes, $rotation_unique unique, $rotation_rows rows, key $current_key" >&2
  exit 1
fi
rotation_rotated_audits=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='rotate_enrollment_key' and outcome='rotated' and detail->>'target_rotation_id'='$rotation_id'")
rotation_retry_audits=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='rotate_enrollment_key' and outcome='already_rotated' and detail->>'target_rotation_id'='$rotation_id'")
rotation_audit_actor=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='rotate_enrollment_key' and detail->>'target_rotation_id'='$rotation_id' and actor_role='sentinel_enrollment_verifier'")
rotation_audit_sensitive=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='rotate_enrollment_key' and detail->>'target_rotation_id'='$rotation_id' and (detail ? 'token_digest' or detail ? 'old_signature_hex' or detail ? 'new_signature_hex' or detail ? 'old_public_key_hex' or detail ? 'new_public_key_hex')")
if [ "$rotation_rotated_audits" != "1" ] || [ "$rotation_retry_audits" != "7" ] || [ "$rotation_audit_actor" != "8" ] || [ "$rotation_audit_sensitive" != "0" ]; then
  echo "managed rotation audit race failed: $rotation_rotated_audits rotated, $rotation_retry_audits retries, actor rows $rotation_audit_actor, sensitive rows $rotation_audit_sensitive" >&2
  exit 1
fi

# Eight independent sessions race the distributed enrollment ceiling for one
# fixed minute. Exactly the configured three may be allowed, and skipped
# over-limit updates must not rewrite the shared count.
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "select sentinel_private.sentinel_enrollment_rate_limit_at(3,'2101-01-01 00:00:00+00'::timestamptz)"     >"$tmp/enroll-rate-$i" 2>"$tmp/enroll-rate-$i.err" &
done
wait
if grep -h . "$tmp"/enroll-rate-{1,2,3,4,5,6,7,8}.err >/dev/null 2>&1; then
  echo "distributed enrollment rate race produced PostgreSQL errors" >&2
  cat "$tmp"/enroll-rate-{1,2,3,4,5,6,7,8}.err >&2
  exit 1
fi
rate_allowed=$(cat "$tmp"/enroll-rate-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -Ec '^t$' || true)
rate_count=$(psql -qAtc "select request_count from public.sentinel_managed_verifier_rate_windows where bucket='enrollment' and window_start='2101-01-01 00:00:00+00'::timestamptz")
if [ "$rate_allowed" != "3" ] || [ "$rate_count" != "3" ]; then
  echo "distributed enrollment rate race failed: $rate_allowed allowed, count $rate_count" >&2
  exit 1
fi

# The dispatcher ceiling shares the counter table but remains an isolated
# bucket. Eight concurrent sessions may produce exactly three admissions.
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "select sentinel_private.sentinel_dispatcher_rate_limit_at(3,'2101-01-01 00:00:00+00'::timestamptz)"     >"$tmp/dispatch-rate-$i" 2>"$tmp/dispatch-rate-$i.err" &
done
wait
if grep -h . "$tmp"/dispatch-rate-{1,2,3,4,5,6,7,8}.err >/dev/null 2>&1; then
  echo "distributed dispatcher rate race produced PostgreSQL errors" >&2
  cat "$tmp"/dispatch-rate-{1,2,3,4,5,6,7,8}.err >&2
  exit 1
fi
dispatch_rate_allowed=$(cat "$tmp"/dispatch-rate-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -Ec '^t$' || true)
dispatch_rate_count=$(psql -qAtc "select request_count from public.sentinel_managed_verifier_rate_windows where bucket='dispatcher' and window_start='2101-01-01 00:00:00+00'::timestamptz")
if [ "$dispatch_rate_allowed" != "3" ] || [ "$dispatch_rate_count" != "3" ]; then
  echo "distributed dispatcher rate race failed: $dispatch_rate_allowed allowed, count $dispatch_rate_count" >&2
  exit 1
fi

# The audit-export ceiling is isolated in the same counter table. Eight
# concurrent sessions may produce exactly three admissions.
for i in 1 2 3 4 5 6 7 8; do
  psql -qAt -c "select sentinel_private.sentinel_audit_export_rate_limit_at(3,'2101-01-01 00:00:00+00'::timestamptz)"     >"$tmp/audit-rate-$i" 2>"$tmp/audit-rate-$i.err" &
done
wait
if grep -h . "$tmp"/audit-rate-{1,2,3,4,5,6,7,8}.err >/dev/null 2>&1; then
  echo "distributed audit-export rate race produced PostgreSQL errors" >&2
  cat "$tmp"/audit-rate-{1,2,3,4,5,6,7,8}.err >&2
  exit 1
fi
audit_rate_allowed=$(cat "$tmp"/audit-rate-{1,2,3,4,5,6,7,8} 2>/dev/null | grep -Ec '^t$' || true)
audit_rate_count=$(psql -qAtc "select request_count from public.sentinel_managed_verifier_rate_windows where bucket='audit_export' and window_start='2101-01-01 00:00:00+00'::timestamptz")
if [ "$audit_rate_allowed" != "3" ] || [ "$audit_rate_count" != "3" ]; then
  echo "distributed audit-export rate race failed: $audit_rate_allowed allowed, count $audit_rate_count" >&2
  exit 1
fi

# Concurrent exact cancellation of outstanding invitations converges without
# rewriting the first withdrawal evidence. Cancellation is administrator
# authority reduction only; it does not alter device state.
cancel_invite_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$asset')" | tail -1)
cancel_invitation=$(printf '%s' "$cancel_invite_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
if [ -z "$cancel_invitation" ]; then
  echo "managed race fixture could not create its cancellation invitation" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_withdraw_invitation('$org','$asset','$cancel_invitation')" \
    | tail -1 >"$tmp/cancel-invite-$i" 2>"$tmp/cancel-invite-$i.err" &
done
wait
if grep -h . "$tmp"/cancel-invite-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed invitation-cancellation race produced PostgreSQL errors" >&2
  cat "$tmp"/cancel-invite-{1,2,3,4}.err >&2
  exit 1
fi
cancel_trues=$(cat "$tmp"/cancel-invite-{1,2,3,4} 2>/dev/null | grep -c '^t$' || true)
cancel_evidence=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where id='$cancel_invitation' and withdrawn_at is not null and withdrawn_by='$owner'")
cancel_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_invitation' and outcome='withdrawn' and detail->>'target_invitation_id'='$cancel_invitation'")
cancel_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_invitation' and outcome='already_withdrawn' and detail->>'target_invitation_id'='$cancel_invitation'")
if [ "$cancel_trues" != "4" ] || [ "$cancel_evidence" != "1" ] || [ "$cancel_audit" != "1" ] || [ "$cancel_retry_audit" != "3" ]; then
  echo "managed invitation-cancellation race failed: $cancel_trues true, evidence $cancel_evidence, audits $cancel_audit/$cancel_retry_audit" >&2
  exit 1
fi

rotation_cancel_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite_rotation('$org','$asset','$enrollment')" | tail -1)
rotation_cancel_invitation=$(printf '%s' "$rotation_cancel_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
if [ -z "$rotation_cancel_invitation" ]; then
  echo "managed race fixture could not create its rotation-cancellation invitation" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_withdraw_rotation_invitation('$org','$asset','$enrollment','$rotation_cancel_invitation')" \
    | tail -1 >"$tmp/cancel-rotation-$i" 2>"$tmp/cancel-rotation-$i.err" &
done
wait
if grep -h . "$tmp"/cancel-rotation-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed rotation-cancellation race produced PostgreSQL errors" >&2
  cat "$tmp"/cancel-rotation-{1,2,3,4}.err >&2
  exit 1
fi
rotation_cancel_trues=$(cat "$tmp"/cancel-rotation-{1,2,3,4} 2>/dev/null | grep -c '^t$' || true)
rotation_cancel_evidence=$(psql -qAtc "select count(*) from public.sentinel_managed_rotation_invitations where id='$rotation_cancel_invitation' and withdrawn_at is not null and withdrawn_by='$owner'")
rotation_cancel_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_rotation_invitation' and outcome='withdrawn' and detail->>'target_invitation_id'='$rotation_cancel_invitation'")
rotation_cancel_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_rotation_invitation' and outcome='already_withdrawn' and detail->>'target_invitation_id'='$rotation_cancel_invitation'")
if [ "$rotation_cancel_trues" != "4" ] || [ "$rotation_cancel_evidence" != "1" ] || [ "$rotation_cancel_audit" != "1" ] || [ "$rotation_cancel_retry_audit" != "3" ]; then
  echo "managed rotation-cancellation race failed: $rotation_cancel_trues true, evidence $rotation_cancel_evidence, audits $rotation_cancel_audit/$rotation_cancel_retry_audit" >&2
  exit 1
fi

# Concurrent exact cancellation of one nonterminal command converges on one
# first-cancellation row. The partial receipt remains outcome evidence; the
# cancellation does not claim that the device stopped or rolled back.
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_cancel_command('$org','$admitted')" \
    | tail -1 >"$tmp/cancel-command-$i" 2>"$tmp/cancel-command-$i.err" &
done
wait
if grep -h . "$tmp"/cancel-command-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed command-cancellation race produced PostgreSQL errors" >&2
  cat "$tmp"/cancel-command-{1,2,3,4}.err >&2
  exit 1
fi
command_cancel_trues=$(cat "$tmp"/cancel-command-{1,2,3,4} 2>/dev/null | grep -c '^t$' || true)
command_cancel_evidence=$(psql -qAtc "select count(*) from public.sentinel_managed_command_cancellations where organization_id='$org' and command_id='$admitted' and cancelled_by='$owner'")
command_cancel_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='cancel_command' and outcome='cancelled' and detail->>'target_command_id'='$admitted'")
command_cancel_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='cancel_command' and outcome='already_cancelled' and detail->>'target_command_id'='$admitted'")
if [ "$command_cancel_trues" != "4" ] || [ "$command_cancel_evidence" != "1" ] || [ "$command_cancel_audit" != "1" ] || [ "$command_cancel_retry_audit" != "3" ]; then
  echo "managed command-cancellation race failed: $command_cancel_trues true, evidence $command_cancel_evidence, audits $command_cancel_audit/$command_cancel_retry_audit" >&2
  exit 1
fi

# Six independent dispatcher sessions race the same first-dispatch claim. The
# organization/authority-chain locks and claim primary key serialize them:
# exactly one new fact is admitted, while every lost-response retry reconciles
# that same claim. This remains only a database claim; nothing is sent to a device.
disp_grant=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_issue_grant('$org','$asset','$enrollment','$owner','host_firewall',1,now()+interval '1 hour')" | tail -1)
disp_plan_payload=$(firewall_payload_hex 45301)
disp_plan_digest=$(payload_digest "$disp_plan_payload")
disp_plan=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_create_plan('$org','$asset','$enrollment','$disp_grant','$disp_plan_payload','$disp_plan_digest',now()+interval '20 minutes')::text,'')" | tail -1)
disp_approval=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select coalesce(public.sentinel_managed_approve_plan('$org','$disp_plan','$disp_plan_digest',now()+interval '10 minutes')::text,'')" | tail -1)
disp_review=$(psql -qAt -c "set role service_role; select public.sentinel_managed_reserve_review('$org','$disp_plan','$owner','$disp_plan_digest')" | tail -1)
disp_command=$(cat /proc/sys/kernel/random/uuid)
disp_nonce=$(printf '%064x' 800)
disp_digest="$disp_nonce"
if ! printf '%s' "$disp_approval" | grep -Eq '^[0-9a-f-]{36}$' || [ "$disp_review" != "reserved_for_review" ]; then
  echo "managed dispatch race fixture could not prepare approval/review" >&2
  exit 1
fi
disp_admitted=$(psql -qAt -c "select coalesce(public.sentinel_managed_admit_command('$org','$disp_plan','$disp_command','$asset','$enrollment','$owner','$disp_grant','$disp_approval','host_firewall',1,'$disp_plan_digest','$signer_key_id','$disp_nonce','$disp_digest','$command_signature','$signer_fingerprint',pg_catalog.date_trunc('second',now()),pg_catalog.date_trunc('second',now())+interval '5 minutes')::text,'')" | tail -1)
if [ "$disp_admitted" != "$disp_command" ]; then
  echo "managed dispatch race fixture could not admit its command" >&2
  exit 1
fi
for i in 1 2 3 4 5 6; do
  psql -qAt -c "set role sentinel_dispatcher; select public.sentinel_managed_begin_dispatch('$org','$disp_command')"     | tail -1 >"$tmp/dispatch-$i" 2>"$tmp/dispatch-$i.err" &
done
wait
if grep -h . "$tmp"/dispatch-{1,2,3,4,5,6}.err >/dev/null 2>&1; then
  echo "managed dispatch race produced PostgreSQL errors" >&2
  cat "$tmp"/dispatch-{1,2,3,4,5,6}.err >&2
  exit 1
fi
dispatch_claimed=$(cat "$tmp"/dispatch-{1,2,3,4,5,6} 2>/dev/null | grep -c '^claimed$' || true)
dispatch_reconciled=$(cat "$tmp"/dispatch-{1,2,3,4,5,6} 2>/dev/null | grep -c '^already_claimed$' || true)
dispatch_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_dispatch_claims where organization_id='$org' and command_id='$disp_command'")
if [ "$dispatch_claimed" != "1" ] || [ "$dispatch_reconciled" != "5" ] || [ "$dispatch_rows" != "1" ]; then
  echo "managed dispatch race failed: $dispatch_claimed claimed, $dispatch_reconciled reconciled, $dispatch_rows rows" >&2
  exit 1
fi
dispatch_audit_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$disp_command' and action='begin_dispatch'")
dispatch_audit_claimed=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$disp_command' and action='begin_dispatch' and outcome='claimed'")
dispatch_audit_reconciled=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and command_id='$disp_command' and action='begin_dispatch' and outcome='already_claimed'")
audit_chain_broken=$(psql -qAtc "select count(*) from (select lag(row_hash) over (order by sequence) expected,previous_hash from public.sentinel_managed_audit_events where organization_id='$org') links where coalesce(expected,'') is distinct from coalesce(previous_hash,'')")
if [ "$dispatch_audit_rows" != "6" ] || [ "$dispatch_audit_claimed" != "1" ] || [ "$dispatch_audit_reconciled" != "5" ] || [ "$audit_chain_broken" != "0" ]; then
  echo "managed dispatch audit race failed: $dispatch_audit_rows rows, $dispatch_audit_claimed claimed, $dispatch_audit_reconciled reconciled, $audit_chain_broken broken links" >&2
  exit 1
fi

# Concurrent exact enrollment withdrawal converges on one revocation row. One
# winning transaction withdraws the outstanding rotation invitation as a
# truthful side effect; retries reconcile without duplicating either fact.
withdraw_rotation_invitation=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select (public.sentinel_managed_invite_rotation('$org','$asset','$enrollment')->>'invitation')" | tail -1)
if ! printf '%s' "$withdraw_rotation_invitation" | grep -Eq '^[0-9a-f-]{36}$'; then
  echo "managed withdrawal race fixture could not issue its rotation invitation" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_revoke_enrollment('$org','$asset','$enrollment')"     | tail -1 >"$tmp/withdraw-enrollment-$i" 2>"$tmp/withdraw-enrollment-$i.err" &
done
wait
if grep -h . "$tmp"/withdraw-enrollment-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed enrollment-withdrawal race produced PostgreSQL errors" >&2
  cat "$tmp"/withdraw-enrollment-{1,2,3,4}.err >&2
  exit 1
fi
withdrawal_trues=$(cat "$tmp"/withdraw-enrollment-{1,2,3,4} 2>/dev/null | grep -c '^t$' || true)
withdrawal_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollment_revocations where organization_id='$org' and enrollment_id='$enrollment'")
withdrawal_first_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='revoke_enrollment' and outcome='revoked' and detail->>'target_enrollment_id'='$enrollment'")
withdrawal_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='revoke_enrollment' and outcome='already_revoked' and detail->>'target_enrollment_id'='$enrollment'")
withdrawal_invitation_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_rotation_invitation' and outcome='withdrawn' and detail->>'target_invitation_id'='$withdraw_rotation_invitation' and detail->>'revoked_enrollment_id'='$enrollment'")
withdrawal_invitation_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_rotation_invitations where id='$withdraw_rotation_invitation' and withdrawn_at is not null and withdrawn_by='$owner'")
if [ "$withdrawal_trues" != "4" ] || [ "$withdrawal_rows" != "1" ] || [ "$withdrawal_first_audit" != "1" ] || [ "$withdrawal_retry_audit" != "3" ] || [ "$withdrawal_invitation_audit" != "1" ] || [ "$withdrawal_invitation_rows" != "1" ]; then
  echo "managed enrollment-withdrawal race failed: $withdrawal_trues true, rows $withdrawal_rows, audits $withdrawal_first_audit/$withdrawal_retry_audit, invitation audit $withdrawal_invitation_audit, invitation row $withdrawal_invitation_rows" >&2
  exit 1
fi

# Concurrent exact managed-asset offboarding converges on one terminal fact.
# The winning transaction withdraws the outstanding invitations and revokes
# the enrollment; retries reconcile without duplicating either side effect.
offboard_asset=$(psql -qAtc "insert into public.sentinel_assets(organization_id,kind,identifier,created_by) values ('$org','host','198.51.100.83','$owner') returning id")
offboard_invite_json=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_invite('$org','$offboard_asset')" | tail -1)
offboard_invitation=$(printf '%s' "$offboard_invite_json" | sed -n 's/.*"invitation": "\([^"]*\)".*/\1/p')
offboard_token=$(printf '%s' "$offboard_invite_json" | sed -n 's/.*"token": "\([^"]*\)".*/\1/p')
if [ -z "$offboard_invitation" ] || [ -z "$offboard_token" ]; then
  echo "managed offboarding race fixture could not create its invitation" >&2
  exit 1
fi
offboard_digest=$(printf '%s' "$offboard_token" | sha256sum | cut -d' ' -f1)
offboard_enrollment=$(psql -qAtc "select coalesce(public.sentinel_managed_consume_invite('$org','$offboard_asset','$offboard_invitation','$offboard_digest','f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9')::text,'')")
offboard_open_invitation=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select (public.sentinel_managed_invite('$org','$offboard_asset')->>'invitation')" | tail -1)
offboard_rotation_invitation=$(psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select (public.sentinel_managed_invite_rotation('$org','$offboard_asset','$offboard_enrollment')->>'invitation')" | tail -1)
if ! printf '%s' "$offboard_enrollment" | grep -Eq '^[0-9a-f-]{36}$' || ! printf '%s' "$offboard_open_invitation" | grep -Eq '^[0-9a-f-]{36}$' || ! printf '%s' "$offboard_rotation_invitation" | grep -Eq '^[0-9a-f-]{36}$'; then
  echo "managed offboarding race fixture could not prepare its enrollment and invitations" >&2
  exit 1
fi
for i in 1 2 3 4; do
  psql -qAt -c "set role authenticated; select set_config('request.jwt.claim.sub','$owner',false); select public.sentinel_managed_offboard_asset('$org','$offboard_asset')"     | tail -1 >"$tmp/offboard-asset-$i" 2>"$tmp/offboard-asset-$i.err" &
done
wait
if grep -h . "$tmp"/offboard-asset-{1,2,3,4}.err >/dev/null 2>&1; then
  echo "managed asset-offboarding race produced PostgreSQL errors" >&2
  cat "$tmp"/offboard-asset-{1,2,3,4}.err >&2
  exit 1
fi
offboard_trues=$(cat "$tmp"/offboard-asset-{1,2,3,4} 2>/dev/null | grep -c '^t$' || true)
offboard_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_asset_offboardings where organization_id='$org' and asset_id='$offboard_asset'")
offboard_first_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='offboard_asset' and outcome='offboarded' and detail->>'target_asset_id'='$offboard_asset'")
offboard_retry_audit=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='offboard_asset' and outcome='already_offboarded' and detail->>'target_asset_id'='$offboard_asset'")
offboard_revocation_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_enrollment_revocations where organization_id='$org' and enrollment_id='$offboard_enrollment'")
offboard_invitation_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_invitations where id='$offboard_open_invitation' and withdrawn_at is not null")
offboard_rotation_rows=$(psql -qAtc "select count(*) from public.sentinel_managed_rotation_invitations where id='$offboard_rotation_invitation' and withdrawn_at is not null")
offboard_archived=$(psql -qAtc "select count(*) from public.sentinel_assets where id='$offboard_asset' and archived_at is not null")
offboard_audit_revocations=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='revoke_enrollment' and outcome='revoked' and detail->>'target_enrollment_id'='$offboard_enrollment' and detail->>'offboarded_asset_id'='$offboard_asset'")
offboard_audit_invitations=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_invitation' and outcome='withdrawn' and detail->>'target_invitation_id'='$offboard_open_invitation' and detail->>'offboarded_asset_id'='$offboard_asset'")
offboard_audit_rotations=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='withdraw_rotation_invitation' and outcome='withdrawn' and detail->>'target_invitation_id'='$offboard_rotation_invitation' and detail->>'offboarded_asset_id'='$offboard_asset'")
if [ "$offboard_trues" != "4" ] || [ "$offboard_rows" != "1" ] || [ "$offboard_first_audit" != "1" ] || [ "$offboard_retry_audit" != "3" ] || [ "$offboard_revocation_rows" != "1" ] || [ "$offboard_invitation_rows" != "1" ] || [ "$offboard_rotation_rows" != "1" ] || [ "$offboard_archived" != "1" ] || [ "$offboard_audit_revocations" != "1" ] || [ "$offboard_audit_invitations" != "1" ] || [ "$offboard_audit_rotations" != "1" ]; then
  echo "managed asset-offboarding race failed: $offboard_trues true, rows $offboard_rows, audits $offboard_first_audit/$offboard_retry_audit, side effects $offboard_revocation_rows/$offboard_invitation_rows/$offboard_rotation_rows, archived $offboard_archived, side-effect audits $offboard_audit_revocations/$offboard_audit_invitations/$offboard_audit_rotations" >&2
  exit 1
fi

# Concurrent exact export-anchor calls serialize on the same organization
# chain lock. One call appends the anchor; the others reconcile that same row
# instead of duplicating evidence.
anchor_before=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='anchor_export'")
for i in 1 2 3 4 5 6; do
  psql -qAt -c "set role sentinel_audit_exporter; with once as (select public.sentinel_managed_audit_anchor_export('$org') as a) select (a->>'appended')||'|'||(a->>'sequence')||'|'||(a->>'row_hash') from once"     | tail -1 >"$tmp/audit-anchor-$i" 2>"$tmp/audit-anchor-$i.err" &
done
wait
if grep -h . "$tmp"/audit-anchor-{1,2,3,4,5,6}.err >/dev/null 2>&1; then
  echo "managed audit-anchor race produced PostgreSQL errors" >&2
  cat "$tmp"/audit-anchor-{1,2,3,4,5,6}.err >&2
  exit 1
fi
anchor_appended=$(cat "$tmp"/audit-anchor-{1,2,3,4,5,6} 2>/dev/null | grep -c '^true|' || true)
anchor_reconciled=$(cat "$tmp"/audit-anchor-{1,2,3,4,5,6} 2>/dev/null | grep -c '^false|' || true)
anchor_identities=$(cat "$tmp"/audit-anchor-{1,2,3,4,5,6} 2>/dev/null | sed 's/^[^|]*|//' | sort -u | wc -l | tr -d ' ')
anchor_after=$(psql -qAtc "select count(*) from public.sentinel_managed_audit_events where organization_id='$org' and action='anchor_export'")
anchor_chain_broken=$(psql -qAtc "select count(*) from (select lag(row_hash) over (order by sequence) expected,previous_hash from public.sentinel_managed_audit_events where organization_id='$org') links where coalesce(expected,'') is distinct from coalesce(previous_hash,'')")
if [ "$anchor_before" != "0" ] || [ "$anchor_appended" != "1" ] || [ "$anchor_reconciled" != "5" ] || [ "$anchor_identities" != "1" ] || [ "$anchor_after" != "1" ] || [ "$anchor_chain_broken" != "0" ]; then
  echo "managed audit-anchor race failed: before $anchor_before, appended $anchor_appended, reconciled $anchor_reconciled, identities $anchor_identities, rows $anchor_after, broken $anchor_chain_broken" >&2
  exit 1
fi

echo "MANAGED AUTHORITY RACE PASSED"
