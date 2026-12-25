#!/usr/bin/env bash
# Build and run the real Linux native-vault runtime drill. The drill uses a
# disposable HOME, session bus and Secret Service keyring; it never reads the
# developer's keyring or application data.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
apps=(invest wellness)
probe=()
while (($#)); do
  case "$1" in
    --apps) IFS=, read -ra apps <<<"$2"; shift 2 ;;
    --missing-service-probe) probe=(--missing-service-probe); shift ;;
    *) echo "linux_native_runtime: unknown option $1" >&2; exit 64 ;;
  esac
done

for app in "${apps[@]}"; do
  case "$app" in
    invest|wellness) ;;
    *) echo "linux_native_runtime: unsupported app $app" >&2; exit 64 ;;
  esac
  (
    cd "$root/apps/$app"
    flutter build linux --profile \
      --dart-define=SUPABASE_URL=https://example.invalid \
      --dart-define=SUPABASE_ANON_KEY=public-fixture
  )
done

if ((${#probe[@]})); then
  python3 "$root/tool/linux_native_runtime.py" --apps "$(IFS=,; echo "${apps[*]}")" "${probe[@]}"
else
  python3 "$root/tool/linux_native_runtime.py" --apps "$(IFS=,; echo "${apps[*]}")" --missing-service-check
fi
