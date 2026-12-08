#!/usr/bin/env bash
# Real two-session contention; ONLY on a disposable migrated local database.
set -euo pipefail
[[ "${DUTIVA_DISPOSABLE_DB:-}" == 1 && -n "${TEST_DATABASE_URL:-}" ]] || {
  echo 'Set DUTIVA_DISPOSABLE_DB=1 and TEST_DATABASE_URL for a disposable DB' >&2; exit 2;
}
# Restrict to a local PostgreSQL address; never a live Supabase project.
case "$TEST_DATABASE_URL" in
  postgres://*@localhost:*/*|postgresql://*@localhost:*/*|postgres://*@127.0.0.1:*/*|postgresql://*@127.0.0.1:*/*) ;;
  *) echo 'A loopback database URL is required' >&2; exit 2 ;;
esac
psqlq() { psql "$TEST_DATABASE_URL" -X -qAt -v ON_ERROR_STOP=1 "$@"; }
tmp="$(mktemp -d)"
cleanup() {
  psqlq -c "delete from auth.users where id='00000000-0000-4000-8000-00000000f601'" >/dev/null || true
  rm -rf "$tmp"
}
# Use a different fixture identity from the sequential suite. Refuse existing
# fixtures before enabling cleanup so unrelated records cannot be removed.
if [[ "$(psqlq -c "select count(*) from auth.users where id='00000000-0000-4000-8000-00000000f601'")" != 0 ]]; then
  rm -rf "$tmp"; echo 'Fixture already exists; use a fresh test DB' >&2; exit 2
fi
trap cleanup EXIT
psqlq <<'SQL'
begin;
insert into auth.users(id) values ('00000000-0000-4000-8000-00000000f601');
insert into public.candidate_profiles(id,user_id) values
 ('00000000-0000-4000-8000-00000000f611','00000000-0000-4000-8000-00000000f601');
insert into public.candidate_agent_settings(user_id,enabled,autonomy,daily_apply_cap,boards,
 auto_submit_consented_at,auto_submit_consent_version,auto_submit_consented_cap)
values ('00000000-0000-4000-8000-00000000f601',true,'auto_submit',1,
 '[{"ats":"greenhouse","slug":"fixture"}]','2026-12-07T00:00:00Z','fixture-v1',1);
insert into public.candidate_discovered_jobs(id,candidate_id,source,external_id,board_slug)
select ('00000000-0000-4000-8000-00000000f62'||n)::uuid,
 '00000000-0000-4000-8000-00000000f611','greenhouse',n::text,'fixture' from generate_series(1,2) n;
insert into public.candidate_external_applications(id,candidate_id,discovered_job_id)
select ('00000000-0000-4000-8000-00000000f63'||n)::uuid,
 '00000000-0000-4000-8000-00000000f611',('00000000-0000-4000-8000-00000000f62'||n)::uuid
 from generate_series(1,2) n;
commit;
SQL
claim() {
  local n="$1"
  psqlq <<SQL
begin;
set local statement_timeout = '15s';
select public.reserve_candidate_submission(
 '00000000-0000-4000-8000-00000000f601',
 '00000000-0000-4000-8000-00000000f611',
 '00000000-0000-4000-8000-00000000f63${n}',
 true,'2026-12-07T00:00:00Z','fixture-v1','greenhouse','fixture','${n}');
select pg_sleep(1);
commit;
SQL
}
claim 1 >"$tmp/first" & first=$!
claim 2 >"$tmp/second" & second=$!
wait "$first"; wait "$second"
actual="$(cat "$tmp/first" "$tmp/second" | grep -E '^(reserved|cap_reached)$' | sort)"
[[ "$actual" == $'cap_reached\nreserved' ]] || { echo "Unexpected claims: $actual" >&2; exit 1; }
[[ "$(psqlq -c "select count(*) from public.candidate_submission_reservations where candidate_id='00000000-0000-4000-8000-00000000f611'")" == 1 ]]
echo 'PASS: two concurrent claims at cap=1 produce exactly one reservation'
