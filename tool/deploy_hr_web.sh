#!/usr/bin/env bash
# Builds HR's web app and deploys it to dutiva.ca/app (ADR-0008 and
# ADR-0020 as amended): the Flutter build goes into the HR repo's
# public/app/ (ignored by Git there) and the Vercel CLI deploys the HR
# site with it, from the HR repo's link to its project.
#
#   tool/deploy_hr_web.sh <path to the HR repo>            # production
#   tool/deploy_hr_web.sh <path to the HR repo> --preview  # a preview only
#
# Before it: the core for the browser, on Linux (WSL here):
#   tool/build_web_core.sh hr
# Needs: Flutter, the Vercel CLI signed in, and HR's public Supabase
# address and anon key in HR_SUPABASE_URL and HR_SUPABASE_ANON_KEY (the
# anon key is public; never a service key).
set -euo pipefail

hr="${1:?usage: tool/deploy_hr_web.sh <hr repo> [--preview]}"
mode="${2:-}"
root="$(cd "$(dirname "$0")/.." && pwd)"
url="${HR_SUPABASE_URL:?set HR_SUPABASE_URL}"
anon="${HR_SUPABASE_ANON_KEY:?set HR_SUPABASE_ANON_KEY}"

[[ -f "$root/apps/hr/web/pkg/dutiva_bridge_bg.wasm" ]] || {
  echo "deploy_hr_web: no core for the browser; run tool/build_web_core.sh hr first" >&2
  exit 1
}
[[ -f "$hr/vercel.json" && -d "$hr/.vercel" ]] || {
  echo "deploy_hr_web: $hr is not the HR repo linked to its Vercel project" >&2
  exit 1
}

# The base path is /app/; Git Bash would rewrite it into a Windows path.
(cd "$root/apps/hr" && MSYS_NO_PATHCONV=1 flutter build web --release --wasm \
  --no-web-resources-cdn --base-href /app/ \
  --dart-define=SUPABASE_URL="$url" --dart-define=SUPABASE_ANON_KEY="$anon")
(cd "$root" && dart run tool/web_shell.dart hr)

rm -rf "$hr/public/app"
cp -r "$root/apps/hr/build/web" "$hr/public/app"
# Never shipped: source maps and type declarations.
rm -f "$hr/public/app/flutter.js.map" "$hr/public/app/pkg/"*.d.ts

if [[ "$mode" == "--preview" ]]; then
  (cd "$hr" && vercel deploy --yes)
else
  (cd "$hr" && vercel deploy --prod --yes)
fi
