#!/bin/sh
# Deploys build/worker.js as the Cloudflare Worker "mark-brain".
# Needs CLOUDFLARE_API_TOKEN (Workers Scripts: Edit) and CLOUDFLARE_ACCOUNT_ID.
set -e
cd "$(dirname "$0")"
curl -sf -X PUT "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/workers/scripts/mark-brain" \
  -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  -F 'metadata={"main_module":"worker.js","compatibility_date":"2026-10-01"};type=application/json' \
  -F "worker.js=@build/worker.js;filename=worker.js;type=application/javascript+module" >/dev/null
echo deployed
