#!/bin/sh
# Configure deployment-local scheduler wiring after product migrations. Secret
# values arrive only through the migration container environment; this script
# never prints them.
set -eu

: "${POSTGRES_HOST:=db}"
: "${POSTGRES_PORT:=5432}"
: "${POSTGRES_DB:=postgres}"
: "${POSTGRES_USER:=postgres}"
: "${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"
: "${PRODUCT:?PRODUCT is required}"

export PGPASSWORD="$POSTGRES_PASSWORD"

psql_admin() {
  psql -X -q -v ON_ERROR_STOP=1 \
    "host=$POSTGRES_HOST port=$POSTGRES_PORT dbname=$POSTGRES_DB user=$POSTGRES_USER" \
    "$@"
}

sql_literal() {
  printf '%s' "$1" | sed "s/'/''/g"
}

upsert_secret() {
  name=$1
  value=$2
  if [ -z "$value" ]; then
    echo "configure-runtime: missing required scheduler secret for $name" >&2
    exit 1
  fi
  qname=$(sql_literal "$name")
  qvalue=$(sql_literal "$value")
  {
    cat <<SQL
do \$\$
declare
  v_id uuid;
  v_current text;
begin
  select id into v_id from vault.secrets where name = '$qname';
  if v_id is null then
    perform vault.create_secret('$qvalue', '$qname', 'compatibility runtime scheduler wiring');
  else
    select decrypted_secret into v_current from vault.decrypted_secrets where id = v_id;
    if v_current is distinct from '$qvalue' then
      perform vault.update_secret(v_id, '$qvalue');
    end if;
  end if;
end
\$\$;
SQL
  } | psql_admin
}

edge_base=${EDGE_FUNCTION_BASE:-http://api-gw:8000/functions/v1}
qedge=$(sql_literal "$edge_base")
printf '%s\n' "alter database \"$POSTGRES_DB\" set app.settings.edge_function_base = '$qedge';" | psql_admin
printf '%s\n' "alter database \"$POSTGRES_DB\" set app.settings.allow_internal_edge_http = 'on';" | psql_admin

case "$PRODUCT" in
  wellness)
    test -n "${NOTIFY_CRON_KEY:-}" || { echo 'configure-runtime: NOTIFY_CRON_KEY is required' >&2; exit 1; }
    test -n "${COMMUNITY_CRON_KEY:-}" || { echo 'configure-runtime: COMMUNITY_CRON_KEY is required' >&2; exit 1; }
    upsert_secret portal_notify_key "$NOTIFY_CRON_KEY"
    upsert_secret community_moderate_key "$COMMUNITY_CRON_KEY"
    upsert_secret portal_notify_bearer "$ANON_KEY"
    upsert_secret community_moderate_bearer "$ANON_KEY"
    ;;
  press)
    upsert_secret press_desk_url "$edge_base/press-desk"
    upsert_secret press_sweep_secret "${PRESS_SWEEP_SECRET:-}"
    upsert_secret press_desk_anon_key "$ANON_KEY"
    ;;
  ops)
    upsert_secret ops_sweep_url "$edge_base/ops-sweep"
    upsert_secret ops_sweep_secret "${OPS_SWEEP_SECRET:-}"
    upsert_secret ops_sweep_anon_key "$ANON_KEY"
    ;;
  sentinel)
    upsert_secret sentinel_bot_url "$edge_base/sentinel-bot"
    upsert_secret sentinel_sweep_secret "${SENTINEL_SWEEP_SECRET:-}"
    upsert_secret sentinel_bot_anon_key "$ANON_KEY"
    ;;
  library)
    upsert_secret library-sweep-url "$edge_base/library-sweep"
    upsert_secret library-sweep-secret "${LIBRARY_SWEEP_SECRET:-}"
    ;;
  invest)
    upsert_secret invest_sweep_url "$edge_base/invest-bot"
    upsert_secret invest_sweep_secret "${INVEST_SWEEP_SECRET:-}"
    printf '%s\n' 'select invest_private.invest_schedule_sweep();' | psql_admin
    ;;
  *)
    echo "configure-runtime: unknown product $PRODUCT" >&2
    exit 2
    ;;
esac

echo "configure-runtime: deployment-local scheduler wiring is present"
