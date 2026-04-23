#!/usr/bin/env bash
# Supabase REST wrapper. Thin curl shim — no dependencies beyond bash + curl + jq.
#
# Usage:
#   source platform/lib/supabase.sh
#   sb_select leads "campaign_id=eq.$CID&status=eq.scraped&limit=50"
#   sb_insert leads '{"campaign_id":"...","domain":"stripe.com"}'
#   sb_update leads "id=eq.$LEAD_ID" '{"status":"enriched","company":"Stripe"}'
#
# Requires env: SUPABASE_URL, SUPABASE_SECRET_KEY (loaded from .env by caller)

set -euo pipefail

: "${SUPABASE_URL:?SUPABASE_URL must be set}"
: "${SUPABASE_SECRET_KEY:?SUPABASE_SECRET_KEY must be set}"

_SB_HDR=(
  -H "apikey: $SUPABASE_SECRET_KEY"
  -H "Authorization: Bearer $SUPABASE_SECRET_KEY"
  -H "Content-Type: application/json"
)

# sb_select <table> <query_string>
# Example: sb_select leads "status=eq.scraped&limit=10"
sb_select() {
  local table="$1" query="${2:-}"
  curl -sS -f "${_SB_HDR[@]}" "$SUPABASE_URL/rest/v1/$table?$query"
}

# sb_insert <table> <json_body>
# Returns inserted row(s) with all columns (Prefer: return=representation).
sb_insert() {
  local table="$1" body="$2"
  curl -sS -f "${_SB_HDR[@]}" \
    -H "Prefer: return=representation" \
    -X POST "$SUPABASE_URL/rest/v1/$table" \
    -d "$body"
}

# sb_update <table> <query_string> <json_body>
# Example: sb_update leads "id=eq.$ID" '{"status":"enriched"}'
sb_update() {
  local table="$1" query="$2" body="$3"
  curl -sS -f "${_SB_HDR[@]}" \
    -H "Prefer: return=representation" \
    -X PATCH "$SUPABASE_URL/rest/v1/$table?$query" \
    -d "$body"
}

# sb_upsert <table> <json_body>
# Uses ON CONFLICT on UNIQUE constraint. Body can be a single object or array.
sb_upsert() {
  local table="$1" body="$2"
  curl -sS -f "${_SB_HDR[@]}" \
    -H "Prefer: return=representation,resolution=merge-duplicates" \
    -X POST "$SUPABASE_URL/rest/v1/$table" \
    -d "$body"
}

# sb_count <table> <query_string>
# Returns exact count via Content-Range header.
sb_count() {
  local table="$1" query="${2:-}"
  curl -sS -f "${_SB_HDR[@]}" \
    -H "Prefer: count=exact" \
    -I "$SUPABASE_URL/rest/v1/$table?$query&select=id" \
    | grep -i '^content-range:' \
    | sed -E 's/.*\/([0-9]+).*/\1/' \
    | tr -d '\r\n'
}

# sb_ping — sanity check. Returns 0 if schema reachable with current key.
sb_ping() {
  local status
  status=$(curl -sS -o /dev/null -w "%{http_code}" "${_SB_HDR[@]}" "$SUPABASE_URL/rest/v1/")
  [[ "$status" == "200" ]] && { echo "supabase OK"; return 0; }
  echo "supabase FAIL (HTTP $status)" >&2
  return 1
}
