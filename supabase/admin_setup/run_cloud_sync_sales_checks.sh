#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
migration=supabase/migrations/20261203160000_cloud_sync_sales.sql
fixture=supabase/admin_setup/cloud_sync_sales_functional.sql
test "$(grep -c '^BEGIN;$' "$migration")" = 1
test "$(grep -c '^COMMIT;$' "$migration")" = 1
test "$(tail -n 1 "$migration")" = 'COMMIT;'
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
{ printf 'BEGIN;\n'; sed '/^BEGIN;$/d; /^COMMIT;$/d' "$migration"; cat "$fixture"; printf '\nROLLBACK;\n'; } > "$tmp"
# Explicit local-only connection; baseline schema must exist.
psql "host=127.0.0.1 port=54322 dbname=postgres user=postgres" -X -v ON_ERROR_STOP=1 -f "$tmp"
