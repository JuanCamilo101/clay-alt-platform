---
name: clay-alt-generate-copy
description: Generate personalized cold email copy (subject + body) for one enriched lead. Input is a JSON lead record + a copy template from the campaign config; output is strict JSON with `copy_subject` and `copy_body`. Use in the Clay Alt Platform after a lead reaches status='enriched' and has a valid email. Skips leads without a verified-email-or-strong-guess to save tokens.
allowed-tools: Bash
---

# clay-alt-generate-copy

Takes one enriched lead and the campaign's copy template, returns personalized subject + body as strict JSON. Only called after the verify step — no token spend on leads that'll never send.

## When to use

- Lead status = `'enriched'` AND (`email_verified = true` OR campaign config allows unverified-email copy)
- You have the campaign's copy template loaded from `campaigns.config.copy_template`

## When NOT to use

- Lead has no `email` or `email_guess` (no point personalizing for a null recipient)
- `copy_body` already populated (idempotent — skip unless explicitly regenerating)
- You're doing bulk A/B test copy variants — use a separate variant-generation skill

## Input contract

Caller passes a JSON object on stdin with:

```json
{
  "lead": {
    "company": "Stripe",
    "first_name": "Patrick",
    "title": "CEO",
    "domain": "stripe.com",
    "enrichment": { ... },
    ...
  },
  "template": {
    "subject": "{{ hook }} — {{ company }}",
    "body": "Hey {{ first_name }},\n\n{{ hook_line }}\n\n{{ value_prop }}\n\n{{ cta }}"
  },
  "campaign": {
    "name": "reference",
    "offer_summary": "cheaper Clay alternative for B2B lead-gen teams",
    "audience": "B2B ops teams running outbound"
  }
}
```

## Output contract

**Print exactly one JSON object to stdout.** Schema:

```json
{
  "copy_subject": "Clay's $500/mo gutting your ops budget?",
  "copy_body": "Hey Patrick,\n\nSaw Stripe's recent push into...\n\n..."
}
```

No markdown fences, no preamble, no explanation. If you cannot personalize (insufficient data), emit `{"copy_subject": null, "copy_body": null, "notes": "why"}` and exit 0 — the caller will leave the lead at `status='enriched'` and skip send.

## How

### Step 1: Fill template placeholders

Replace each `{{ var }}` in the template. Source priority:
1. `lead.<var>` (e.g. `{{ first_name }}` → `lead.first_name`)
2. `campaign.<var>` (e.g. `{{ offer_summary }}`)
3. Derived via one line of reasoning (see below)

### Step 2: Derive personalization slots

For template variables not in the lead data, derive them in ONE sentence of thinking each:
- `{{ hook }}` or `{{ hook_line }}` — a short, concrete personalization drawn from `lead.enrichment` (recent news, company description, role seniority). Must be specific to this company; generic openers are worthless.
- `{{ value_prop }}` — tie the campaign's `offer_summary` to the lead's likely pain, in one sentence.
- `{{ cta }}` — the template usually provides this; if not, use "Worth a 10-minute call?"

### Step 3: Tone + length guardrails

- Subject line: under 50 characters, lowercase, no "Quick question" / "Following up" clichés.
- Body: 60–80 words total. Plain text, no HTML. One paragraph or two max.
- No emojis unless campaign config explicitly sets `allow_emojis: true`.
- No "I hope this finds you well", "I came across your profile", "circling back" — these tank reply rates.

### Step 4: Validate before emit

Before printing, confirm:
- Every `{{ var }}` has been replaced (no literal `{{` in output).
- `copy_subject` fits the subject-line rules.
- `copy_body` does not contain the lead's email address, campaign name, or any internal identifiers.

### Step 5: Emit

One JSON object, stdout, done. No extra text.

## Token cost

~400 input + ~200 output tokens per lead = roughly $0.003 per lead on Sonnet. 100 leads/day ≈ $9/month.

## Anti-patterns (don't do these)

- Don't invent facts about the company. If `lead.enrichment.recent_news` is null, use role seniority or industry instead — never fabricate.
- Don't include stats ("30% increase", "top 1%") unless they appear verbatim in the enrichment.
- Don't end with a meeting link or booking URL — the CTA should prompt a reply, not a calendar click.
