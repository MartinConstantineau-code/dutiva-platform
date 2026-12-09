#!/usr/bin/env bash
# Prepare a non-mutating HR migration-push workdir. The repository keeps the
# complete archaeological duplicate-prefix history, but Supabase's remote
# ledger cannot represent two files with the same numeric version. Production
# already applied the duplicate files through historical manual ledger entries;
# the push workdir therefore keeps only the ledger-canonical 0024/0194 files.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dest="${1:?usage: tool/backend_hr_migration_workdir.sh <empty-output-directory>}"
if [[ -e "$dest" && -n "$(find "$dest" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "backend_hr_migration_workdir: destination is not empty: $dest" >&2
  exit 64
fi
mkdir -p "$dest"
cp -a "$root/backends/hr/." "$dest/"
rm -rf "$dest/supabase/.temp"
rm -f \
  "$dest/supabase/migrations/0024_reconcile_billing_schema.sql" \
  "$dest/supabase/migrations/0194_dutiva_pr_growth.sql"
echo "HR migration-push workdir prepared at $dest"
echo "Excluded already-applied duplicate-prefix archaeology: 0024_reconcile_billing_schema.sql, 0194_dutiva_pr_growth.sql"
