# Clay Alt Platform

A Clay.com alternative for B2B outbound, built with Claude Code + Supabase + bash.

**~$110/mo all-in** vs Clay's ~$500/mo, for teams that want waterfall enrichment and campaign orchestration without the platform tax.

> ⚠️ **Scope honesty.** This is a scoped-down alternative, not a drop-in replacement. If you run 10-provider waterfalls across dozens of ICPs, Clay is probably still the right tool. If you run a handful of focused campaigns against narrow ICPs, this will carry the load.

## What's in the box

- **Supabase schema** (`platform/schema/001_init.sql`) — `campaigns` + `leads` tables with JSONB for flexible enrichment, a `lead_status` enum for pipeline stages, and a `UNIQUE(campaign_id, domain, email)` constraint so dedup is free.
- **Bash+curl helpers** (`platform/lib/*.sh`) — `sb_select`, `sb_insert`, `sb_upsert`, plus a `waterfall_one` orchestrator that iterates providers in priority order and short-circuits on first hit.
- **Skills library** (`.claude/skills/clay-alt-*`) — one Claude Code skill per pipeline stage. Enrich, research (claygent-style), generate copy, route to Instantly (gated off in v1). Add a provider by dropping a new SKILL.md + one line in the `PROVIDERS=(...)` array.
- **Reference campaign** (`campaigns/reference/`) — a working 10-company synthetic campaign. Start here to validate the pipeline end-to-end before running real traffic.

## Architecture

```
┌──────────────────┐
│  Claude Routine  │  daily cron in Anthropic's cloud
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

Pipeline: `scraped → enriched → copy_ready → queued → sent → replied/dead`. v1 stops at `copy_ready`.

## Quickstart

**Prerequisites:** Claude Code (Max plan recommended), Supabase project (free tier works), `bash`, `curl`, `jq`, Exa API key (free tier).

1. **Apply the schema.** Open Supabase Studio → SQL Editor → paste `platform/schema/001_init.sql` → Run.

2. **Set env.** Copy `.env.example` to `.env` and fill in:
   ```
   SUPABASE_URL=https://<ref>.supabase.co
   SUPABASE_SECRET_KEY=sb_secret_...
   EXA_API_KEY=...
   ```

3. **Load the helpers + ping.**
   ```bash
   source platform/lib/supabase.sh && sb_ping
   # → supabase OK
   ```

4. **Run the reference campaign.**
   ```bash
   claude -p "Run clay-alt-campaign-init with name=reference ..."
   # Then follow campaigns/reference/routine-prompt.md
   ```

5. **Verify end-to-end.** Check Supabase Studio — 10 leads should advance through `scraped → enriched → copy_ready`. Spot-check 3 generated copy rows for placeholder leakage (`{{ ... }}`) or fabricated facts. If clean, you're ready to launch a real campaign.

## Add a new campaign

```bash
claude -p "Run clay-alt-campaign-init with name=my-campaign, offer_summary='...', audience='...'"
```

This scaffolds `campaigns/my-campaign/` with `config.yml`, `seed-leads.csv`, `routine-prompt.md`, and inserts a row in Supabase. Edit the files for ICP-specific copy, then register a Claude Routine to run it daily.

## Add a new provider (v2+)

Three files, no orchestrator changes:

1. `.claude/skills/clay-alt-enrich-via-<name>/SKILL.md` — same input/output contract as `clay-alt-enrich-via-exa`. Strict JSON to stdout.
2. Optional: `platform/lib/<name>.sh` — thin curl wrapper if the provider's API is complex.
3. Append `"clay-alt-enrich-via-<name>"` to the `PROVIDERS=(...)` array in `platform/lib/waterfall.sh`, in priority order.

Done. The waterfall tries providers in sequence and short-circuits on first hit that passes the acceptance threshold.

## v1 constraints — read this before going live

- **Email verification is pattern-guessing only.** No ZeroBounce / NeverBounce / Hunter / LeadMagic integration yet. Roughly 60–70% of guessed emails land; the rest bounce.
- **`route_to_instantly: false`** on all campaigns by default. The pipeline stops at `copy_ready` — nothing is sent until you explicitly flip the gate per campaign.
- **Don't flip the Instantly gate without a real verifier.** Sending unverified emails tanks inbox reputation in under a week. Adding ZeroBounce or similar is a ~30-line skill.

## Cost (v1, ~1000 leads/month)

| Component | Cost |
|---|---|
| Claude Code Max | $100/mo |
| Supabase (free tier) | $0/mo |
| Exa API | ~$5–10/mo |
| **Total** | **~$110/mo** |

vs Clay's $500/mo — break-even is obvious once you're running real volume.

## What this is NOT

- Not a hosted SaaS. You run it yourself.
- Not a visual pipeline builder. It's YAML + bash + SKILL.md files.
- Not multi-tenant as shipped. Add your own auth layer if you need that.
- Not a replacement for Clay if you're happy there. Don't rip out working infrastructure.

## License

MIT — see `LICENSE`.

## Credit

Built on top of Anthropic's [Claude Code](https://claude.com/claude-code) and [Supabase](https://supabase.com). The architecture pattern (skills library + bash orchestration + AI routines) is a direct application of the techniques Nick Saraev teaches in the Claude Code Skills course.
