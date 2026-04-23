#!/usr/bin/env bash
# Waterfall enrichment orchestrator.
#
# Iterates provider skills in order for a single lead. Stops on the first
# provider that returns a "good enough" result (configurable threshold).
# Records every attempt to leads.provider_raw for debugging.
#
# In v1 only one provider exists (clay-alt-enrich-via-exa). The skeleton is
# the point — adding providers in v2 is one line in the PROVIDERS array.
#
# Usage:
#   source platform/lib/supabase.sh
#   source platform/lib/waterfall.sh
#   waterfall_one "$LEAD_ID" "$DOMAIN"
#
# Requires env: SUPABASE_URL, SUPABASE_SECRET_KEY, plus anything the providers need.

set -euo pipefail

# Ordered list of provider skills. Waterfall short-circuits on first hit.
PROVIDERS=(
  "clay-alt-enrich-via-exa"
  # v2 additions:
  # "clay-alt-enrich-via-apollo"
  # "clay-alt-enrich-via-clearbit"
  # "clay-alt-find-via-linkup"
)

# waterfall_one <lead_id> <domain>
# Side effects: updates the leads row in Supabase on success.
# Returns 0 on enrichment success, 1 if every provider failed.
waterfall_one() {
  local lead_id="$1" domain="$2"
  local provider result company linkedin first_name
  local raw_acc='{}'

  for provider in "${PROVIDERS[@]}"; do
    echo "[waterfall] trying $provider for $domain" >&2

    # Invoke the provider skill via claude -p. The skill prints strict JSON.
    if ! result=$(claude -p "Run skill $provider with input {\"domain\":\"$domain\"}. Print only the JSON output." \
        --allowed-tools "mcp__exa__web_search_exa mcp__exa__crawling_exa Bash" \
        --output-format text 2>/dev/null); then
      echo "[waterfall] $provider errored, trying next" >&2
      raw_acc=$(jq --arg p "$provider" --arg v "error" '. + {($p):$v}' <<<"$raw_acc")
      continue
    fi

    # Extract required fields
    company=$(echo "$result"    | jq -r '.company // empty')
    linkedin=$(echo "$result"   | jq -r '.linkedin_url // empty')
    first_name=$(echo "$result" | jq -r '.first_name // empty')

    # Log the attempt
    raw_acc=$(jq --arg p "$provider" --argjson r "$result" '. + {($p):$r}' <<<"$raw_acc")

    # Accept if we have company + (linkedin OR first_name) — tunable threshold
    if [[ -n "$company" && ( -n "$linkedin" || -n "$first_name" ) ]]; then
      echo "[waterfall] $provider HIT for $domain" >&2

      # Build the UPDATE payload from the provider result + accumulated raw
      local patch
      patch=$(jq -n \
        --argjson r "$result" \
        --argjson raw "$raw_acc" \
        '{
          status: "enriched",
          company:      $r.company,
          first_name:   $r.first_name,
          last_name:    $r.last_name,
          title:        $r.title,
          email:        $r.email_guess,
          linkedin_url: $r.linkedin_url,
          enrichment:   $r,
          provider_raw: $raw
        }')

      sb_update leads "id=eq.$lead_id" "$patch" >/dev/null
      return 0
    fi
  done

  # Every provider failed — log the attempts and mark as dead.
  local dead_patch
  dead_patch=$(jq -n --argjson raw "$raw_acc" '{status: "dead", provider_raw: $raw}')
  sb_update leads "id=eq.$lead_id" "$dead_patch" >/dev/null
  echo "[waterfall] ALL providers failed for $domain" >&2
  return 1
}

# waterfall_batch <campaign_id>
# Enriches every lead in the campaign with status='scraped'. Skips dead rows.
waterfall_batch() {
  local cid="$1"
  local leads count hit=0 miss=0

  leads=$(sb_select leads "campaign_id=eq.$cid&status=eq.scraped&select=id,domain")
  count=$(jq 'length' <<<"$leads")
  echo "[waterfall_batch] $count scraped leads for campaign $cid" >&2

  while IFS= read -r row; do
    local id domain
    id=$(jq -r '.id' <<<"$row")
    domain=$(jq -r '.domain' <<<"$row")
    if waterfall_one "$id" "$domain"; then
      hit=$((hit + 1))
    else
      miss=$((miss + 1))
    fi
  done < <(jq -c '.[]' <<<"$leads")

  echo "[waterfall_batch] done: $hit enriched, $miss dead" >&2
  jq -n --argjson h "$hit" --argjson m "$miss" '{enriched:$h, dead:$m}'
}
