#!/usr/bin/env bash
# Instantly.ai REST wrapper — stub in v1.
# Only invoked when campaign.config.route_to_instantly == true.
#
# Usage:
#   source platform/lib/instantly.sh
#   instantly_ping
#   instantly_add_leads "$CAMPAIGN_ID" "$LEADS_JSON"
#
# Requires env: INSTANTLY_API_KEY (only when actually calling the API)

set -euo pipefail

INSTANTLY_BASE="${INSTANTLY_BASE:-https://api.instantly.ai/api/v2}"

# instantly_ping — sanity check. Returns 0 if key works.
instantly_ping() {
  [[ -z "${INSTANTLY_API_KEY:-}" ]] && { echo "instantly: INSTANTLY_API_KEY not set" >&2; return 1; }
  local status
  status=$(curl -sS -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $INSTANTLY_API_KEY" \
    "$INSTANTLY_BASE/campaigns")
  [[ "$status" == "200" ]] && { echo "instantly OK"; return 0; }
  echo "instantly FAIL (HTTP $status)" >&2
  return 1
}

# instantly_add_leads <campaign_id> <leads_json_array>
# leads_json_array: [{"email":"...","first_name":"...","personalization":"..."}]
# Max 500 leads per call. Returns the API response body.
instantly_add_leads() {
  local cid="$1" leads="$2"
  : "${INSTANTLY_API_KEY:?INSTANTLY_API_KEY must be set}"

  local body
  body=$(jq -n \
    --arg cid "$cid" \
    --argjson leads "$leads" \
    '{campaign_id: $cid, leads: $leads}')

  curl -sS -f \
    -H "Authorization: Bearer $INSTANTLY_API_KEY" \
    -H "Content-Type: application/json" \
    -X POST "$INSTANTLY_BASE/leads/list" \
    -d "$body"
}
