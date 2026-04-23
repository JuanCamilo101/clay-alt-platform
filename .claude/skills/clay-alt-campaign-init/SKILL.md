---
name: clay-alt-campaign-init
description: Scaffold a new Clay Alt Platform campaign by creating campaigns/<name>/ with config.yml, seed-leads.csv, and routine-prompt.md, then inserting a row into the Supabase campaigns table. Use when launching a new outbound campaign on the Clay Alt Platform. Takes a campaign name and a few config parameters; produces a working campaign folder ready for the routine to execute.
allowed-tools: Read Write Bash
---

# clay-alt-campaign-init

One-step campaign scaffolder. Creates the file layout and the Supabase row so a new campaign can immediately be run through the platform's routine.

## When to use

- User says "create a new campaign", "scaffold campaign X", "start outbound for Y"
- You need a working `campaigns/<name>/` folder populated with defaults
- You want the campaign registered in Supabase so the routine can find it

## When NOT to use

- Campaign folder already exists (this skill does not overwrite — caller should `rm -rf campaigns/<name>/` first or pick a new name)
- The platform schema is not applied yet (no `campaigns` table to insert into)

## Inputs

Caller passes:
- `name` (required) — slug, e.g. `"energy-connector"`, `"saas-proc-leaders"`
- `offer_summary` (required) — 1-sentence description of what you're selling
- `audience` (required) — 1-sentence ICP description
- `route_to_instantly` (optional, default false) — gate for send step
- `instantly_campaign_id` (optional) — required if `route_to_instantly=true`

## Outputs

- Files written under `campaigns/<name>/`:
  - `config.yml` — campaign parameters
  - `seed-leads.csv` — empty template with header row
  - `routine-prompt.md` — the Claude Routine prompt customized for this campaign
- One row inserted into Supabase `campaigns` table
- Final stdout: JSON `{"campaign_id":"uuid","path":"campaigns/<name>"}`

## How

### Step 1: Validate

Check `campaigns/<name>/` does not exist. If it does, exit 1 with a clear error. Validate `name` matches `^[a-z0-9][a-z0-9-]*$` (safe slug).

### Step 2: Create the files

Write these three files with the content templates from `platform/README.md` (or the canonical templates in `campaigns/reference/`):
- `config.yml` — copy from `campaigns/reference/config.yml`, overwrite `name`, `offer_summary`, `audience`, `route_to_instantly`, and `instantly_campaign_id` from inputs.
- `seed-leads.csv` — header row only: `domain,company,first_name,last_name,title,email_hint`
- `routine-prompt.md` — copy from `campaigns/reference/routine-prompt.md`, substitute `{{ campaign_name }}` tokens with the new name.

### Step 3: Insert into Supabase

Source `platform/lib/supabase.sh`. Call:

```bash
sb_insert campaigns "$(jq -n \
  --arg name  "$NAME" \
  --argjson cfg "$CONFIG_JSON" \
  '{name:$name, config:$cfg, active:true}')"
```

where `CONFIG_JSON` is the parsed YAML-to-JSON of the newly-written `config.yml`.

### Step 4: Emit the result

Print `{"campaign_id":"<id-from-insert>","path":"campaigns/<name>"}` to stdout.

## Gotchas

- YAML → JSON conversion for the `config` column: use `yq -o json` if installed, else a one-off Python call (`python -c "import yaml,json,sys; print(json.dumps(yaml.safe_load(sys.stdin)))" < config.yml`).
- The Supabase `name` column is `UNIQUE` — a duplicate name will 409. Catch and report as "campaign already registered" with an ID lookup.
