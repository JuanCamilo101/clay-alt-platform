# Clay Alt Platform

Reusable B2B lead-gen infrastructure. Replaces Clay.com at ~$100/mo instead of ~$500/mo.

**Stack:** Claude Code (Max plan) + Supabase + Exa MCP + Instantly. No TypeScript, no Python, no Trigger.dev. Bash + `claude -p` + curl, plus a library of SKILL.md files.

## Mental model

```
┌──────────────────┐
│  Claude Routine  │  daily cron, runs in Anthropic's cloud
│  (routine-       │
│   generator)     │
└────────┬─────────┘
         │ reads
         v
┌──────────────────┐      ┌────────────────────────┐
│  Supabase        │<---->│  Enrichment skills     │
│  - campaigns     │      │  - enrich-via-exa      │  (fixed shape)
│  - leads         │      │  - claygent            │  (arbitrary shape)
│  (enrichment     │      │  - (future providers)  │
│   JSONB holds    │      └────────────────────────┘
│   claygent.*)    │
└────────┬─────────┘
         │
         v
┌──────────────────┐
│  Instantly       │  (v1 gated off — verified-email-only)
└──────────────────┘
```

## How to add a provider (v2+)

Adding a new enrichment provider takes 3 files, no orchestrator changes:

1. `.claude/skills/clay-alt-enrich-via-<name>/SKILL.md` — follows the same input/output contract as `clay-alt-enrich-via-exa`. Strict JSON output to stdout.
2. (Optional) `platform/lib/<name>.sh` — thin curl wrapper if the provider's API is complex.
3. Add `"clay-alt-enrich-via-<name>"` to the `PROVIDERS=(...)` array in `platform/lib/waterfall.sh`, in priority order.

That's it. The waterfall will automatically try the new provider in sequence.

**Priority order guidance:**
- Cheapest first if data quality is similar
- Most accurate first if you're willing to pay for quality
- Put specialized providers (e.g. LinkedIn-only) for specific lead types behind a routing check rather than in the global waterfall

## How to add a campaign

```
claude -p "Run clay-alt-campaign-init with name=my-new-campaign, offer_summary='...', audience='...'"
```

This creates `campaigns/my-new-campaign/` with `config.yml`, `seed-leads.csv`, and `routine-prompt.md`, and inserts a row in Supabase. Edit the files for campaign-specific copy and ICP, then register the routine:

```
claude -p "Create a Claude Routine from campaigns/my-new-campaign/routine-prompt.md, scheduled daily 07:03 UTC"
```

## v1 constraints (what's disabled until you add paid providers)

- Email verification is pattern-guessing only (no ZeroBounce/NeverBounce/Hunter)
- `route_to_instantly: false` on all campaigns by default — the pipeline stops at `status='copy_ready'`
- Enrichment coverage is limited to what Exa can surface (company info + LinkedIn URL + contact name). Expect ~60–70% hit rate.

Flip the Instantly gate only after adding a real verifier provider; sending unverified emails tanks inbox reputation in under a week.

## Environment

Required in `.env` at the repo root:
```
SUPABASE_URL=https://<ref>.supabase.co
SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
SUPABASE_SECRET_KEY=sb_secret_...
SUPABASE_DB_PASSWORD=...
```

Optional (v2):
```
INSTANTLY_API_KEY=...
APOLLO_API_KEY=...
# etc.
```

`EXA_API_KEY` is read from the user's global env — already configured per `CLAUDE.md`.

## Directory layout

```
platform/
  schema/001_init.sql        — Supabase DDL (apply once)
  lib/supabase.sh            — curl wrapper around REST
  lib/instantly.sh           — curl wrapper around Instantly
  lib/waterfall.sh           — orchestrates providers per lead
  README.md                  — this file
campaigns/
  <name>/config.yml          — ICP, copy templates, gates
  <name>/seed-leads.csv      — initial lead list
  <name>/routine-prompt.md   — the Claude Routine prompt
.claude/skills/
  clay-alt-campaign-init/    — scaffold a new campaign
  clay-alt-enrich-via-exa/   — fixed-shape enrichment (provider #1)
  clay-alt-claygent/         — prompt-configurable research agent (arbitrary columns)
  clay-alt-generate-copy/    — AI copy per lead (can reference claygent results)
  clay-alt-route-to-instantly/ — send (gated)
```

## Verification

Before shipping any campaign to production:

1. `bash -c 'source platform/lib/supabase.sh && sb_ping'` returns `supabase OK`
2. Run the reference campaign (`campaigns/reference/`) with `route_to_instantly: false`. ≥7/10 seed leads reach `status='copy_ready'`.
3. Spot-check 3 generated copy rows in Supabase Studio — no placeholder leakage (`{{ ... }}`), no fabricated facts.
4. Only then flip `route_to_instantly: true` for your first real campaign (and only after adding a paid email verifier).

## Cost at steady state (v1, ~1000 leads/month)

| Component | Cost |
|---|---|
| Claude Code Max | $100/mo |
| Supabase (free tier) | $0/mo |
| Exa API | ~$5–10/mo |
| **Total** | **~$110/mo** |

vs Clay's $500/mo plan — break-even threshold is obvious.
