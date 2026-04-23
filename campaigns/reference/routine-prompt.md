# Routine — reference campaign

This is the prompt executed by the Claude Routine on schedule. Convert to a routine via `routine-generator`.

---

You are running the `reference` campaign pipeline for the Clay Alt Platform. Execute these steps in order. Stop and report if any step fails. All data reads/writes go through Supabase REST via `platform/lib/supabase.sh`.

## Setup

```bash
cd /workspace
set -a; source <(sed 's/\r$//' .env); set +a
source platform/lib/supabase.sh
source platform/lib/waterfall.sh
source platform/lib/instantly.sh
CAMPAIGN_NAME="reference"
```

Verify Supabase reachable: `sb_ping`. Exit on failure.

## 1. Load campaign row

```bash
CAMPAIGN_ROW=$(sb_select campaigns "name=eq.$CAMPAIGN_NAME&limit=1")
CAMPAIGN_ID=$(jq -r '.[0].id' <<<"$CAMPAIGN_ROW")
CONFIG=$(jq -r '.[0].config' <<<"$CAMPAIGN_ROW")
```

If `CAMPAIGN_ID` is null, the campaign is not registered in Supabase. Insert it from `campaigns/reference/config.yml` (requires yq), or exit with instruction to run `clay-alt-campaign-init`.

## 2. Scrape → seed the leads table

Read `campaigns/reference/seed-leads.csv`. For each row, check Supabase (`sb_select leads "campaign_id=eq.$CAMPAIGN_ID&domain=eq.<d>"`). Skip if exists. Insert via `sb_insert leads '{"campaign_id":"$CID","domain":"<d>","status":"scraped"}'`.

## 3. Waterfall enrich

```bash
waterfall_batch "$CAMPAIGN_ID"
```

Each `status='scraped'` lead goes through `clay-alt-enrich-via-exa`. On a non-null `company` plus `linkedin_url` OR `first_name`, the row transitions to `status='enriched'` with Exa's output merged in.

## 4. Verify (v1 pattern-only)

For each `status='enriched'` lead with a non-null `email` guess, check the pattern:
- `email` matches `^[a-z0-9._-]+@<lead.domain>$` (strict)
- `first_name` is non-null

If both true, patch `email_verified=true`. If not, leave `email_verified=false` — copy generation will skip.

## 4b. Claygent research (arbitrary per-lead columns)

For each `status='enriched'` lead with `email_verified=true`, loop over `config.claygent_prompts`. For each prompt:

1. **Cache check** — skip if `lead.enrichment.claygent.<key>` is already present and `created_at` within last 30 days.
2. **Invoke** — call `clay-alt-claygent` with `{ lead, prompt }`. The skill does its own Exa searches (bounded by `prompt.max_searches`).
3. **Merge** — patch `leads.enrichment` with the returned `{ value, confidence, sources, notes }` under `enrichment.claygent.<key>`. Use JSONB merge so you don't overwrite other claygent results.
4. **Cost cap** — if total `searches_used` across all prompts for this lead exceeds 10, skip remaining prompts and note it. Prevents runaway cost on pathological cases.

```bash
for prompt in $(echo "$CONFIG" | jq -c '.claygent_prompts[]? // empty'); do
  # pseudo — actual bash loops per lead per prompt
  RESULT=$(echo "{\"lead\": $LEAD, \"prompt\": $prompt}" | \
    claude -p "Run clay-alt-claygent on stdin. Print only JSON." \
    --allowed-tools "mcp__exa__web_search_exa mcp__exa__crawling_exa Bash" \
    --output-format text)
  KEY=$(echo "$prompt" | jq -r '.key')
  # Merge into enrichment.claygent.<key>
  PATCH=$(jq -n --arg k "$KEY" --argjson r "$RESULT" \
    '{enrichment: {claygent: {($k): $r}}}')
  sb_update leads "id=eq.$LEAD_ID" "$PATCH"
done
```

If `config.claygent_prompts` is null or empty, skip this step entirely.

## 5. Generate copy

For each `status='enriched'` lead with `email_verified=true`, call `clay-alt-generate-copy` passing the lead + campaign template. The template can reference claygent results via merge-field syntax (e.g. `{{ enrichment.claygent.recent_announcement.headline }}`) — this is what makes personalization specific rather than generic. Patch the row with `copy_subject`, `copy_body`, and `status='copy_ready'`.

## 6. Route (gated)

```bash
ROUTE_FLAG=$(jq -r '.route_to_instantly // false' <<<"$CONFIG")
if [[ "$ROUTE_FLAG" == "true" ]]; then
  claude -p "Run clay-alt-route-to-instantly for campaign $CAMPAIGN_ID" \
    --allowed-tools "Bash" --output-format text
else
  echo "route_to_instantly is false — stopping at copy_ready"
fi
```

## 7. Report

Count leads by status:

```bash
REPORT=$(sb_select leads "campaign_id=eq.$CAMPAIGN_ID&select=status" | jq 'group_by(.status) | map({status: .[0].status, count: length})')
echo "Campaign $CAMPAIGN_NAME complete: $REPORT"
```

If `config.slack_webhook_url` is non-null, POST the report there. Otherwise emit to stdout.

## Error handling

- Supabase unreachable → abort, no retries, alert via Slack (if configured).
- Enrichment failure on a single lead → row flagged `status='dead'`, loop continues.
- Copy generation failure on a single lead → row stays at `status='enriched'`, next run retries.
- Never escalate errors via `exit 1` mid-loop — one bad lead should not halt the whole campaign.

## Success criteria for the reference campaign

Measured via one SQL query at end of run:
- ≥7 of 10 leads reach `status='copy_ready'` (i.e., have non-null `company`, `linkedin_url`, `email`, `copy_body`)
- No rows stuck at `status='scraped'` (every row either enriched or dead)
- All `copy_body` values contain the company name (spot-check 3)
