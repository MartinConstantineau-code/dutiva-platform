#!/usr/bin/env bash
# Builds Careers' web app and deploys it to dutiva.ca/careers/portal (ADR-0008
# and ADR-0026, decision 7): the Flutter build goes into the HR repo's
# public/careers/portal/ (ignored by Git there) and the Vercel CLI deploys the HR
# site with it, from the HR repo's link to its project.
#
#   tool/deploy_careers_web.sh <path to the HR repo>            # production
#   tool/deploy_careers_web.sh <path to the HR repo> --preview  # a preview only
#
# Before it: the core for the browser, on Linux (WSL here):
#   tool/build_web_core.sh careers
# Careers runs on HR's project (ADR-0026, decision 2). Needs: Flutter, the
# Vercel CLI signed in, and HR's public Supabase
# address and anon key in HR_SUPABASE_URL and HR_SUPABASE_ANON_KEY (the
# anon key is public; never a service key).
set -euo pipefail

hr="${1:?usage: tool/deploy_careers_web.sh <hr repo> [--preview]}"
mode="${2:-}"
root="$(cd "$(dirname "$0")/.." && pwd)"
url="${HR_SUPABASE_URL:?set HR_SUPABASE_URL}"
anon="${HR_SUPABASE_ANON_KEY:?set HR_SUPABASE_ANON_KEY}"

[[ -f "$root/apps/careers/web/pkg/dutiva_bridge_bg.wasm" ]] || {
  echo "deploy_careers_web: no core for the browser; run tool/build_web_core.sh careers first" >&2
  exit 1
}
[[ -f "$hr/vercel.json" && -d "$hr/.vercel" ]] || {
  echo "deploy_careers_web: $hr is not the HR repo linked to its Vercel project" >&2
  exit 1
}

# The base path is /careers/portal/; Git Bash would rewrite it into a Windows path.
(cd "$root/apps/careers" && MSYS_NO_PATHCONV=1 flutter build web --release --wasm \
  --no-web-resources-cdn --base-href /careers/portal/ \
  --dart-define=SUPABASE_URL="$url" --dart-define=SUPABASE_ANON_KEY="$anon")
(cd "$root" && dart run tool/web_shell.dart careers)

rm -rf "$hr/public/careers/portal"
mkdir -p "$hr/public/careers"
cp -r "$root/apps/careers/build/web" "$hr/public/careers/portal"
# Never shipped: source maps and type declarations.
rm -f "$hr/public/careers/portal/flutter.js.map" "$hr/public/careers/portal/pkg/"*.d.ts

if [[ "$mode" == "--preview" ]]; then
  (cd "$hr" && vercel deploy --yes)
else
  (cd "$hr" && vercel deploy --prod --yes)
fi
