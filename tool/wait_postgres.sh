#!/usr/bin/env bash
# Wait for a disposable PostgreSQL server to stay genuinely usable.
# The postgres image first runs a socket-only temporary initialization server,
# stops it, then starts the durable TCP server. Neither one pg_isready answer
# nor one successful SQL read is enough: require a real read on the caller's
# path to remain successful across an interval before migrations or fixtures
# are applied.
set -euo pipefail

host=${1:?host required}
port=${2:?port required}
user=${3:?user required}
database=${4:-postgres}

first_success=0
ready=0
for _ in $(seq 1 150); do
  if pg_isready -h "$host" -p "$port" -U "$user" >/dev/null 2>&1 &&
    [[ "$(psql -X -h "$host" -p "$port" -U "$user" -d "$database" -Atc 'select 1' 2>/dev/null)" == "1" ]]; then
    now="$(date +%s%N)"
    if [[ "$first_success" -eq 0 ]]; then
      first_success="$now"
    elif (( now - first_success >= 2000000000 )); then
      ready=1
      break
    fi
  else
    first_success=0
  fi
  sleep 0.2
done

if [[ "$ready" -ne 1 ]]; then
  echo "PostgreSQL did not remain ready at $host:$port" >&2
  exit 1
fi
